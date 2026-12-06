import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

class CheckoutService {
  CheckoutService._();

  static SupabaseClient get _db => Supabase.instance.client;

  static String? get authEmail => _db.auth.currentUser?.email;

  static Future<({String name, String phone, String email})> contactPrefill() async {
    final user = _db.auth.currentUser;
    if (user == null) return (name: '', phone: '', email: '');
    var name = (user.userMetadata?['name'] ?? (user.email?.split('@').first ?? '')).toString();
    var phone = (user.userMetadata?['phone'] ?? '').toString();
    try {
      final row = await _db.from('users').select('name, phone').eq('email', user.email as Object).maybeSingle();
      if ((row?['name'] as String?)?.isNotEmpty ?? false) name = row!['name'];
      if ((row?['phone'] as String?)?.isNotEmpty ?? false) phone = row!['phone'];
    } catch (e) {
      debugPrint('CheckoutService.contactPrefill: $e');
    }
    return (name: name, phone: phone, email: user.email ?? '');
  }

  static Future<String?> reverseGeocode(double lat, double lng) async {
    try {
      final res = await http.get(
        Uri.parse('https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lng&zoom=18&addressdetails=1'),
        headers: {'User-Agent': 'TezRiderApp/1.0'},
      );
      if (res.statusCode == 200) {
        final name = jsonDecode(res.body)['display_name'] as String?;
        if (name != null && name.isNotEmpty) return name;
      }
    } catch (e) {
      debugPrint('Reverse geocode failed: $e');
    }
    return null;
  }

  /// Stores in the cart that are switched off or outside their opening hours
  /// right now (server time, Pakistan). Empty when all are open, or when the
  /// server check is not installed yet.
  static Future<List<Map<String, dynamic>>> closedVendors(List<int> vendorIds) async {
    if (vendorIds.isEmpty) return const [];
    try {
      final res = await _db.rpc('tez_closed_vendors', params: {'p_vendor_ids': vendorIds});
      if (res is List) {
        return res.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (e) {
      debugPrint('CheckoutService.closedVendors: $e');
    }
    return const [];
  }

  /// The signed-in customer's users.id without changing their profile
  /// (used for gift orders, where the contact fields hold the recipient).
  static Future<dynamic> currentCustomerId() async {
    final email = authEmail;
    if (email == null || email.isEmpty) {
      throw Exception('Please sign in again to place your order.');
    }
    final row = await _db.from('users').select('id').eq('email', email).order('id').limit(1).single();
    return row['id'];
  }

  static Future<dynamic> saveCustomerProfile({required String name, required String phone}) async {
    final email = authEmail;
    if (email == null || email.isEmpty) {
      throw Exception('Please sign in again to place your order.');
    }
    final row = await _db
        .from('users')
        .update({'name': name, 'phone': phone})
        .eq('email', email)
        .select('id')
        .single();
    return row['id'];
  }

  static Future<Map<String, dynamic>> insertOrder(
    Map<String, dynamic> core,
    Map<String, dynamic> financial,
    Map<String, dynamic> delivery, {
    Map<String, dynamic> extra = const {},
    Map<String, dynamic> gift = const {},
  }) async {
    // Gift recipient fields are dropped last, so a gift order keeps its
    // recipient whenever the gift columns exist.
    final attempts = [
      if (gift.isNotEmpty && extra.isNotEmpty) {...core, ...financial, ...delivery, ...extra, ...gift},
      if (gift.isNotEmpty) {...core, ...financial, ...delivery, ...gift},
      if (extra.isNotEmpty) {...core, ...financial, ...delivery, ...extra},
      {...core, ...financial, ...delivery},
      {...core, ...financial},
      core,
    ];
    for (var i = 0; i < attempts.length; i++) {
      try {
        return await _db.from('orders').insert(attempts[i]).select('id').single();
      } catch (e) {
        if (i == attempts.length - 1) rethrow;
        debugPrint('Order insert retry without optional columns: $e');
      }
    }
    throw Exception('Order could not be created.');
  }

  static Future<String?> createVendorOrder({
    required String orderId,
    required String vendorId,
    required List<Map<String, dynamic>> items,
    required double subtotal,
    required bool declarationAccepted,
    bool requiresPrescription = false,
  }) async {
    try {
      final vo = await _db
          .from('vendor_orders')
          .insert({
            'order_id': orderId,
            'vendor_id': int.tryParse(vendorId),
            'sub_total': subtotal,
            // Prescription items wait for the pharmacy's review before the
            // store can accept the order.
            'status': requiresPrescription ? 'pending_prescription' : 'pending',
            'requires_prescription': requiresPrescription,
            'customer_declaration_accepted': declarationAccepted,
            'declaration_accepted_at': declarationAccepted ? DateTime.now().toUtc().toIso8601String() : null,
          })
          .select('id')
          .single();
      final voId = vo['id'];
      final rows = items.map((item) {
        final addons = (item['selected_addons'] as List?) ?? [];
        final double addonsTotal = addons.fold(
          0.0,
          (s, a) => s + (((a['price'] as num?)?.toDouble() ?? 0.0) * ((a['qty'] as num?)?.toInt() ?? 1)),
        );
        return {
          'vendor_order_id': voId,
          'product_id': item['product_id'] ?? item['id'],
          'quantity': item['qty'] ?? 1,
          'price_at_time': item['price'],
          'selected_addons': addons,
          'addons_total': addonsTotal,
          if (item['selected_size'] != null) 'selected_size': item['selected_size'],
          if (item['selected_color'] != null) 'selected_color': item['selected_color'],
        };
      }).toList();
      if (rows.isNotEmpty) await _db.from('order_items').insert(rows);
      return voId.toString();
    } catch (e) {
      debugPrint('CreateVendorOrder Error: $e');
      return null;
    }
  }

  static Future<void> redeemCoupon({
    required dynamic orderId,
    required String code,
    required double subtotal,
    required double deliveryFee,
    required List<String> categories,
    required List<int> vendorIds,
  }) async {
    try {
      await _db.rpc('redeem_coupon', params: {
        'p_order_id': orderId,
        'p_code': code,
        'p_subtotal': subtotal,
        'p_delivery_fee': deliveryFee,
        'p_categories': categories,
        'p_vendor_ids': vendorIds,
      });
    } catch (e) {
      debugPrint('redeem_coupon skipped: $e');
    }
  }
}
