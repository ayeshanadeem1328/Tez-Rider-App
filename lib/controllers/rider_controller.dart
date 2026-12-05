import 'package:flutter/material.dart';
import '../screens/account_verification_screen.dart';
import '../services/verification_service.dart';
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/order_status.dart';
import '../models/personal_errand_model.dart';
import '../services/delivery_otp_dispatch_service.dart';
import '../services/errand_workflow_service.dart';
import '../services/financial_service.dart';
import '../services/order_workflow_service.dart';
import '../utils/product_variants.dart';
import 'current_user_controller.dart';

class RiderController extends GetxController {
  final _supabase = Supabase.instance.client;

  RxList<Map<String, dynamic>> availableOrders = <Map<String, dynamic>>[].obs;
  RxList<Map<String, dynamic>> availableTailoring = <Map<String, dynamic>>[].obs;
  RxList<PersonalErrand> availableErrands = <PersonalErrand>[].obs;
  RxMap<String, Map<String, dynamic>> errandOffers = <String, Map<String, dynamic>>{}.obs;
  Rx<Map<String, dynamic>?> currentOrder = Rx<Map<String, dynamic>?>(null);

  /// Every store delivery the rider holds right now (assigned → on the way).
  /// [currentOrder] is the one being worked on; the rest are listed on the map.
  RxList<Map<String, dynamic>> activeDeliveries = <Map<String, dynamic>>[].obs;
  String? _preferredOrderId;

  /// Delivery photos already uploaded, per order id. Once a proof photo is
  /// uploaded it is locked: reopening the verification sheet goes straight to
  /// the OTP step with the same photo instead of allowing a retake.
  final Map<String, Map<String, dynamic>> uploadedDeliveryProofs = {};
  RxBool isOnline = true.obs;
  RxBool isUpdatingStage = false.obs;
  RxSet<String> respondingOffers = <String>{}.obs;
  RxString locationWarning = ''.obs;

  RxString locationStatus = 'checking'.obs;

  final Rx<(double, double)?> lastFix = Rx<(double, double)?>(null);

  Future<void> refreshLocation() => _sendLocation(force: true);

  RxString todayEarnings   = 'PKR 0'.obs;
  RxString weeklyEarnings  = 'PKR 0'.obs;
  RxString monthlyEarnings = 'PKR 0'.obs;
  RxString allTimeNetEarnings = 'PKR 0'.obs;
  RxString grossDeliveryFares = 'PKR 0'.obs;
  RxString companyCommissionTotal = 'PKR 0'.obs;
  RxDouble companyCommissionPercent = 10.0.obs;
  RxDouble riderSharePercent = 90.0.obs;

  RxInt codOrders = 0.obs;
  RxDouble codCashCollected = 0.0.obs;
  RxDouble codRiderEarnings = 0.0.obs;
  RxDouble codCompanyCommission = 0.0.obs;
  RxDouble codPayableToCompany = 0.0.obs;

  RxDouble codSettled = 0.0.obs;

  double get codOutstanding =>
      (codPayableToCompany.value - codSettled.value).clamp(0.0, double.infinity).toDouble();

