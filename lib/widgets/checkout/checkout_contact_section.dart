import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/checkout_controller.dart';

class CheckoutSectionTitle extends StatelessWidget {
  final String text;
  const CheckoutSectionTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      );
}

class CheckoutContactSection extends StatelessWidget {
  final CheckoutController ctrl;
  final VoidCallback onPickOnMap;
  final Color green;

  const CheckoutContactSection({super.key, required this.ctrl, required this.onPickOnMap, required this.green});

  InputDecoration _field(String hint, IconData icon, {Widget? suffix}) => InputDecoration(
        hintText: hint,
        prefixIcon: Icon(icon),
        suffixIcon: suffix,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );

  @override
  Widget build(BuildContext context) {
    final gift = ctrl.isGift;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (gift) ...[
        CheckoutSectionTitle('Recipient Details'.tr),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Icon(Icons.card_giftcard, size: 16, color: green),
            const SizedBox(width: 6),
            Expanded(
              child: Text("This order will be delivered to the recipient's address.".tr,
                  style: TextStyle(fontSize: 12, color: green)),
            ),
          ]),
        ),
      ] else
        const CheckoutSectionTitle('Contact Details'),
      TextField(controller: ctrl.nameCtrl, decoration: _field('Full name', Icons.person_outline)),
      const SizedBox(height: 12),
      TextField(
        controller: ctrl.phoneCtrl,
        keyboardType: TextInputType.phone,
        decoration: _field('Phone number', Icons.phone_outlined),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: ctrl.emailCtrl,
        keyboardType: TextInputType.emailAddress,
        decoration: _field('Email address', Icons.email_outlined),
      ),
      const SizedBox(height: 25),
      gift ? CheckoutSectionTitle("Recipient's Address".tr) : const CheckoutSectionTitle('Delivery Address'),
      TextField(
        controller: ctrl.addressCtrl,
        readOnly: true,
        onTap: gift && ctrl.addressCtrl.text.trim().isEmpty ? onPickOnMap : null,
        decoration: _field(
          gift ? "Tap the map icon to pick the recipient's location".tr : 'Select delivery location',
          Icons.location_on,
          suffix: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(icon: const Icon(Icons.my_location), onPressed: ctrl.useCurrentLocation),
            IconButton(icon: const Icon(Icons.map), onPressed: onPickOnMap),
          ]),
        ),
      ),
      const SizedBox(height: 25),
      const CheckoutSectionTitle('Payment Method'),
      Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
        decoration: BoxDecoration(
          color: green.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: green, width: 1.5),
        ),
        child: Row(children: [
          Icon(Icons.payments_outlined, color: green),
          const SizedBox(width: 12),
          Text('Cash on Delivery'.tr, style: TextStyle(fontWeight: FontWeight.bold)),
        ]),
      ),
      const SizedBox(height: 12),
      CashNoteField(ctrl: ctrl, green: green),
    ]);
  }
}

/// "Which note will you pay with?" for cash on delivery, so the rider brings
/// the right change. Optional: empty means the customer has the exact amount.
class CashNoteField extends StatelessWidget {
  final CheckoutController ctrl;
  final Color green;
  const CashNoteField({super.key, required this.ctrl, required this.green});

  static const _quickNotes = [1000, 5000];

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextField(
        controller: ctrl.cashNoteCtrl,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: 'Paying with a bigger note? (optional)'.tr,
          hintText: 'e.g. 5000'.tr,
          prefixIcon: const Icon(Icons.money_rounded),
          prefixText: 'Rs ',
          helperText: 'The rider will bring your change.'.tr,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        ActionChip(
          label: Text('Exact amount'.tr),
          onPressed: ctrl.cashNoteCtrl.clear,
        ),
        for (final n in _quickNotes)
          ActionChip(
            label: Text('Rs $n'),
            side: BorderSide(color: green.withValues(alpha: 0.4)),
            onPressed: () => ctrl.cashNoteCtrl.text = '$n',
          ),
      ]),
    ]);
  }
}
