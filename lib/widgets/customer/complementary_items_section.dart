import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/cart_controller.dart';
import '../../controllers/product_controller.dart';
import '../../controllers/vendor_info_controller.dart';
import '../../models/product_model.dart';
import '../../services/addon_service.dart';
import '../../services/complementary_matcher.dart';
import 'customer_home_sections.dart';

class ComplementaryItemsSection extends StatefulWidget {
  final ProductModel product;
  final Color green;
  final Color textColor;
  final Color textSubColor;

  const ComplementaryItemsSection({
    super.key,
    required this.product,
    required this.green,
    required this.textColor,
    required this.textSubColor,
  });

  @override
  State<ComplementaryItemsSection> createState() => _ComplementaryItemsSectionState();
}

class _ComplementaryItemsSectionState extends State<ComplementaryItemsSection> {
  List<ProductModel>? _items;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (ComplementaryMatcher.familyOf(widget.product.category).isEmpty) {
      setState(() => _items = const []);
      return;
    }
    final ctrl = Get.isRegistered<ProductController>() ? Get.find<ProductController>() : null;
    final visible = ctrl == null
        ? <ProductModel>[]
        : ctrl.products.where(ctrl.isCustomerVisible).toList();
    final items = await AddonService().getSuggestedItems(mainProduct: widget.product, allProducts: visible);
    if (mounted) setState(() => _items = items.where((p) => p.id != widget.product.id).toList());
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items == null) return const SizedBox(height: 8);
    if (ComplementaryMatcher.familyOf(widget.product.category).isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(Icons.auto_awesome_rounded, color: widget.green, size: 20),
        const SizedBox(width: 8),
        Text('Goes well with'.tr,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: widget.textColor)),
      ]),
      const SizedBox(height: 10),
      if (items.isEmpty)
        Text('No matching items from this store right now.'.tr,
            style: TextStyle(color: widget.textSubColor, fontSize: 13))
      else
        CustomerProductCarousel(
          products: items,
          cart: Get.find<CartController>(),
          vendorInfoCtrl: Get.isRegistered<VendorInfoController>()
              ? Get.find<VendorInfoController>()
              : Get.put(VendorInfoController()),
          green: widget.green,
          cardColor: Colors.white,
          textColor: widget.textColor,
          textSubColor: widget.textSubColor,
        ),
    ]);
  }
}
