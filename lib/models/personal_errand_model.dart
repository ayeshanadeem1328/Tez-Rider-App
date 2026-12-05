import 'package:flutter/material.dart';
import '../core/dynamic_translator.dart';

class ErrandStatuses {
  static const String requested = 'REQUESTED';
  static const String awaitingAcceptance = 'AWAITING_RIDER_ACCEPTANCE';
  static const String accepted = 'ACCEPTED';
  static const String onTheWayToPickup = 'ON_THE_WAY_TO_PICKUP';
  static const String itemCollected = 'ITEM_COLLECTED';
  static const String inProgress = 'IN_PROGRESS';
  static const String onTheWayToDestination = 'ON_THE_WAY_TO_DESTINATION';
  static const String completed = 'COMPLETED';
  static const String cancelled = 'CANCELLED';

  static const List<String> progressionOrder = [
    requested,
    awaitingAcceptance,
    accepted,
    onTheWayToPickup,
    itemCollected,
    inProgress,
    onTheWayToDestination,
    completed,
  ];

  static String normalize(String? raw) {
    final up = (raw ?? requested).trim().toUpperCase();
    if (progressionOrder.contains(up) || up == cancelled) return up;
    return requested;
  }

  static bool isSeekingRider(String? raw) {
    final s = normalize(raw);
    return s == requested || s == awaitingAcceptance;
  }

  static bool isPharmacy(String? category) => (category ?? '').trim().toLowerCase() == 'pharmacy';

  static bool needsReceipt(String? category, double purchasingBudget) =>
      (category ?? '').trim().toLowerCase() == 'shopping' || purchasingBudget > 0;

  static bool isLive(String? raw) {
    final s = normalize(raw);
    return s != completed && s != cancelled;
  }

  static String? nextRiderStep(String? current) {
    switch (normalize(current)) {
      case requested:
        return accepted;
      case accepted:
        return onTheWayToPickup;
      case onTheWayToPickup:
        return itemCollected;
      case itemCollected:
        return inProgress;
      case inProgress:
        return onTheWayToDestination;
      case onTheWayToDestination:
        return completed;
      default:
        return null;
    }
  }

  static String label(String? raw) => _labelEn(raw).trd;

  static String _labelEn(String? raw) {
    switch (normalize(raw)) {
      case requested:
        return 'Request Submitted';
      case awaitingAcceptance:
        return 'Waiting for Rider to Accept';
      case accepted:
        return 'Rider Assigned';
      case onTheWayToPickup:
        return 'On the Way to Pickup';
      case itemCollected:
        return 'Item Collected';
      case inProgress:
        return 'Task In Progress';
      case onTheWayToDestination:
        return 'On the Way to Destination';
      case completed:
        return 'Completed';
      case cancelled:
        return 'Cancelled';
      default:
        return 'Requested';
    }
  }

  static String riderActionLabel(String? current) => _riderActionLabelEn(current).trd;

  static String _riderActionLabelEn(String? current) {
    switch (normalize(current)) {
      case accepted:
        return 'Start Heading to Pickup';
      case onTheWayToPickup:
        return 'Upload Pickup Photo & Collect Item';
      case itemCollected:
        return 'Start Errand / Task';
      case inProgress:
        return 'Head to Destination';
      case onTheWayToDestination:
        return 'Upload Delivery Photo & Complete';
      default:
        return 'Advance Step';
    }
  }

  static Color statusColor(String? raw) {
    switch (normalize(raw)) {
      case requested:
        return const Color(0xFFD97706);
      case awaitingAcceptance:
        return const Color(0xFFEA580C);
      case accepted:
        return const Color(0xFF2563EB);
      case onTheWayToPickup:
        return const Color(0xFF0284C7);
      case itemCollected:
        return const Color(0xFF7C3AED);
      case inProgress:
        return const Color(0xFF9333EA);
      case onTheWayToDestination:
        return const Color(0xFF0D9488);
      case completed:
        return const Color(0xFF10B981);
      case cancelled:
        return const Color(0xFFEF4444);
      default:
        return const Color(0xFF1B5E20);
    }
  }
}

class ErrandCategories {
  static const List<String> all = [
    'Shopping',
    'Pharmacy',
    'Store Pickup',
    'Tailor',
    'Documents',
    'Parcel',
    'Personal Pick & Drop',
    'Other',
  ];

