import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';

import '../models/checkout_models.dart';
import '../models/product_model.dart';
import '../services/addon_service.dart';
import '../services/checkout_service.dart';
import '../services/coupon_service.dart';
import '../services/delivery_otp_dispatch_service.dart';
import '../services/delivery_pricing_service.dart';
import '../services/financial_service.dart';
import '../services/prescription_service.dart';
import '../utils/otc_items.dart';
import 'cart_controller.dart';
import 'product_controller.dart';
import 'vendor_info_controller.dart';

class CheckoutController extends GetxController {
  final CartController cart;
  /// Gift recipient details (is_gift, recipient_name/phone/email, gift_message).
  final Map<String, dynamic>? gift;
  CheckoutController(this.cart, {this.gift});

  /// Gift order: the contact fields and the delivery point are the recipient's.
  bool get isGift => gift?['is_gift'] == true;

  final nameCtrl = TextEditingController();
  final phoneCtrl = TextEditingController();
  final emailCtrl = TextEditingController();
  final addressCtrl = TextEditingController();
  final couponCtrl = TextEditingController();

  /// Cash on delivery: the note the customer will pay with (optional), so the
  /// rider can bring the right change.
  final cashNoteCtrl = TextEditingController();

  final String paymentMethod = 'cod';

  /// The note entered for cash on delivery, or null when left empty.
  double? get cashNote {
    final t = cashNoteCtrl.text.replaceAll(RegExp(r'[^0-9.]'), '');
    if (t.isEmpty) return null;
    return double.tryParse(t);
  }

  final ProductController _products =
      Get.isRegistered<ProductController>() ? Get.find<ProductController>() : Get.put(ProductController());

  final isProcessing = false.obs;
  final lat = RxnDouble();
  final lng = RxnDouble();

  final couponDiscount = 0.0.obs;
  final appliedCouponCode = RxnString();
  final eligibleLoyaltyCode = RxnString();
  final customerOrderCount = 0.obs;
  final feeConfig = const FeeConfig().obs;

  final medicineDeclarationAccepted = false.obs;

  /// Photo of the prescription for items that require one.
  final prescriptionImage = Rxn<Uint8List>();
  String prescriptionExt = 'jpg';
  final prescriptionUploading = false.obs;

  final deliverySpeed = 'standard'.obs;
  final useTwoRiders = false.obs;
  final pricing = DeliveryPricingConfig.existingDefaults.obs;
  final onePlan = Rxn<DeliveryPlan>();
  final twoPlan = Rxn<DeliveryPlan>();
  final planStoreNames = <String>[].obs;
  List<String> _planVendorIds = [];
  final roadDistances = false.obs;
  final ridersAvailable = RxnInt();
  final deliveryNotice = RxnString();
  final deliveryLoading = false.obs;

  final vendorCount = 0.obs;
  bool get hasMultipleVendors => vendorCount.value > 1;
  final nearbyProducts = <ProductModel>[].obs;

  double get expressSurcharge => pricing.value.expressSurcharge;
  double get speedFee => deliverySpeed.value == 'express' ? expressSurcharge : 0;
  DeliveryPlan? get selectedPlan => (useTwoRiders.value && twoPlan.value != null) ? twoPlan.value : onePlan.value;

  double get selectedDeliveryFee => selectedPlan?.totalFee ?? pricing.value.minimumFare;
  double get totalDeliveryFee => selectedDeliveryFee + speedFee;
  double get submissionFee => FinancialService.computeSubmissionFee(cart.totalPrice, feeConfig.value);
  double get grandTotal =>
      (cart.totalPrice + totalDeliveryFee + submissionFee - couponDiscount.value).clamp(0, double.infinity).toDouble();

  bool get hasMedicineItems => cart.cartItems.any(_itemIsMedicine);

  bool _itemIsMedicine(Map item) {
    final id = item['product_id']?.toString();
    final product = id == null ? null : _products.products.firstWhereOrNull((p) => p.id == id);
    return CheckoutMath.isMedicineCategory(product?.category ?? item['category']?.toString() ?? '');
  }

