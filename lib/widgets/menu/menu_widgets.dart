import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../controllers/cart_controller.dart';
import '../../models/product_model.dart';
import '../../screens/product_detail_screen.dart';
import '../app_network_image.dart';
import '../quick_add_addons_sheet.dart';

class MenuSectionBanner {
  final String key;
  final String title;
  final String subtitle;
  final Color color;
  final List<ProductModel> items;

  const MenuSectionBanner({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.items,
  });
}

class VisualMenuBannerCard extends StatelessWidget {
  final MenuSectionBanner banner;
  final bool imageOnLeft;
  final bool selected;
  final VoidCallback onTap;

  const VisualMenuBannerCard({
    super.key,
    required this.banner,
    required this.imageOnLeft,
    required this.selected,
    required this.onTap,
  });

  static const _dark = Color(0xFF10231A);
  static const _sub = Color(0xFF5F6F66);
  static const _green = Color(0xFF1E7A4C);

  @override
  Widget build(BuildContext context) {
    // Light card: a pale tint of the banner colour, with dark text.
    final bg = Color.lerp(banner.color, Colors.white, 0.80)!;
    final previewUrl = banner.items
        .map((p) => p.imageUrl)
        .firstWhere((u) => u.trim().isNotEmpty, orElse: () => '');

    final textBlock = Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            banner.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: _dark,
              fontSize: 20,
              fontWeight: FontWeight.w900,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            banner.subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: _sub,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );

    final photoBlock = Container(
      width: 108,
      height: 108,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipOval(
        child: previewUrl.isNotEmpty
            ? Padding(
                // Inset + contain so the whole picture fits in the circle.
                padding: const EdgeInsets.all(8),
                child: AppNetworkImage(
                  imageUrl: previewUrl,
                  width: 92,
                  height: 92,
                  memCacheWidth: 240,
                  fit: BoxFit.contain,
                ),
              )
            : const Icon(Icons.restaurant_rounded,
                size: 42, color: Colors.black45),
      ),
    );

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 128,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(22),
          border: selected
              ? Border.all(color: _green, width: 2)
              : Border.all(color: banner.color.withValues(alpha: 0.18)),
          boxShadow: [
            BoxShadow(
              color: banner.color.withValues(alpha: 0.12),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: imageOnLeft
              ? [photoBlock, const SizedBox(width: 16), textBlock]
              : [textBlock, const SizedBox(width: 16), photoBlock],
        ),
      ),
    );
  }
}

class ShopMenuItemCard extends StatelessWidget {
  final ProductModel product;
  final CartController cart;

  const ShopMenuItemCard({
    super.key,
    required this.product,
    required this.cart,
  });

  static const _dark = Color(0xFF10231A);
  static const _green = Color(0xFF1E7A4C);

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => Get.to(() => ProductDetailScreen(product: product.toJson())),
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(18),
              ),
              child: AppNetworkImage(
                imageUrl: product.imageUrl,
                width: 108,
                height: 108,
                memCacheWidth: 240,
                fit: BoxFit.contain,
                errorWidget: (_, __, ___) => Container(
                  width: 108,
                  height: 108,
                  color: Colors.grey.shade200,
                  child: const Icon(Icons.storefront, color: Colors.grey),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            product.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15.5,
                              color: _dark,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: _green.withValues(alpha: 0.09),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            product.category,
                            style: const TextStyle(
                              color: _green,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      product.description,
                      style:
                          TextStyle(color: Colors.grey.shade600, fontSize: 12),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Rs. ${product.price.toInt()}',
                          style: const TextStyle(
                            color: _green,
                            fontWeight: FontWeight.w900,
                            fontSize: 15,
                          ),
                        ),
                        InkWell(
                          onTap: () {
                            // Size / colour must be picked on the product page.
                            if (product.sizes.isNotEmpty || product.colors.isNotEmpty) {
                              Get.to(() => ProductDetailScreen(product: product.toJson()));
                              return;
                            }
                            cart.addItem(product.toJson());
                            showQuickAddAddonsSheet(productId: product.id.toString(), name: product.name, vendorId: product.vendorId.toString(), category: product.category);
                            Get.snackbar(
                              'Added to Cart'.tr,
                              '${product.name} added successfully',
                              backgroundColor: _green,
                              colorText: Colors.white,
                              snackPosition: SnackPosition.BOTTOM,
                              margin: const EdgeInsets.all(16),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 6),
                            decoration: BoxDecoration(
                              color: _green,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              'Add'.tr,
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