  static String emoji(String? cat) {
    switch ((cat ?? '').toLowerCase().trim()) {
      case 'shopping':
        return '🛍️';
      case 'pharmacy':
        return '💊';
      case 'store pickup':
        return '🏬';
      case 'tailor':
      case 'tailoring':
        return '✂️';
      case 'documents':
        return '📄';
      case 'parcel':
        return '📦';
      case 'personal pick & drop':
        return '🛵';
      default:
        return '🧰';
    }
  }
}

class ErrandServiceType {
  final String id;
  final String category;
  final String title;

  final String summary;
  final String defaultDescription;
  final String titleHint;
  final IconData icon;

  const ErrandServiceType({
    required this.id,
    required this.category,
    required this.title,
    required this.summary,
    required this.defaultDescription,
    required this.titleHint,
    required this.icon,
  });

  bool get isShoppingLike =>
      category == 'Shopping' || category == 'Store Pickup' || category == 'Pharmacy';

  /// Medicines bought by the rider: optional prescription photo (shown to the
  /// rider for the pharmacy) and a required responsibility declaration.
  bool get isPharmacy => category == 'Pharmacy';

  static const List<ErrandServiceType> all = [
    ErrandServiceType(
      id: 'market_shopping',
      category: 'Shopping',
      title: 'Market Shopping',
      summary:
          'Request a rider to shop for you at local markets and bazaars. Add your shopping list with quantities, set your preferred budget, and upload reference pictures if needed.',
      defaultDescription:
          'Please shop for me at a local market or bazaar. I have added my shopping list with quantities and my preferred budget, and reference pictures where helpful.',
      titleHint: 'e.g. Buy vegetables from the bazaar',
      icon: Icons.shopping_basket_rounded,
    ),
    ErrandServiceType(
      id: 'personal_shopping',
      category: 'Shopping',
      title: 'Personal Shopping',
      summary:
          'Let a rider purchase items on your behalf. Add the products, quantities, your estimated budget and any shopping instructions.',
      defaultDescription:
          'Please purchase the listed items on my behalf. I have added the products, quantities and my estimated budget, along with any brand, size or shopping preferences.',
      titleHint: 'e.g. Buy a school bag and stationery',
      icon: Icons.shopping_bag_rounded,
    ),
    ErrandServiceType(
      id: 'pharmacy',
      category: 'Pharmacy',
      title: 'Medicine from Pharmacy',
      summary:
          'A rider buys your medicines from a pharmacy. List the medicines and quantities, add a photo of your prescription if you have one, and the rider shows it at the pharmacy.',
      defaultDescription:
          'Please buy the listed medicines from a pharmacy and deliver them to me. If I attached a prescription photo, please show it to the pharmacist.',
      titleHint: 'e.g. Buy Panadol and cough syrup',
      icon: Icons.medication_rounded,
    ),
    ErrandServiceType(
      id: 'store_pickup',
      category: 'Store Pickup',
      title: 'Store / Outlet Pickup',
      summary:
          'Have a rider collect an item from a specific shop or outlet. Share the store name, item details, location and reference pictures so the correct item is collected.',
      defaultDescription:
          'Please collect an item from a specific shop or outlet and deliver it to me. I have shared the store name, item details and location, with reference pictures so the correct item is collected.',
      titleHint: 'e.g. Collect my order from the mobile shop',
      icon: Icons.storefront_rounded,
    ),
    ErrandServiceType(
      id: 'tailor',
      category: 'Tailor',
      title: 'Tailor Service',
      summary:
          'Send clothes to a tailor for stitching or alterations, or collect stitched clothes. Provide tailor details, pickup and delivery locations, and any special instructions.',
      defaultDescription:
          'Please take my clothes to the tailor for stitching or alterations, or collect my stitched clothes. I have shared the tailor\'s details, pickup and delivery locations, and any special instructions.',
      titleHint: 'e.g. Collect stitched suit from the tailor',
      icon: Icons.checkroom_rounded,
    ),
    ErrandServiceType(
      id: 'documents',
      category: 'Documents',
      title: 'Document Delivery',
      summary:
          'Send important documents safely from one place to another. Add pickup and delivery details and any handling instructions.',
      defaultDescription:
          'Please deliver my documents safely from the pickup location to the recipient. Keep them sealed and dry, and hand them over only to the named recipient.',
      titleHint: 'e.g. Deliver signed contract to the office',
      icon: Icons.description_rounded,
    ),
    ErrandServiceType(
      id: 'parcel',
      category: 'Parcel',
      title: 'Parcel Delivery',
      summary:
          'Send a personal parcel or gift to someone. Describe the item and how it should be handled.',
      defaultDescription:
          'Please deliver my personal parcel or gift from the pickup location to the recipient. Handle it with care and contact the receiver before arrival.',
      titleHint: 'e.g. Deliver a birthday gift',
      icon: Icons.inventory_2_rounded,
    ),
    ErrandServiceType(
      id: 'pick_drop',
      category: 'Personal Pick & Drop',
      title: 'Personal Pick & Drop',
      summary:
          'Move a personal belonging between two places, such as keys, a charger or a bag.',
      defaultDescription:
          'Please pick up my personal item from the pickup location and drop it at the destination. The pickup contact will hand it over and the receiver will collect it.',
      titleHint: 'e.g. Bring my laptop charger from home',
      icon: Icons.two_wheeler_rounded,
    ),
    ErrandServiceType(
      id: 'custom',
      category: 'Other',
      title: 'Custom Request',
      summary:
          'Describe any other personal task you need help with. Give complete details and add optional reference pictures so the rider understands your request.',
      defaultDescription:
          'I need help with a personal task. Here are the complete details of what the rider should do, with reference pictures if they help explain the request.',
      titleHint: 'e.g. Drop my keys with the building guard',
      icon: Icons.edit_note_rounded,
    ),
  ];

