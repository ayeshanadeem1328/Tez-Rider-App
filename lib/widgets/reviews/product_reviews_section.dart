import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../../services/product_review_service.dart';
import 'write_review_sheet.dart';

const _kGreen = Color(0xFF1E7A4C);
const _kStar = Color(0xFFF2994A);
const _kText = Color(0xFF10231A);
const _kTextSub = Color(0xFF5F6F66);
const _kSoft = Color(0xFFEFF6F1);

/// Stars for a rating such as 4.3 (half stars included).
class StarRow extends StatelessWidget {
  final double rating;
  final double size;
  const StarRow({super.key, required this.rating, this.size = 16});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (i) {
        final fill = rating - i;
        final icon = fill >= 0.75
            ? Icons.star_rounded
            : fill >= 0.25
                ? Icons.star_half_rounded
                : Icons.star_border_rounded;
        return Icon(icon, color: _kStar, size: size);
      }),
    );
  }
}

/// Reviews of one product on its detail page: average, the latest reviews,
/// and "Write a review" for customers who received the product.
class ProductReviewsSection extends StatefulWidget {
  final dynamic productId;
  final String productName;

  /// Called whenever the average / count is (re)loaded, so the page header
  /// can show the same numbers.
  final ValueChanged<ProductReviewSummary>? onSummary;

  const ProductReviewsSection({
    super.key,
    required this.productId,
    required this.productName,
    this.onSummary,
  });

  @override
  State<ProductReviewsSection> createState() => _ProductReviewsSectionState();
}

class _ProductReviewsSectionState extends State<ProductReviewsSection> {
  ProductReviewSummary _summary = const ProductReviewSummary();
  List<ProductReview> _reviews = const [];
  bool _loading = true;
  bool _showAll = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final results = await Future.wait([
      ProductReviewService.summary(widget.productId),
      ProductReviewService.list(widget.productId),
    ]);
    if (!mounted) return;
    setState(() {
      _summary = results[0] as ProductReviewSummary;
      _reviews = results[1] as List<ProductReview>;
      _loading = false;
    });
    widget.onSummary?.call(_summary);
  }

  Future<void> _write() async {
    ProductReview? mine;
    for (final r in _reviews) {
      if (r.isMine) mine = r;
    }
    final saved = await WriteReviewSheet.show(
      productId: widget.productId,
      productName: widget.productName,
      initialRating: mine?.rating,
      initialComment: mine?.comment,
    );
    if (saved) _load();
  }

  @override
  Widget build(BuildContext context) {
    final hasMine = _reviews.any((r) => r.isMine);
    final visible = _showAll ? _reviews : _reviews.take(3).toList();

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: Text('Customer Reviews'.tr,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kText)),
        ),
        if (_summary.count > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: _kStar.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.star_rounded, color: _kStar, size: 14),
              const SizedBox(width: 4),
              Text('${_summary.average.toStringAsFixed(1)} · ${_summary.count}',
                  style: const TextStyle(color: _kStar, fontSize: 12, fontWeight: FontWeight.w800)),
            ]),
          ),
      ]),
      const SizedBox(height: 12),
      if (_loading)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: _kGreen))),
        )
      else if (_reviews.isEmpty)
        Text(
          _summary.canReview
              ? 'No reviews yet. You received this product: be the first to review it!'.tr
              : 'No reviews yet'.tr,
          style: TextStyle(fontSize: 13, color: _kText.withValues(alpha: 0.6)),
        )
      else ...[
        ...visible.map(_card),
        if (_reviews.length > 3)
          TextButton(
            onPressed: () => setState(() => _showAll = !_showAll),
            child: Text(_showAll ? 'Show fewer reviews'.tr : 'Show all reviews'.tr,
                style: const TextStyle(color: _kGreen, fontWeight: FontWeight.w700)),
          ),
      ],
      if (_summary.canReview) ...[
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _write,
            icon: Icon(hasMine ? Icons.edit_rounded : Icons.rate_review_rounded, size: 18),
            label: Text(hasMine ? 'Edit your review'.tr : 'Write a review'.tr),
            style: OutlinedButton.styleFrom(
              foregroundColor: _kGreen,
              side: const BorderSide(color: _kGreen),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
      ],
    ]);
  }

  Widget _card(ProductReview r) {
    final initial = r.reviewerName.isNotEmpty ? r.reviewerName[0].toUpperCase() : 'C';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _kSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _kGreen.withValues(alpha: r.isMine ? 0.35 : 0.08)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: _kGreen.withValues(alpha: 0.12),
            child: Text(initial, style: const TextStyle(color: _kGreen, fontWeight: FontWeight.bold, fontSize: 14)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.isMine ? '${r.reviewerName} (${'You'.tr})' : r.reviewerName,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: _kText)),
              if (r.createdAt != null)
                Text(timeago.format(r.createdAt!), style: const TextStyle(fontSize: 11, color: _kTextSub)),
            ]),
          ),
          StarRow(rating: r.rating.toDouble(), size: 14),
        ]),
        if (r.comment != null) ...[
          const SizedBox(height: 8),
          Text(r.comment!, style: const TextStyle(fontSize: 13, color: _kTextSub, height: 1.5)),
        ],
      ]),
    );
  }
}
