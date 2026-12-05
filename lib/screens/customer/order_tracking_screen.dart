import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/order_status.dart';
import '../../services/order_workflow_service.dart';
import '../../services/routing_service.dart';
import '../../core/order_presentation.dart';
import '../../widgets/order/rider_vehicle_details.dart';
import '../../widgets/user_avatar.dart';
import '../../widgets/delivery_otp_card.dart';
import '../../widgets/order_progress_timeline.dart';
import '../chat_rooms_screen.dart';
import 'rating_screen.dart';
import '../../core/dynamic_translator.dart';

const _kGreen = Color(0xFF1B5E20);
Color get _kBg =>
    Get.isDarkMode ? const Color(0xFF0B1410) : const Color(0xFFF8F7FF);
Color get _kCard => Get.isDarkMode ? const Color(0xFF141F19) : Colors.white;
Color get _kText =>
    Get.isDarkMode ? const Color(0xFFE5EEE8) : const Color(0xFF1A1340);
Color get _kTextSub =>
    Get.isDarkMode ? const Color(0xFFADBCB1) : const Color(0xFF6B6B8A);

class OrderTrackingScreen extends StatefulWidget {
  final dynamic orderId;
  const OrderTrackingScreen({super.key, required this.orderId});

  @override
  State<OrderTrackingScreen> createState() => _OrderTrackingScreenState();
}

class _OrderTrackingScreenState extends State<OrderTrackingScreen> {
  final _supabase = Supabase.instance.client;
  final _mapCtrl = MapController();

  Map<String, dynamic>? _data;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  StreamSubscription? _orderSub;
  StreamSubscription? _gpsSub;
  Timer? _poll;
  Timer? _debounce;
  String? _gpsRiderId;

  LatLng? _riderLive;
  DateTime? _riderSeenAt;
  RouteResult? _leg1;
  RouteResult? _leg2;
  bool _leg1Approx = false;
  LatLng? _leg1From;
  DateTime? _leg1At;
  bool _fitted = false;

  int? get _orderId => int.tryParse(widget.orderId?.toString() ?? '');

  @override
  void initState() {
    super.initState();
    _load();
    final id = _orderId;
    if (id != null) {
      _orderSub = _supabase
          .from('orders')
          .stream(primaryKey: ['id'])
          .eq('id', id)
          .listen((_) => _scheduleReload(), onError: (_) {});
    }
    _poll = Timer.periodic(const Duration(seconds: 20), (_) => _tick());
  }

  @override
  void dispose() {
    _orderSub?.cancel();
    _gpsSub?.cancel();
    _poll?.cancel();
    _debounce?.cancel();
    super.dispose();
  }

  Map<String, dynamic> get _order =>
      Map<String, dynamic>.from((_data?['order'] as Map?) ?? const {});
  Map<String, dynamic>? get _rider => _data?['rider'] is Map
      ? Map<String, dynamic>.from(_data!['rider'] as Map)
      : null;
  List<Map<String, dynamic>> get _vendors =>
      ((_data?['vendors'] as List?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
  String get _status => OrderStatus.normalize(_order['order_status']);

  void _scheduleReload() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _load);
  }

  Future<void> _tick() async {
    if (_data != null && OrderStatus.isSearchingRider(_status)) {
      await OrderWorkflowService.refreshAssignment(widget.orderId);
    }
    await _load();
  }

  Future<void> _load() async {
    final d = await OrderWorkflowService.tracking(widget.orderId);
    if (!mounted) return;
    if (d == null) {
      setState(() {
        _loading = false;
        if (_data == null) {
          _error = 'We could not load this order. Pull down to retry.';
        }
      });
      return;
    }
    final prevStatus = _data == null ? null : _status;
    setState(() {
      _data = d;
      _loading = false;
      _error = null;
    });
    final r = _rider;
    if (r != null && _riderLive == null) {
      final lat = (r['latitude'] as num?)?.toDouble();
      final lng = (r['longitude'] as num?)?.toDouble();
      if (lat != null && lng != null) {
        _riderLive = LatLng(lat, lng);
        _riderSeenAt = DateTime.tryParse(
          r['location_updated_at']?.toString() ?? '',
        )?.toLocal();
      }
    }
    _bindRiderGps();
    _updateRoutes(force: prevStatus != _status);
    _fitMap();
    _maybePromptRating();
  }

  bool _ratingPromptChecked = false;

