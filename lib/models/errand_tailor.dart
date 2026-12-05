class ErrandTailorChoice {
  static const own = 'own';
  static const registered = 'registered';
  static const legDropoff = 'dropoff';
  static const legPickup = 'pickup';

  final String? source;
  final String leg;
  final String? vendorId;
  final String name;
  final String phone;
  final String address;
  final double? lat;
  final double? lng;
  final String instructions;

  const ErrandTailorChoice({
    this.source,
    this.leg = legDropoff,
    this.vendorId,
    this.name = '',
    this.phone = '',
    this.address = '',
    this.lat,
    this.lng,
    this.instructions = '',
  });

  bool get isOwn => source == own;
  bool get isRegistered => source == registered;
  bool get hasLocation => lat != null && lng != null && !(lat == 0 && lng == 0);

  ErrandTailorChoice copyWith({
    String? source,
    String? leg,
    String? vendorId,
    bool clearVendor = false,
    String? name,
    String? phone,
    String? address,
    double? lat,
    double? lng,
    bool clearLocation = false,
    String? instructions,
  }) =>
      ErrandTailorChoice(
        source: source ?? this.source,
        leg: leg ?? this.leg,
        vendorId: clearVendor ? null : (vendorId ?? this.vendorId),
        name: name ?? this.name,
        phone: phone ?? this.phone,
        address: address ?? this.address,
        lat: clearLocation ? null : (lat ?? this.lat),
        lng: clearLocation ? null : (lng ?? this.lng),
        instructions: instructions ?? this.instructions,
      );

  ErrandTailorChoice selectRegistered(AvailableTailor t) => ErrandTailorChoice(
        source: registered,
        leg: leg,
        vendorId: t.vendorId,
        name: t.shopName,
        phone: t.phone ?? '',
        address: t.address,
        lat: t.lat,
        lng: t.lng,
        instructions: instructions,
      );

  Map<String, dynamic> toPayload() => {
        'tailor_source': source,
        'tailor_leg': leg,
        if (isRegistered) 'tailor_vendor_id': int.tryParse(vendorId ?? ''),
        'tailor_name': name.trim().isEmpty ? null : name.trim(),
        'tailor_phone': phone.trim().isEmpty ? null : phone.trim(),
        'tailor_address': address.trim(),
        'tailor_lat': lat,
        'tailor_lng': lng,
        'tailor_instructions': instructions.trim().isEmpty ? null : instructions.trim(),
      };

  String? validate() {
    if (source == null) return 'Choose your own tailor or one of the available tailors.';
    if (isRegistered) {
      if ((vendorId ?? '').isEmpty || !hasLocation) return 'Please select a tailor from the available list.';
      return null;
    }
    if (address.trim().length < 8) return "Please enter the tailor shop's complete address.";
    if (!hasLocation) return 'Please pin the tailor shop on the map.';
    if (phone.trim().isNotEmpty && !RegExp(r'^[0-9+\-\s]{7,16}$').hasMatch(phone.trim())) {
      return "Please enter a valid tailor's phone number (or leave it empty).";
    }
    return null;
  }
}

class AvailableTailor {
  final String vendorId;
  final String shopName;
  final String address;
  final String? phone;
  final double lat;
  final double lng;
  final double? rating;
  final List<String> services;

  const AvailableTailor({
    required this.vendorId,
    required this.shopName,
    required this.address,
    required this.lat,
    required this.lng,
    this.phone,
    this.rating,
    this.services = const [],
  });

  static AvailableTailor? fromJson(Map<String, dynamic> j) {
    final lat = double.tryParse('${j['lat'] ?? ''}');
    final lng = double.tryParse('${j['lng'] ?? ''}');
    final id = j['vendor_id']?.toString();
    if (lat == null || lng == null || id == null || id.isEmpty) return null;
    return AvailableTailor(
      vendorId: id,
      shopName: (j['shop_name'] ?? 'Tailor').toString(),
      address: (j['address'] ?? '').toString(),
      phone: (j['phone'] ?? '').toString().trim().isEmpty ? null : j['phone'].toString(),
      lat: lat,
      lng: lng,
      rating: double.tryParse('${j['rating'] ?? ''}'),
      services: ((j['services'] as List?) ?? const []).map((e) => e.toString()).toList(),
    );
  }
}

class TailorErrors {
  TailorErrors._();

  static bool isUnavailable(String message) => message.contains('TAILOR_UNAVAILABLE');

  static String clean(String message) {
    final m = RegExp(r'TAILOR_[A-Z_]+:\s*(.+)').firstMatch(message);
    return (m?.group(1) ?? message).trim();
  }
}
