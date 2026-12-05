import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import '../../controllers/checkout_controller.dart';
import 'checkout_contact_section.dart';

/// Shown at checkout when the cart holds a medicine that needs a prescription.
/// The photo is OPTIONAL; the responsibility declaration below
/// (CheckoutMedicineSection) is always required. The pharmacy reviews the
/// order (with the photo, or the declaration only) and accepts or rejects it.
class CheckoutPrescriptionSection extends StatelessWidget {
  final CheckoutController ctrl;
  final Color green;

  const CheckoutPrescriptionSection({super.key, required this.ctrl, required this.green});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (!ctrl.hasPrescriptionItems) return const SizedBox.shrink();
      final bytes = ctrl.prescriptionImage.value;
      final met = bytes != null;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CheckoutSectionTitle('Prescription photo (optional)'.tr),
        Text(
          'If you have a prescription, attach a clear photo. The pharmacy reviews your order and accepts or rejects it.'
              .tr,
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
        const SizedBox(height: 10),
        Row(children: [
          Icon(met ? Icons.check_circle_rounded : Icons.info_outline_rounded,
              size: 18, color: met ? green : Theme.of(context).hintColor),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              bytes != null
                  ? 'Prescription attached. The pharmacy will review it.'.tr
                  : 'No photo: the pharmacy will review your order with your declaration.'.tr,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: met ? green : Theme.of(context).hintColor,
              ),
            ),
          ),
        ]),
        const SizedBox(height: 20),
      ]);
    });
  }
}
