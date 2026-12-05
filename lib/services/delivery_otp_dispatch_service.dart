import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DeliveryOtpDispatchService {
  DeliveryOtpDispatchService._();
  static final _supabase = Supabase.instance.client;

  static Future<void> recordAuditLog({
    required dynamic actorId,
    required String action,
    required String targetType,
    required String targetId,
  }) async {
    try {
      await _supabase.from('security_audit_log').insert({
        'actor_id': actorId?.toString() ?? 'system',
        'action': action,
        'target_type': targetType,
        'target_id': targetId,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (_) {
    }
  }

  static Future<void> dispatchDeliveredReceiptAndAudit({
    required dynamic orderId,
    required dynamic riderId,
  }) async {
    try {
      final order = await _supabase
          .from('orders')
          .select('id, user_id, amount, fare, delivery_address, payment_method')
          .eq('id', orderId)
          .maybeSingle();
      if (order == null) return;

      final customerId = order['user_id'];
      final amount = (order['amount'] as num?)?.toDouble() ?? 0.0;
      final address = (order['delivery_address'] ?? 'Customer address').toString();

      await recordAuditLog(
        actorId: riderId,
        action: 'ORDER_DELIVERED_COD_COLLECTED',
        targetType: 'order',
        targetId: orderId.toString(),
      );

      if (customerId == null) return;

      final userRow = await _supabase
          .from('users')
          .select('email, name')
          .eq('id', customerId)
          .maybeSingle();
      final email = (userRow?['email'] ?? '').toString().trim();
      final name = (userRow?['name'] ?? 'Customer').toString().trim();
      if (email.isEmpty) return;

      await _supabase.from('email_outbox').insert({
        'to_email': email,
        'subject': '🧾 TezRider Digital Invoice — Order #$orderId',
        'body_text':
            'Hi $name,\n\n'
            'Thank you for ordering with TezRider! Your order has been verified with OTP & delivery proof.\n\n'
            'Order ID: #$orderId\n'
            'Payment Method: Cash on Delivery (COLLECTED)\n'
            'Total Paid: PKR ${amount.toStringAsFixed(0)}\n'
            'Delivered To: $address\n\n'
            'If you have any concerns, you can open a dispute within 24 hours via Inbox / Chat.\n\n'
            'Team TezRider',
        'template': 'invoice',
        'status': 'pending',
      });
    } catch (e) {
      debugPrint('dispatchDeliveredReceiptAndAudit error: $e');
    }
  }
}
