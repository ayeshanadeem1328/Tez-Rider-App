import '../../core/dynamic_translator.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:shimmer/shimmer.dart';
import '../../controllers/cart_controller.dart';
import '../../controllers/vendor_info_controller.dart';
import '../../screens/product_detail_screen.dart';
import '../../screens/product_screen.dart';
import '../app_network_image.dart';
import '../category_icon.dart';
import '../quick_add_addons_sheet.dart';

class CustomerProductCard extends StatelessWidget {
  final dynamic product;
  final int index;
  final AnimationController cardAnim;
  final CartController cart;
  final VendorInfoController vendorInfoCtrl;
  final Set<dynamic> favIds;
  final ValueChanged<dynamic> onToggleFavourite;
  final Color purple;
  final Color saffron;
  final Color green;
  final Color pink;
  final Color teal;
  final Color cardColor;
  final Color cardSubColor;
  final Color textColor;
  final Color textSubColor;

  const CustomerProductCard({
    super.key,
    required this.product,
    required this.index,
    required this.cardAnim,
    required this.cart,
    required this.vendorInfoCtrl,
    required this.favIds,
    required this.onToggleFavourite,
    required this.purple,
    required this.saffron,
    required this.green,
    required this.pink,
    required this.teal,
    required this.cardColor,
    required this.cardSubColor,
    required this.textColor,
    required this.textSubColor,
  });