  static ErrandServiceType byId(String id) =>
      all.firstWhere((s) => s.id == id, orElse: () => all.last);

  static ErrandServiceType forCategory(String? category) {
    final c = (category ?? '').trim().toLowerCase();
    return all.firstWhere(
      (s) => s.category.toLowerCase() == c || (c == 'tailoring' && s.id == 'tailor'),
      orElse: () => byId('pick_drop'),
    );
  }

  static bool isCustomized(String current, String lastSuggestion) {
    final t = current.trim();
    return t.isNotEmpty && t != lastSuggestion.trim();
  }
}

double _asDouble(dynamic v, [double fallback = 0.0]) {
  if (v is num) return v.toDouble();
  return double.tryParse('${v ?? ''}') ?? fallback;
}

int _asInt(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse('${v ?? ''}') ?? fallback;
}

String? _asText(dynamic v) {
  final s = v?.toString().trim() ?? '';
  return s.isEmpty ? null : s;
}

class ErrandItem {
  final String name;
  final int quantity;
  final String? note;

  const ErrandItem({required this.name, this.quantity = 1, this.note});

  Map<String, dynamic> toJson() => {
        'name': name,
        'quantity': quantity,
        if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
      };

  static List<ErrandItem> listFromJson(dynamic raw) {
    if (raw is! List) return const [];
    final out = <ErrandItem>[];
    for (final x in raw) {
      if (x is Map && (x['name'] ?? '').toString().trim().isNotEmpty) {
        out.add(ErrandItem(
          name: x['name'].toString().trim(),
          quantity: _asInt(x['quantity'], 1).clamp(1, 999),
          note: _asText(x['note']),
        ));
      }
    }
    return out;
  }

  @override
  String toString() => quantity > 1 ? '$quantity× $name' : name;
}

DateTime? _asDate(dynamic v) {
  if (v == null) return null;
  return DateTime.tryParse(v.toString())?.toLocal();
}

class PersonalErrand {
  final String id;
  final String customerId;
  final String? riderId;

  final String title;
  final String description;
  final String category;
  final String? itemDetails;
  final String? itemPhotoUrl;
  final String? specialInstructions;

  final String pickupAddress;
  final double pickupLat;
  final double pickupLng;

  final String? stopAddress;
  final double? stopLat;
  final double? stopLng;

  final String dropoffAddress;
  final double dropoffLat;
  final double dropoffLng;

  final DateTime? scheduledFor;
  final double estimatedDistanceKm;
  final int estimatedDurationMin;

  final double deliveryCharge;
  final double serviceFee;
  final double purchasingBudget;
  final double totalPayable;

