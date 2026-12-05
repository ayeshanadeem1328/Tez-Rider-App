import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import '../../core/dynamic_translator.dart';

import '../../services/product_review_service.dart';

const _kGreen = Color(0xFF1E7A4C);
const _kStar = Color(0xFFF2994A);

/// Five tappable stars.
class StarRatingInput extends StatelessWidget {
  final int value;
  final ValueChanged<int> onChanged;
  final double size;
  const StarRatingInput({super.key, required this.value, required this.onChanged, this.size = 34});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (i) {
        final n = i + 1;
        return Semantics(
          button: true,
          selected: n <= value,
          label: '$n star',
          child: InkResponse(
            radius: size * 0.7,
            onTap: () {
              HapticFeedback.selectionClick();
              onChanged(n);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Icon(
                n <= value ? Icons.star_rounded : Icons.star_border_rounded,
                color: _kStar,
                size: size,
              ),
            ),
          ),
        );
      }),
    );
  }
}

/// Bottom sheet to rate one product. Returns true when the review was saved.
class WriteReviewSheet extends StatefulWidget {
  final dynamic productId;
  final String productName;
  final dynamic orderId;
  final int? initialRating;
  final String? initialComment;

  const WriteReviewSheet({
    super.key,
    required this.productId,
    required this.productName,
    this.orderId,
    this.initialRating,
    this.initialComment,
  });

  static Future<bool> show({
    required dynamic productId,
    required String productName,
    dynamic orderId,
    int? initialRating,
    String? initialComment,
  }) async {
    final saved = await Get.bottomSheet<bool>(
      WriteReviewSheet(
        productId: productId,
        productName: productName,
        orderId: orderId,
        initialRating: initialRating,
        initialComment: initialComment,
      ),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
    );
    return saved == true;
  }

  @override
  State<WriteReviewSheet> createState() => _WriteReviewSheetState();
}

class _WriteReviewSheetState extends State<WriteReviewSheet> {
  late int _rating = widget.initialRating ?? 0;
  late final _comment = TextEditingController(text: widget.initialComment ?? '');
  bool _saving = false;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_rating == 0) {
      Get.snackbar('Rating needed'.tr, 'Please tap the stars to rate this product.'.tr);
      return;
    }
    setState(() => _saving = true);
    final error = await ProductReviewService.submit(
      productId: widget.productId,
      rating: _rating,
      comment: _comment.text.trim(),
      orderId: widget.orderId,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      Get.snackbar('Review not saved'.tr, error.tr,
          backgroundColor: Colors.red.shade600, colorText: Colors.white);
      return;
    }
    Get.back(result: true);
    Get.snackbar('Thank you!'.tr, 'Your review has been saved.'.tr,
        backgroundColor: _kGreen, colorText: Colors.white);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 16),
            Text('Rate this product'.tr, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(widget.productName.trd, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.65))),
            const SizedBox(height: 16),
            Center(child: StarRatingInput(value: _rating, onChanged: (v) => setState(() => _rating = v), size: 40)),
            const SizedBox(height: 16),
            TextField(
              controller: _comment,
              maxLength: 500,
              maxLines: 3,
              minLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: 'What did you like or dislike? (optional)'.tr,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: _saving ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _kGreen,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: _saving
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Text('Submit Review'.tr, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
