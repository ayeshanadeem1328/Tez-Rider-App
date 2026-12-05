import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../services/delivery_pricing_service.dart';

String? deliveryRecommendation(DeliveryPlan one, DeliveryPlan? two) {
  if (two == null) return null;
  final saving = one.totalFee - two.totalFee;
  if (saving > 0) {
    return 'Save on delivery charges! Choosing two nearby riders reduces your estimated delivery charges by PKR ${saving.toStringAsFixed(0)}.';
  }
  if (saving < 0) {
    return 'One rider is the more economical option for these stores (PKR ${(-saving).toStringAsFixed(0)} less than two riders).';
  }
  final faster = one.etaMinutes - two.etaMinutes;
  return faster > 0
      ? 'Both options cost the same; two riders may arrive about $faster min sooner.'
      : 'Both options cost the same; one rider is recommended.';
}

class DeliveryOptionsCard extends StatelessWidget {
  final DeliveryPricingConfig pricing;
  final DeliveryPlan? onePlan;
  final DeliveryPlan? twoPlan;

  final List<String> storeNames;
  final bool roadDistances;
  final bool useTwoRiders;
  final ValueChanged<bool> onSelectTwoRiders;
  final bool loading;

  final int? ridersAvailable;

  final String? notice;
  final Color green;

  const DeliveryOptionsCard({
    super.key,
    required this.pricing,
    required this.onePlan,
    required this.twoPlan,
    required this.storeNames,
    required this.roadDistances,
    required this.useTwoRiders,
    required this.onSelectTwoRiders,
    required this.loading,
    required this.ridersAvailable,
    required this.notice,
    required this.green,
  });

  bool get twoRidersPossible => twoPlan != null && (ridersAvailable == null || ridersAvailable! >= 2);

  /// Saving from switching to two riders, when one rider is selected and two
  /// can be booked and are cheaper.
  double? get _twoRiderSaving {
    if (useTwoRiders || onePlan == null || !twoRidersPossible) return null;
    final s = onePlan!.totalFee - twoPlan!.totalFee;
    return s > 0 ? s : null;
  }

  Widget _savingBanner(double saving) {
    final stores = storeNames.length;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7E6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF5B841)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.savings_rounded, color: Color(0xFFB7791F), size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text('${'Save'.tr} PKR ${saving.toStringAsFixed(0)} ${'with 2 riders'.tr}',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Color(0xFF7A4B00))),
          ),
        ]),
        const SizedBox(height: 6),
        Text(
          'Your order is from ${stores > 1 ? stores : 2} different stores. One rider has to visit every store before '
          'coming to you, so the trip is longer and costs more. With 2 riders, each brings one store\'s items '
          'straight to you.',
          style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B5A3A), height: 1.35),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: () => onSelectTwoRiders(true),
            icon: const Icon(Icons.two_wheeler_rounded, size: 18),
            label: Text('Switch to 2 riders'.tr),
            style: ElevatedButton.styleFrom(
              backgroundColor: green,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 42),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
      ]),
    );
  }

  String _route(RiderLeg leg) =>
      [...leg.stores.map((i) => i < storeNames.length ? storeNames[i] : 'Store'), 'You'].join(' → ');

  @override
  Widget build(BuildContext context) {
    final rate = 'PKR ${pricing.ratePerKm.toStringAsFixed(0)} per km'
        '${pricing.baseFare > 0 ? ' + PKR ${pricing.baseFare.toStringAsFixed(0)} base' : ''}'
        '${pricing.minimumFare > 0 ? ' · minimum PKR ${pricing.minimumFare.toStringAsFixed(0)}' : ''}';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: green.withValues(alpha: 0.25)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.route_rounded, color: green),
          const SizedBox(width: 8),
          Expanded(child: Text('Delivery'.tr, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17))),
          if (loading) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
        const SizedBox(height: 6),
        Text('Rate: $rate', style: TextStyle(color: Colors.grey.shade700, fontSize: 12.5)),
        if (!pricing.fromServer)
          Text('Standard rates shown — live admin rates could not be loaded.'.tr,
              style: TextStyle(color: Colors.orange.shade800, fontSize: 11.5)),
        if (notice != null) ...[
          const SizedBox(height: 10),
          _note(Icons.info_outline_rounded, notice!, Colors.orange.shade800),
        ],
        if (_twoRiderSaving case final saving?) ...[
          const SizedBox(height: 12),
          _savingBanner(saving),
        ],
        if (onePlan != null) ...[
          const SizedBox(height: 12),
          _option(
            selected: !useTwoRiders,
            enabled: true,
            title: 'One rider'.tr,
            lines: [_route(onePlan!.legs.first)],
            plan: onePlan!,
            onTap: () => onSelectTwoRiders(false),
          ),
          if (twoPlan != null) ...[
            const SizedBox(height: 10),
            _option(
              selected: useTwoRiders,
              enabled: twoRidersPossible,
              title: 'Two riders'.tr,
              lines: [
                for (var i = 0; i < twoPlan!.legs.length; i++)
                  'Rider ${i + 1}: ${_route(twoPlan!.legs[i])} · '
                      '${twoPlan!.legs[i].km.toStringAsFixed(1)} km · ~${twoPlan!.legs[i].etaMinutes} min · '
                      'PKR ${twoPlan!.legs[i].fee.toStringAsFixed(0)}',
              ],
              plan: twoPlan!,
              onTap: twoRidersPossible ? () => onSelectTwoRiders(true) : null,
            ),
            if (!twoRidersPossible)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: _note(
                    Icons.two_wheeler_rounded,
                    'Only ${ridersAvailable ?? 0} rider${ridersAvailable == 1 ? ' is' : 's are'} available near these stores right now, so two riders cannot be booked. One rider will deliver everything.',
                    Colors.grey.shade700),
              ),
            // The banner above already says it when two riders are cheaper.
            if (_twoRiderSaving == null && twoRidersPossible)
              if (deliveryRecommendation(onePlan!, twoPlan) case final rec?) ...[
              const SizedBox(height: 10),
              _note(Icons.lightbulb_outline_rounded, rec, green),
            ],
          ],
          const SizedBox(height: 10),
          Text(
            '${roadDistances ? 'Road distances' : 'Straight-line distances (road routing unavailable)'} · '
            'estimates until a rider is assigned.',
            style: TextStyle(color: Colors.grey.shade600, fontSize: 11.5),
          ),
        ],
      ]),
    );
  }

  Widget _note(IconData icon, String text, Color color) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12.5))),
      ]);

  Widget _option({
    required bool selected,
    required bool enabled,
    required String title,
    required List<String> lines,
    required DeliveryPlan plan,
    required VoidCallback? onTap,
  }) {
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected ? green.withValues(alpha: 0.06) : Colors.white,
            border: Border.all(color: selected ? green : Colors.grey.shade300, width: selected ? 2 : 1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                color: selected ? green : Colors.grey, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                Text('${plan.totalKm.toStringAsFixed(1)} km total · ~${plan.etaMinutes} min',
                    style: TextStyle(color: Colors.grey.shade700, fontSize: 12.5)),
                for (final l in lines)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(l, style: TextStyle(color: Colors.grey.shade600, fontSize: 11.5)),
                  ),
              ]),
            ),
            Text('PKR ${plan.totalFee.toStringAsFixed(0)}',
                style: TextStyle(fontWeight: FontWeight.w800, color: selected ? green : Colors.grey.shade800)),
          ]),
        ),
      ),
    );
  }
}
