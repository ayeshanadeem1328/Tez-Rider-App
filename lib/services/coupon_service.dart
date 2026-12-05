import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../controllers/notification_controller.dart';

class CouponService {
  CouponService._();
  static final _supabase = Supabase.instance.client;

  static const String regularCustomerCode = 'REGULAR15';
  static const int regularOrderThreshold = 2;

  static List<Map<String, dynamic>> _builtInOffers(int orderCount) {
    final offers = <Map<String, dynamic>>[];

    if (orderCount >= regularOrderThreshold) {
      offers.add({
        'code': regularCustomerCode,
        'title': 'Regular Customer Reward — 15% OFF',
        'description':
            'You are a valued regular TezRider customer ($orderCount+ orders)! Apply $regularCustomerCode at checkout for 15% OFF (up to PKR 300).',
        'discount_type': 'percentage',
        'discount_value': 15,
        'minimum_order_amount': 400,
        'maximum_discount_amount': 300,
        'is_loyalty': true,
        'unlocked': true,
        'required_orders': regularOrderThreshold,
        'order_count': orderCount,
      });
    } else {
      offers.add({
        'code': regularCustomerCode,
        'title': 'Regular Customer Reward — 15% OFF',
        'description':
            'Place $regularOrderThreshold orders to become a regular customer and unlock $regularCustomerCode (15% OFF via email & in-app reward).',
        'discount_type': 'percentage',
        'discount_value': 15,
        'minimum_order_amount': 400,
        'maximum_discount_amount': 300,
        'is_loyalty': true,
        'unlocked': false,
        'required_orders': regularOrderThreshold,
        'order_count': orderCount,
      });
    }

    if (orderCount == 0) {
      offers.add({
        'code': 'WELCOME50',
        'title': 'First Order Welcome Discount',
        'description': 'Get PKR 50 off on your first TezRider order.',
        'discount_type': 'fixed',
        'discount_value': 50,
        'minimum_order_amount': 300,
        'first_order_only': true,
        'unlocked': true,
      });
    }

    offers.add({
      'code': 'FREEDEL',
      'title': 'Free Delivery on Orders PKR 600+',
      'description': 'Zero delivery fee on eligible orders of PKR 600 or more.',
      'discount_type': 'free_delivery',
      'discount_value': 0,
      'minimum_order_amount': 600,
      'unlocked': true,
    });

    return offers;
  }

  static Future<({dynamic userId, String email, String name, int orderCount})>
  getCustomerOrderStats() async {
    final authUser = _supabase.auth.currentUser;
    if (authUser?.email == null || authUser!.email!.isEmpty) {
      return (userId: null, email: '', name: '', orderCount: 0);
    }

    try {
      final userRec = await _supabase
          .from('users')
          .select('id, name, email')
          .ilike('email', authUser.email!)
          .maybeSingle();
      if (userRec == null) {
        return (
          userId: null,
          email: authUser.email!,
          name: authUser.userMetadata?['name']?.toString() ?? '',
          orderCount: 0,
        );
      }

      final uid = userRec['id'];
      final orders = await _supabase
          .from('orders')
          .select('id, order_status')
          .eq('user_id', uid)
          .neq('order_status', 'cancelled');

      final count = (orders as List).length;
      return (
        userId: uid,
        email: (userRec['email'] ?? authUser.email!).toString(),
        name: (userRec['name'] ?? authUser.userMetadata?['name'] ?? '')
            .toString(),
        orderCount: count,
      );
    } catch (e) {
      debugPrint('CouponService.getCustomerOrderStats error: $e');
      return (
        userId: null,
        email: authUser.email ?? '',
        name: authUser.userMetadata?['name']?.toString() ?? '',
        orderCount: 0,
      );
    }
  }

  static Future<List<Map<String, dynamic>>> getActiveCoupons() async {
    final stats = await getCustomerOrderStats();
    final List<Map<String, dynamic>> combined = [];
    final Set<String> seenCodes = {};

    try {
      final rows = await _supabase
          .from('coupons')
          .select()
          .eq('is_active', true)
          .lte('starts_at', DateTime.now().toUtc().toIso8601String())
          .or(
            'expires_at.is.null,expires_at.gte.${DateTime.now().toUtc().toIso8601String()}',
          )
          .order('expires_at', ascending: true);
      for (final r in List<Map<String, dynamic>>.from(rows)) {
        final c = (r['code'] ?? '').toString().toUpperCase();
        if (c.isNotEmpty) seenCodes.add(c);
        combined.add({...r, 'unlocked': true});
      }
    } catch (e) {
      debugPrint('CouponService.getActiveCoupons DB fallback: $e');
    }

    for (final offer in _builtInOffers(stats.orderCount)) {
      final code = (offer['code'] ?? '').toString().toUpperCase();
      if (!seenCodes.contains(code)) {
        seenCodes.add(code);
        combined.add(offer);
      }
    }

    if (stats.orderCount >= regularOrderThreshold && stats.userId != null) {
      await rewardRegularCustomerIfEligible(
        customerId: stats.userId,
        email: stats.email,
        name: stats.name,
        orderCount: stats.orderCount,
      );
    }

    return combined;
  }

