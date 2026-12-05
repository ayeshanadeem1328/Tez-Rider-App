import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/checkout_controller.dart';
import 'available_coupons_list.dart';
import 'checkout_contact_section.dart';

class CheckoutCouponSection extends StatelessWidget {
  final CheckoutController ctrl;
  final Color green;

  const CheckoutCouponSection({super.key, required this.ctrl, required this.green});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final applied = ctrl.appliedCouponCode.value;
      final loyalty = ctrl.eligibleLoyaltyCode.value;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const CheckoutSectionTitle('Coupon'),
        AvailableCouponsList(
          subtotal: ctrl.cart.totalPrice,
          orderCount: ctrl.customerOrderCount.value,
          appliedCode: applied,
          green: green,
          onApply: (code) => ctrl.applyCoupon(code: code),
        ),
        if (loyalty != null && applied == null) ...[
          const SizedBox(height: 8),
          InkWell(
            onTap: () => ctrl.applyCoupon(code: loyalty),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.green.withValues(alpha: 0.35)),
              ),
              child: Row(children: [
                const Icon(Icons.card_giftcard_rounded, color: Colors.green, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Regular Customer (${ctrl.customerOrderCount.value} orders): Tap to apply $loyalty (15% OFF)',
                    style: const TextStyle(color: Color(0xFF1B5E20), fontWeight: FontWeight.w600, fontSize: 12),
                  ),
                ),
              ]),
            ),
          ),
        ],
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: TextField(
              controller: ctrl.couponCtrl,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                hintText: 'Enter coupon code'.tr,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: applied == null ? () => ctrl.applyCoupon() : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: green,
              foregroundColor: Colors.white,
              minimumSize: const Size(84, 50),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
            child: Text('Apply'.tr),
          ),
          if (applied != null)
            IconButton(
              tooltip: 'Remove coupon'.tr,
              onPressed: ctrl.removeCoupon,
              icon: const Icon(Icons.close_rounded, color: Colors.red),
            ),
        ]),
        if (applied != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('$applied applied', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.w700)),
          ),
      ]);
    });
  }
}
