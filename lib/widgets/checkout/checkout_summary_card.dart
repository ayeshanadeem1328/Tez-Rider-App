import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/checkout_controller.dart';

class CheckoutSummaryCard extends StatelessWidget {
  final CheckoutController ctrl;
  const CheckoutSummaryCard({super.key, required this.ctrl});

  Widget _row(String label, String value, {TextStyle? style}) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(label, style: style),
          Text(value, style: style),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final plan = ctrl.selectedPlan;
      final pricing = ctrl.pricing.value;
      final twoRiders = ctrl.useTwoRiders.value && ctrl.twoPlan.value != null;
      final distanceNote = plan == null
          ? (ctrl.deliveryNotice.value ?? 'Distance not available')
          : '${plan.totalKm.toStringAsFixed(1)} km x PKR ${pricing.ratePerKm.toStringAsFixed(0)}/km'
              '${pricing.baseFare > 0 ? ' + PKR ${pricing.baseFare.toStringAsFixed(0)} base' : ''}'
              '${plan.riders > 1 ? ' (each rider charged for their own route)' : ''}';
      const green = TextStyle(color: Colors.green, fontWeight: FontWeight.w700);
      return Card(
        elevation: 2,
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('Subtotal'.tr),
              Text('PKR ${ctrl.cart.totalPrice.toStringAsFixed(0)}'),
            ]),
            _row(twoRiders ? 'Delivery (2 riders)' : 'Delivery Charges',
                'PKR ${ctrl.selectedDeliveryFee.toStringAsFixed(0)}'),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(distanceNote, style: TextStyle(color: Colors.grey.shade600, fontSize: 11.5)),
              ),
            ),
            if (ctrl.speedFee > 0) _row('Express Delivery', 'PKR ${ctrl.speedFee.toStringAsFixed(0)}'),
            _row('Submission / Service Fee (${ctrl.feeConfig.value.submissionFeeLabel})',
                'PKR ${ctrl.submissionFee.toStringAsFixed(2)}'),
            if (ctrl.couponDiscount.value > 0)
              _row('Coupon Discount', '- PKR ${ctrl.couponDiscount.value.toStringAsFixed(0)}', style: green),
            const Divider(),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('Total'.tr, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              Text('PKR ${ctrl.grandTotal.toStringAsFixed(0)}',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.green)),
            ]),
          ]),
        ),
      );
    });
  }
}
