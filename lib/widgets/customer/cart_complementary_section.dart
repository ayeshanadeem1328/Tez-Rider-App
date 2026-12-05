import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/cart_controller.dart';
import '../../controllers/product_controller.dart';
import '../../controllers/vendor_info_controller.dart';
import '../../models/product_model.dart';
import '../../services/complementary_matcher.dart';
import 'customer_home_sections.dart';

/// "More from (store name)" on the cart page: products from the same vendor(s)
/// as the cart items, best matches first (e.g. shoes / bags for a shirt,
/// drinks / sides for a burger), never items already in the cart.
class CartComplementarySection extends StatelessWidget {
  final Color green;
  final Color cardColor;
  final Color textColor;
  final Color textSubColor;

  const CartComplementarySection({
    super.key,
    required this.green,
    required this.cardColor,
    required this.textColor,
    required this.textSubColor,
  });

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<ProductController>()) return const SizedBox.shrink();
    final productCtrl = Get.find<ProductController>();
    final cart = Get.find<CartController>();
    final vendorInfoCtrl = Get.isRegistered<VendorInfoController>()
        ? Get.find<VendorInfoController>()
        : Get.put(VendorInfoController());

    return Obx(() {
      final items = cart.cartItems.toList();
      if (items.isEmpty) return const SizedBox.shrink();

      final all = productCtrl.products.where(productCtrl.isCustomerVisible).toList();
      final byId = {for (final p in all) p.id: p};
      final inCartIds = items.map((e) => (e['product_id'] ?? e['id'])?.toString()).toSet();
      final inCartNames = items.map((e) => e['name']?.toString()).toSet();

      // Vendors in the cart, in cart order.
      final vendorIds = <String>[];
      for (final e in items) {
        final v = e['vendor_id']?.toString() ?? '';
        if (v.isNotEmpty && !vendorIds.contains(v)) vendorIds.add(v);
      }

      final picked = <ProductModel>[];
      final seen = <String>{};
      void add(ProductModel p) {
        if (inCartIds.contains(p.id) || inCartNames.contains(p.name)) return;
        if (!p.isAvailable || !vendorIds.contains(p.vendorId)) return;
        if (seen.add(p.id)) picked.add(p);
      }

      // 1) Smart matches for each cart item (same store only).
      for (final e in items) {
        final main = byId[(e['product_id'] ?? e['id'])?.toString()];
        if (main == null) continue;
        for (final p in ComplementaryMatcher.pick(main, all, forceSameStore: true)) {
          add(p);
        }
      }
      // 2) Fill up with anything else the same store(s) sell.
      for (final v in vendorIds) {
        for (final p in all.where((p) => p.vendorId == v)) {
          if (picked.length >= 10) break;
          add(p);
        }
      }
      if (picked.isEmpty) return const SizedBox.shrink();

      if (vendorIds.any((v) => vendorInfoCtrl.infoFor(v) == null)) {
        Future.microtask(() => vendorInfoCtrl.loadVendorInfo(vendorIds));
      }
      final storeName = vendorIds.length == 1
          ? (vendorInfoCtrl.infoFor(vendorIds.first)?.storeName ?? '')
          : '';
      final title = storeName.isNotEmpty
          ? '${'More from'.tr} $storeName'
          : 'More from this store'.tr;

      return Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.auto_awesome_rounded, color: green, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: textColor)),
            ),
          ]),
          const SizedBox(height: 10),
          // The carousel has its own 20px side padding; pull it to the edges.
          Transform.translate(
            offset: const Offset(-16, 0),
            child: SizedBox(
              width: MediaQuery.of(context).size.width,
              child: CustomerProductCarousel(
                products: picked.take(10).toList(),
                cart: cart,
                vendorInfoCtrl: vendorInfoCtrl,
                green: green,
                cardColor: cardColor,
                textColor: textColor,
                textSubColor: textSubColor,
              ),
            ),
          ),
        ]),
      );
    });
  }
}
