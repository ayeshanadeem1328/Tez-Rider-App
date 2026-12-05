import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/checkout_controller.dart';
import 'checkout_contact_section.dart';

/// The responsibility declaration for medicines. Always required: no order
/// with a medicine is placed until it is ticked (the photo is optional).
class CheckoutMedicineSection extends StatelessWidget {
  final CheckoutController ctrl;
  final Color green;

  const CheckoutMedicineSection({super.key, required this.ctrl, required this.green});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (!ctrl.needsPrescriptionOrDeclaration) return const SizedBox.shrink();
      final missing = !ctrl.prescriptionRequirementMet;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CheckoutSectionTitle('Medicine Responsibility Declaration'.tr),
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: missing ? Colors.orange.shade400 : green.withValues(alpha: 0.35),
              width: missing ? 1.5 : 1,
            ),
          ),
          child: CheckboxListTile(
            value: ctrl.medicineDeclarationAccepted.value,
            onChanged: (v) => ctrl.setDeclarationAccepted(v ?? false),
            activeColor: green,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text('I am ordering this medicine on my own responsibility.'.tr),
            subtitle: Text(
              '${'I confirm that the medicine and quantity are accurate and suitable for me. The vendor may reject any unsafe or legally restricted order.'.tr}\n'
              'Required to place your order.'.tr,
            ),
          ),
        ),
        const SizedBox(height: 25),
      ]);
    });
  }
}
