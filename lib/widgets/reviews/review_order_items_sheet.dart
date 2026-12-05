import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../core/dynamic_translator.dart';

import '../../services/product_review_service.dart';
import '../app_network_image.dart';
import 'product_reviews_section.dart';
import 'write_review_sheet.dart';

const _kGreen = Color(0xFF1E7A4C);

/// Lists the products of a delivered order so the customer can review each one.
class ReviewOrderItemsSheet extends StatefulWidget {
  final dynamic orderId;
  const ReviewOrderItemsSheet({super.key, required this.orderId});

  static Future<void> show(dynamic orderId) => Get.bottomSheet(
        ReviewOrderItemsSheet(orderId: orderId),
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
      );

  @override
  State<ReviewOrderItemsSheet> createState() => _ReviewOrderItemsSheetState();
}

class _ReviewOrderItemsSheetState extends State<ReviewOrderItemsSheet> {
  List<ReviewableProduct> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await ProductReviewService.forOrder(widget.orderId);
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  Future<void> _review(ReviewableProduct p) async {
    final saved = await WriteReviewSheet.show(
      productId: p.productId,
      productName: p.name,
      orderId: widget.orderId,
      initialRating: p.myRating,
      initialComment: p.myComment,
    );
    if (saved) _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
          Text('Review your items'.tr, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text('Your reviews help other customers choose.'.tr,
              style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.65), fontSize: 13)),
          const SizedBox(height: 14),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator(color: _kGreen, strokeWidth: 2)),
            )
          else if (_items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text('No items to review for this order.'.tr),
            )
          else
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _items.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final p = _items[i];
                  final rated = p.myRating != null;
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(vertical: 4),
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: (p.imageUrl ?? '').isEmpty
                            ? Container(
                                color: _kGreen.withValues(alpha: 0.08),
                                child: const Icon(Icons.shopping_bag_outlined, color: _kGreen),
                              )
                            : AppNetworkImage(imageUrl: p.imageUrl!, fit: BoxFit.cover, memCacheWidth: 150),
                      ),
                    ),
                    title: Text(p.name.trd, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    subtitle: rated
                        ? Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: StarRow(rating: p.myRating!.toDouble(), size: 14),
                          )
                        : Text('Not reviewed yet'.tr, style: const TextStyle(fontSize: 12)),
                    trailing: TextButton(
                      onPressed: () => _review(p),
                      child: Text(rated ? 'Edit'.tr : 'Rate'.tr,
                          style: const TextStyle(color: _kGreen, fontWeight: FontWeight.w800)),
                    ),
                    onTap: () => _review(p),
                  );
                },
              ),
            ),
        ]),
      ),
    );
  }
}
