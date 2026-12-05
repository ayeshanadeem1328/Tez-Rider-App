import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/checkout_controller.dart';
import 'checkout_contact_section.dart';

class CheckoutMedicineSection extends StatelessWidget {
  final CheckoutController ctrl;
  final Color green;

  const CheckoutMedicineSection({super.key, required this.ctrl, required this.green});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (!ctrl.hasMedicineItems) return const SizedBox.shrink();
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const CheckoutSectionTitle('Medicine Responsibility Declaration'),
        CheckboxListTile(
          value: ctrl.medicineDeclarationAccepted.value,
          onChanged: (v) => ctrl.setDeclarationAccepted(v ?? false),
          activeColor: green,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text('I am ordering this medicine on my own responsibility.'.tr),
          subtitle: Text(
            'I confirm that the medicine and quantity are accurate and suitable for me. The vendor may reject any unsafe or legally restricted order.'.tr,
          ),
        ),
        const SizedBox(height: 25),
      ]);
    });
  }
}
