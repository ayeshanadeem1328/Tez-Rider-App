import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/location_personalizer.dart';
import '../services/user_lookup.dart';

class VendorBranch {
  final String name;
  final String address;
  final double? latitude;
  final double? longitude;

  VendorBranch({
    required this.name,
    required this.address,
    this.latitude,
    this.longitude,
  });

  factory VendorBranch.fromJson(Map<String, dynamic> json) {
    return VendorBranch(
      name: (json['name'] ?? '').toString(),
      address: (json['address'] ?? '').toString(),
      latitude: json['latitude'] == null
          ? null
          : double.tryParse(json['latitude'].toString()),
      longitude: json['longitude'] == null
          ? null
          : double.tryParse(json['longitude'].toString()),
    );
  }
}

class VendorInfo {
  final String storeName;
  final double? rating;
  final int reviewCount;
  final List<VendorBranch> branches;

  final double? mainLat;
  final double? mainLng;

  final double? radiusKm;

  VendorInfo({
    required this.storeName,
    this.rating,
    this.reviewCount = 0,
    this.branches = const [],
    this.mainLat,
    this.mainLng,
    this.radiusKm,
  });

  VendorReach reachFrom(double lat, double lng) => LocationPersonalizer.reach(
        lat: lat,
        lng: lng,
        storePoints: [
          (mainLat, mainLng),
          for (final b in branches) (b.latitude, b.longitude),
        ],
        radiusKm: radiusKm,
      );

  ({VendorBranch branch, double distanceKm})? nearestBranch(
      double? fromLat, double? fromLng) {
    if (fromLat == null || fromLng == null) return null;
    ({VendorBranch branch, double distanceKm})? best;
    for (final b in branches) {
      if (b.latitude == null || b.longitude == null) continue;
      final distMeters = Geolocator.distanceBetween(
          fromLat, fromLng, b.latitude!, b.longitude!);
      final distKm = distMeters / 1000;
      if (best == null || distKm < best.distanceKm) {
        best = (branch: b, distanceKm: distKm);
      }
    }
    return best;
  }
}

class VendorInfoController extends GetxController {
  final _supabase = Supabase.instance.client;

  final RxMap<String, VendorInfo> vendorInfoMap = <String, VendorInfo>{}.obs;
  final Rx<Position?> customerPosition = Rx<Position?>(null);

  final Rx<DeliveryPoint?> deliveryPoint = Rx<DeliveryPoint?>(null);

  final RxBool needsAddress = false.obs;

  VendorReach? reachOf(String vendorId) {
    final at = deliveryPoint.value;
    final info = vendorInfoMap[vendorId];
    if (at == null || info == null) return null;
    return info.reachFrom(at.lat, at.lng);
  }

  Future<void> loadDeliveryPoint() async {
    try {
      final me = await UserLookup.current();
      if (me != null) {
        final rows = await _supabase
            .from('addresses')
            .select()
            .eq('user_id', me['id']) as List;
        final withCoords = rows
            .map((e) => Map<String, dynamic>.from(e as Map))
            .where((a) => LocationPersonalizer.validCoord(
                  double.tryParse('${a['latitude'] ?? ''}'),
                  double.tryParse('${a['longitude'] ?? ''}'),
                ))
            .toList()
          ..sort((a, b) => (b['is_default'] == true ? 1 : 0).compareTo(a['is_default'] == true ? 1 : 0));
        if (withCoords.isNotEmpty) {
          final a = withCoords.first;
          deliveryPoint.value = DeliveryPoint(
            label: (a['label'] ?? 'Saved address').toString(),
            address: (a['address'] ?? '').toString(),
            lat: double.parse('${a['latitude']}'),
            lng: double.parse('${a['longitude']}'),
          );
          needsAddress.value = false;
          return;
        }
      }
    } catch (e) {
      debugPrint('VendorInfoController: saved address lookup failed — $e');
    }
    needsAddress.value = true;
    await loadCustomerLocation();
    final pos = customerPosition.value;
    deliveryPoint.value = pos == null
        ? null
        : DeliveryPoint(
            label: 'Current location'.tr,
            address: '',
            lat: pos.latitude,
            lng: pos.longitude,
            fromSavedAddress: false,
          );
  }
  final RxBool isLoadingLocation = false.obs;

