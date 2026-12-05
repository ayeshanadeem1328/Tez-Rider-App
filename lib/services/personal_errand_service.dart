import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/personal_errand_model.dart';
import '../services/financial_service.dart';
import '../services/routing_service.dart';
import '../services/user_lookup.dart';
import 'errand_workflow_service.dart';

class ErrandFareQuote {
  final double distanceKm;
  final int durationMin;
  final double deliveryCharge;
  final double serviceFee;
  final double purchasingBudget;
  final double totalPayable;
  final double companyCommission;
  final double riderEarning;
  final double companyRate;
  final double riderRate;
  final List<LatLng> routePoints;

  const ErrandFareQuote({
    required this.distanceKm,
    required this.durationMin,
    required this.deliveryCharge,
    required this.serviceFee,
    required this.purchasingBudget,
    required this.totalPayable,
    required this.companyCommission,
    required this.riderEarning,
    required this.companyRate,
    required this.riderRate,
    required this.routePoints,
  });
}

class PersonalErrandService {
  PersonalErrandService._();

  static final SupabaseClient _db = Supabase.instance.client;

  static const double baseFarePkr = 120.0;
  static const double baseIncludedKm = 2.0;
  static const double perKmRatePkr = 25.0;
  static const double extraStopFeePkr = 60.0;

  static double _round2(double v) => (v * 100).roundToDouble() / 100.0;

