import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../services/order_workflow_service.dart';
import '../../widgets/order/rider_rating_card.dart';
import '../../widgets/reviews/review_order_items_sheet.dart';

class RatingScreen extends StatefulWidget {
  final String orderId;

  final String revieweeId;
  final String title;

  /// Also offer "Review Items" (used by the automatic after-delivery prompt).
  final bool showItemReviews;

  const RatingScreen({
    super.key,
    required this.orderId,
    required this.revieweeId,
    required this.title,
    this.showItemReviews = false,
  });

  @override
  State<RatingScreen> createState() => _RatingScreenState();
}

class _RatingScreenState extends State<RatingScreen> {
  late final Future<Map<String, dynamic>?> _tracking = OrderWorkflowService.tracking(widget.orderId);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final card = dark ? const Color(0xFF141F19) : Colors.white;
    final text = dark ? const Color(0xFFE5EEE8) : const Color(0xFF1A1340);
    final sub = dark ? const Color(0xFFADBCB1) : const Color(0xFF6B6B8A);

    return Dialog(
      backgroundColor: card,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: FutureBuilder<Map<String, dynamic>?>(
          future: _tracking,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox(height: 160, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
            }
            final rider = snap.data?['rider'];
            if (rider is! Map) {
              return Column(mainAxisSize: MainAxisSize.min, children: [
                Text('No rider to rate for this order.'.tr, style: TextStyle(color: sub)),
                const SizedBox(height: 12),
                TextButton(onPressed: Get.back, child: Text('Close'.tr)),
              ]);
            }
            final review = snap.data?['my_rider_review'];
            return Column(mainAxisSize: MainAxisSize.min, children: [
              Align(
                alignment: AlignmentDirectional.topEnd,
                child: IconButton(
                  tooltip: 'Close'.tr,
                  icon: Icon(Icons.close_rounded, color: sub),
                  onPressed: Get.back,
                ),
              ),
              RiderRatingCard(
                orderId: widget.orderId,
                riderName: (rider['name'] ?? 'Your rider').toString(),
                riderPhoto: rider['profile_image']?.toString(),
                initialReview: review is Map ? Map<String, dynamic>.from(review) : null,
                flat: true,
                cardColor: card,
                textColor: text,
                subTextColor: sub,
                onCancel: Get.back,
              ),
              if (widget.showItemReviews) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Get.back();
                      ReviewOrderItemsSheet.show(widget.orderId);
                    },
                    icon: const Icon(Icons.rate_review_rounded, size: 18),
                    label: Text('Review Items'.tr, style: const TextStyle(fontWeight: FontWeight.w700)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFF59E0B),
                      side: const BorderSide(color: Color(0xFFF59E0B)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
              ],
            ]);
          },
        ),
      ),
    );
  }
}