  static Future<Map<String, dynamic>> validate({
    required String code,
    required double subtotal,
    required double deliveryFee,
    required List<String> categories,
    required List<int> vendorIds,
  }) async {
    final normalized = code.trim().toUpperCase();
    if (normalized.isEmpty) {
      return {'valid': false, 'reason': 'Please enter a coupon code.'};
    }

    try {
      final result = await _supabase.rpc(
        'validate_coupon',
        params: {
          'p_code': normalized,
          'p_subtotal': subtotal,
          'p_delivery_fee': deliveryFee,
          'p_categories': categories,
          'p_vendor_ids': vendorIds,
        },
      );
      final map = Map<String, dynamic>.from(result as Map);
      if (map['valid'] == true) return map;
      if (normalized != regularCustomerCode &&
          normalized != 'WELCOME50' &&
          normalized != 'FREEDEL') {
        return map;
      }
    } catch (e) {
      debugPrint('CouponService.validate RPC fallback: $e');
    }

    final stats = await getCustomerOrderStats();

    if (normalized == regularCustomerCode) {
      if (stats.orderCount < regularOrderThreshold) {
        final remaining = regularOrderThreshold - stats.orderCount;
        return {
          'valid': false,
          'reason':
              'Regular customer coupon ($regularCustomerCode) unlocks after $regularOrderThreshold orders ($remaining more to go).',
        };
      }
      if (subtotal < 400) {
        return {
          'valid': false,
          'reason': 'Minimum order amount is PKR 400 for $regularCustomerCode.',
        };
      }
      final discount = math.min(subtotal * 0.15, 300.0).roundToDouble();
      return {
        'valid': true,
        'code': regularCustomerCode,
        'discount_type': 'percentage',
        'discount_amount': discount,
        'reason': null,
      };
    }

    if (normalized == 'WELCOME50') {
      if (stats.orderCount > 0) {
        return {
          'valid': false,
          'reason': 'WELCOME50 is valid only on your first order.',
        };
      }
      if (subtotal < 300) {
        return {
          'valid': false,
          'reason': 'Minimum order amount is PKR 300 for WELCOME50.',
        };
      }
      return {
        'valid': true,
        'code': 'WELCOME50',
        'discount_type': 'fixed',
        'discount_amount': math.min(50.0, subtotal),
        'reason': null,
      };
    }

    if (normalized == 'FREEDEL') {
      if (subtotal < 600) {
        return {
          'valid': false,
          'reason': 'Minimum order amount is PKR 600 for FREEDEL.',
        };
      }
      return {
        'valid': true,
        'code': 'FREEDEL',
        'discount_type': 'free_delivery',
        'discount_amount': deliveryFee,
        'reason': null,
      };
    }

    return {'valid': false, 'reason': 'Invalid or expired coupon code.'};
  }

  static Future<bool> rewardRegularCustomerIfEligible({
    required dynamic customerId,
    required String email,
    String name = '',
    int? orderCount,
  }) async {
    if (customerId == null) return false;
    try {
      int totalOrders = orderCount ?? 0;
      if (orderCount == null) {
        final rows = await _supabase
            .from('orders')
            .select('id')
            .eq('user_id', customerId)
            .neq('order_status', 'cancelled');
        totalOrders = (rows as List).length;
      }

      if (totalOrders < regularOrderThreshold) return false;

      final existingNotif = await _supabase
          .from('notifications')
          .select('id')
          .eq('user_id', customerId)
          .ilike('message', '%$regularCustomerCode%')
          .limit(1);

      if ((existingNotif as List).isEmpty) {
        final displayName = name.trim().isNotEmpty ? name.trim() : 'Valued Customer';
        await NotificationController.sendNotification(
          userId: customerId,
          title: '🎁 Regular Customer Coupon: $regularCustomerCode',
          message:
              'You are a regular TezRider customer ($totalOrders+ orders)! Use coupon code $regularCustomerCode at checkout to get 15% OFF (up to PKR 300).',
          type: 'promo',
        );

        if (email.trim().isNotEmpty) {
          try {
            await _supabase.from('email_outbox').insert({
              'to_email': email.trim(),
              'subject':
                  '🎁 Regular Customer Reward: Use $regularCustomerCode for 15% OFF!',
              'body_text':
                  'Hi $displayName,\n\n'
                  'Thank you for being a regular TezRider customer! Since you have placed $totalOrders orders with us, we have unlocked a special loyalty coupon just for you.\n\n'
                  'Coupon Code: $regularCustomerCode\n'
                  'Discount: 15% OFF (up to PKR 300 on orders PKR 400+)\n\n'
                  'Type $regularCustomerCode at checkout on your next order to enjoy your discount!\n\n'
                  'Team TezRider',
              'template': 'loyalty_coupon',
              'status': 'pending',
            });
          } catch (e) {
            debugPrint('email_outbox insert skipped: $e');
          }
        }
      }

      return true;
    } catch (e) {
      debugPrint('rewardRegularCustomerIfEligible error: $e');
      return false;
    }
  }
}