  final String paymentMethod;
  final String paymentStatus;
  final double companyCommission;
  final double riderEarning;
  final double commissionRateCompany;
  final double commissionRateRider;
  final String commissionStatus;

  final String status;
  final List<String> rejectedRiderIds;

  final String? pickupProofUrl;
  final double? pickupProofLat;
  final double? pickupProofLng;
  final DateTime? pickupProofAt;

  final String? deliveryProofUrl;
  final double? deliveryProofLat;
  final double? deliveryProofLng;
  final DateTime? deliveryProofAt;

  final String? cancelReason;
  final String? cancelledBy;

  final String? pickupContactName;
  final String? pickupContactPhone;
  final String? dropoffContactName;
  final String? dropoffContactPhone;
  final String? locationNotes;
  final List<ErrandItem> shoppingItems;

  final String? tailorSource;
  final String? tailorLeg;
  final String? tailorVendorId;
  final String? tailorName;
  final String? tailorPhone;
  final String? tailorAddress;
  final String? tailorInstructions;
  final String? offeredRiderId;
  final DateTime? offerExpiresAt;
  final String assignmentMode;
  final String pricingStatus;
  final DateTime? riderAssignedAt;
  final DateTime? pickedUpAt;

  final DateTime? completedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const PersonalErrand({
    required this.id,
    required this.customerId,
    this.riderId,
    required this.title,
    required this.description,
    required this.category,
    this.itemDetails,
    this.itemPhotoUrl,
    this.specialInstructions,
    required this.pickupAddress,
    required this.pickupLat,
    required this.pickupLng,
    this.stopAddress,
    this.stopLat,
    this.stopLng,
    required this.dropoffAddress,
    required this.dropoffLat,
    required this.dropoffLng,
    this.scheduledFor,
    this.estimatedDistanceKm = 0,
    this.estimatedDurationMin = 15,
    this.deliveryCharge = 120,
    this.serviceFee = 0,
    this.purchasingBudget = 0,
    this.totalPayable = 120,
    this.paymentMethod = 'cod',
    this.paymentStatus = 'pending',
    this.companyCommission = 0,
    this.riderEarning = 0,
    this.commissionRateCompany = 10,
    this.commissionRateRider = 90,
    this.commissionStatus = 'pending',
    this.status = ErrandStatuses.requested,
    this.rejectedRiderIds = const [],
    this.pickupProofUrl,
    this.pickupProofLat,
    this.pickupProofLng,
    this.pickupProofAt,
    this.deliveryProofUrl,
    this.deliveryProofLat,
    this.deliveryProofLng,
    this.deliveryProofAt,
    this.cancelReason,
    this.cancelledBy,
    this.pickupContactName,
    this.pickupContactPhone,
    this.dropoffContactName,
    this.dropoffContactPhone,
    this.locationNotes,
    this.shoppingItems = const [],
    this.tailorSource,
    this.tailorLeg,
    this.tailorVendorId,
    this.tailorName,
    this.tailorPhone,
    this.tailorAddress,
    this.tailorInstructions,
    this.offeredRiderId,
    this.offerExpiresAt,
    this.assignmentMode = 'manual',
    this.pricingStatus = 'estimated',
    this.riderAssignedAt,
    this.pickedUpAt,
    this.completedAt,
    this.createdAt,
    this.updatedAt,
  });

  bool get hasExtraStop =>
      (stopAddress ?? '').trim().isNotEmpty && stopLat != null && stopLng != null;

  bool get isLive => ErrandStatuses.isLive(status);
  bool get isCompleted => ErrandStatuses.normalize(status) == ErrandStatuses.completed;
  bool get isCancelled => ErrandStatuses.normalize(status) == ErrandStatuses.cancelled;

