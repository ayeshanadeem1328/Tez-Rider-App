import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import '../../controllers/checkout_controller.dart';
import 'checkout_contact_section.dart';

/// Shown at checkout only when the cart holds a medicine that requires a
/// doctor's prescription. The photo is uploaded when the order is placed and
/// the pharmacy reviews it before accepting.
class CheckoutPrescriptionSection extends StatelessWidget {
  final CheckoutController ctrl;
  final Color green;

  const CheckoutPrescriptionSection({super.key, required this.ctrl, required this.green});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (!ctrl.hasPrescriptionItems) return const SizedBox.shrink();
      final bytes = ctrl.prescriptionImage.value;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const CheckoutSectionTitle('Prescription Required'),
        Text(
          'One or more medicines need a doctor\'s prescription. Attach a clear photo; '
          'the pharmacy reviews it before accepting your order.',
          style: TextStyle(fontSize: 13, color: Theme.of(context).hintColor, height: 1.4),
        ),
        const SizedBox(height: 12),
        if (bytes != null)
          Stack(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(bytes, height: 180, width: double.infinity, fit: BoxFit.cover),
            ),
            PositionedDirectional(
              top: 6,
              end: 6,
              child: IconButton.filled(
                tooltip: 'Remove prescription'.tr,
                onPressed: ctrl.clearPrescription,
                style: IconButton.styleFrom(backgroundColor: Colors.black54),
                icon: const Icon(Icons.close_rounded, color: Colors.white),
              ),
            ),
          ])
        else
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => ctrl.pickPrescription(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined),
                label: Text('Take photo'.tr),
                style: OutlinedButton.styleFrom(
                  foregroundColor: green,
                  side: BorderSide(color: green),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => ctrl.pickPrescription(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: Text('Gallery'.tr),
                style: OutlinedButton.styleFrom(
                  foregroundColor: green,
                  side: BorderSide(color: green),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
          ]),
        const SizedBox(height: 25),
      ]);
    });
  }
}
