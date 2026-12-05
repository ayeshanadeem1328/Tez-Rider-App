import 'package:flutter/material.dart';

import '../../core/order_presentation.dart';

class RiderVehicleDetails extends StatelessWidget {
  final Map<String, dynamic> rider;
  final Color textColor;
  final Color subTextColor;

  const RiderVehicleDetails({
    super.key,
    required this.rider,
    this.textColor = const Color(0xFF1A1340),
    this.subTextColor = const Color(0xFF6B6B8A),
  });

  String _f(String k) => (rider[k] ?? '').toString().trim();

  IconData get _icon {
    final t = _f('vehicle_type').toLowerCase();
    if (t.contains('car')) return Icons.directions_car_rounded;
    if (t.contains('bicycle') || t.contains('cycle')) return Icons.pedal_bike_rounded;
    if (t.contains('rickshaw')) return Icons.electric_rickshaw_rounded;
    return Icons.two_wheeler_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final type = _f('vehicle_type');
    final model = _f('vehicle_model');
    final color = _f('vehicle_color');
    final plate = OrderPresentation.plateOf(rider);
    final title = [type, model].where((s) => s.isNotEmpty).join(' · ');

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: subTextColor.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(children: [
        Icon(_icon, color: const Color(0xFF1B5E20), size: 26),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title.isEmpty ? 'Vehicle' : title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: textColor, fontWeight: FontWeight.w700, fontSize: 13.5)),
            if (color.isNotEmpty)
              Text('Colour: $color', style: TextStyle(color: subTextColor, fontSize: 12)),
          ]),
        ),
        if (plate.isNotEmpty) ...[
          const SizedBox(width: 8),
          Semantics(
            label: 'Number plate $plate',
            excludeSemantics: true,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.black87, width: 1.6),
              ),
              child: Text(
                plate,
                style: const TextStyle(
                  color: Colors.black,
                  fontWeight: FontWeight.w900,
                  fontSize: 14,
                  letterSpacing: 1.2,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}
