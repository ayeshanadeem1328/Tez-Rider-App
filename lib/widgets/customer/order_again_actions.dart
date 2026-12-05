import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/order_status.dart';
import '../../screens/customer/cart_screen.dart';
import '../../services/reorder_service.dart';
import '../reviews/review_order_items_sheet.dart';

const _kGreen = Color(0xFF1B5E20);
const _kSaffron = Color(0xFFF59E0B);

/// "Review Items" (delivered orders) and "Order Again" (finished orders)
/// buttons for an order card. Shows nothing for orders still in progress.
class OrderAgainActions extends StatefulWidget {
  final Map<String, dynamic> order;
  const OrderAgainActions({super.key, required this.order});

  static bool showsFor(String status) =>
      status == OrderStatus.delivered ||
      status == OrderStatus.cancelled ||
      status == OrderStatus.rejected;

  @override
  State<OrderAgainActions> createState() => _OrderAgainActionsState();
}

class _OrderAgainActionsState extends State<OrderAgainActions> {
  bool _busy = false;

  Future<void> _reorder() async {
    setState(() => _busy = true);
    final result = await ReorderService.reorder(widget.order['id']);
    if (!mounted) return;
    setState(() => _busy = false);

    if (result.failed) {
      Get.snackbar('Could not reorder'.tr, 'Check your connection and try again.'.tr,
          backgroundColor: Colors.red.shade600, colorText: Colors.white);
      return;
    }
    if (result.added == 0) {
      Get.snackbar('Items unavailable'.tr, 'None of the items from this order are available right now.'.tr,
          backgroundColor: _kSaffron, colorText: Colors.white);
      return;
    }
    if (result.unavailable.isNotEmpty) {
      Get.snackbar(
        'Some items are unavailable'.tr,
        '${'Not added:'.tr} ${result.unavailable.join(', ')}',
        backgroundColor: _kSaffron,
        colorText: Colors.white,
        duration: const Duration(seconds: 5),
      );
    }
    Get.to(() => const CartScreen());
  }

  @override
  Widget build(BuildContext context) {
    final status = OrderStatus.normalize(widget.order['order_status']);
    if (widget.order['id'] == null || !OrderAgainActions.showsFor(status)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(children: [
        if (status == OrderStatus.delivered) ...[
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => ReviewOrderItemsSheet.show(widget.order['id']),
              icon: const Icon(Icons.rate_review_rounded, size: 16),
              label: Text('Review Items'.tr, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              style: OutlinedButton.styleFrom(
                foregroundColor: _kSaffron,
                side: const BorderSide(color: _kSaffron),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: ElevatedButton.icon(
            onPressed: _busy ? null : _reorder,
            icon: _busy
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.replay_rounded, size: 16),
            label: Text('Order Again'.tr, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: _kGreen,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
      ]),
    );
  }
}