  /// Once per order: after delivery, open the rating dialog automatically
  /// (rider stars + "Review Items"). Skipped if already rated or shown before.
  Future<void> _maybePromptRating() async {
    if (_ratingPromptChecked || _status != OrderStatus.delivered || _rider == null) return;
    // Only the customer who placed the order (never vendor / admin / rider).
    if (_data?['viewer']?.toString() != 'customer') return;
    final review = _data?['my_rider_review'];
    if (review is Map && review['rating'] != null) {
      _ratingPromptChecked = true;
      return;
    }
    final id = _orderId;
    if (id == null) return;
    _ratingPromptChecked = true;
    final key = 'rating_prompt_shown_order_$id';
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(key) == true) return;
      await prefs.setBool(key, true);
    } catch (_) {
      return; // no local storage: never risk showing it repeatedly
    }
    if (!mounted || Get.isDialogOpen == true || Get.isBottomSheetOpen == true) return;
    await Future.delayed(const Duration(milliseconds: 600));
    if (!mounted || Get.isDialogOpen == true) return;
    Get.dialog(
      RatingScreen(
        orderId: id.toString(),
        revieweeId: _rider?['id']?.toString() ?? '',
        title: 'Rate your delivery'.tr,
        showItemReviews: true,
      ),
    );
  }

  void _bindRiderGps() {
    final riderId = _rider?['id']?.toString();
    if (!OrderStatus.hasLiveRider(_status) || riderId == null) {
      _gpsSub?.cancel();
      _gpsSub = null;
      _gpsRiderId = null;
      return;
    }
    if (riderId == _gpsRiderId) return;
    _gpsSub?.cancel();
    _gpsRiderId = riderId;
    _gpsSub = _supabase
        .from('gps_locations')
        .stream(primaryKey: ['id'])
        .eq('rider_id', riderId)
        .listen((rows) {
          if (rows.isEmpty || !mounted) return;
          final row = rows.last;
          final lat = (row['latitude'] as num?)?.toDouble();
          final lng = (row['longitude'] as num?)?.toDouble();
          if (lat == null || lng == null) return;
          setState(() {
            _riderLive = LatLng(lat, lng);
            _riderSeenAt =
                DateTime.tryParse(
                  row['updated_at']?.toString() ?? '',
                )?.toLocal() ??
                DateTime.now();
          });
          _updateRoutes();
        }, onError: (_) {});
  }

  LatLng? get _pickup {
    final o = _order;
    final lat = (o['pickup_lat'] as num?)?.toDouble();
    final lng = (o['pickup_lng'] as num?)?.toDouble();
    if (lat != null && lng != null) return LatLng(lat, lng);
    for (final v in _vendors) {
      final vl = (v['latitude'] as num?)?.toDouble();
      final vg = (v['longitude'] as num?)?.toDouble();
      if (vl != null && vg != null && (vl != 0 || vg != 0)) {
        return LatLng(vl, vg);
      }
    }
    return null;
  }

  LatLng? get _dropoff {
    final lat = (_order['delivery_lat'] as num?)?.toDouble();
    final lng = (_order['delivery_lng'] as num?)?.toDouble();
    if (lat == null || lng == null || (lat == 0 && lng == 0)) return null;
    return LatLng(lat, lng);
  }

  bool get _beforePickup =>
      _status == OrderStatus.riderAssigned ||
      _status == OrderStatus.riderAtVendor;

  static double _km(LatLng a, LatLng b) {
    const r = 6371.0;
    final dLat = (b.latitude - a.latitude) * pi / 180;
    final dLng = (b.longitude - a.longitude) * pi / 180;
    final h =
        sin(dLat / 2) * sin(dLat / 2) +
        cos(a.latitude * pi / 180) *
            cos(b.latitude * pi / 180) *
            sin(dLng / 2) *
            sin(dLng / 2);
    return r * 2 * atan2(sqrt(h), sqrt(1 - h));
  }

  Future<(RouteResult, bool)> _route(LatLng from, LatLng to) async {
    final r = await RoutingService.fetchRoute(from, to);
    if (r != null) return (r, false);
    final d = _km(from, to);
    return (
      RouteResult(points: [from, to], distanceKm: d, durationMin: d / 20 * 60),
      true,
    );
  }

  Future<void> _updateRoutes({bool force = false}) async {
    final rider = _riderLive;
    if (!OrderStatus.hasLiveRider(_status) || rider == null) {
      if (_leg1 != null && mounted) setState(() => _leg1 = null);
      return;
    }
    final target = _beforePickup ? _pickup : _dropoff;
    if (target == null) return;

    final fresh =
        _leg1From != null &&
        _km(rider, _leg1From!) < 0.15 &&
        _leg1At != null &&
        DateTime.now().difference(_leg1At!) < const Duration(seconds: 60);
    if (!force && fresh) return;

    _leg1From = rider;
    _leg1At = DateTime.now();
    final (leg1, approx) = await _route(rider, target);
    RouteResult? leg2;
    if (_beforePickup && _pickup != null && _dropoff != null) {
      leg2 = _leg2 ?? (await _route(_pickup!, _dropoff!)).$1;
    }
    if (!mounted) return;
    setState(() {
      _leg1 = leg1;
      _leg1Approx = approx;
      _leg2 = _beforePickup ? leg2 : null;
    });
  }

  void _fitMap() {
    if (_fitted) return;
    final pts = <LatLng>[
      if (_pickup != null) _pickup!,
      if (_dropoff != null) _dropoff!,
      if (_riderLive != null) _riderLive!,
    ];
    if (pts.length < 2) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        _mapCtrl.fitCamera(
          CameraFit.bounds(
            bounds: LatLngBounds.fromPoints(pts),
            padding: const EdgeInsets.all(48),
          ),
        );
        _fitted = true;
      } catch (_) {}
    });
  }

  Future<void> _cancelOrder() async {
    final ok = await Get.dialog<bool>(
      AlertDialog(
        title: Text('Cancel order?'.tr),
        content: Text(
          'You can cancel until the vendor accepts your order.'.tr,
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: Text('Keep Order'.tr),
          ),
          ElevatedButton(
            onPressed: () => Get.back(result: true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: Text('Cancel Order'.tr),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    final res = await OrderWorkflowService.customerCancel(widget.orderId);
    if (!mounted) return;
    setState(() => _busy = false);
    Get.snackbar(
      res.success ? 'Order Cancelled' : 'Could not cancel',
      res.message,
      backgroundColor: res.success ? _kGreen : Colors.red,
      colorText: Colors.white,
    );
    _load();
  }

  Future<void> _launch(Uri uri) async {
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      Get.snackbar(
        'Unavailable'.tr,
        'This action is not supported on this device.'.tr,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: _kGreen,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          'Order #${widget.orderId}',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        actions: [
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _load),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: _kGreen, strokeWidth: 2),
            )
          : _data == null
          ? _errorState()
          : RefreshIndicator(
              color: _kGreen,
              onRefresh: _tick,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                children: [
                  _statusHeader(),
                  if (_showMap) ...[const SizedBox(height: 14), _mapCard()],
                  if (OrderStatus.isSearchingRider(_status)) ...[
                    const SizedBox(height: 14),
                    _searchingCard(),
                  ],
                  if (_rider != null && !OrderStatus.isFailed(_status)) ...[
                    if (_order['auto_assigned'] == true && _status != OrderStatus.delivered) ...[
                      const SizedBox(height: 14),
                      _infoNote(Icons.bolt_rounded,
                          'Your order has been automatically assigned to the nearest available Rider.'),
                    ],
                    const SizedBox(height: 14),
                    _riderCard(),
                  ],
                  if (OrderStatus.hasLiveRider(_status)) ...[
                    const SizedBox(height: 14),
                    if (_order['rider_arrived_customer_at'] != null)
                      DeliveryOtpCard(orderId: widget.orderId)
                    else
                      _infoNote(Icons.password_rounded,
                          'Your 6-digit delivery OTP will be sent when your rider reaches your location.'),
                  ],
                  const SizedBox(height: 14),
                  _card(
                    title: 'Order Progress'.tr,
                    child: OrderProgressTimeline(
                      order: _order,
                      activeColor: _kGreen,
                      textColor: _kText,
                      subTextColor: _kTextSub,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _detailsCard(),
                  const SizedBox(height: 14),
                  _actions(),
                ],
              ),
            ),
    );
  }

  bool get _showMap =>
      !OrderStatus.isFinal(_status) &&
      (_pickup != null || _dropoff != null || _riderLive != null);

  Widget _errorState() => ListView(
    children: [
      const SizedBox(height: 120),
      Icon(Icons.receipt_long_rounded, size: 64, color: _kTextSub),
      const SizedBox(height: 12),
      Center(
        child: Text(
          _error ?? 'Order not found',
          style: TextStyle(color: _kTextSub),
        ),
      ),
      const SizedBox(height: 12),
      Center(
        child: TextButton(
          onPressed: () {
            setState(() => _loading = true);
            _load();
          },
          child: Text('Retry'.tr),
        ),
      ),
    ],
  );

  Widget _card({String? title, required Widget child, EdgeInsets? padding}) =>
      Container(
        padding: padding ?? const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _kCard,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null) ...[
              Text(
                title,
                style: TextStyle(
                  color: _kText,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 14),
            ],
            child,
          ],
        ),
      );

  String _fmtMin(double m) => m < 1 ? '< 1 min' : '${m.round()} min';

  Widget _statusHeader() {
    final col = OrderStatus.color(_status);
    final reason = (_order['rejection_reason'] ?? _order['cancellation_reason'])
        ?.toString();
    final eta = _leg1 == null
        ? null
        : _leg1!.durationMin + (_leg2?.durationMin ?? 0);
    final remainingKm = _leg1 == null
        ? null
        : _leg1!.distanceKm + (_leg2?.distanceKm ?? 0);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [col, Color.lerp(col, Colors.black, 0.25)!],
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: col.withValues(alpha: 0.3),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                OrderStatus.emoji(_status),
                style: const TextStyle(fontSize: 28),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  OrderStatus.label(_status),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 20,
                  ),
                ),
              ),
              if (!OrderStatus.isFinal(_status))
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.circle, size: 8, color: Colors.white),
                      SizedBox(width: 5),
                      Text(
                        'LIVE'.tr,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            OrderStatus.customerMessage(
              _status,
              riderName: _rider?['name']?.toString(),
              reason: reason,
            ),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
          if (eta != null &&
              remainingKm != null &&
              OrderStatus.hasLiveRider(_status)) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                _headerChip(
                  Icons.schedule_rounded,
                  '${_leg1Approx ? '~' : ''}${_fmtMin(eta)} to you',
                ),
                const SizedBox(width: 8),
                _headerChip(
                  Icons.route_rounded,
                  '${remainingKm.toStringAsFixed(1)} km left',
                ),
              ],
            ),
            if (_leg1Approx)
              Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  'Approximate — live route service unavailable'.tr,
                  style: TextStyle(color: Colors.white70, fontSize: 10.5),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _headerChip(IconData icon, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.18),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: Colors.white),
        const SizedBox(width: 5),
        Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );

  Widget _mapCard() {
    final pickup = _pickup;
    final drop = _dropoff;
    final rider = _riderLive;
    final center = rider ?? pickup ?? drop!;
    final stale =
        _riderSeenAt != null &&
        DateTime.now().difference(_riderSeenAt!) > const Duration(minutes: 2);

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        height: 260,
        child: Stack(
          children: [
            FlutterMap(
              mapController: _mapCtrl,
              options: MapOptions(initialCenter: center, initialZoom: 14),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.tezrider.app',
                ),
                PolylineLayer(
                  polylines: [
                    if (_leg2 != null)
                      Polyline(
                        points: _leg2!.points,
                        color: Colors.grey.withValues(alpha: 0.7),
                        strokeWidth: 4,
                      ),
                    if (_leg1 != null)
                      Polyline(
                        points: _leg1!.points,
                        color: _kGreen,
                        strokeWidth: 5,
                      ),
                  ],
                ),
                MarkerLayer(
                  markers: [
                    if (pickup != null)
                      Marker(
                        point: pickup,
                        width: 44,
                        height: 44,
                        child: _pin(Icons.storefront_rounded, Colors.orange),
                      ),
                    if (drop != null)
                      Marker(
                        point: drop,
                        width: 44,
                        height: 44,
                        child: _pin(Icons.home_rounded, Colors.redAccent),
                      ),
                    if (rider != null && OrderStatus.hasLiveRider(_status))
                      Marker(
                        point: rider,
                        width: 52,
                        height: 52,
                        child: _pin(
                          Icons.two_wheeler_rounded,
                          _kGreen,
                          big: true,
                        ),
                      ),
                  ],
                ),
              ],
            ),
            if (OrderStatus.hasLiveRider(_status) && (rider == null || stale))
              PositionedDirectional(
                start: 10,
                end: 10,
                bottom: 10,
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    rider == null
                        ? 'Waiting for the rider\'s live location…'
                        : 'Rider location last updated a few minutes ago',
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _pin(IconData icon, Color color, {bool big = false}) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      shape: BoxShape.circle,
      border: Border.all(color: color, width: 2.5),
      boxShadow: [
        BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 8),
      ],
    ),
    child: Icon(icon, color: color, size: big ? 26 : 20),
  );

  Widget _searchingCard() {
    final offer = _data?['active_offer'];
    return _card(
      child: Row(
        children: [
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(color: _kGreen, strokeWidth: 2.5),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Finding the nearest rider'.tr,
                  style: TextStyle(
                    color: _kText,
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  offer is Map
                      ? 'A nearby rider (${offer['distance_km'] ?? '?'} km from the store) is reviewing your delivery request.'
                      : 'No rider is free nearby right now. We keep searching automatically — no need to refresh.',
                  style: TextStyle(color: _kTextSub, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoNote(IconData icon, String text) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: _kGreen.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _kGreen.withValues(alpha: 0.2)),
        ),
        child: Row(children: [
          Icon(icon, color: _kGreen, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: _kGreen)),
          ),
        ]),
      );

  Widget _riderCard() {
    final r = _rider!;
    final name = (r['name'] ?? 'Your rider').toString();
    final phone = r['phone']?.toString();
    final img = r['profile_image']?.toString();
    final rating = r['rating'];
    final deliveries = r['deliveries'];
    return _card(
      title: _status == OrderStatus.delivered ? 'Delivered by' : 'Your Rider',
      child: Column(
        children: [
          Row(
            children: [
              UserAvatar(imageUrl: img, name: name, size: 56),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.trd,
                      style: TextStyle(
                        color: _kText,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          size: 15,
                          color: Color(0xFFF59E0B),
                        ),
                        const SizedBox(width: 3),
                        Text(
                          rating != null ? '$rating' : 'New rider',
                          style: TextStyle(
                            color: _kTextSub,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (deliveries != null) ...[
                          Text(
                            '  ·  $deliveries deliveries',
                            style: TextStyle(color: _kTextSub, fontSize: 12.5),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (OrderPresentation.hasVehicle(r)) ...[
            const SizedBox(height: 12),
            RiderVehicleDetails(rider: r, textColor: _kText, subTextColor: _kTextSub),
          ],
          if (phone != null &&
              phone.isNotEmpty &&
              !OrderStatus.isFinal(_status)) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _launch(Uri(scheme: 'tel', path: phone)),
                    icon: const Icon(Icons.call_rounded, size: 18),
                    label: Text('Call'.tr),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _kGreen,
                      side: const BorderSide(color: _kGreen),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => ChatRoomsScreen.openDirectChat(
                      otherUserId: r['id'],
                      title: name,
                    ),
                    icon: const Icon(Icons.sms_rounded, size: 18),
                    label: Text('Message'.tr),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _kGreen,
                      side: const BorderSide(color: _kGreen),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _detailsCard() {
    final o = _order;
    final amount = (o['amount'] as num?)?.toDouble() ?? 0;
    return _card(
      title: 'Order Details'.tr,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final v in _vendors) ...[
            Row(
              children: [
                const Icon(Icons.storefront_rounded, size: 16, color: _kGreen),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    (v['name'] ?? 'Store').toString().trd,
                    style: TextStyle(
                      color: _kText,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (OrderStatus.normalize(v['status']) == OrderStatus.cancelled)
                  Text(
                    'Not available'.tr,
                    style: TextStyle(
                      color: Colors.red,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            for (final it in ((v['items'] as List?) ?? const []))
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 22, bottom: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${it['quantity'] ?? 1}× ${(it['name'] ?? 'Item').toString().trd}',
                        style: TextStyle(color: _kTextSub, fontSize: 13),
                      ),
                    ),
                    Text(
                      'PKR ${((it['price'] as num?) ?? 0).toStringAsFixed(0)}',
                      style: TextStyle(color: _kTextSub, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
          ],
          if ((o['delivery_address'] ?? '').toString().isNotEmpty)
            _detailRow(
              Icons.location_on_rounded,
              o['delivery_address'].toString(),
            ),
          _detailRow(
            Icons.payments_rounded,
            '${(o['payment_method'] ?? 'COD').toString().toUpperCase()} · PKR ${amount.toStringAsFixed(0)}',
          ),
        ],
      ),
    );
  }

  Widget _detailRow(IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: _kTextSub),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text, style: TextStyle(color: _kTextSub, fontSize: 13)),
        ),
      ],
    ),
  );

  Widget _actions() {
    if (_status == OrderStatus.pending) {
      return SizedBox(
        height: 48,
        child: OutlinedButton.icon(
          onPressed: _busy ? null : _cancelOrder,
          icon: const Icon(Icons.close_rounded),
          label: Text(
            'Cancel Order'.tr,
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.red,
            side: const BorderSide(color: Colors.red),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
      );
    }
    if (_status == OrderStatus.delivered && _rider != null) {
      return SizedBox(
        height: 48,
        child: ElevatedButton.icon(
          onPressed: () => Get.dialog(
            RatingScreen(
              orderId: widget.orderId.toString(),
              revieweeId: _rider!['id'].toString(),
              title: 'Rate your delivery'.tr,
            ),
          ),
          icon: const Icon(Icons.star_rounded),
          label: Text(
            'Rate your delivery'.tr,
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: _kGreen,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}
