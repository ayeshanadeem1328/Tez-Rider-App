import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/checkout_controller.dart';
import 'checkout_contact_section.dart';

class CheckoutSpeedSection extends StatelessWidget {
  final CheckoutController ctrl;
  const CheckoutSpeedSection({super.key, required this.ctrl});

  @override
  Widget build(BuildContext context) {
    return Obx(() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const CheckoutSectionTitle('Delivery Speed'),
          _option('standard', 'Standard Delivery', 'Arrives in ~30-45 min', 'Included'),
          const SizedBox(height: 10),
          _option('express', 'Express Delivery', 'Priority rider · arrives in ~15-20 min',
              '+ PKR ${ctrl.expressSurcharge.toStringAsFixed(0)}'),
        ]));
  }

  Widget _option(String value, String title, String subtitle, String priceLabel) {
    final selected = ctrl.deliverySpeed.value == value;
    return InkWell(
      onTap: () => ctrl.setSpeed(value),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? Colors.green.withValues(alpha: 0.06) : Colors.white,
          border: Border.all(color: selected ? Colors.green : Colors.grey.shade300, width: selected ? 2 : 1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(children: [
          Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
              color: selected ? Colors.green : Colors.grey, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              const SizedBox(height: 2),
              Text(subtitle, style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
            ]),
          ),
          Text(priceLabel,
              style: TextStyle(
                  fontWeight: FontWeight.bold, fontSize: 13, color: selected ? Colors.green : Colors.grey.shade700)),
        ]),
      ),
    );
  }
}
