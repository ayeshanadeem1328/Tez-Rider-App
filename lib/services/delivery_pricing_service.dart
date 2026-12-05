import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DeliveryPricingConfig {
  final double baseFare;
  final double ratePerKm;
  final double minimumFare;
  final double expressSurcharge;

  final bool fromServer;

  const DeliveryPricingConfig({
    required this.baseFare,
    required this.ratePerKm,
    required this.minimumFare,
    required this.expressSurcharge,
    this.fromServer = false,
  });

  static const existingDefaults = DeliveryPricingConfig(
    baseFare: 120,
    ratePerKm: 18,
    minimumFare: 120,
    expressSurcharge: 90,
  );

  double fare(double routeKm) =>
      DeliveryPricingService.roundPkr(max(minimumFare, baseFare + routeKm * ratePerKm));

  static double? _num(dynamic v) => v == null ? null : double.tryParse(v.toString());

  factory DeliveryPricingConfig.fromJson(Map<String, dynamic> j) {
    final rate = _num(j['rate_per_km']);
    if (rate == null || rate <= 0) return existingDefaults;
    return DeliveryPricingConfig(
      baseFare: _num(j['base_fare']) ?? existingDefaults.baseFare,
      ratePerKm: rate,
      minimumFare: _num(j['minimum_fare']) ?? existingDefaults.minimumFare,
      expressSurcharge: _num(j['express_surcharge']) ?? existingDefaults.expressSurcharge,
      fromServer: true,
    );
  }
}

class DistanceMatrix {
  final List<List<double>> km;
  final List<List<double>>? minutes;

  final bool road;

  const DistanceMatrix(this.km, {this.minutes, required this.road});

  static DistanceMatrix straightLine(List<LatLng> points) => DistanceMatrix(
        [
          for (final a in points) [for (final b in points) DeliveryPricingService.haversineKm(a, b)],
        ],
        road: false,
      );
}

class RiderLeg {
  final List<int> stores;
  final double km;
  final int etaMinutes;
  final double fee;

  const RiderLeg({required this.stores, required this.km, required this.etaMinutes, required this.fee});
}

class DeliveryPlan {
  final List<RiderLeg> legs;
  const DeliveryPlan(this.legs);

  double get totalKm => legs.fold(0.0, (s, l) => s + l.km);
  double get totalFee => legs.fold(0.0, (s, l) => s + l.fee);
  int get etaMinutes => legs.fold(0, (m, l) => max(m, l.etaMinutes));
  int get riders => legs.length;
}

class DeliveryQuote {
  final double fee;
  final double distanceKm;
  final int etaMinutes;

  const DeliveryQuote({required this.fee, required this.distanceKm, required this.etaMinutes});
}

class DeliveryPricingService {
  DeliveryPricingService._();

  static const double baseFare = 120;
  static const double perKmRate = 18;
  static const double minimumFare = 120;
  static const double preparationMinutesPerVendor = 10;
  static const double ridingMinutesPerKm = 3;

  static double roundPkr(double amount) => (amount / 10).roundToDouble() * 10;