  Future<bool> ensureRiderReady() async {
    final info = await VerificationService.load();
    if (info == null) return true;
    final ready = info.status == AccountVerificationStatus.approved && info.missing.isEmpty;
    if (ready) return true;
    final missing = info.missing.map(VerificationService.labelFor).toList();
    await Get.dialog(AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text('Complete your profile first'.tr),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(info.status == AccountVerificationStatus.approved || missing.isNotEmpty
            ? 'You can accept and pick up deliveries once these are completed:'
            : 'Your account is ${info.status.label.toLowerCase()}. You can accept deliveries after admin approval.'),
        const SizedBox(height: 8),
        for (final m in missing.take(8))
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(children: [
              const Icon(Icons.error_outline_rounded, size: 16, color: Colors.orange),
              const SizedBox(width: 6),
              Expanded(child: Text(m)),
            ]),
          ),
      ]),
      actions: [
        TextButton(onPressed: Get.back, child: Text('Later'.tr)),
        ElevatedButton(
          onPressed: () {
            Get.back();
            Get.to(() => const AccountVerificationScreen());
          },
          child: Text('Complete profile'.tr),
        ),
      ],
    ));
    return false;
  }
  RxInt tripsToday       = 0.obs;
  RxInt totalDeliveries  = 0.obs;
  RxInt pendingDeliveries = 0.obs;
  RxInt cancelledDeliveries = 0.obs;
  dynamic _riderAppUserId;
  Timer? _gpsStreamTimer;
  Timer? _offersTimer;
  Timer? _ordersDebounce;
  StreamSubscription? _assignmentsSub;
  StreamSubscription? _ordersSub;
  DateTime? _lastGpsSent;

  static const _activeStatuses = [
    OrderStatus.riderAssigned,
    OrderStatus.riderAtVendor,
    OrderStatus.pickedUp,
    OrderStatus.onTheWay,
  ];

  @override
  void onInit() {
    super.onInit();
    _bootstrap();
    listenToTailoringRequests();
    listenToErrands();
    loadEarnings();
    _startGpsStreamingLoop();
  }

  @override
  void onClose() {
    _gpsStreamTimer?.cancel();
    _offersTimer?.cancel();
    _ordersDebounce?.cancel();
    _assignmentsSub?.cancel();
    _ordersSub?.cancel();
    super.onClose();
  }

  /// The users.id this rider app works with (orders, earnings, profile).
  Future<dynamic> resolveRiderId() => _resolveRiderId();

  Future<dynamic> _resolveRiderId() async {
    if (_riderAppUserId != null) return _riderAppUserId;
    final email = _supabase.auth.currentUser?.email;
    if (email == null) return null;
    try {
      final rows = await _supabase
          .from('users')
          .select('id, role, email')
          .ilike('email', email) as List;
      if (rows.isEmpty) return null;
      // Same account the earnings use (exact e-mail) when several rows match.
      final exactRider = rows.firstWhereOrNull((r) =>
          r['email']?.toString() == email && (r['role'] ?? '').toString().toLowerCase() == 'rider');
      final rider = exactRider ?? CurrentUserController.pickProfileRow(rows, 'rider');
      _riderAppUserId = rider['id'];
      debugPrint('Rider account ids for $email: ${rows.map((r) => '${r['id']}(${r['role']})').join(', ')} -> using ${rider['id']}');
    } catch (_) {}
    return _riderAppUserId;
  }

  Future<void> _bootstrap() async {
    await _resolveRiderId();
    await checkCurrentOrder();
    listenToOrders();
    if (isOnline.value) {
      await _sendLocation(force: true);
      await OrderWorkflowService.riderSetOnline(true);
    }
    await loadOffers();
  }

  void _startGpsStreamingLoop() {
    _gpsStreamTimer?.cancel();
    _gpsStreamTimer = Timer.periodic(const Duration(seconds: 5), (_) => _sendLocation());
  }

  Future<void> _sendLocation({bool force = false}) async {
    final active = currentOrder.value != null;
    if (!active && !isOnline.value) {
      locationStatus.value = 'offline';
      return;
    }
    final interval = active ? const Duration(seconds: 5) : const Duration(seconds: 15);
    if (!force && _lastGpsSent != null && DateTime.now().difference(_lastGpsSent!) < interval) {
      return;
    }
    _lastGpsSent = DateTime.now();
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        locationStatus.value = 'disabled';
        locationWarning.value = 'GPS is turned off. Turn on location to receive new orders.';
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied && force) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        locationStatus.value = 'permission';
        locationWarning.value = perm == LocationPermission.deniedForever
            ? 'Location permission is blocked. Allow location for Tez Rider in your phone/browser settings to receive new orders.'
            : 'Your location is unavailable. Allow location permission to receive new orders.';
        return;
      }
      Position pos;
      try {
        pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high)
            .timeout(const Duration(seconds: 10));
      } on TimeoutException {
        // Laptops / browsers often cannot give a precise fix in time:
        // fall back to the normal (Wi-Fi / network) position.
        pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.medium)
            .timeout(const Duration(seconds: 20));
      }
      lastFix.value = (pos.latitude, pos.longitude);
      final res = await OrderWorkflowService.riderUpdateLocation(
        lat: pos.latitude,
        lng: pos.longitude,
        accuracy: pos.accuracy,
        heading: pos.heading,
        speed: pos.speed,
        isMocked: pos.isMocked,
      );
      locationWarning.value = res.success ? '' : res.message;
      locationStatus.value = res.success ? 'active' : 'unavailable';
      if (res.success) await _checkCustomerArrival(pos.latitude, pos.longitude);
    } catch (e) {
      locationStatus.value = 'unavailable';
      locationWarning.value = 'Your location could not be updated (weak GPS signal or no internet). '
          'You will not receive new orders until it is shared again.';
      debugPrint('Rider location update failed: $e');
    }
  }

  Future<void> loadEarnings() async {
    final user = _supabase.auth.currentUser;
    if (user == null) return;
    final userRecord = await _supabase.from('users').select('id').eq('email', user.email!).maybeSingle();
    if (userRecord == null) return;
    final riderId = userRecord['id'];

    try {
      final cfg = await FinancialService.loadFeeConfig();
      companyCommissionPercent.value = cfg.companyCommissionPercent;
      riderSharePercent.value = cfg.riderSharePercent;

      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day).toUtc();
      final weekStart = now.subtract(const Duration(days: 7)).toUtc();
      final monthStart = now.subtract(const Duration(days: 30)).toUtc();

      List allRiderOrders;
      try {
        allRiderOrders = await _supabase
            .from('orders')
            .select('id, fare, delivery_fee, amount, rider_earning, company_commission, commission_status, order_status, payment_status, payment_method, created_at, delivered_at, otp_verified_at')
            .eq('rider_id', riderId) as List;
      } catch (_) {
        try {
          allRiderOrders = await _supabase
              .from('orders')
              .select('id, fare, delivery_fee, amount, rider_earning, company_commission, commission_status, order_status, payment_status, payment_method, created_at')
              .eq('rider_id', riderId) as List;
        } catch (_) {
        allRiderOrders = await _supabase
            .from('orders')
            .select('id, fare, amount, order_status, created_at')
            .eq('rider_id', riderId) as List;
        }
      }

      double todayTotal = 0, weekTotal = 0, monthTotal = 0, allTimeNet = 0;
      double grossTotal = 0, commTotal = 0;
      int todayTrips = 0, completedCount = 0, pendingCount = 0, cancelledCount = 0;

      for (final o in allRiderOrders) {
        final os = (o['order_status'] ?? 'placed').toString().toLowerCase();
        final ps = (o['payment_status'] ?? 'pending').toString().toLowerCase();
        final isVoid = FinancialService.isOrderCancelledOrVoid(orderStatus: os, paymentStatus: ps);

        if (isVoid) {
          cancelledCount++;
          continue;
        }
        if (os != 'delivered') {
          // Only deliveries the rider is actually working on (same list as the map tab).
          if (_activeStatuses.contains(OrderStatus.normalize(os))) pendingCount++;
          continue;
        }

        completedCount++;
        final deliveryFare = ((o['fare'] as num?)?.toDouble() ??
            (o['delivery_fee'] as num?)?.toDouble() ??
            0.0);
        final savedStatus = (o['commission_status'] ?? 'pending').toString().toLowerCase();

        double riderShare;
        double companyFee;
        if (savedStatus == 'calculated' &&
            ((o['rider_earning'] as num?)?.toDouble() ?? 0) > 0) {
          riderShare = (o['rider_earning'] as num).toDouble();
          companyFee = (o['company_commission'] as num?)?.toDouble() ??
              (deliveryFare - riderShare).clamp(0.0, deliveryFare);
        } else {
          final b = FinancialService.computeCommissionBreakdown(
            deliveryAmount: deliveryFare,
            orderStatus: os,
            paymentStatus: ps,
            config: cfg,
          );
          riderShare = b.riderEarning;
          companyFee = b.companyCommission;
        }

        grossTotal += deliveryFare;
        commTotal += companyFee;
        allTimeNet += riderShare;

        // A trip counts on the day it was delivered (not the day it was ordered).
        final doneAt = (o['delivered_at'] ?? o['otp_verified_at'] ?? o['created_at'])?.toString();
        final date = doneAt == null ? null : DateTime.tryParse(doneAt)?.toUtc();
        if (date != null && date.isAfter(monthStart)) {
          monthTotal += riderShare;
          if (date.isAfter(weekStart)) {
            weekTotal += riderShare;
            if (date.isAfter(todayStart)) {
              todayTotal += riderShare;
              todayTrips++;
            }
          }
        }
      }

      try {
        final errandRows = await _supabase
            .from('personal_errands')
            .select()
            .eq('rider_id', riderId) as List;
        for (final raw in errandRows) {
          final e = PersonalErrand.fromJson(Map<String, dynamic>.from(raw as Map));
          if (e.isCancelled) {
            cancelledCount++;
            continue;
          }
          if (!e.isCompleted) {
            pendingCount++;
            continue;
          }
          completedCount++;
          final deliveryCharge = e.deliveryCharge;
          double riderShare = e.riderEarning;
          double companyFee = e.companyCommission;
          if (riderShare <= 0) {
            final b = FinancialService.computeCommissionBreakdown(
              deliveryAmount: deliveryCharge,
              orderStatus: 'delivered',
              paymentStatus: 'paid',
              config: cfg,
            );
            riderShare = b.riderEarning;
            companyFee = b.companyCommission;
          }
          grossTotal += deliveryCharge;
          commTotal += companyFee;
          allTimeNet += riderShare;

          final date = (e.completedAt ?? e.createdAt)?.toUtc();
          if (date != null && date.isAfter(monthStart)) {
            monthTotal += riderShare;
            if (date.isAfter(weekStart)) {
              weekTotal += riderShare;
              if (date.isAfter(todayStart)) {
                todayTotal += riderShare;
                todayTrips++;
              }
            }
          }
        }
      } catch (_) {}

      final cod = FinancialService.summarizeCod(
        allRiderOrders.map((e) => Map<String, dynamic>.from(e as Map)),
        config: cfg,
      );
      codOrders.value = cod.codOrders;
      codCashCollected.value = cod.cashCollected;
      codRiderEarnings.value = cod.riderEarnings;
      codCompanyCommission.value = cod.companyCommission;
      codPayableToCompany.value = cod.payableToCompany;
      try {
        final paid = await _supabase
            .from('rider_cod_settlements')
            .select('*')
            .eq('rider_user_id', riderId) as List;
        codSettled.value = paid
            .where((r) => (r['status'] ?? 'verified') == 'verified')
            .fold<double>(0, (t, r) => t + ((r['amount'] as num?)?.toDouble() ?? 0));
      } catch (_) {
        codSettled.value = 0;
      }

      todayEarnings.value = 'PKR ${todayTotal.toStringAsFixed(0)}';
      weeklyEarnings.value = 'PKR ${weekTotal.toStringAsFixed(0)}';
      monthlyEarnings.value = 'PKR ${monthTotal.toStringAsFixed(0)}';
      allTimeNetEarnings.value = 'PKR ${allTimeNet.toStringAsFixed(0)}';
      grossDeliveryFares.value = 'PKR ${grossTotal.toStringAsFixed(0)}';
      companyCommissionTotal.value = 'PKR ${commTotal.toStringAsFixed(0)}';
      tripsToday.value = todayTrips;
      totalDeliveries.value = completedCount;
      pendingDeliveries.value = pendingCount;
      cancelledDeliveries.value = cancelledCount;
    } catch (_) {}
  }

  void listenToOrders() {
    final riderId = _riderAppUserId;
    if (riderId == null) return;

    _assignmentsSub?.cancel();
    _assignmentsSub = _supabase
        .from('rider_assignments')
        .stream(primaryKey: ['id'])
        .eq('riderid', riderId)
        .listen((_) => loadOffers(), onError: (_) {});

    _ordersSub?.cancel();
    _ordersSub = _supabase
        .from('orders')
        .stream(primaryKey: ['id'])
        .eq('rider_id', riderId)
        .listen((_) {
      _ordersDebounce?.cancel();
      _ordersDebounce = Timer(const Duration(milliseconds: 400), checkCurrentOrder);
    }, onError: (_) {});

    _offersTimer?.cancel();
    _offersTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (isOnline.value) loadOffers();
    });
  }

  Future<void> loadOffers() async {
    if (!isOnline.value) {
      availableOrders.clear();
      availableErrands.clear();
      errandOffers.clear();
      return;
    }
    final offers = await OrderWorkflowService.riderOffers();
    final now = DateTime.now();
    for (final o in offers) {
      final server = DateTime.tryParse(o['server_time']?.toString() ?? '');
      final expires = DateTime.tryParse(o['expires_at']?.toString() ?? '');
      if (server != null && expires != null) {
        o['local_deadline'] = now.add(expires.difference(server)).toIso8601String();
      }
    }
    final prevIds = {
      ...availableOrders.map((e) => e['assignment_id'].toString()),
      ...errandOffers.values.map((e) => e['assignment_id'].toString()),
    };

    final orderOffers = offers.where((o) => o['kind'] != 'errand').toList();
    final errandList = <PersonalErrand>[];
    final errandMap = <String, Map<String, dynamic>>{};
    for (final o in offers.where((o) => o['kind'] == 'errand')) {
      if (o['errand'] is! Map) continue;
      final e = PersonalErrand.fromJson(Map<String, dynamic>.from(o['errand'] as Map));
      errandList.add(e);
      errandMap[e.id] = o;
    }
    availableOrders.value = orderOffers;
    errandOffers.value = errandMap;
    availableErrands.value = errandList;

    final fresh = offers.where((o) => !prevIds.contains(o['assignment_id'].toString())).toList();
    if (fresh.isNotEmpty) {
      HapticFeedback.heavyImpact();
      final f = fresh.first;
      final auto = f['auto_assigned'] == true;
      Get.snackbar(
        f['kind'] == 'errand'
            ? 'New Personal Errand Request 🛵'
            : (auto ? 'Order Assigned To You 🛵' : 'New Delivery Request 🛎️'),
        auto
            ? 'You are the nearest rider. Confirm the assignment before the timer ends.'
            : 'Pickup ${f['distance_km'] ?? '?'} km away. Tap Accept before it expires.',
        snackPosition: SnackPosition.TOP,
        duration: const Duration(seconds: 4),
      );
    }
  }

  Future<void> checkCurrentOrder() async {
    final riderId = await _resolveRiderId();
    if (riderId == null) return;

    try {
      // Status spellings differ between databases (and the column may be an
      // enum that rejects unknown values), so no status filter is sent: the
      // rider's latest orders are read and the active ones picked here.
      List rows;
      try {
        rows = await _supabase
            .from('orders')
            .select()
            .eq('rider_id', riderId)
            .order('created_at', ascending: false)
            .limit(50) as List;
      } catch (e) {
        // e.g. a column the rider may not read: ask only for what the screen needs.
        debugPrint('Rider active orders (all columns) failed: $e');
        rows = await _supabase
            .from('orders')
            .select('id, user_id, rider_id, vendor_id, order_status, amount, fare, delivery_fee, '
                'payment_method, delivery_address, delivery_lat, delivery_lng, pickup_lat, pickup_lng, '
                'rider_assigned_at, rider_arrived_customer_at, created_at')
            .eq('rider_id', riderId)
            .order('created_at', ascending: false)
            .limit(50) as List;
      }
      debugPrint('Rider $riderId: ${rows.length} orders, statuses '
          '${rows.map((r) => '${r['id']}:${r['order_status']}').take(8).join(', ')}');
      final active = rows
          .map((r) => Map<String, dynamic>.from(r as Map))
          .where((o) => _activeStatuses.contains(OrderStatus.normalize(o['order_status'])))
          .toList();
      activeDeliveries.value = active;
      if (active.isNotEmpty) {
        final order = active.firstWhereOrNull((o) => o['id'].toString() == _preferredOrderId) ??
            active.firstWhereOrNull((o) => o['id'].toString() == currentOrder.value?['id']?.toString()) ??
            active.first;
        await _setCurrentDelivery(order);
        return;
      }
    } catch (e) {
      debugPrint('Rider active orders failed: $e');
    }

    if (currentOrder.value?['type'] == 'order') currentOrder.value = null;

    try {
      final errandRows = await _supabase
          .from('personal_errands')
          .select()
          .eq('rider_id', riderId)
          .order('created_at', ascending: false)
          .limit(5) as List;
      for (final raw in errandRows) {
        final e = PersonalErrand.fromJson(Map<String, dynamic>.from(raw as Map));
        if (e.isLive) {
          currentOrder.value = {...Map<String, dynamic>.from(raw), 'type': 'errand'};
          return;
        }
      }
    } catch (_) {}

    try {
      final tailorData = await _supabase
          .from('tailoring_requests')
          .select()
          .eq('rider_id', riderId)
          .inFilter('status', ['picked_up_from_customer', 'picked_up_from_tailor'])
          .limit(1)
          .maybeSingle();
      if (tailorData != null) {
        currentOrder.value = {...tailorData, 'type': 'tailoring'};
      }
    } catch (_) {}
  }

  /// e.g. "2× T-shirt (Size: M · Colour: Black) + Belt"
  Future<List<String>> _variantLines(dynamic orderId) async {
    final id = int.tryParse(orderId?.toString() ?? '');
    if (id == null) return [];
    try {
      final res = await _supabase.rpc('get_order_item_variants', params: {'p_order_id': id});
      if (res is! List) return [];
      return [
        for (final it in res.whereType<Map>())
          () {
            final variant = ProductVariants.describe(
              size: it['selected_size']?.toString(),
              color: it['selected_color']?.toString(),
            );
            final extras = <String>[
              for (final a in ((it['selected_addons'] as List?) ?? const []).whereType<Map>())
                if ((a['name'] ?? '').toString().isNotEmpty)
                  (a['qty'] ?? 1) == 1 ? '${a['name']}' : '${a['name']} x${a['qty']}',
            ];
            var line = '${it['quantity'] ?? 1}× ${it['name'] ?? 'Item'}';
            if (variant.isNotEmpty) line += ' ($variant)';
            if (extras.isNotEmpty) line += ' + ${extras.join(' + ')}';
            return line;
          }(),
      ];
    } catch (_) {
      return [];
    }
  }

  /// The rider picks which of the deliveries they hold to work on next.
  Future<void> switchToDelivery(Map<String, dynamic> order) async {
    _preferredOrderId = order['id']?.toString();
    await _setCurrentDelivery(order);
  }

  Future<void> _setCurrentDelivery(Map<String, dynamic> order) async {
    final base = <String, dynamic>{...order, 'type': 'order'};
    // Shown at once; store / customer details are added when loaded.
    if (currentOrder.value?['id']?.toString() != order['id']?.toString()) currentOrder.value = base;
    final t = await OrderWorkflowService.tracking(order['id']);
    if (t != null) {
      final vendors = ((t['vendors'] as List?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .where((v) => OrderStatus.normalize(v['status']) != OrderStatus.cancelled)
          .toList();
      final customer = t['customer'] is Map ? Map<String, dynamic>.from(t['customer'] as Map) : null;
      // Exact lines with size / colour / extras, so the rider checks the
      // right package. Falls back to plain names if the RPC isn't installed.
      var items = await _variantLines(order['id']);
      if (items.isEmpty) {
        for (final v in vendors) {
          for (final it in ((v['items'] as List?) ?? const [])) {
            items.add('${it['quantity'] ?? 1}× ${it['name'] ?? 'Item'}');
          }
        }
      }
      base['vendors'] = vendors;
      base['customer_name'] = customer?['name'];
      base['customer_phone'] = customer?['phone'];
      base['items_summary'] = items.join(', ');
      if (vendors.isNotEmpty) {
        base['pickup_name'] = vendors.first['name'];
        base['pickup_address'] = vendors.first['address'];
        base['pickup_phone'] = vendors.first['phone'];
      }
      final o = t['order'];
      if (o is Map) {
        base['pickup_lat'] = o['pickup_lat'];
        base['pickup_lng'] = o['pickup_lng'];
      }
    }
    currentOrder.value = base;
  }

  Map<String, dynamic>? get pendingAutoAssignment =>
      availableOrders.firstWhereOrNull((o) => o['auto_assigned'] == true);

  Future<bool> confirmAutoAssignment(Map<String, dynamic> offer) async {
    if (!await ensureRiderReady()) return false;
    final key = offer['assignment_id'].toString();
    respondingOffers.add(key);
    try {
      final res = await OrderWorkflowService.riderRespond(offer['assignment_id'], true);
      await loadOffers();
      await checkCurrentOrder();
      Get.snackbar(res.success ? 'Assignment Confirmed' : 'Not confirmed', res.message,
          backgroundColor: res.success ? Get.theme.colorScheme.primary : Get.theme.colorScheme.error,
          colorText: res.success ? Get.theme.colorScheme.onPrimary : Get.theme.colorScheme.onError);
      return res.success;
    } finally {
      respondingOffers.remove(key);
    }
  }

  Future<bool> acceptOffer(Map<String, dynamic> offer) async {
    if (offer['auto_assigned'] == true) return confirmAutoAssignment(offer);
    if (currentOrder.value != null) {
      Get.snackbar('Ongoing Delivery'.tr, 'Please complete your current job first.'.tr,
          backgroundColor: Get.theme.colorScheme.error, colorText: Get.theme.colorScheme.onError);
      return false;
    }
    if (!await ensureRiderReady()) return false;
    final key = offer['assignment_id'].toString();
    respondingOffers.add(key);
    try {
      final res = await OrderWorkflowService.riderRespond(offer['assignment_id'], true);
      availableOrders.removeWhere((o) => o['assignment_id'].toString() == key);
      if (res.success) {
        await checkCurrentOrder();
        Get.snackbar('Delivery Accepted'.tr, res.message,
            backgroundColor: Get.theme.colorScheme.primary, colorText: Get.theme.colorScheme.onPrimary);
        return true;
      }
      Get.snackbar('Could not accept'.tr, res.message,
          backgroundColor: Get.theme.colorScheme.error, colorText: Get.theme.colorScheme.onError);
      await loadOffers();
      return false;
    } finally {
      respondingOffers.remove(key);
    }
  }

  Future<void> rejectOffer(Map<String, dynamic> offer, {String? reason}) async {
    final key = offer['assignment_id'].toString();
    respondingOffers.add(key);
    try {
      final res = await OrderWorkflowService.riderRespond(offer['assignment_id'], false, reason: reason);
      availableOrders.removeWhere((o) => o['assignment_id'].toString() == key);
      if (!res.success) Get.snackbar('Request'.tr, res.message);
      if (offer['auto_assigned'] == true) await checkCurrentOrder();
    } finally {
      respondingOffers.remove(key);
    }
  }

  Future<void> acceptOrder(Map<String, dynamic> order) async {
    if (order['assignment_id'] != null) {
      await acceptOffer(order);
      return;
    }
    final match = availableOrders.firstWhereOrNull((o) => o['order_id'] == order['id']);
    if (match != null) {
      await acceptOffer(match);
    } else {
      Get.snackbar('Not available'.tr, 'Orders are assigned automatically to the nearest rider.'.tr);
    }
  }

  Future<bool> _advanceStage(String stage, String okTitle) async {
    final current = currentOrder.value;
    if (current == null || current['type'] != 'order') return false;
    if (!await ensureRiderReady()) return false;
    isUpdatingStage.value = true;
    try {
      await _sendLocation(force: true);
      final res = await OrderWorkflowService.riderStage(current['id'], stage);
      if (res.success) {
        HapticFeedback.mediumImpact();
        await checkCurrentOrder();
      }
      Get.snackbar(res.success ? okTitle : 'Not updated', res.message,
          backgroundColor: res.success ? Get.theme.colorScheme.primary : Get.theme.colorScheme.error,
          colorText: res.success ? Get.theme.colorScheme.onPrimary : Get.theme.colorScheme.onError);
      return res.success;
    } finally {
      isUpdatingStage.value = false;
    }
  }

  Future<void> markArrivedAtVendor() => _advanceStage('arrived_at_vendor', 'Arrived at Store');

  Future<void> confirmPickup() => _advanceStage('picked_up', 'Delivery Started');

  static const double customerArrivalRadiusM = 50;

  final distanceToCustomerM = RxnDouble();
  String? _arrivalRequestedFor;

  Future<void> arriveAtCustomer() => _advanceStage('arrived_at_customer', 'Arrived at Customer');

  Future<void> _checkCustomerArrival(double lat, double lng) async {
    final o = currentOrder.value;
    if (o == null || o['type'] != 'order' || !OrderStatus.isInTransit(o['order_status'])) {
      distanceToCustomerM.value = null;
      return;
    }
    final dLat = double.tryParse('${o['delivery_lat'] ?? ''}');
    final dLng = double.tryParse('${o['delivery_lng'] ?? ''}');
    if (dLat == null || dLng == null) return;
    final metres = Geolocator.distanceBetween(lat, lng, dLat, dLng);
    distanceToCustomerM.value = metres;
    final id = o['id'].toString();
    if (o['rider_arrived_customer_at'] == null && metres <= customerArrivalRadiusM && _arrivalRequestedFor != id) {
      _arrivalRequestedFor = id;
      await arriveAtCustomer();
    }
  }

  Future<void> cancelCurrentAssignment({String? reason}) async {
    final current = currentOrder.value;
    if (current == null || current['type'] != 'order') return;
    final res = await OrderWorkflowService.riderCancelAssignment(current['id'], reason: reason);
    if (res.success) {
      currentOrder.value = null;
      await checkCurrentOrder();
    }
    Get.snackbar(res.success ? 'Assignment Released' : 'Not updated', res.message);
  }

  Future<Map<String, dynamic>> completeDeliveryWithProofAndOtp({
    required String enteredOtp,
    required String deliveryProofUrl,
    required double latitude,
    required double longitude,
    required String capturedAtUtc,
    String? locationInfo,
    double accuracy = 0.0,
    bool isMocked = false,
  }) async {
    final current = currentOrder.value;
    if (current == null) {
      return {'success': false, 'message': 'No active order found.'};
    }
    if (!OrderStatus.isInTransit(current['order_status'])) {
      return {'success': false, 'message': 'Confirm pickup from the store before completing delivery.'};
    }
    if (deliveryProofUrl.trim().isEmpty) {
      return {'success': false, 'message': 'Delivery photo proof is required.'};
    }
    if (latitude == 0.0 && longitude == 0.0) {
      return {'success': false, 'message': 'Actual device GPS location is required.'};
    }
    if (capturedAtUtc.trim().isEmpty) {
      return {'success': false, 'message': 'Image capture timestamp is required.'};
    }
    if (isMocked) {
      return {'success': false, 'message': 'Fake GPS detected. Mock locations must be disabled.'};
    }

    try {
      final orderId = current['id'];
      final rpcRes = await _supabase.rpc('verify_order_delivery_otp', params: {
        'p_order_id': orderId,
        'p_entered_otp': enteredOtp.trim(),
        'p_rider_id': current['rider_id'],
        'p_image_url': deliveryProofUrl,
        'p_lat': latitude,
        'p_lng': longitude,
        'p_location': locationInfo ?? '',
        'p_captured_at': capturedAtUtc,
        'p_accuracy': accuracy,
        'p_is_mocked': isMocked,
      });
      if (rpcRes is Map && rpcRes['success'] == true) {
        await DeliveryOtpDispatchService.dispatchDeliveredReceiptAndAudit(
          orderId: orderId,
          riderId: current['rider_id'],
        );
        HapticFeedback.mediumImpact();
        currentOrder.value = null;
        loadEarnings();
        loadOffers();
        return {'success': true, 'message': rpcRes['message'] ?? 'Delivered successfully!'};
      }
      HapticFeedback.heavyImpact();
      return {
        'success': false,
        'message': rpcRes is Map ? (rpcRes['message'] ?? 'Invalid OTP').toString() : 'Verification failed.',
      };
    } catch (e) {
      return {'success': false, 'message': 'Could not complete delivery: $e'};
    }
  }

  Future<Map<String, dynamic>> resendDeliveryOtp() async {
    final current = currentOrder.value;
    if (current == null) {
      return {'success': false, 'message': 'No active order found.'};
    }
    try {
      final res = await _supabase.rpc('resend_delivery_otp', params: {
        'p_order_id': current['id'],
        'p_user_id': current['rider_id'],
      });
      if (res is Map && res['success'] == true) {
        return {'success': true, 'message': res['message'] ?? 'New OTP sent to the customer.'};
      }
      return {'success': false, 'message': res?['message'] ?? 'Could not resend OTP.'};
    } catch (e) {
      return {'success': false, 'message': 'Resend failed: $e'};
    }
  }

  void listenToTailoringRequests() {
    _supabase
        .from('tailoring_requests')
        .stream(primaryKey: ['id'])
        .listen((data) {
      availableTailoring.value = data
          .where((o) => o['status'] == 'pickup_requested' || o['status'] == 'ready_for_customer')
          .toList();
      availableTailoring.sort((a, b) =>
          (b['created_at'] ?? '').compareTo(a['created_at'] ?? ''));
    });
  }

  void listenToErrands() {
    try {
      _supabase
          .from('personal_errands')
          .stream(primaryKey: ['id'])
          .listen((data) {
        final myIdStr = _riderAppUserId?.toString();
        if (myIdStr == null) return;
        Map<String, dynamic>? live;
        for (final raw in data) {
          final e = PersonalErrand.fromJson(raw);
          if (e.riderId == myIdStr && e.isLive) live = raw;
        }
        if (live != null) {
          currentOrder.value = {...live, 'type': 'errand'};
        } else if (currentOrder.value?['type'] == 'errand') {
          currentOrder.value = null;
        }
      }, onError: (_) {});
    } catch (_) {}
  }

  Future<Map<String, dynamic>> reportDeliveryException({
    required String reason,
    required String proofImageUrl,
    required double lat,
    required double lng,
    String notes = '',
  }) async {
    final current = currentOrder.value;
    if (current == null) {
      return {'success': false, 'message': 'No active order found.'};
    }
    try {
      final res = await _supabase.rpc('report_delivery_exception', params: {
        'p_order_id': current['id'],
        'p_rider_id': current['rider_id'],
        'p_reason': reason,
        'p_image_url': proofImageUrl,
        'p_lat': lat,
        'p_lng': lng,
        'p_notes': notes,
      });
      if (res is Map && res['success'] == true) {
        currentOrder.value = null;
        return {'success': true, 'message': 'Delivery exception reported for admin review.'};
      }
      return {'success': false, 'message': res?['message'] ?? 'Could not report exception.'};
    } catch (e) {
      return {'success': false, 'message': 'Exception reporting failed: $e'};
    }
  }

  Future<void> acceptTailoring(Map<String, dynamic> request) async {
    if (currentOrder.value != null) {
      Get.snackbar('Ongoing Delivery'.tr, 'Please complete your current order first.'.tr);
      return;
    }
    final user = _supabase.auth.currentUser;
    if (user == null) return;
    try {
      final userRecord = await _supabase.from('users').select('id').eq('email', user.email!).maybeSingle();
      if (userRecord == null) return;

      String nextStatus = request['status'] == 'pickup_requested'
          ? 'picked_up_from_customer'
          : 'picked_up_from_tailor';

      await _supabase.from('tailoring_requests').update({
        'rider_id': userRecord['id'],
        'status': nextStatus
      }).eq('id', request['id']);

      currentOrder.value = {...request, 'status': nextStatus, 'type': 'tailoring'};
      Get.snackbar('Accepted'.tr, 'Please proceed with the pickup.'.tr);
    } catch (e) {
      Get.snackbar('Error'.tr, 'Could not accept tailoring request.'.tr);
    }
  }

  Future<void> markDelivered() async {
    final current = currentOrder.value;
    if (current == null) return;

    try {
      if (current['type'] == 'order') {
        Get.snackbar(
          'Verification Required'.tr,
          'Orders cannot be delivered manually. Live camera proof and customer OTP are required.'.tr,
          backgroundColor: Get.theme.colorScheme.error,
          colorText: Get.theme.colorScheme.onError,
        );
        return;
      } else if (current['type'] == 'tailoring') {
        String nextStatus = current['status'] == 'picked_up_from_customer'
            ? 'delivered_to_tailor'
            : 'completed';
        await _supabase.from('tailoring_requests').update({
          'status': nextStatus
        }).eq('id', current['id']);
        Get.snackbar('Success'.tr, 'Tailoring delivery complete!'.tr);
      }
      currentOrder.value = null;
    } catch (e) {
      Get.snackbar('Error'.tr, 'Could not complete delivery.'.tr);
    }
  }

  Future<void> acceptErrand(PersonalErrand errand) async {
    if (!await ensureRiderReady()) return;
    final offer = errandOffers[errand.id];
    if (offer == null) {
      Get.snackbar('Unavailable'.tr, 'This errand request is no longer available.'.tr);
      await loadOffers();
      return;
    }
    await acceptOffer(offer);
  }

  Future<void> rejectErrand(PersonalErrand errand) async {
    final offer = errandOffers[errand.id];
    availableErrands.removeWhere((e) => e.id == errand.id);
    if (offer != null) await rejectOffer(offer);
  }

  Future<bool> advanceErrandStatus({
    required String nextStatus,
    double? lat,
    double? lng,
  }) async {
    final current = currentOrder.value;
    if (current == null || current['type'] != 'errand') return false;
    final res = await ErrandWorkflowService.advance(current['id'], nextStatus, lat: lat, lng: lng);
    if (!res.success) {
      Get.snackbar('Not updated'.tr, res.message,
          backgroundColor: Get.theme.colorScheme.error, colorText: Get.theme.colorScheme.onError);
      return false;
    }
    await _refreshCurrentErrand(current['id']);
    HapticFeedback.mediumImpact();
    return true;
  }

  Future<Map<String, dynamic>> completeErrandWithOtp({
    required String otp,
    required double lat,
    required double lng,
    bool isMocked = false,
  }) async {
    final current = currentOrder.value;
    if (current == null || current['type'] != 'errand') {
      return {'success': false, 'message': 'No active errand.'};
    }
    final res = await ErrandWorkflowService.verifyOtp(current['id'], otp, lat: lat, lng: lng, isMocked: isMocked);
    if (res.success) {
      HapticFeedback.mediumImpact();
      currentOrder.value = null;
      await loadEarnings();
      await loadOffers();
    } else {
      HapticFeedback.heavyImpact();
    }
    return {'success': res.success, 'message': res.message};
  }

  Future<void> _refreshCurrentErrand(dynamic errandId) async {
    try {
      final row = await _supabase
          .from('personal_errands')
          .select()
          .eq('id', int.tryParse(errandId.toString()) ?? errandId)
          .maybeSingle();
      if (row == null) return;
      final e = PersonalErrand.fromJson(row);
      currentOrder.value = e.isLive ? {...row, 'type': 'errand'} : null;
      if (!e.isLive) await loadEarnings();
    } catch (_) {}
  }

  Future<void> setOnlineStatus(bool status) async {
    final previous = isOnline.value;
    isOnline.value = status;
    if (status) await _sendLocation(force: true);
    final res = await OrderWorkflowService.riderSetOnline(status);
    if (!res.success) {
      isOnline.value = previous;
      Get.snackbar('Status not changed'.tr, res.message);
      return;
    }
    if (status) {
      await loadOffers();
    } else {
      availableOrders.clear();
    }
  }
}
