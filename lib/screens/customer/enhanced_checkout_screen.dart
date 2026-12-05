import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/cart_controller.dart';
import '../../controllers/checkout_controller.dart';
import '../../widgets/checkout/checkout_contact_section.dart';
import '../../widgets/checkout/checkout_coupon_section.dart';
import '../../widgets/checkout/checkout_medicine_section.dart';
import '../../widgets/checkout/checkout_prescription_section.dart';
import '../../widgets/checkout/checkout_speed_section.dart';
import '../../widgets/checkout/checkout_summary_card.dart';
import '../../widgets/checkout/delivery_options_card.dart';
import '../../widgets/checkout/multi_vendor_prompt.dart';
import '../../widgets/errand_location_picker_sheet.dart';
import 'order_tracking_screen.dart';

class EnhancedCheckoutScreen extends StatefulWidget {
  final CartController cart;
  final String customerId;
  /// Recipient details when the order is sent as a gift (null otherwise).
  final Map<String, dynamic>? gift;

  const EnhancedCheckoutScreen({super.key, required this.cart, required this.customerId, this.gift});

  @override
  State<EnhancedCheckoutScreen> createState() => _EnhancedCheckoutScreenState();
}

class _EnhancedCheckoutScreenState extends State<EnhancedCheckoutScreen> {
  static const Color _green = Color(0xFF1B5E20);

  late final String _tag = 'checkout_${identityHashCode(this)}';
  late final CheckoutController ctrl = Get.put(CheckoutController(widget.cart, gift: widget.gift), tag: _tag);

  @override
  void dispose() {
    Get.delete<CheckoutController>(tag: _tag);
    super.dispose();
  }

  Future<void> _pickOnMap() async {
    final hasPoint = ctrl.lat.value != null && ctrl.lng.value != null;
    final address = ctrl.addressCtrl.text.trim();
    final picked = await ErrandLocationPickerSheet.pick(
      context,
      title: 'Select Delivery Location'.tr,
      initial: hasPoint
          ? PickedErrandLocation(
              address: address == 'Fetching address...' ? '' : address,
              lat: ctrl.lat.value!,
              lng: ctrl.lng.value!,
            )
          : null,
      accentColor: _green,
    );
    if (picked == null || !mounted) return;
    await ctrl.setDeliveryPoint(picked.lat, picked.lng, picked.address);
  }

  Future<void> _placeOrder() async {
    if (!await ctrl.validateBeforeOrder()) return;
    if (ctrl.hasMultipleVendors &&
        !await confirmMultipleVendors(
          vendorCount: ctrl.vendorCount.value,
          deliveryFee: ctrl.selectedDeliveryFee,
          nearbyProducts: ctrl.nearbyProducts.toList(),
          twoRiderSaving: ctrl.twoRiderSaving,
          onUseTwoRiders: () => ctrl.setTwoRiders(true),
        )) {
      return;
    }
    final orderIds = await ctrl.placeOrder();
    if (orderIds.isNotEmpty) Get.off(() => OrderTrackingScreen(orderId: orderIds.first));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Checkout'.tr), backgroundColor: _green),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CheckoutContactSection(ctrl: ctrl, onPickOnMap: _pickOnMap, green: _green),
          const SizedBox(height: 10),
          Obx(() => DeliveryOptionsCard(
                pricing: ctrl.pricing.value,
                onePlan: ctrl.onePlan.value,
                twoPlan: ctrl.twoPlan.value,
                storeNames: ctrl.planStoreNames.toList(),
                roadDistances: ctrl.roadDistances.value,
                useTwoRiders: ctrl.useTwoRiders.value,
                loading: ctrl.deliveryLoading.value,
                ridersAvailable: ctrl.ridersAvailable.value,
                notice: ctrl.deliveryNotice.value,
                green: _green,
                onSelectTwoRiders: ctrl.setTwoRiders,
              )),
          const SizedBox(height: 25),
          CheckoutPrescriptionSection(ctrl: ctrl, green: _green),
          CheckoutMedicineSection(ctrl: ctrl, green: _green),
          CheckoutCouponSection(ctrl: ctrl, green: _green),
          const SizedBox(height: 25),
          CheckoutSpeedSection(ctrl: ctrl),
          const SizedBox(height: 25),
          CheckoutSummaryCard(ctrl: ctrl),
          const SizedBox(height: 30),
          Obx(() => SizedBox(
                width: double.infinity,
                height: 55,
                child: ElevatedButton(
                  onPressed: ctrl.isProcessing.value ? null : _placeOrder,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _green,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: ctrl.isProcessing.value
                      ? const CircularProgressIndicator(color: Colors.white)
                      : Text('Place Order (Cash on Delivery)'.tr,
                          style: TextStyle(fontSize: 18, color: Colors.white)),
                ),
              )),
          const SizedBox(height: 20),
        ]),
      ),
    );
  }
}