  factory PersonalErrand.fromJson(Map<String, dynamic> j) {
    final rejRaw = j['rejected_rider_ids'];
    final rejected = <String>[];
    if (rejRaw is List) {
      for (final x in rejRaw) {
        if (x != null) rejected.add(x.toString());
      }
    }

    return PersonalErrand(
      id: (j['id'] ?? '').toString(),
      customerId: (j['customer_id'] ?? '').toString(),
      riderId: j['rider_id']?.toString(),
      title: (j['title'] ?? 'Personal Errand').toString(),
      description: (j['description'] ?? '').toString(),
      category: (j['category'] ?? 'Personal Pick & Drop').toString(),
      itemDetails: j['item_details']?.toString(),
      itemPhotoUrl: j['item_photo_url']?.toString(),
      specialInstructions: j['special_instructions']?.toString(),
      pickupAddress: (j['pickup_address'] ?? '').toString(),
      pickupLat: _asDouble(j['pickup_lat']),
      pickupLng: _asDouble(j['pickup_lng']),
      stopAddress: j['stop_address']?.toString(),
      stopLat: j['stop_lat'] != null ? _asDouble(j['stop_lat']) : null,
      stopLng: j['stop_lng'] != null ? _asDouble(j['stop_lng']) : null,
      dropoffAddress: (j['dropoff_address'] ?? '').toString(),
      dropoffLat: _asDouble(j['dropoff_lat']),
      dropoffLng: _asDouble(j['dropoff_lng']),
      scheduledFor: _asDate(j['scheduled_for']),
      estimatedDistanceKm: _asDouble(j['estimated_distance_km']),
      estimatedDurationMin: _asInt(j['estimated_duration_min'], 15),
      deliveryCharge: _asDouble(j['delivery_charge'], 120),
      serviceFee: _asDouble(j['service_fee']),
      purchasingBudget: _asDouble(j['purchasing_budget']),
      totalPayable: _asDouble(j['total_payable'], 120),
      paymentMethod: (j['payment_method'] ?? 'cod').toString(),
      paymentStatus: (j['payment_status'] ?? 'pending').toString(),
      companyCommission: _asDouble(j['company_commission']),
      riderEarning: _asDouble(j['rider_earning']),
      commissionRateCompany:
          j['commission_rate_company'] != null ? _asDouble(j['commission_rate_company'], 10) : 10,
      commissionRateRider:
          j['commission_rate_rider'] != null ? _asDouble(j['commission_rate_rider'], 90) : 90,
      commissionStatus: (j['commission_status'] ?? 'pending').toString(),
      status: ErrandStatuses.normalize(j['status']?.toString()),
      rejectedRiderIds: rejected,
      pickupProofUrl: j['pickup_proof_url']?.toString(),
      pickupProofLat: j['pickup_proof_lat'] != null ? _asDouble(j['pickup_proof_lat']) : null,
      pickupProofLng: j['pickup_proof_lng'] != null ? _asDouble(j['pickup_proof_lng']) : null,
      pickupProofAt: _asDate(j['pickup_proof_at']),
      deliveryProofUrl: j['delivery_proof_url']?.toString(),
      deliveryProofLat: j['delivery_proof_lat'] != null ? _asDouble(j['delivery_proof_lat']) : null,
      deliveryProofLng: j['delivery_proof_lng'] != null ? _asDouble(j['delivery_proof_lng']) : null,
      deliveryProofAt: _asDate(j['delivery_proof_at']),
      cancelReason: j['cancel_reason']?.toString(),
      cancelledBy: j['cancelled_by']?.toString(),
      pickupContactName: _asText(j['pickup_contact_name']),
      pickupContactPhone: _asText(j['pickup_contact_phone']),
      dropoffContactName: _asText(j['dropoff_contact_name']),
      dropoffContactPhone: _asText(j['dropoff_contact_phone']),
      locationNotes: _asText(j['location_notes']),
      shoppingItems: ErrandItem.listFromJson(j['shopping_items']),
      tailorSource: _asText(j['tailor_source']),
      tailorLeg: _asText(j['tailor_leg']),
      tailorVendorId: j['tailor_vendor_id']?.toString(),
      tailorName: _asText(j['tailor_name']),
      tailorPhone: _asText(j['tailor_phone']),
      tailorAddress: _asText(j['tailor_address']),
      tailorInstructions: _asText(j['tailor_instructions']),
      offeredRiderId: j['offered_rider_id']?.toString(),
      offerExpiresAt: _asDate(j['offer_expires_at']),
      assignmentMode: (j['assignment_mode'] ?? 'manual').toString(),
      pricingStatus: (j['pricing_status'] ?? 'estimated').toString(),
      riderAssignedAt: _asDate(j['rider_assigned_at']),
      pickedUpAt: _asDate(j['picked_up_at']),
      completedAt: _asDate(j['completed_at']),
      createdAt: _asDate(j['created_at']),
      updatedAt: _asDate(j['updated_at']),
    );
  }
}
