import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class TailoringController extends GetxController {
  final _supabase = Supabase.instance.client;
  static const _secureStore = FlutterSecureStorage();
  static const String localTailorSettingsKeyPrefix = 'vendor_tailor_busy_';
  static const String localVendorCategoryKeyPrefix = 'vendor_store_category_';

  var isLoadingShops = false.obs;
  var isSubmitting = false.obs;
  var shops = <Map<String, dynamic>>[].obs;
  var myRequests = <Map<String, dynamic>>[].obs;

  static const Map<String, List<Map<String, dynamic>>> categorizedServices = {
    'Men': [
      {'name': 'Shalwar Qameez', 'base_price': 1800, 'days': 4},
      {'name': 'Pent Coat', 'base_price': 4500, 'days': 7},
      {'name': 'Customized', 'base_price': 0, 'days': 5},
    ],
    'Women': [
      {'name': 'Shalwar Qameez', 'base_price': 2000, 'days': 5},
      {'name': 'Kurti', 'base_price': 1500, 'days': 4},
      {'name': 'Pent Coat', 'base_price': 4800, 'days': 7},
      {'name': 'Customized', 'base_price': 0, 'days': 6},
    ],
    'Children': [
      {'name': 'Shalwar Qameez', 'base_price': 1200, 'days': 3},
      {'name': 'Kurti', 'base_price': 1000, 'days': 3},
      {'name': 'Pent Coat', 'base_price': 2800, 'days': 5},
      {'name': 'Customized', 'base_price': 0, 'days': 4},
    ],
    'Customized': [
      {'name': 'Customized Stitching', 'base_price': 0, 'days': 5},
    ],
  };

  bool isShopBusy(Map<String, dynamic> shop) {
    if (shop['accepting_orders'] == false) return true;
    final reason = (shop['busy_reason'] ?? '').toString().trim();
    final untilRaw = (shop['busy_until'] ?? '').toString().trim();
    if (untilRaw.isNotEmpty) {
      final until = DateTime.tryParse(untilRaw);
      final today = DateTime.now();
      final todayDate = DateTime(today.year, today.month, today.day);
      if (until != null && !until.isBefore(todayDate)) return true;
    }
    if (reason.isNotEmpty) return true;
    final cap = (shop['daily_booking_capacity'] as num?)?.toInt() ?? 10;
    final jobs = (shop['active_jobs'] as num?)?.toInt() ?? 0;
    return cap > 0 && jobs >= cap;
  }

  String shopStatusLabel(Map<String, dynamic> shop) {
    if (shop['accepting_orders'] == false) {
      final r = (shop['busy_reason'] ?? '').toString().trim();
      return r.isNotEmpty ? 'Closed • $r' : 'Holiday Closed';
    }
    final reason = (shop['busy_reason'] ?? '').toString().trim();
    final untilRaw = (shop['busy_until'] ?? '').toString().trim();
    if (untilRaw.isNotEmpty) {
      final until = DateTime.tryParse(untilRaw);
      final today = DateTime.now();
      final todayDate = DateTime(today.year, today.month, today.day);
      if (until != null && !until.isBefore(todayDate)) {
        final base = 'Busy until ${until.day}/${until.month}';
        return reason.isNotEmpty ? '$base • $reason' : '$base • Eid/Holiday Rush';
      }
    }
    if (reason.isNotEmpty) return 'Busy • $reason';
    final cap = (shop['daily_booking_capacity'] as num?)?.toInt() ?? 10;
    final jobs = (shop['active_jobs'] as num?)?.toInt() ?? 0;
    if (cap > 0 && jobs >= cap) return 'Slots Full Today';
    return 'Open for Stitching';
  }

  static bool _matchesTailoringName(String text) {
    final low = text.toLowerCase().trim();
    return low == 'tailoring' ||
        low.contains('tailor') ||
        low.contains('darzi') ||
        low.contains('stitching');
  }

  Future<void> loadNearbyShops() async {
    isLoadingShops.value = true;
    final List<Map<String, dynamic>> resolved = [];

    try {
      // Every profile is loaded, also the ones not taking bookings, so a busy
      // shop shows as busy instead of being re-added below as open.
      final rows = await _supabase
          .from('tailoring_vendor_profiles')
          .select('*')
          .order('rating', ascending: false);
      for (final r in List<Map<String, dynamic>>.from(rows)) {
        resolved.add({
          ...r,
          'accepting_orders': r['is_active'] != false && r['accepting_orders'] != false,
          'busy_reason': r['busy_reason'] ?? '',
        });
      }
    } catch (_) {}

    try {
      final vendorUsers = await _supabase
          .from('users')
          .select('*')
          .eq('role', 'vendor') as List;
      List vendorRows = [];
      try {
        vendorRows = await _supabase.from('vendors').select('*') as List;
      } catch (_) {}

      final vendorMeta = <dynamic, Map<String, dynamic>>{};
      for (final v in vendorRows) {
        vendorMeta[v['user_id']] = Map<String, dynamic>.from(v as Map);
      }

      final existingIds = resolved.map((s) => s['vendor_id'].toString()).toSet();

      for (final u in vendorUsers) {
        final uid = u['id'];
        if (uid == null || existingIds.contains(uid.toString())) continue;
        final meta = vendorMeta[uid];

        final shopName =
            ((meta?['store_name'] ?? u['store_name'] ?? u['name']) ?? '')
                .toString()
                .trim();

        bool isTailorVendor = false;
        for (final src in [u, if (meta != null) meta]) {
          for (final field in [
            'category',
            'store_type',
            'vendor_type',
            'business_type',
            'store_category',
            'type',
          ]) {
            final val = (src[field] ?? '').toString();
            if (_matchesTailoringName(val)) {
              isTailorVendor = true;
              break;
            }
          }
          if (isTailorVendor) break;
        }

        if (!isTailorVendor && _matchesTailoringName(shopName)) {
          isTailorVendor = true;
        }

        if (!isTailorVendor) {
          try {
            final savedCat = await _secureStore.read(
              key: '$localVendorCategoryKeyPrefix$uid',
            );
            if (savedCat != null && _matchesTailoringName(savedCat)) {
              isTailorVendor = true;
            }
          } catch (_) {}
        }

        if (!isTailorVendor) continue;

        Map<String, dynamic>? savedBusy;
        try {
          final raw = await _secureStore.read(
            key: '$localTailorSettingsKeyPrefix$uid',
          );
          if (raw != null && raw.isNotEmpty) {
            savedBusy = Map<String, dynamic>.from(jsonDecode(raw) as Map);
          }
        } catch (_) {}

        resolved.add({
          'vendor_id': uid,
          'shop_name': shopName.isEmpty ? 'Tailoring Shop #$uid' : shopName,
          'city': (meta?['city'] ?? meta?['address'] ?? 'Lahore').toString(),
          'rating': 4.8,
          'accepting_orders': savedBusy?['accepting_orders'] ?? true,
          'busy_until': savedBusy?['busy_until'],
          'busy_reason': savedBusy?['busy_reason'] ?? '',
          'avg_days': savedBusy?['avg_days'] ?? 4,
          'daily_booking_capacity': savedBusy?['daily_booking_capacity'] ?? 10,
          'active_jobs': 0,
          'is_active': meta?['is_active'] != false,
        });
        existingIds.add(uid.toString());
      }
    } catch (_) {}

    shops.value = resolved;
    isLoadingShops.value = false;
  }

  Future<void> loadMyRequests() async {
    try {
      final user = _supabase.auth.currentUser;
      if (user?.email == null) return;
      final userRecord = await _supabase
          .from('users')
          .select('id')
          .ilike('email', user!.email!)
          .maybeSingle();
      if (userRecord == null) return;
      final rows = await _supabase
          .from('tailoring_requests')
          .select()
          .eq('customer_id', userRecord['id'])
          .order('created_at', ascending: false)
          .limit(10) as List;
      myRequests.value = List<Map<String, dynamic>>.from(rows);
    } catch (_) {}
  }

  Future<String?> uploadReferenceImageBytes({
    required Uint8List bytes,
    String ext = 'jpg',
  }) async {
    if (bytes.isEmpty) return null;
    final cleanExt = ext.toLowerCase() == 'png'
        ? 'png'
        : ext.toLowerCase() == 'webp'
            ? 'webp'
            : 'jpg';
    final contentType = cleanExt == 'png'
        ? 'image/png'
        : cleanExt == 'webp'
            ? 'image/webp'
            : 'image/jpeg';
    final fileName = 'tailoring_ref_${DateTime.now().millisecondsSinceEpoch}.$cleanExt';

    for (final bucket in ['documents', 'product-images']) {
      try {
        final path = 'tailoring/$fileName';
        await _supabase.storage.from(bucket).uploadBinary(
              path,
              bytes,
              fileOptions: FileOptions(contentType: contentType, upsert: true),
            );
        return _supabase.storage.from(bucket).getPublicUrl(path);
      } catch (_) {}
    }
    return null;
  }

  Future<bool> submitRequest({
    required String instructions,
    required Map<String, dynamic> measurements,
    required String audienceCategory,
    required String serviceName,
    String? customStyleNote,
    Map<String, dynamic>? selectedShop,
    DateTime? bookingDate,
    String? bookingTime,
    String? referenceImageUrl,
    String? localImageName,
    String fulfillmentType = 'pickup',
  }) async {
    isSubmitting.value = true;
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) throw Exception('Please log in first.');
      final userRecord = await _supabase
          .from('users')
          .select('id')
          .ilike('email', user.email!)
          .maybeSingle();
      if (userRecord == null) throw Exception('User account not found.');
      final customerId = userRecord['id'];

      final dynamic rawVendorId = selectedShop?['vendor_id'];
      final int? dbVendorId = rawVendorId is int
          ? rawVendorId
          : int.tryParse(rawVendorId?.toString() ?? '');

      final detailsBuffer = StringBuffer()
        ..writeln('Category: $audienceCategory')
        ..writeln('Stitching Service: $serviceName');
      if (customStyleNote != null && customStyleNote.trim().isNotEmpty) {
        detailsBuffer.writeln('Custom Design Note: ${customStyleNote.trim()}');
      }
      if (instructions.trim().isNotEmpty) {
        detailsBuffer.writeln('Instructions: ${instructions.trim()}');
      }
      if (selectedShop != null) {
        detailsBuffer.writeln('Shop: ${selectedShop['shop_name']}');
        if (isShopBusy(selectedShop)) {
          detailsBuffer.writeln('Busy/Holiday Note: ${shopStatusLabel(selectedShop)}');
        }
      }
      if (bookingDate != null) {
        detailsBuffer.writeln(
          'Preferred Date: ${bookingDate.day}/${bookingDate.month}/${bookingDate.year}${bookingTime != null ? ' • $bookingTime' : ''}',
        );
      }
      detailsBuffer.writeln(
        'Fulfillment: ${fulfillmentType == 'dropoff' ? 'Customer Drop-off' : 'Rider Cloth Pickup & Delivery'}',
      );
      final nonEmptyMeasurements = measurements.entries
          .where((e) => e.value != null && e.value.toString().trim().isNotEmpty)
          .map((e) => '${e.key}: ${e.value}')
          .join(', ');
      if (nonEmptyMeasurements.isNotEmpty) {
        detailsBuffer.writeln('Measurements: $nonEmptyMeasurements');
      }
      if (referenceImageUrl != null && referenceImageUrl.isNotEmpty) {
        detailsBuffer.writeln('Reference Photo: $referenceImageUrl');
      } else if (localImageName != null && localImageName.isNotEmpty) {
        detailsBuffer.writeln('Reference Photo Attached: $localImageName');
      }

      final minimalPayload = <String, dynamic>{
        'customer_id': customerId,
        if (dbVendorId != null) 'vendor_id': dbVendorId,
        'instructions': detailsBuffer.toString().trim(),
        'status': 'awaiting_tailor',
      };

      try {
        await _supabase.from('tailoring_requests').insert({
          ...minimalPayload,
          'measurements': measurements,
          if (referenceImageUrl != null) 'reference_image_url': referenceImageUrl,
          'fulfillment_type': fulfillmentType,
        });
      } catch (_) {
        await _supabase.from('tailoring_requests').insert(minimalPayload);
      }

      if (dbVendorId != null) {
        try {
          await _supabase.from('notifications').insert({
            'user_id': dbVendorId,
            'title': 'New Tailoring Request',
            'message':
                'New $audienceCategory • $serviceName request for ${selectedShop?['shop_name'] ?? 'your tailoring shop'}.',
            'type': 'tailoring',
          });
        } catch (_) {}
      }

      await loadMyRequests();
      Get.snackbar(
        'Tailoring Request Sent'.tr,
        selectedShop != null
            ? 'Sent to ${selectedShop['shop_name']} ($audienceCategory • $serviceName).'
            : 'Tailoring request submitted ($audienceCategory • $serviceName).',
        backgroundColor: const Color(0xFF1B5E20),
        colorText: Colors.white,
        snackPosition: SnackPosition.BOTTOM,
      );
      return true;
    } catch (e) {
      // Server refused: the tailor switched off bookings or is busy.
      if (e.toString().contains('not taking bookings')) {
        Get.snackbar(
          'Shop Closed'.tr,
          'This tailor is not taking bookings right now.'.tr,
          backgroundColor: Colors.orange,
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
        );
        await loadNearbyShops();
        return false;
      }
      Get.snackbar(
        'Error'.tr,
        'Failed to request tailoring: $e',
        backgroundColor: Colors.redAccent,
        colorText: Colors.white,
        snackPosition: SnackPosition.BOTTOM,
      );
      return false;
    } finally {
      isSubmitting.value = false;
    }
  }
}
