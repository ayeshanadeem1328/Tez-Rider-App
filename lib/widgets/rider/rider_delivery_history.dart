import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../services/financial_service.dart';
import '../../theme/app_theme.dart';

class RiderDeliveryHistoryList extends StatefulWidget {
  const RiderDeliveryHistoryList({super.key});

  @override
  State<RiderDeliveryHistoryList> createState() =>
      _RiderDeliveryHistoryListState();
}

class _RiderDeliveryHistoryListState extends State<RiderDeliveryHistoryList> {
  final _supabase = Supabase.instance.client;
  List<Map<String, dynamic>> _history = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;
      final rec = await _supabase
          .from('users')
          .select('id')
          .eq('email', user.email!)
          .maybeSingle();
      if (rec == null) return;
      List data;
      try {
        data = await _supabase
            .from('orders')
            .select(
              'id, amount, fare, delivery_fee, rider_earning, company_commission, commission_status, created_at, delivery_address, order_status',
            )
            .eq('rider_id', rec['id'])
            .eq('order_status', 'delivered')
            .order('created_at', ascending: false)
            .limit(20) as List;
      } catch (_) {
        data = await _supabase
            .from('orders')
            .select('id, amount, fare, created_at, delivery_address, order_status')
            .eq('rider_id', rec['id'])
            .eq('order_status', 'delivered')
            .order('created_at', ascending: false)
            .limit(20) as List;
      }
      if (mounted) setState(() => _history = data.cast<Map<String, dynamic>>());
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: CircularProgressIndicator(
            color: AppColors.primary,
            strokeWidth: 2,
          ),
        ),
      );
    }
    if (_history.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 32),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 8,
            ),
          ],
        ),
        child: Center(
          child: Text(
            'No completed deliveries yet.'.tr,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
          ),
        ),
      );
    }
    return Column(
      children: _history.map((o) {
        final rawId = o['id']?.toString() ?? '--------';
        final id = rawId.substring(0, rawId.length < 8 ? rawId.length : 8);
        final fareVal = ((o['fare'] as num?)?.toDouble() ??
            (o['delivery_fee'] as num?)?.toDouble() ??
            0.0);
        final savedNet = (o['rider_earning'] as num?)?.toDouble() ?? 0.0;
        final riderNet = savedNet > 0
            ? savedNet
            : FinancialService.computeCommissionBreakdown(
                deliveryAmount: fareVal,
                orderStatus: (o['order_status'] ?? 'delivered').toString(),
              ).riderEarning;
        final addr = o['delivery_address'] as String? ?? 'Customer location';
        final date = o['created_at'] != null
            ? DateTime.tryParse(o['created_at'])?.toLocal()
            : null;
        final dateStr =
            date != null ? '${date.day}/${date.month}/${date.year}' : '';
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 10,
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.check_circle_rounded,
                  color: AppColors.success,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Order #$id',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      addr,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '+PKR ${riderNet.toStringAsFixed(0)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      color: AppColors.primary,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Fare PKR ${fareVal.toStringAsFixed(0)} · $dateStr',
                    style: const TextStyle(
                      color: AppColors.textHint,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}
