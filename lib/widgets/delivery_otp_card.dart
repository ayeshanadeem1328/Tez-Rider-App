import 'dart:async';
import 'package:get/get.dart';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DeliveryOtpCard extends StatefulWidget {
  final dynamic orderId;

  final dynamic errandId;
  const DeliveryOtpCard({super.key, this.orderId, this.errandId})
      : assert(orderId != null || errandId != null);

  @override
  State<DeliveryOtpCard> createState() => _DeliveryOtpCardState();
}

class _DeliveryOtpCardState extends State<DeliveryOtpCard> {
  static const _green = Color(0xFF1B5E20);

  final _supabase = Supabase.instance.client;
  String? _otp;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final errandId = int.tryParse(widget.errandId?.toString() ?? '');
    if (errandId != null) {
      try {
        final rows = await _supabase
            .from('notifications')
            .select('message, created_at')
            .eq('related_errand_id', errandId)
            .inFilter('title', ['Errand OTP', 'New Errand OTP'])
            .order('created_at', ascending: false)
            .limit(1);
        String? found;
        if (rows.isNotEmpty) {
          found = RegExp(r'\b(\d{6})\b').firstMatch(rows.first['message']?.toString() ?? '')?.group(1);
        }
        if (mounted && found != _otp) setState(() => _otp = found);
      } catch (_) {}
      return;
    }
    final id = int.tryParse(widget.orderId?.toString() ?? '');
    if (id == null) return;
    try {
      final rows = await _supabase
          .from('notifications')
          .select('message, created_at')
          .eq('related_order_id', id)
          .inFilter('title', ['Delivery OTP', 'New Delivery OTP'])
          .order('created_at', ascending: false)
          .limit(1);

      String? found;
      if (rows.isNotEmpty) {
        final msg = rows.first['message']?.toString() ?? '';
        found = RegExp(r'\b(\d{6})\b').firstMatch(msg)?.group(1);
      }

      if (found == null) {
        final email = _supabase.auth.currentUser?.email;
        if (email != null) {
          final userRec = await _supabase
              .from('users')
              .select('id')
              .ilike('email', email)
              .maybeSingle();
          if (userRec != null) {
            final fallbackRows = await _supabase
                .from('notifications')
                .select('message')
                .eq('user_id', userRec['id'])
                .inFilter('title', ['Delivery OTP', 'New Delivery OTP'])
                .order('created_at', ascending: false)
                .limit(1);
            if (fallbackRows.isNotEmpty) {
              final msg = fallbackRows.first['message']?.toString() ?? '';
              found = RegExp(r'\b(\d{6})\b').firstMatch(msg)?.group(1);
            }
          }
        }
      }

      if (mounted && found != _otp) setState(() => _otp = found);
    } catch (_) {
    }
  }

  @override
  Widget build(BuildContext context) {
    final otp = _otp;
    if (otp == null) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: _green.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _green.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.lock_rounded, color: _green, size: 16),
              const SizedBox(width: 6),
              Text(
                widget.errandId != null ? 'Your errand OTP' : 'Your delivery OTP',
                style: const TextStyle(
                  color: _green,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            otp.split('').join('  '),
            style: const TextStyle(
              color: _green,
              fontWeight: FontWeight.w900,
              fontSize: 26,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Tell this code to the rider only when they reach your door.'.tr,
            style: TextStyle(color: Colors.grey.shade700, fontSize: 11),
          ),
        ],
      ),
    );
  }
}