  @override
  Widget build(BuildContext context) {
    final p = product;
    final accents = [
      purple,
      saffron,
      green,
      pink,
      teal,
      const Color(0xFF8B5CF6),
    ];
    final accent = accents[index % accents.length];
    const double cardImageHeight = 150;

    final anim = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: cardAnim, curve: Curves.easeOutBack),
    );
    final slideAnim =
        Tween<Offset>(begin: const Offset(0, 0.25), end: Offset.zero).animate(
          CurvedAnimation(
            parent: cardAnim,
            curve: Curves.easeOutCubic,
          ),
        );

    return FadeTransition(
      key: ValueKey('prod_${p.id}_${p.category}_${p.imageUrl}'),
      opacity: anim,
      child: SlideTransition(
        position: slideAnim,
        child: GestureDetector(
          onTap: () => Get.to(
            () => ProductDetailScreen(product: p.toJson()),
          ),
          child: Container(
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: purple.withValues(alpha: 0.08),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(20),
                  ),
                  child: Stack(
                    children: [
                      SizedBox(
                        height: cardImageHeight,
                        width: double.infinity,
                        child: p.imageUrl.isNotEmpty
                            ? AppNetworkImage(
                                key: ValueKey('card_img_${p.id}_${p.imageUrl}'),
                                imageUrl: p.imageUrl,
                                width: double.infinity,
                                height: cardImageHeight,
                                memCacheWidth: 400,
                                fadeInDuration: const Duration(milliseconds: 150),
                                fit: BoxFit.contain,
                                placeholder: (_, __) => Shimmer.fromColors(
                                  baseColor: cardSubColor,
                                  highlightColor: Colors.white,
                                  child: Container(
                                    width: double.infinity,
                                    height: cardImageHeight,
                                    color: cardSubColor,
                                  ),
                                ),
                                errorWidget: (_, url, err) {
                                  debugPrint('IMG ERR: $url -> $err');
                                  return _placeholderBox(
                                    accent,
                                    cardImageHeight,
                                    p.category,
                                  );
                                },
                              )
                            : _placeholderBox(
                                accent,
                                cardImageHeight,
                                p.category,
                              ),
                      ),
                      PositionedDirectional(
                        top: 10,
                        start: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: accent,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            (p.category ?? 'Food').trd,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      PositionedDirectional(
                        top: 8,
                        end: 8,
                        child: Material(
                          color: Colors.white,
                          shape: const CircleBorder(),
                          elevation: 4,
                          shadowColor: Colors.black26,
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            splashColor: accent.withValues(alpha: 0.25),
                            onTap: () {
                              HapticFeedback.mediumImpact();
                              // Size / colour must be picked on the product page.
                              if (p.sizes.isNotEmpty || p.colors.isNotEmpty) {
                                Get.to(() => ProductDetailScreen(product: p.toJson()));
                                return;
                              }
                              cart.addItem({
                                'product_id': p.id,
                                'name': p.name,
                                'price': p.price,
                                'image_url': p.imageUrl,
                                'vendor_id': p.vendorId,
                              });
                              showQuickAddAddonsSheet(productId: p.id.toString(), name: p.name, vendorId: p.vendorId.toString(), category: p.category);
                              Get.snackbar(
                                '',
                                '${p.name.trd} ${'added to cart!'.trd} 🛒',
                                titleText: const SizedBox.shrink(),
                                messageText: Text(
                                  '${p.name.trd} ${'added to cart!'.trd} 🛒',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                backgroundColor: green,
                                snackPosition: SnackPosition.BOTTOM,
                                margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                                borderRadius: 16,
                                duration: const Duration(seconds: 2),
                                icon: const Icon(
                                  Icons.check_circle_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              );
                            },
                            child: SizedBox(
                              width: 34,
                              height: 34,
                              child: Icon(
                                Icons.add_rounded,
                                color: accent,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                  child: Obx(() {
                    final info = vendorInfoCtrl.infoFor(p.vendorId);
                    final pos = vendorInfoCtrl.customerPosition.value;
                    final nearest = info?.nearestBranch(
                      pos?.latitude,
                      pos?.longitude,
                    );
                    final ratingText = info?.rating != null
                        ? info!.rating!.toStringAsFixed(1)
                        : '—';

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name.trd,
                          style: TextStyle(
                            color: textColor,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (info != null && info.storeName.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          GestureDetector(
                            onTap: () => Get.to(
                              () => ProductScreen(
                                vendor: {
                                  'id': p.vendorId,
                                  'name': info.storeName,
                                },
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.storefront_rounded,
                                  size: 11,
                                  color: accent,
                                ),
                                const SizedBox(width: 3),
                                Expanded(
                                  child: Text(
                                    info.storeName.trd,
                                    style: TextStyle(
                                      color: accent,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      decoration: TextDecoration.underline,
                                      decorationColor: accent.withValues(alpha: 0.5),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (nearest != null) ...[
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Icon(
                                Icons.location_on_rounded,
                                size: 11,
                                color: textSubColor,
                              ),
                              const SizedBox(width: 2),
                              Expanded(
                                child: Text(
                                  '${nearest.branch.name.trd} • ${nearest.distanceKm.toStringAsFixed(1)} km',
                                  style: TextStyle(
                                    color: textSubColor,
                                    fontSize: 10,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Text(
                              'Rs.${p.price}',
                              style: TextStyle(
                                color: saffron,
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const Spacer(),
                            GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                onToggleFavourite(p.id);
                              },
                              child: Icon(
                                favIds.contains(int.tryParse(p.id.toString()))
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                color: pink,
                                size: 18,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              Icons.star_rounded,
                              size: 12,
                              color: saffron,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              ratingText,
                              style: TextStyle(
                                color: textSubColor,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (info != null && info.reviewCount > 0) ...[
                              const SizedBox(width: 2),
                              Text(
                                '(${info.reviewCount})',
                                style: TextStyle(color: textSubColor, fontSize: 9),
                              ),
                            ],
                          ],
                        ),
                      ],
                    );
                  }),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _placeholderBox(Color accent, double height, String? category) {
    final emojis = {
      'Food': '🍔',
      'Grocery': '🥦',
      'Pharmacy': '💊',
      'Thrift': '👗',
      'Tailoring': '✂️',
      'Preloved': '♻️',
      'Electronics': '💻',
    };
    final emoji = emojis[category] ?? '🍽️';
    return Container(
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            accent.withValues(alpha: 0.15),
            accent.withValues(alpha: 0.05),
          ],
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
        ),
      ),
      child: Center(
        child: CategoryIcon(
          category: category,
          size: (height * 0.6).clamp(48, 110).toDouble(),
          radius: 14,
          fallback: Text(emoji, style: const TextStyle(fontSize: 44)),
        ),
      ),
    );
  }
}

class CustomerShimmerGrid extends StatelessWidget {
  final Color cardSubColor;
  const CustomerShimmerGrid({super.key, required this.cardSubColor});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            children: [
              _shimmerCard(false),
              _shimmerCard(true),
              _shimmerCard(false),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            children: [
              const SizedBox(height: 24),
              _shimmerCard(true),
              _shimmerCard(false),
              _shimmerCard(false),
            ],
          ),
        ),
      ],
    );
  }

  Widget _shimmerCard(bool tall) {
    return Shimmer.fromColors(
      baseColor: cardSubColor,
      highlightColor: Colors.white,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        height: tall ? 200 : 160,
        decoration: BoxDecoration(
          color: cardSubColor,
          borderRadius: BorderRadius.circular(20),
        ),
      ),
    );
  }
}

class CustomerEmptyProductsState extends StatelessWidget {
  final Color textColor;
  final Color textSubColor;
  const CustomerEmptyProductsState({
    super.key,
    required this.textColor,
    required this.textSubColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 60),
      child: Column(
        children: [
          const Text('😔', style: TextStyle(fontSize: 60)),
          const SizedBox(height: 16),
          Text(
            'Nothing here yet'.tr,
            style: TextStyle(
              color: textColor,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'No items in this category.'.tr,
            style: TextStyle(color: textSubColor, fontSize: 14),
          ),
        ],
      ),
    );
  }
}