  /// Medicines need a prescription; everyday pharmacy items (masks, bandages)
  /// don't. Follows the product's flag, which the server also enforces.
  bool _itemNeedsPrescription(Map item) {
    if (item['requires_prescription'] == true) return true;
    final id = item['product_id']?.toString();
    final product = id == null ? null : _products.products.firstWhereOrNull((p) => p.id == id);
    if (product != null) return product.requiresPrescription;
    // Product not loaded: decide like the server would.
    final name = (item['name'] ?? '').toString();
    // Same rule as the server (tez_is_medicine_category): medic / pharma.
    final cat = (item['category']?.toString() ?? '').toLowerCase();
    return (cat.contains('medic') || cat.contains('pharma')) &&
        !OtcItems.isOverTheCounter(name);
  }

  bool get hasPrescriptionItems => cart.cartItems.any(_itemNeedsPrescription);

  /// Any medicine in the cart: the responsibility declaration must be ticked.
  /// A prescription photo is optional; for medicines that need one, the
  /// pharmacy reviews the order (with the photo, or with the declaration
  /// only) and accepts or rejects it.
  bool get needsPrescriptionOrDeclaration => hasMedicineItems || hasPrescriptionItems;

  /// The declaration is always required for medicines; the photo is optional.
  bool get prescriptionRequirementMet => medicineDeclarationAccepted.value;

  Future<void> pickPrescription(ImageSource source) async {
    try {
      final x = await ImagePicker().pickImage(source: source, maxWidth: 1800, imageQuality: 85);
      if (x == null) return; // cancelled
      final name = x.name.toLowerCase();
      prescriptionExt = name.endsWith('.png') ? 'png' : 'jpg';
      prescriptionImage.value = await x.readAsBytes();
    } catch (e) {
      // Camera / gallery permission denied, or no camera (e.g. on a computer).
      debugPrint('Prescription photo pick failed: $e');
      Get.snackbar(
        'Could not open the camera or gallery'.tr,
        'Allow camera and photo access for Tez Rider in your phone settings, or tick the declaration instead.'.tr,
        backgroundColor: Colors.orange,
        colorText: Colors.white,
      );
    }
  }

  void clearPrescription() => prescriptionImage.value = null;

  List<String> get _cartCategories =>
      cart.cartItems.map((i) => i['category']?.toString() ?? '').where((c) => c.isNotEmpty).toSet().toList();
  List<int> get _cartVendorIds =>
      cart.cartItems.map((i) => int.tryParse(i['vendor_id']?.toString() ?? '')).whereType<int>().toSet().toList();

  @override
  void onInit() {
    super.onInit();
    _checkMultipleVendors();
    _prefillContact();
    _loadLoyaltyStatus();
    _loadFeeConfig();
    _loadPricing();
    // A gift goes to the recipient's address, not to where the sender is now.
    if (!isGift) useCurrentLocation();
  }

  @override
  void onClose() {
    for (final c in [nameCtrl, phoneCtrl, emailCtrl, addressCtrl, couponCtrl, cashNoteCtrl]) {
      c.dispose();
    }
    super.onClose();
  }

  void _checkMultipleVendors() {
    final vendors = cart.cartItems.map((e) => e['vendor_id'].toString()).toSet();
    vendorCount.value = vendors.length;
    if (!hasMultipleVendors) return;
    final ids = cart.cartItems.map((e) => e['product_id'].toString()).toSet();
    final cats = _products.products.where((p) => ids.contains(p.id)).map((p) => p.category.toLowerCase().trim()).toSet();
    nearbyProducts.assignAll(_products.products
        .where((p) => cats.contains(p.category.toLowerCase().trim()) && !vendors.contains(p.vendorId))
        .take(8));
  }

