import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../theme/app_theme.dart';

/// Cash on delivery note for the rider: how much to collect and, when the
/// customer said which note they will pay with, how much change to bring.
class CashChangeBanner extends StatelessWidget {
  final Map<String, dynamic> order;
  const CashChangeBanner({super.key, required this.order});

  static double? _num(dynamic v) => v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '');

  /// Change the rider should bring, or null when none is needed.
  static double? changeFor(Map<String, dynamic> order) {
    final amount = _num(order['amount']);
    final note = _num(order['cash_change_for']);
    if (amount == null || note == null || note <= amount) return null;
    return note - amount;
  }

  @override
  Widget build(BuildContext context) {
    final amount = _num(order['amount']) ?? 0;
    if (amount <= 0) return const SizedBox.shrink();
    final note = _num(order['cash_change_for']);
    final change = changeFor(order);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.accentSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.30)),
      ),
      child: Row(children: [
        const Icon(Icons.payments_rounded, size: 18, color: AppColors.accent),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              'Collect PKR @amount in cash'.trParams({'amount': amount.toStringAsFixed(0)}),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
            ),
            if (change != null && note != null)
              Text(
                'Customer will pay with PKR @note: bring PKR @change change'.trParams({
                  'note': note.toStringAsFixed(0),
                  'change': change.toStringAsFixed(0),
                }),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.accent),
              ),
          ]),
        ),
      ]),
    );
  }
}