  static double haversineKm(LatLng a, LatLng b) {
    const earthRadiusKm = 6371.0;
    final lat1 = a.latitude * pi / 180;
    final lat2 = b.latitude * pi / 180;
    final dLat = (b.latitude - a.latitude) * pi / 180;
    final dLng = (b.longitude - a.longitude) * pi / 180;
    final h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLng / 2) * sin(dLng / 2);
    return earthRadiusKm * 2 * atan2(sqrt(h), sqrt(1 - h));
  }

  static double fareForDistance(double distanceKm, {double surge = 1}) {
    final raw = (baseFare + (distanceKm * perKmRate)) * surge;
    return roundPkr(max(minimumFare, raw));
  }

  static Future<DeliveryPricingConfig> loadConfig() async {
    try {
      final res = await Supabase.instance.client.rpc('get_delivery_pricing');
      if (res is Map) return DeliveryPricingConfig.fromJson(Map<String, dynamic>.from(res));
    } catch (e) {
      debugPrint('DeliveryPricingService.loadConfig: $e');
    }
    return DeliveryPricingConfig.existingDefaults;
  }

  static Future<int?> availableRidersNear(LatLng p) async {
    try {
      final res = await Supabase.instance.client.rpc('count_available_riders_near',
          params: {'p_lat': p.latitude, 'p_lng': p.longitude});
      return res is num ? res.toInt() : int.tryParse('$res');
    } catch (e) {
      debugPrint('DeliveryPricingService.availableRidersNear: $e');
      return null;
    }
  }

  static Future<DistanceMatrix> distanceMatrix(List<LatLng> points) async {
    if (points.length < 2) return DistanceMatrix.straightLine(points);
    final coords = points.map((p) => '${p.longitude},${p.latitude}').join(';');
    final url = Uri.parse(
        'https://router.project-osrm.org/table/v1/driving/$coords?annotations=distance,duration');
    try {
      final res = await http.get(url).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final body = json.decode(res.body) as Map<String, dynamic>;
        final d = body['distances'] as List?;
        final t = body['durations'] as List?;
        if (body['code'] == 'Ok' && d != null && d.length == points.length) {
          List<List<double>> conv(List rows, double scale) => [
                for (final row in rows)
                  [for (final v in row as List) v == null ? double.nan : (v as num).toDouble() / scale],
              ];
          final km = conv(d, 1000);
          if (km.every((r) => r.every((v) => v.isFinite))) {
            return DistanceMatrix(km, minutes: t == null ? null : conv(t, 60), road: true);
          }
        }
      }
    } catch (e) {
      debugPrint('DeliveryPricingService.distanceMatrix: routing unavailable — $e');
    }
    return DistanceMatrix.straightLine(points);
  }

  static RiderLeg bestLeg(List<int> stores, DistanceMatrix m, int customer, DeliveryPricingConfig cfg) {
    double kmOf(List<int> order) {
      var km = 0.0;
      for (var i = 0; i + 1 < order.length; i++) {
        km += m.km[order[i]][order[i + 1]];
      }
      return km + m.km[order.last][customer];
    }

    double minutesOf(List<int> order) {
      final mins = m.minutes;
      if (mins == null) return kmOf(order) * ridingMinutesPerKm;
      var t = 0.0;
      for (var i = 0; i + 1 < order.length; i++) {
        t += mins[order[i]][order[i + 1]];
      }
      return t + mins[order.last][customer];
    }

    List<int> best = List.of(stores);
    var bestKm = kmOf(best);
    if (stores.length <= 7) {
      void permute(List<int> prefix, List<int> rest) {
        if (rest.isEmpty) {
          final k = kmOf(prefix);
          if (k < bestKm) {
            bestKm = k;
            best = List.of(prefix);
          }
          return;
        }
        for (var i = 0; i < rest.length; i++) {
          permute([...prefix, rest[i]], [...rest]..removeAt(i));
        }
      }

      permute([], stores);
    }
    final eta = (minutesOf(best) + best.length * preparationMinutesPerVendor).ceil();
    return RiderLeg(stores: best, km: bestKm, etaMinutes: eta, fee: cfg.fare(bestKm));
  }

  static DeliveryPlan planOneRider(int storeCount, DistanceMatrix m, DeliveryPricingConfig cfg) =>
      DeliveryPlan([bestLeg(List.generate(storeCount, (i) => i), m, storeCount, cfg)]);

  static DeliveryPlan? planTwoRiders(int storeCount, DistanceMatrix m, DeliveryPricingConfig cfg) {
    if (storeCount < 2) return null;
    DeliveryPlan? best;
    for (var mask = 1; mask < (1 << (storeCount - 1)); mask++) {
      final a = <int>[0], b = <int>[];
      for (var i = 1; i < storeCount; i++) {
        ((mask >> (i - 1)) & 1) == 1 ? b.add(i) : a.add(i);
      }
      if (b.isEmpty) continue;
      final plan = DeliveryPlan([bestLeg(a, m, storeCount, cfg), bestLeg(b, m, storeCount, cfg)]);
      if (best == null ||
          plan.totalFee < best.totalFee ||
          (plan.totalFee == best.totalFee && plan.etaMinutes < best.etaMinutes)) {
        best = plan;
      }
    }
    return best;
  }

  static DeliveryQuote _quote(DeliveryPlan p) =>
      DeliveryQuote(fee: roundPkr(p.totalFee), distanceKm: p.totalKm, etaMinutes: p.etaMinutes);

  static const _legacyCfg = DeliveryPricingConfig(
      baseFare: baseFare, ratePerKm: perKmRate, minimumFare: minimumFare, expressSurcharge: 90);

  static DeliveryQuote singleRider(List<LatLng> vendorPoints, LatLng customer) {
    if (vendorPoints.isEmpty) return const DeliveryQuote(fee: 120, distanceKm: 0, etaMinutes: 30);
    final m = DistanceMatrix.straightLine([...vendorPoints, customer]);
    return _quote(planOneRider(vendorPoints.length, m, _legacyCfg));
  }

  static DeliveryQuote twoRiders(List<LatLng> vendorPoints, LatLng customer) {
    if (vendorPoints.length < 2) return singleRider(vendorPoints, customer);
    final m = DistanceMatrix.straightLine([...vendorPoints, customer]);
    return _quote(planTwoRiders(vendorPoints.length, m, _legacyCfg)!);
  }
}
