import 'package:intl/intl.dart';

const List<List<String>> kMeasurementFields = [
  ['length', 'Shirt length'],
  ['shoulder', 'Shoulder'],
  ['chest', 'Chest'],
  ['waist', 'Waist'],
  ['hip', 'Hip'],
  ['sleeve', 'Sleeve'],
  ['neck', 'Neck'],
  ['armhole', 'Armhole'],
  ['trouser_length', 'Trouser length'],
  ['trouser_waist', 'Trouser waist'],
];

const Map<String, List<String>> kTailorStatusText = {
  'awaiting_tailor': ['Waiting for tailor', 'The tailor has to accept your request first.'],
  'pickup_requested': ['Rider coming', 'A rider will pick up your cloth soon.'],
  'picked_up_from_customer': ['Cloth picked up', 'Your cloth is on its way to the tailor.'],
  'delivered_to_tailor': ['Stitching', 'The tailor has your cloth and is stitching it.'],
  'ready_for_customer': ['Ready', 'Your clothes are ready. A rider will deliver them.'],
  'completed': ['Delivered', 'Your stitched clothes were delivered.'],
  'rejected': ['Declined', 'The tailor could not take this order.'],
  'cancelled': ['Cancelled', 'This request was cancelled.'],
};

const List<String> kTailorSteps = [
  'awaiting_tailor',
  'pickup_requested',
  'picked_up_from_customer',
  'delivered_to_tailor',
  'ready_for_customer',
  'completed',
];

int? toInt(dynamic v) {
  if (v == null) return null;
  if (v is int) return v;
  return int.tryParse(v.toString());
}

double toDouble(dynamic v, [double fallback = 0]) {
  if (v == null) return fallback;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? fallback;
}

DateTime? toDate(dynamic v) {
  if (v == null) return null;
  final d = DateTime.tryParse(v.toString());
  if (d == null) return null;
  return DateTime(d.year, d.month, d.day);
}

String fmtDate(DateTime d) => DateFormat('d MMM yyyy').format(d);
String fmtDay(DateTime d) => DateFormat('d MMM').format(d);
String dbDate(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

class TailorService {
  final int? id;
  final String name;
  final double price;
  TailorService({this.id, required this.name, required this.price});

  factory TailorService.fromJson(Map<String, dynamic> j) => TailorService(
        id: toInt(j['id']),
        name: (j['name'] ?? '').toString(),
        price: toDouble(j['price']),
      );
}

enum TailorStatus { open, busy, full, closed }

class TailorShop {
  final int vendorId;
  final String shopName;
  final String bio;
  final String city;
  final bool acceptingOrders;
  final DateTime? busyUntil;
  final String busyReason;
  final int maxActiveJobs;
  final int avgDays;
  final bool rushAvailable;
  final double rushFee;
  final int rushDays;
  final int activeJobs;
  final double? rating;
  final int reviewCount;
  final List<TailorService> services;

  TailorShop({
    required this.vendorId,
    required this.shopName,
    this.bio = '',
    this.city = '',
    this.acceptingOrders = true,
    this.busyUntil,
    this.busyReason = '',
    this.maxActiveJobs = 10,
    this.avgDays = 5,
    this.rushAvailable = false,
    this.rushFee = 0,
    this.rushDays = 2,
    this.activeJobs = 0,
    this.rating,
    this.reviewCount = 0,
    this.services = const [],
  });

  factory TailorShop.fromJson(
    Map<String, dynamic> j, {
    String? shopName,
    List<TailorService> services = const [],
    int activeJobs = 0,
    double? rating,
    int reviewCount = 0,
  }) {
    final name = (shopName != null && shopName.trim().isNotEmpty)
        ? shopName.trim()
        : ((j['shop_name'] ?? '').toString().trim().isNotEmpty
            ? j['shop_name'].toString().trim()
            : 'Tailor #${j['vendor_id']}');
    return TailorShop(
      vendorId: toInt(j['vendor_id']) ?? 0,
      shopName: name,
      bio: (j['bio'] ?? '').toString(),
      city: (j['city'] ?? '').toString(),
      acceptingOrders: j['accepting_orders'] != false,
      busyUntil: toDate(j['busy_until']),
      busyReason: (j['busy_reason'] ?? '').toString(),
      maxActiveJobs: toInt(j['max_active_jobs']) ?? 10,
      avgDays: toInt(j['avg_days']) ?? 5,
      rushAvailable: j['rush_available'] == true,
      rushFee: toDouble(j['rush_fee']),
      rushDays: toInt(j['rush_days']) ?? 2,
      activeJobs: activeJobs,
      rating: rating,
      reviewCount: reviewCount,
      services: services,
    );
  }

  static DateTime get today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  bool get isBusyByDate => busyUntil != null && !busyUntil!.isBefore(today);

  TailorStatus get status {
    if (!acceptingOrders) return TailorStatus.closed;
    if (isBusyByDate) return TailorStatus.busy;
    if (activeJobs >= maxActiveJobs) return TailorStatus.full;
    return TailorStatus.open;
  }

  bool get canBook => status == TailorStatus.open;

  String get statusText {
    switch (status) {
      case TailorStatus.open:
        return 'Open for orders';
      case TailorStatus.busy:
        final why = busyReason.isNotEmpty ? ' · $busyReason' : '';
        return 'Busy until ${fmtDay(busyUntil!)}$why';
      case TailorStatus.full:
        return 'Too many orders right now';
      case TailorStatus.closed:
        return busyReason.isNotEmpty
            ? 'Not taking orders · $busyReason'
            : 'Not taking orders right now';
    }
  }

  DateTime get startDate {
    if (isBusyByDate) return busyUntil!.add(const Duration(days: 1));
    return today;
  }

  DateTime earliestDelivery({bool rush = false}) =>
      startDate.add(Duration(days: rush ? rushDays : avgDays));

  double? get minPrice {
    if (services.isEmpty) return null;
    return services.map((s) => s.price).reduce((a, b) => a < b ? a : b);
  }
}

class MeasurementProfile {
  final int? id;
  final String label;
  final Map<String, String> measurements;
  final bool isDefault;
  MeasurementProfile({
    this.id,
    required this.label,
    required this.measurements,
    this.isDefault = false,
  });

  factory MeasurementProfile.fromJson(Map<String, dynamic> j) {
    final raw = j['measurements'];
    final m = <String, String>{};
    if (raw is Map) {
      raw.forEach((k, v) {
        if (v != null && v.toString().trim().isNotEmpty) {
          m[k.toString()] = v.toString();
        }
      });
    }
    return MeasurementProfile(
      id: toInt(j['id']),
      label: (j['label'] ?? 'Profile').toString(),
      measurements: m,
      isDefault: j['is_default'] == true,
    );
  }

  String get summary {
    if (measurements.isEmpty) return 'No measurements saved';
    final parts = <String>[];
    for (final f in kMeasurementFields) {
      final v = measurements[f[0]];
      if (v != null && v.isNotEmpty) parts.add('${f[1]} $v');
    }
    return parts.take(4).join(' · ');
  }
}