  static double haversineKm(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * pi / 180;
    final dLon = (lon2 - lon1) * pi / 180;
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1 * pi / 180) * cos(lat2 * pi / 180) * sin(dLon / 2) * sin(dLon / 2);
    return r * 2 * atan2(sqrt(a), sqrt(1 - a));
  }

  static ErrandFareQuote computeFareQuote({
    required double distanceKm,
    required int durationMin,
    required bool hasExtraStop,
    required double purchasingBudget,
    required FeeConfig feeConfig,
    List<LatLng> routePoints = const [],
  }) {
    final safeDist = distanceKm.clamp(0.0, 200.0);
    final billableExtraKm = max(0.0, safeDist - baseIncludedKm);
    final rawDelivery = baseFarePkr + (billableExtraKm * perKmRatePkr) + (hasExtraStop ? extraStopFeePkr : 0.0);
    final deliveryCharge = max(baseFarePkr, (rawDelivery / 5).round() * 5.0);

    final serviceFee = FinancialService.computeSubmissionFee(deliveryCharge, feeConfig);
    final safeBudget = max(0.0, _round2(purchasingBudget));

    final split = FinancialService.computeCommissionBreakdown(
      deliveryAmount: deliveryCharge,
      orderStatus: 'delivered',
      paymentStatus: 'paid',
      config: feeConfig,
    );

    return ErrandFareQuote(
      distanceKm: _round2(safeDist),
      durationMin: max(5, durationMin),
      deliveryCharge: _round2(deliveryCharge),
      serviceFee: _round2(serviceFee),
      purchasingBudget: safeBudget,
      totalPayable: _round2(deliveryCharge + serviceFee + safeBudget),
      companyCommission: split.companyCommission,
      riderEarning: split.riderEarning,
      companyRate: split.companyRate,
      riderRate: split.riderRate,
      routePoints: routePoints,
    );
  }

  static Future<ErrandFareQuote> quoteRoute({
    required LatLng pickup,
    LatLng? stop,
    required LatLng dropoff,
    double purchasingBudget = 0,
  }) async {
    final cfg = await FinancialService.loadFeeConfig();
    final legs = <LatLng>[pickup, if (stop != null) stop, dropoff];

    double totalKm = 0.0;
    double totalMin = 0.0;
    final allPoints = <LatLng>[];

    for (var i = 0; i < legs.length - 1; i++) {
      final a = legs[i];
      final b = legs[i + 1];
      final res = await RoutingService.fetchRoute(a, b);
      if (res != null) {
        totalKm += res.distanceKm;
        totalMin += res.durationMin;
        allPoints.addAll(res.points);
      } else {
        final straightKm = haversineKm(a.latitude, a.longitude, b.latitude, b.longitude);
        final estKm = max(0.5, straightKm * 1.25);
        totalKm += estKm;
        totalMin += (estKm / 25.0) * 60.0 + 4.0;
        allPoints.addAll([a, b]);
      }
    }

    return computeFareQuote(
      distanceKm: totalKm,
      durationMin: totalMin.round(),
      hasExtraStop: stop != null,
      purchasingBudget: purchasingBudget,
      feeConfig: cfg,
      routePoints: allPoints,
    );
  }

  static Future<String?> uploadPhotoBytes({
    required Uint8List bytes,
    required String folder,
    String ext = 'jpg',
  }) async {
    if (bytes.isEmpty) return null;
    final cleanExt = ext.toLowerCase() == 'png' ? 'png' : 'jpg';
    final contentType = cleanExt == 'png' ? 'image/png' : 'image/jpeg';
    final name = '${folder}_${DateTime.now().millisecondsSinceEpoch}.$cleanExt';
    final path = 'personal_errands/$folder/$name';

    for (final bucket in ['delivery_proofs', 'documents', 'product-images']) {
      try {
        await _db.storage.from(bucket).uploadBinary(
              path,
              bytes,
              fileOptions: FileOptions(contentType: contentType, upsert: true),
            );
        return _db.storage.from(bucket).getPublicUrl(path);
      } catch (e) {
        debugPrint('Errand photo upload ($bucket) skipped: $e');
      }
    }
    return null;
  }

  static Future<PersonalErrand> createErrand({
    required String title,
    required String description,
    required String category,
    String? itemDetails,
    String? itemPhotoUrl,
    String? specialInstructions,
    required String pickupAddress,
    required double pickupLat,
    required double pickupLng,
    String? stopAddress,
    double? stopLat,
    double? stopLng,
    required String dropoffAddress,
    required double dropoffLat,
    required double dropoffLng,
    DateTime? scheduledFor,
    required ErrandFareQuote quote,
    String paymentMethod = 'cod',
    String? pickupContactName,
    String? pickupContactPhone,
    String? dropoffContactName,
    String? dropoffContactPhone,
    String? locationNotes,
    List<ErrandItem> shoppingItems = const [],
    Map<String, dynamic>? extraFields,
  }) async {
    final authUser = _db.auth.currentUser;
    if (authUser?.email == null) {
      throw Exception('Please sign in first.');
    }
    final userRec = await UserLookup.byEmail(authUser!.email!, columns: 'id, name');
    if (userRec == null || userRec['id'] == null) {
      throw Exception('Customer account not found.');
    }

    final payload = <String, dynamic>{
      'customer_id': userRec['id'],
      'title': title.trim(),
      'description': description.trim(),
      'category': category.trim(),
      'item_details': (itemDetails ?? '').trim().isEmpty ? null : itemDetails!.trim(),
      'item_photo_url': itemPhotoUrl,
      'special_instructions':
          (specialInstructions ?? '').trim().isEmpty ? null : specialInstructions!.trim(),
      'pickup_address': pickupAddress.trim(),
      'pickup_lat': pickupLat,
      'pickup_lng': pickupLng,
      'stop_address': (stopAddress ?? '').trim().isEmpty ? null : stopAddress!.trim(),
      'stop_lat': stopLat,
      'stop_lng': stopLng,
      'dropoff_address': dropoffAddress.trim(),
      'dropoff_lat': dropoffLat,
      'dropoff_lng': dropoffLng,
      'scheduled_for': scheduledFor?.toUtc().toIso8601String(),
      'estimated_distance_km': quote.distanceKm,
      'estimated_duration_min': quote.durationMin,
      'delivery_charge': quote.deliveryCharge,
      'service_fee': quote.serviceFee,
      'purchasing_budget': quote.purchasingBudget,
      'total_payable': quote.totalPayable,
      'payment_method': paymentMethod,
      'payment_status': 'pending',
      'company_commission': quote.companyCommission,
      'rider_earning': quote.riderEarning,
      'commission_rate_company': quote.companyRate,
      'commission_rate_rider': quote.riderRate,
      'commission_status': 'pending',
      'status': ErrandStatuses.requested,
      'pickup_contact_name': _clean(pickupContactName),
      'pickup_contact_phone': _clean(pickupContactPhone),
      'dropoff_contact_name': _clean(dropoffContactName),
      'dropoff_contact_phone': _clean(dropoffContactPhone),
      'location_notes': _clean(locationNotes),
      'shopping_items': shoppingItems.map((i) => i.toJson()).toList(),
      ...?extraFields,
    };

    try {
      final inserted = await _db
          .from('personal_errands')
          .insert(payload)
          .select()
          .single();

      return PersonalErrand.fromJson(inserted);
    } on PostgrestException catch (e) {
      // Table itself missing.
      if (e.code == '42P01' || e.code == 'PGRST205') {
        throw Exception(
          'Personal Errands table is not deployed yet. Run personal_errands_migration.sql in Supabase SQL Editor.',
        );
      }
      // Table exists but the v2 columns (contacts, items, offers…) do not.
      if (e.code == '42703' || e.code == 'PGRST204') {
        throw Exception(
          'Personal Errands v2 is not deployed yet. Run migrations/personal_errands_v2_migration.sql in Supabase SQL Editor.',
        );
      }
      // Anything else (permissions, validation): show the real reason.
      throw Exception(e.message);
    }
  }

  static Stream<List<PersonalErrand>> streamMyErrands(dynamic customerId) {
    try {
      return _db
          .from('personal_errands')
          .stream(primaryKey: ['id'])
          .eq('customer_id', customerId)
          .map((rows) {
            final list = rows.map(PersonalErrand.fromJson).toList();
            list.sort((a, b) => (b.createdAt ?? DateTime(2000))
                .compareTo(a.createdAt ?? DateTime(2000)));
            return list;
          });
    } catch (_) {
      return Stream.value(const []);
    }
  }

  static Future<void> cancelErrandByCustomer({
    required String errandId,
    required String reason,
  }) async {
    final res = await ErrandWorkflowService.cancel(errandId, reason);
    if (!res.success) throw Exception(res.message);
  }

  static String? _clean(String? v) {
    final t = v?.trim() ?? '';
    return t.isEmpty ? null : t;
  }
}
