import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:flutter/services.dart';

import '../../services/coupon_service.dart';

class CouponEligibility {
  final bool canApply;
  final String status;
  const CouponEligibility(this.canApply, this.status);

  static CouponEligibility of(Map<String, dynamic> c, {required double subtotal, required int orderCount}) {
    if (c['unlocked'] == false) {
      final need = int.tryParse('${c['required_orders'] ?? ''}');
      return CouponEligibility(false,
          need == null ? 'Locked' : 'Unlocks after $need orders (${(need - orderCount).clamp(0, need)} more)');
    }
    if (c['first_order_only'] == true && orderCount > 0) {
      return const CouponEligibility(false, 'First order only');
    }
    final expires = DateTime.tryParse('${c['expires_at'] ?? ''}');
    if (expires != null && expires.isBefore(DateTime.now())) {
      return const CouponEligibility(false, 'Expired');
    }
    final min = double.tryParse('${c['minimum_order_amount'] ?? 0}') ?? 0;
    if (subtotal < min) {
      return CouponEligibility(false, 'Add PKR ${(min - subtotal).ceil()} more to use');
    }
    return const CouponEligibility(true, 'Eligible');
  }

  static String discountLabel(Map<String, dynamic> c) {
    final type = '${c['discount_type'] ?? ''}';
    final v = double.tryParse('${c['discount_value'] ?? 0}') ?? 0;
    final cap = double.tryParse('${c['maximum_discount_amount'] ?? ''}');
    switch (type) {
      case 'percentage':
        return '${v.toStringAsFixed(0)}% OFF${cap != null ? ' (up to PKR ${cap.toStringAsFixed(0)})' : ''}';
      case 'fixed':
        return 'PKR ${v.toStringAsFixed(0)} OFF';
      case 'free_delivery':
        return 'Free delivery';
      default:
        return 'Discount';
    }
  }
}

class AvailableCouponsList extends StatefulWidget {
  final double subtotal;
  final int orderCount;
  final String? appliedCode;
  final ValueChanged<String> onApply;
  final Color green;

  const AvailableCouponsList({
    super.key,
    required this.subtotal,
    required this.orderCount,
    required this.appliedCode,
    required this.onApply,
    required this.green,
  });

  @override
  State<AvailableCouponsList> createState() => _AvailableCouponsListState();
}

class _AvailableCouponsListState extends State<AvailableCouponsList> {
  List<Map<String, dynamic>>? _coupons;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await CouponService.getActiveCoupons();
      if (mounted) setState(() => _coupons = list);
    } catch (e) {
      if (mounted) setState(() => _error = 'Coupons could not be loaded. Check your connection.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(_error!, style: TextStyle(color: Colors.red.shade700, fontSize: 12.5)),
      );
    }
    final coupons = _coupons;
    if (coupons == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 10),
        child: LinearProgressIndicator(minHeight: 2),
      );
    }
    if (coupons.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text('No coupons available right now.'.tr, style: TextStyle(color: Colors.grey.shade600)),
      );
    }
    final rows = coupons
        .map((c) => (c, CouponEligibility.of(c, subtotal: widget.subtotal, orderCount: widget.orderCount)))
        .toList()
      ..sort((a, b) => (b.$2.canApply ? 1 : 0).compareTo(a.$2.canApply ? 1 : 0));
    return Column(children: [
      for (final (c, e) in rows) _tile(c, e),
    ]);
  }

  Widget _tile(Map<String, dynamic> c, CouponEligibility e) {
    final code = '${c['code'] ?? ''}'.toUpperCase();
    final applied = widget.appliedCode?.toUpperCase() == code;
    final min = double.tryParse('${c['minimum_order_amount'] ?? 0}') ?? 0;
    final expires = DateTime.tryParse('${c['expires_at'] ?? ''}')?.toLocal();
    final details = [
      CouponEligibility.discountLabel(c),
      if (min > 0) 'Min order PKR ${min.toStringAsFixed(0)}',
      if (expires != null) 'Expires ${expires.day}/${expires.month}/${expires.year}',
    ].join(' · ');
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: e.canApply ? widget.green.withValues(alpha: 0.05) : Colors.grey.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: applied ? widget.green : (e.canApply ? widget.green.withValues(alpha: 0.3) : Colors.grey.shade300)),
      ),
      child: Row(children: [
        Icon(Icons.local_offer_rounded, color: e.canApply ? widget.green : Colors.grey, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${c['title'] ?? code}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
            Text(code, style: TextStyle(color: widget.green, fontWeight: FontWeight.w800, letterSpacing: 0.6)),
            Text(details, style: TextStyle(color: Colors.grey.shade700, fontSize: 11.5)),
            Text(applied ? 'Applied' : e.status,
                style: TextStyle(
                    color: applied || e.canApply ? widget.green : Colors.orange.shade800,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600)),
          ]),
        ),
        IconButton(
          tooltip: 'Copy code'.tr,
          icon: const Icon(Icons.copy_rounded, size: 18),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: code));
            ScaffoldMessenger.maybeOf(context)
                ?.showSnackBar(SnackBar(content: Text('$code copied'), duration: const Duration(seconds: 1)));
          },
        ),
        TextButton(
          onPressed: e.canApply && !applied && widget.appliedCode == null ? () => widget.onApply(code) : null,
          child: Text(applied ? 'Applied' : 'Apply'),
        ),
      ]),
    );
  }
}
