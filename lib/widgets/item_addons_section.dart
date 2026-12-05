import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../controllers/cart_controller.dart';
import '../controllers/product_controller.dart';
import '../models/addon_model.dart';
import '../models/product_model.dart';
import '../services/addon_service.dart';
import 'app_network_image.dart';
import '../core/dynamic_translator.dart';
import '../utils/addon_labels.dart';
import 'addon_picker.dart';
import 'customer/customer_home_sections.dart' show customerOpenProduct;

class ItemAddonsSection extends StatefulWidget {
  final int itemIndex;
  final Map<String, dynamic> item;
  final VoidCallback? onAddonChanged;
  /// Off on the cart page, which shows "More from this store" once for all items.
  final bool showSuggestions;

  const ItemAddonsSection({
    super.key,
    required this.itemIndex,
    required this.item,
    this.onAddonChanged,
    this.showSuggestions = true,
  });

  @override
  State<ItemAddonsSection> createState() => _ItemAddonsSectionState();
}

class _ItemAddonsSectionState extends State<ItemAddonsSection> {
  final AddonService _addonService = AddonService();
  final CartController _cart = Get.find<CartController>();
  final ProductController _productController = Get.find<ProductController>();

  List<AddonGroup> _addonGroups = [];
  List<ProductModel> _suggestedItems = [];
  bool _isLoading = true;
  String? _errorMessage;
  String _category = '';

  static const _green = Color(0xFF1B5E20);

  @override
  void initState() {
    super.initState();
    _loadAddonsAndSuggestions();
  }

  @override
  void didUpdateWidget(covariant ItemAddonsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item['product_id'] != widget.item['product_id'] ||
        oldWidget.itemIndex != widget.itemIndex) {
      _loadAddonsAndSuggestions();
    }
  }

  Future<void> _loadAddonsAndSuggestions() async {
    final productId = widget.item['product_id']?.toString() ??
        widget.item['id']?.toString() ??
        '';
    final vendorId = widget.item['vendor_id']?.toString() ?? '1';

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      ProductModel? currentProduct;
      try {
        currentProduct = _productController.products.firstWhereOrNull(
          (p) => p.id == productId,
        );
      } catch (_) {}

      // Quick-add cart lines carry no category; fall back to the product's.
      final itemCat = widget.item['category']?.toString() ?? '';
      final category = itemCat.isNotEmpty ? itemCat : (currentProduct?.category ?? '');
      _category = category;

      final groups = await _addonService.getAddonGroupsForProduct(
        productId,
        vendorId: vendorId,
        category: category,
      );

      List<ProductModel> suggested = [];
      if (!widget.showSuggestions) {
        // Cart page shows store suggestions separately.
      } else if (currentProduct != null) {
        suggested = await _addonService.getSuggestedItems(
          mainProduct: currentProduct,
          allProducts: _productController.products,
        );
      } else {
        suggested = _productController.products
            .where((p) =>
                p.vendorId.toString() == vendorId &&
                p.id != productId &&
                p.isAvailable)
            .take(4)
            .toList();
      }

      if (mounted) {
        setState(() {
          _addonGroups = groups;
          _suggestedItems = suggested;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: _green),
            ),
            const SizedBox(width: 8),
            Text(
              'Loading extras...'.tr,
              style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
            ),
          ],
        ),
      );
    }

    if (_errorMessage != null || (_addonGroups.isEmpty && _suggestedItems.isEmpty)) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FBF9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2EFE3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(AddonLabels.of(_category).icon, size: 16, color: _green),
              const SizedBox(width: 6),
              Text(
                AddonLabels.of(_category).title.tr,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  color: Color(0xFF1B5E20),
                ),
              ),
              const Spacer(),
              Text(
                'Add extras'.tr,
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
              ),
            ],
          ),
          const SizedBox(height: 10),

          if (_addonGroups.isNotEmpty)
            Obx(() {
              _cart.cartItems.length; // rebuild when the cart changes
              return AddonPicker(
                groups: _addonGroups,
                tile: 64,
                qtyOf: (id) => _cart.getAddonQtyForItem(widget.itemIndex, id),
                onSetQty: _setAddonQty,
                green: _green,
              );
            }),

          if (_suggestedItems.isNotEmpty) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final suggested in _suggestedItems) ...[
                    _buildSuggestedItemCard(suggested),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Picker callback: step the cart line's add-on quantity to [qty],
  /// respecting the vendor's max choices for the group.
  bool _setAddonQty(AddonGroup group, AddonOption option, int qty) {
    final i = widget.itemIndex;
    var current = _cart.getAddonQtyForItem(i, option.id);
    if (qty > current) {
      final inGroup = _cart.getItemAddons(i).where((a) => a.groupId == group.id).fold<int>(0, (s, a) => s + a.qty);
      if (group.maxSelections > 0 && inGroup >= group.maxSelections) {
        Get.snackbar(group.name.trd,
            '${'You can choose up to'.tr} ${group.maxSelections} ${'from this group.'.tr}',
            backgroundColor: const Color(0xFFF59E0B), colorText: Colors.white, snackPosition: SnackPosition.BOTTOM);
        return false;
      }
    }
    while (current < qty) {
      _cart.addAddonToItem(i, option, group.name);
      current++;
    }
    while (current > qty) {
      _cart.removeAddonFromItem(i, option.id);
      current--;
    }
    widget.onAddonChanged?.call();
    return true;
  }

  Widget _buildSuggestedItemCard(ProductModel product) {
    return Container(
      width: 130,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: product.imageUrl.isNotEmpty
                ? AppNetworkImage(
                    imageUrl: product.imageUrl,
                    width: double.infinity,
                    height: 50,
                    fit: BoxFit.cover,
                    placeholder: (c, u) => Container(
                      height: 50,
                      color: Colors.grey.shade200,
                      child: const Icon(Icons.image, size: 16, color: Colors.grey),
                    ),
                    errorWidget: (c, u, e) => Container(
                      height: 50,
                      color: Colors.grey.shade200,
                      child: const Icon(Icons.fastfood, size: 16, color: Colors.grey),
                    ),
                  )
                : Container(
                    height: 50,
                    color: Colors.grey.shade100,
                    child: const Center(
                      child: Icon(Icons.fastfood, size: 18, color: Colors.grey),
                    ),
                  ),
          ),
          const SizedBox(height: 4),
          Text(
            product.name.trd,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 11,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            'PKR ${product.price.toStringAsFixed(0)}',
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 10,
              color: _green,
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            height: 24,
            child: ElevatedButton(
              onPressed: () {
                if (product.sizes.isNotEmpty || product.colors.isNotEmpty) {
                  customerOpenProduct(product);
                  return;
                }
                _cart.addItem({
                  'name': product.name,
                  'price': product.price,
                  'vendor_id': product.vendorId,
                  'product_id': product.id,
                  'image_url': product.imageUrl,
                });
                Get.snackbar(
                  'Added to Cart'.tr,
                  '${product.name.trd} ${'added to your order'.trd}',
                  snackPosition: SnackPosition.BOTTOM,
                  duration: const Duration(seconds: 2),
                  backgroundColor: _green,
                  colorText: Colors.white,
                );
                widget.onAddonChanged?.call();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: _green,
                foregroundColor: Colors.white,
                elevation: 0,
                minimumSize: const Size(0, 24),
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add, size: 12),
                  SizedBox(width: 2),
                  Text(
                    'Add'.tr,
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
