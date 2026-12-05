import 'dart:math' as math;

import '../models/product_model.dart';

class DeliveryPoint {
  final String label;
  final String address;
  final double lat;
  final double lng;

  final bool fromSavedAddress;

  const DeliveryPoint({
    required this.label,
    required this.address,
    required this.lat,
    required this.lng,
    this.fromSavedAddress = true,
  });
}

class VendorReach {
  final double? distanceKm;
  final double radiusKm;

  const VendorReach({this.distanceKm, required this.radiusKm});

  bool get known => distanceKm != null;
  bool get serves => distanceKm != null && distanceKm! <= radiusKm;
}

class LocationPersonalizer {
  LocationPersonalizer._();

  static String? explainHidden(Iterable<VendorReach?> reaches) {
    var noLocation = 0;
    final far = <VendorReach>[];
    for (final r in reaches) {
      if (r == null || !r.known) {
        noLocation++;
      } else if (!r.serves) {
        far.add(r);
      }
    }
    String stores(int n) => n == 1 ? '1 store' : '$n stores';
    final parts = <String>[
      if (noLocation > 0)
        '${stores(noLocation)} ${noLocation == 1 ? 'has' : 'have'} not saved a store location yet',
      if (far.isNotEmpty) () {
        far.sort((a, b) => a.distanceKm!.compareTo(b.distanceKm!));
        final n = far.first;
        return far.length == 1
            ? '1 store is ${n.distanceKm!.toStringAsFixed(1)} km away (delivers up to ${n.radiusKm.toStringAsFixed(0)} km)'
            : '${far.length} stores are outside their delivery range (nearest ${n.distanceKm!.toStringAsFixed(1)} km, '
                'delivers up to ${n.radiusKm.toStringAsFixed(0)} km)';
      }(),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  static const double defaultRadiusKm = 10;

  static double haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    double rad(double d) => d * math.pi / 180;
    final dLat = rad(lat2 - lat1);
    final dLng = rad(lng2 - lng1);
    final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.sin(dLng / 2) * math.sin(dLng / 2);
    return r * 2 * math.atan2(math.sqrt(h), math.sqrt(1 - h));
  }

  static bool validCoord(double? lat, double? lng) =>
      lat != null && lng != null && !(lat == 0 && lng == 0) && lat.abs() <= 90 && lng.abs() <= 180;

  static VendorReach reach({
    required double lat,
    required double lng,
    required Iterable<(double?, double?)> storePoints,
    double? radiusKm,
  }) {
    double? best;
    for (final (pLat, pLng) in storePoints) {
      if (!validCoord(pLat, pLng)) continue;
      final d = haversineKm(lat, lng, pLat!, pLng!);
      if (best == null || d < best) best = d;
    }
    final r = (radiusKm == null || radiusKm <= 0) ? defaultRadiusKm : radiusKm;
    return VendorReach(distanceKm: best, radiusKm: r);
  }

  static List<ProductModel> prioritize(
    List<ProductModel> products, {
    required DeliveryPoint? at,
    required VendorReach? Function(String vendorId) reachOf,
  }) {
    if (at == null) return products;
    final near = personalize(products, at: at, reachOf: reachOf);
    final nearSet = near.toSet();
    return [...near, ...products.where((p) => !nearSet.contains(p))];
  }

  static List<ProductModel> personalize(
    List<ProductModel> products, {
    required DeliveryPoint? at,
    required VendorReach? Function(String vendorId) reachOf,
  }) {
    if (at == null) return products;
    final indexed = <(int, ProductModel, double)>[];
    for (var i = 0; i < products.length; i++) {
      final p = products[i];
      final r = reachOf(p.vendorId);
      if (r == null || !r.serves) continue;
      indexed.add((i, p, r.distanceKm!));
    }
    indexed.sort((a, b) {
      final c = a.$3.compareTo(b.$3);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
    return [for (final e in indexed) e.$2];
  }
}