  Future<void> _prefillContact() async {
    if (isGift) {
      nameCtrl.text = (gift?['recipient_name'] ?? '').toString();
      phoneCtrl.text = (gift?['recipient_phone'] ?? '').toString();
      emailCtrl.text = (gift?['recipient_email'] ?? '').toString();
      return;
    }
    final c = await CheckoutService.contactPrefill();
    emailCtrl.text = c.email;
    nameCtrl.text = c.name;
    phoneCtrl.text = c.phone;
  }

  Future<void> _loadFeeConfig() async => feeConfig.value = await FinancialService.loadFeeConfig();

  Future<void> _loadLoyaltyStatus() async {
    final stats = await CouponService.getCustomerOrderStats();
    customerOrderCount.value = stats.orderCount;
    eligibleLoyaltyCode.value =
        stats.orderCount >= CouponService.regularOrderThreshold ? CouponService.regularCustomerCode : null;
  }

  Future<void> _loadPricing() async {
    pricing.value = await DeliveryPricingService.loadConfig();
    await calculateDelivery();
  }

  Future<void> useCurrentLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        Get.snackbar('Location'.tr, 'Please enable location.'.tr);
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.deniedForever) {
        Get.snackbar('Permission'.tr, 'Location permission permanently denied.'.tr);
        return;
      }
      final pos = await Geolocator.getCurrentPosition();
      lat.value = pos.latitude;
      lng.value = pos.longitude;
      calculateDelivery();
      addressCtrl.text = 'Fetching address...';
      addressCtrl.text = await CheckoutService.reverseGeocode(pos.latitude, pos.longitude) ??
          'Lat: ${pos.latitude.toStringAsFixed(5)}, Lng: ${pos.longitude.toStringAsFixed(5)}';
    } catch (e) {
      debugPrint('useCurrentLocation: $e');
    }
  }

  Future<void> setDeliveryPoint(double newLat, double newLng, String address) async {
    lat.value = newLat;
    lng.value = newLng;
    addressCtrl.text = address;
    await calculateDelivery();
  }

  /// PKR the customer saves by switching from one rider to two, when two
  /// riders can be booked and are actually cheaper. Null otherwise.
  double? get twoRiderSaving {
    final one = onePlan.value, two = twoPlan.value;
    if (useTwoRiders.value || one == null || two == null) return null;
    final riders = ridersAvailable.value;
    if (riders != null && riders < 2) return null;
    final saving = one.totalFee - two.totalFee;
    return saving > 0 ? saving : null;
  }

  void setTwoRiders(bool v) {
    useTwoRiders.value = v;
    _revalidateCoupon();
  }

  void setSpeed(String speed) {
    deliverySpeed.value = speed;
    _revalidateCoupon();
  }

  void _clearPlans(String notice) {
    onePlan.value = null;
    twoPlan.value = null;
    useTwoRiders.value = false;
    deliveryNotice.value = notice;
  }

  Future<void> calculateDelivery() async {
    final vendors = cart.cartItems.map((e) => e['vendor_id'].toString()).toSet().toList();
    vendorCount.value = vendors.length;

    VendorInfoController? vendorInfo;
    if (Get.isRegistered<VendorInfoController>()) {
      vendorInfo = Get.find<VendorInfoController>();
      await vendorInfo.loadVendorInfo(vendors);
    }
    if (lat.value == null || lng.value == null) {
      _clearPlans('Set your delivery location to calculate the delivery charge.');
      return;
    }
    final customer = LatLng(lat.value!, lng.value!);

    final points = <LatLng>[], names = <String>[], missing = <String>[];
    for (final vendorId in vendors) {
      final info = vendorInfo?.infoFor(vendorId);
      final name = (info?.storeName.isNotEmpty == true) ? info!.storeName : 'Store';
      LatLng? at;
      final mLat = info?.mainLat, mLng = info?.mainLng;
      if (mLat != null && mLng != null && !(mLat == 0 && mLng == 0)) {
        at = LatLng(mLat, mLng);
      } else {
        for (final b in info?.branches ?? const <VendorBranch>[]) {
          final bLat = b.latitude, bLng = b.longitude;
          if (bLat == null || bLng == null) continue;
          final cand = LatLng(bLat, bLng);
          if (at == null ||
              DeliveryPricingService.haversineKm(cand, customer) < DeliveryPricingService.haversineKm(at, customer)) {
            at = cand;
          }
        }
      }
      if (at == null) {
        missing.add(name);
      } else {
        points.add(at);
        names.add(name);
      }
    }
    if (missing.isNotEmpty) {
      _clearPlans('${missing.join(', ')} ${missing.length == 1 ? 'has' : 'have'} no saved store location, so the '
          'distance cannot be measured. The minimum delivery charge '
          '(PKR ${pricing.value.minimumFare.toStringAsFixed(0)}) applies.');
      return;
    }

    deliveryLoading.value = true;
    final matrix = await DeliveryPricingService.distanceMatrix([...points, customer]);
    final one = DeliveryPricingService.planOneRider(points.length, matrix, pricing.value);
    final two = DeliveryPricingService.planTwoRiders(points.length, matrix, pricing.value);
    final riders = two == null ? null : await DeliveryPricingService.availableRidersNear(points.first);

    _planVendorIds = vendors;
    planStoreNames.assignAll(names);
    onePlan.value = one;
    twoPlan.value = two;
    roadDistances.value = matrix.road;
    ridersAvailable.value = riders;
    deliveryNotice.value = null;
    if (two == null || (riders != null && riders < 2)) useTwoRiders.value = false;
    deliveryLoading.value = false;
    _revalidateCoupon();
    debugPrint('Checkout pricing: stores=${points.length} one=${one.totalFee} '
        'two=${two?.totalFee} road=${matrix.road} riders=$riders');
  }

  Future<void> _revalidateCoupon() async {
    if (appliedCouponCode.value == null) return;
    await applyCoupon(code: appliedCouponCode.value, quiet: true);
  }

  Future<void> applyCoupon({String? code, bool quiet = false}) async {
    code ??= couponCtrl.text.trim();
    if (code.isEmpty) return;
    couponCtrl.text = code;
    try {
      final result = await CouponService.validate(
        code: code,
        subtotal: cart.totalPrice,
        deliveryFee: totalDeliveryFee,
        categories: _cartCategories,
        vendorIds: _cartVendorIds,
      );
      if (result['valid'] == true) {
        appliedCouponCode.value = result['code']?.toString() ?? code;
        couponDiscount.value = (result['discount_amount'] as num?)?.toDouble() ?? 0;
        if (quiet) return;
        Get.snackbar('Coupon Applied'.tr, 'Discount: PKR ${couponDiscount.value.toStringAsFixed(0)}',
            backgroundColor: Colors.green, colorText: Colors.white, snackPosition: SnackPosition.BOTTOM);
      } else {
        removeCoupon(clearField: false);
        Get.snackbar('Coupon Not Applicable'.tr, result['reason']?.toString() ?? 'The coupon cannot be used.',
            backgroundColor: Colors.red, colorText: Colors.white, snackPosition: SnackPosition.BOTTOM);
      }
    } catch (e) {
      Get.snackbar('Coupon Error'.tr, 'Could not validate coupon: $e', snackPosition: SnackPosition.BOTTOM);
    }
  }

  void removeCoupon({bool clearField = true}) {
    appliedCouponCode.value = null;
    couponDiscount.value = 0;
    if (clearField) couponCtrl.clear();
  }

  void setDeclarationAccepted(bool v) => medicineDeclarationAccepted.value = v;

  void _warn(String title, String msg) =>
      Get.snackbar(title, msg, backgroundColor: Colors.orange, colorText: Colors.white);

  Future<bool> validateBeforeOrder() async {
    if (cart.cartItems.isEmpty) return _fail('Cart is empty');
    if (nameCtrl.text.trim().isEmpty) return _fail('Please enter your full name');
    final phone = phoneCtrl.text.trim();
    if (phone.isEmpty || phone.length < 10) return _fail('Please enter a valid phone number');
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(emailCtrl.text.trim())) {
      return _fail('Please enter a valid email address');
    }
    if (addressCtrl.text.trim().isEmpty) return _fail('Please enter delivery address');
    if (cashNoteCtrl.text.trim().isNotEmpty) {
      final note = cashNote;
      if (note == null || note <= 0) return _fail('Please enter a valid cash amount'.tr);
      if (note < grandTotal) {
        return _fail('The cash amount must be at least the order total (Rs @total)'
            .trParams({'total': grandTotal.toStringAsFixed(0)}));
      }
    }

    if (isGift && (lat.value == null || lng.value == null)) {
      _warn("Recipient's location required".tr,
          "Pick the recipient's delivery location on the map so the rider can reach them.".tr);
      return false;
    }
    if (lat.value == null || lng.value == null) {
      try {
        var perm = await Geolocator.checkPermission();
        if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
        if (perm != LocationPermission.denied && perm != LocationPermission.deniedForever) {
          final pos = await Geolocator.getCurrentPosition();
          lat.value = pos.latitude;
          lng.value = pos.longitude;
        }
      } catch (_) {}
    }
    if (lat.value == null || lng.value == null) {
      _warn('Delivery location required',
          'Use your current location or pick your delivery point on the map so a rider can reach you.');
      return false;
    }
    // Medicines: a prescription photo OR the ticked declaration. One of the
    // two is required; the pharmacy reviews either before accepting.
    if (needsPrescriptionOrDeclaration && !prescriptionRequirementMet) {
      _warn('Declaration Required'.tr,
          'Please tick the medicine responsibility declaration. A prescription photo is optional.'.tr);
      return false;
    }
    // A store that is switched off or outside its opening hours cannot
    // take the order.
    final closed = await CheckoutService.closedVendors(_cartVendorIds);
    if (closed.isNotEmpty) {
      final c = closed.first;
      final name = (c['name'] ?? '').toString();
      final open = (c['opening_time'] ?? '').toString();
      final close = (c['closing_time'] ?? '').toString();
      final switchedOff = c['is_store_open'] == false;
      _warn(
        'Store closed'.tr,
        switchedOff || open.isEmpty || close.isEmpty
            ? '@store is closed right now. Remove its items or try again later.'.trParams({'store': name})
            : '@store is closed right now. Opening hours: @open - @close.'
                .trParams({'store': name, 'open': open, 'close': close}),
      );
      return false;
    }
    return true;
  }

  bool _fail(String msg) {
    Get.snackbar('Error'.tr, msg);
    return false;
  }

  Future<List<dynamic>> placeOrder() async {
    isProcessing.value = true;
    try {
      final vendorGroups = CheckoutMath.groupByVendor(cart.cartItems);
      // Gift: the contact fields are the recipient's, so the sender's own
      // profile is left unchanged.
      final customerId = isGift
          ? await CheckoutService.currentCustomerId()
          : await CheckoutService.saveCustomerProfile(name: nameCtrl.text.trim(), phone: phoneCtrl.text.trim());
      final giftData = isGift
          ? {
              ...?gift,
              'recipient_name': nameCtrl.text.trim(),
              'recipient_phone': phoneCtrl.text.trim(),
              'recipient_email': emailCtrl.text.trim().toLowerCase(),
            }
          : const <String, dynamic>{};

      for (final entry in vendorGroups.entries) {
        final quote = await AddonService().validateAndQuoteCart(
          vendorId: entry.key,
          items: entry.value
              .map((i) => {
                    'product_id': i['product_id'] ?? i['id'],
                    'qty': i['qty'] ?? 1,
                    'price': i['price'],
                    'selected_addons': i['selected_addons'] ?? [],
                  })
              .toList(),
        );
        if (quote['success'] != true) {
          Get.snackbar('Cannot place order'.tr, (quote['message'] ?? 'Cart validation failed.').toString(),
              backgroundColor: Colors.red, colorText: Colors.white);
          return const [];
        }
      }

      var serverDiscount = 0.0;
      final code = appliedCouponCode.value;
      if (code != null) {
        final v = await CouponService.validate(
          code: code,
          subtotal: cart.totalPrice,
          deliveryFee: totalDeliveryFee,
          categories: _cartCategories,
          vendorIds: _cartVendorIds,
        );
        if (v['valid'] != true) {
          Get.snackbar('Cannot place order'.tr, v['reason']?.toString() ?? 'Coupon is no longer applicable.',
              backgroundColor: Colors.red, colorText: Colors.white);
          return const [];
        }
        serverDiscount = (v['discount_amount'] as num?)?.toDouble() ?? 0;
      }

      String? prescriptionPath;
      if (needsPrescriptionOrDeclaration && !prescriptionRequirementMet) {
        _warn('Declaration Required'.tr,
            'Please tick the medicine responsibility declaration. A prescription photo is optional.'.tr);
        return const [];
      }
      // Optional photo, sent to every pharmacy whose medicines are ordered.
      final bytes = needsPrescriptionOrDeclaration ? prescriptionImage.value : null;
      if (bytes != null) {
        prescriptionUploading.value = true;
        try {
          prescriptionPath = await PrescriptionService.uploadImage(bytes, ext: prescriptionExt);
        } catch (e) {
          Get.snackbar('Prescription upload failed'.tr, 'Please check your connection and try again.\n$e',
              backgroundColor: Colors.red, colorText: Colors.white);
          return const [];
        } finally {
          prescriptionUploading.value = false;
        }
      }

      final cfg = await FinancialService.loadFeeConfig();
      final serviceFee = FinancialService.computeSubmissionFee(cart.totalPrice, cfg);
      final plan = selectedPlan;
      final groups = CheckoutMath.riderGroups(vendorGroups, plan, _planVendorIds);
      final shares = CheckoutMath.allocate(
        groups: groups,
        plan: plan,
        selectedDeliveryFee: selectedDeliveryFee,
        speedFee: speedFee,
        serviceFee: serviceFee,
        couponDiscount: serverDiscount,
        grandTotal: grandTotal,
        minimumFare: pricing.value.minimumFare,
      );
      final groupId = shares.length > 1 ? 'grp_${DateTime.now().millisecondsSinceEpoch}_$customerId' : null;

      final orderIds = <dynamic>[];
      for (final share in shares) {
        final shareNeedsRx =
            share.group.values.any((items) => items.any(_itemNeedsPrescription));
        final created = await CheckoutService.insertOrder(
          {
            'user_id': customerId,
            'amount': share.amount,
            'fare': share.deliveryFee,
            'delivery_speed': deliverySpeed.value,
            'delivery_address': addressCtrl.text.trim(),
            'delivery_lat': lat.value,
            'delivery_lng': lng.value,
            'order_status': 'pending',
            'payment_method': paymentMethod,
            'delivery_rider_count': 1,
            'delivery_vendor_count': share.group.length,
            'has_prescription_items': shareNeedsRx,
            'prescription_status': shareNeedsRx ? 'pending' : 'none',
            'customer_declaration_accepted': medicineDeclarationAccepted.value,
            'declaration_accepted_at':
                medicineDeclarationAccepted.value ? DateTime.now().toUtc().toIso8601String() : null,
          },
          {
            'subtotal_amount': share.subtotal,
            'delivery_fee': share.deliveryFee,
            'submission_fee': share.serviceFee,
            'submission_fee_type': cfg.submissionFeeMode,
            'submission_fee_rate': cfg.submissionFeeValue,
            'coupon_discount': share.discount,
            'commission_rate_company': cfg.companyCommissionPercent,
            'commission_rate_rider': cfg.riderSharePercent,
            'commission_status': 'pending',
            'payment_status': 'pending',
          },
          {
            if (share.routeKm != null) 'delivery_distance_km': double.parse(share.routeKm!.toStringAsFixed(2)),
            if (share.routeKm != null) 'delivery_rate_per_km': pricing.value.ratePerKm,
            if (share.routeKm != null) 'delivery_route_source': roadDistances.value ? 'road' : 'straight_line',
            if (groupId != null) 'delivery_group_id': groupId,
          },
          extra: {
            if (cashNote != null && cashNote! >= share.amount) 'cash_change_for': cashNote,
          },
          gift: giftData,
        );
        orderIds.add(created['id']);
      }
      final firstOrderId = orderIds.first;

      if (code != null) {
        await CheckoutService.redeemCoupon(
          orderId: firstOrderId,
          code: code,
          subtotal: cart.totalPrice,
          deliveryFee: totalDeliveryFee,
          categories: _cartCategories,
          vendorIds: _cartVendorIds,
        );
      }

      for (var g = 0; g < shares.length; g++) {
        for (final entry in shares[g].group.entries) {
          // The pharmacy reviews (accepts or rejects) its part of the order when
          // a medicine needs a prescription (with the photo, or the declaration
          // only), and whenever the customer attached a prescription photo.
          final needsRx = entry.value.any(_itemNeedsPrescription) ||
              (prescriptionPath != null && entry.value.any(_itemIsMedicine));
          final vendorOrderId = await CheckoutService.createVendorOrder(
            orderId: orderIds[g].toString(),
            vendorId: entry.key,
            items: entry.value,
            subtotal: CheckoutMath.itemsSubtotal(entry.value),
            declarationAccepted: medicineDeclarationAccepted.value,
            requiresPrescription: needsRx,
          );
          if (needsRx && vendorOrderId != null) {
            try {
              if (prescriptionPath != null) {
                await PrescriptionService.createForVendorOrder(
                  imagePath: prescriptionPath,
                  vendorOrderId: vendorOrderId,
                );
              } else {
                await PrescriptionService.createDeclarationForVendorOrder(vendorOrderId: vendorOrderId);
              }
            } catch (e) {
              debugPrint('Prescription record failed: $e');
              Get.snackbar('Prescription not attached'.tr,
                  'Your order was placed, but the prescription could not be sent to the pharmacy. Please contact support.'.tr,
                  backgroundColor: Colors.orange, colorText: Colors.white, duration: const Duration(seconds: 6));
            }
          }
        }
      }

      await DeliveryOtpDispatchService.recordAuditLog(
        actorId: customerId,
        action: 'ORDER_PLACED_COD',
        targetType: 'order',
        targetId: firstOrderId.toString(),
      );

      final isRegular = await CouponService.rewardRegularCustomerIfEligible(
        customerId: customerId,
        email: CheckoutService.authEmail ?? emailCtrl.text.trim(),
        name: isGift ? '' : nameCtrl.text.trim(),
      );

      cart.clear();
      prescriptionImage.value = null;
      final base = orderIds.length > 1
          ? 'Placed as ${orderIds.length} deliveries with separate riders (orders #${orderIds.join(', #')}). Track each one from My Orders.'
          : hasMultipleVendors
              ? 'Order placed from ${vendorCount.value} vendors. Waiting for vendor confirmation.'
              : 'Your order has been placed. Waiting for vendor confirmation.';
      final loyalty = isRegular
          ? '\n🎁 Regular Customer Reward: Use coupon ${CouponService.regularCustomerCode} for 15% OFF on your next order (sent to your email & notifications)!'
          : '';
      Get.snackbar('Order Placed Successfully 🎉'.tr, '$base$loyalty',
          backgroundColor: Colors.green, colorText: Colors.white, duration: Duration(seconds: isRegular ? 6 : 4));
      return orderIds;
    } catch (e) {
      Get.snackbar('Error'.tr, 'Failed to place order.\n$e');
      return const [];
    } finally {
      isProcessing.value = false;
    }
  }
}