  VendorInfo? infoFor(String vendorId) => vendorInfoMap[vendorId];

  Future<void> loadCustomerLocation() async {
    if (isLoadingLocation.value) return;
    isLoadingLocation.value = true;
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return;

      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.medium,
      );
      customerPosition.value = pos;
    } catch (e) {
      debugPrint('VendorInfoController: location fetch failed — $e');
    } finally {
      isLoadingLocation.value = false;
    }
  }

  Future<void> loadVendorInfo(Iterable<String> vendorIds) async {
    final ids = vendorIds.where((id) => id.isNotEmpty).toSet().toList();
    if (ids.isEmpty) return;

    final numericIds = ids
        .map((id) => int.tryParse(id))
        .whereType<int>()
        .toList();
    if (numericIds.isEmpty) return;

    try {
      List vendorRows;
      try {
        vendorRows = await _supabase
            .from('vendors')
            .select('user_id, store_name, latitude, longitude')
            .inFilter('user_id', numericIds) as List;
      } catch (_) {
        vendorRows = await _supabase
            .from('vendors')
            .select('user_id, store_name')
            .inFilter('user_id', numericIds) as List;
      }

      final radiusByVendor = <int, double>{};
      try {
        final radiusRows = await _supabase
            .from('users')
            .select('id, delivery_radius_km')
            .inFilter('id', numericIds) as List;
        for (final r in radiusRows) {
          final id = int.tryParse('${r['id']}');
          final rad = double.tryParse('${r['delivery_radius_km'] ?? ''}');
          if (id != null && rad != null && rad > 0) radiusByVendor[id] = rad;
        }
      } catch (e) {
        debugPrint('VendorInfoController: delivery radius lookup failed — $e');
      }

      final storeRows = await _supabase
          .from('stores')
          .select('vendor_id, name, address, latitude, longitude')
          .inFilter('vendor_id', numericIds);

      Map<int, double> ratingByVendor = {};
      Map<int, int> reviewCountByVendor = {};
      try {
        final ratingRows = await _supabase.rpc(
          'get_vendor_ratings',
          params: {'p_vendor_ids': numericIds},
        ) as List;
        for (final r in ratingRows) {
          final vid = r['vendor_id'];
          if (vid == null) continue;
          final vidInt = vid is int ? vid : int.tryParse(vid.toString());
          if (vidInt == null) continue;
          final avg = r['avg_rating'];
          ratingByVendor[vidInt] =
              avg is num ? avg.toDouble() : double.tryParse(avg?.toString() ?? '') ?? 0;
          reviewCountByVendor[vidInt] =
              int.tryParse(r['review_count']?.toString() ?? '0') ?? 0;
        }
      } catch (e) {
        debugPrint('VendorInfoController: get_vendor_ratings RPC failed — $e');
      }

      final branchesByVendor = <int, List<VendorBranch>>{};
      for (final row in storeRows) {
        final vid = row['vendor_id'];
        final vidInt = vid is int ? vid : int.tryParse(vid?.toString() ?? '');
        if (vidInt == null) continue;
        branchesByVendor.putIfAbsent(vidInt, () => []).add(VendorBranch.fromJson(row));
      }

      for (final row in vendorRows) {
        final vid = row['user_id'];
        final vidInt = vid is int ? vid : int.tryParse(vid?.toString() ?? '');
        if (vidInt == null) continue;
        final key = vidInt.toString();
        vendorInfoMap[key] = VendorInfo(
          storeName: (row['store_name'] ?? '').toString(),
          rating: ratingByVendor[vidInt],
          reviewCount: reviewCountByVendor[vidInt] ?? 0,
          branches: branchesByVendor[vidInt] ?? const [],
          mainLat: double.tryParse('${row['latitude'] ?? ''}'),
          mainLng: double.tryParse('${row['longitude'] ?? ''}'),
          radiusKm: radiusByVendor[vidInt],
        );
      }
      vendorInfoMap.refresh();
    } catch (e) {
      debugPrint('VendorInfoController: loadVendorInfo failed — $e');
    }
  }
}