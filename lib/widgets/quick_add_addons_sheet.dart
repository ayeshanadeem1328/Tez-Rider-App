import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../controllers/cart_controller.dart';
import '../controllers/product_controller.dart';
import '../core/dynamic_translator.dart';
import '../models/addon_model.dart';
import '../services/addon_service.dart';
import 'addon_choice_list.dart';

const _green = Color(0xFF1B5E20);

/// After a quick "+" add to cart, shows the product's add-ons in a bottom
/// sheet so the customer can pick extras right away. Does nothing when the
/// product has no add-ons, so plain items behave exactly as before.
Future<void> showQuickAddAddonsSheet({
  required String productId,
  required String name,
  String? vendorId,
  String? category,
}) async {
  if (productId.isEmpty || !Get.isRegistered<CartController>()) return;

  var cat = category ?? '';
  if (cat.isEmpty && Get.isRegistered<ProductController>()) {
    final p = Get.find<ProductController>().products.firstWhereOrNull((p) => p.id == productId);
    cat = p?.category ?? '';
  }

  List<AddonGroup> groups;
  try {
    groups = await AddonService().getAddonGroupsForProduct(
      productId,
      vendorId: vendorId ?? '1',
      category: cat,
    );
  } catch (_) {
    return;
  }
  groups = groups.where((g) => g.options.isNotEmpty).toList();
  if (groups.isEmpty) return;
  if (Get.isBottomSheetOpen == true || Get.isDialogOpen == true) return;

  final cart = Get.find<CartController>();

  // The quick-add line: same name, no size / colour.
  int lineIndex() => cart.cartItems.indexWhere((e) =>
      e['name'] == name && e['selected_size'] == null && e['selected_color'] == null);
  if (lineIndex() < 0) return;

  bool setQty(AddonGroup group, AddonOption option, int qty) {
    final i = lineIndex();
    if (i < 0) return false;
    var current = cart.getAddonQtyForItem(i, option.id);
    if (qty > current) {
      final inGroup = cart.getItemAddons(i).where((a) => a.groupId == group.id).fold<int>(0, (s, a) => s + a.qty);
      if (group.maxSelections > 0 && inGroup >= group.maxSelections) {
        Get.snackbar(group.name.trd,
            '${'You can choose up to'.tr} ${group.maxSelections} ${'from this group.'.tr}',
            backgroundColor: const Color(0xFFF59E0B), colorText: Colors.white, snackPosition: SnackPosition.BOTTOM);
        return false;
      }
    }
    while (current < qty) {
      cart.addAddonToItem(i, option, group.name);
      current++;
    }
    while (current > qty) {
      cart.removeAddonFromItem(i, option.id);
      current--;
    }
    return true;
  }

  await Get.bottomSheet(
    StatefulBuilder(builder: (ctx, setSheet) {
      return Container(
        constraints: BoxConstraints(maxHeight: Get.height * 0.8),
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(4)),
              ),
            ),
            Text(name.trd,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFF1A1340))),
            const SizedBox(height: 2),
            Text('customizations_and_addons'.tr,
                style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600)),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Obx(() {
                  cart.cartItems.length; // rebuild when the cart changes
                  final i = lineIndex();
                  return AddonChoiceList(
                    groups: groups,
                    qtyOf: (id) => i < 0 ? 0 : cart.getAddonQtyForItem(i, id),
                    onSetQty: (g, o, q) {
                      final ok = setQty(g, o, q);
                      setSheet(() {});
                      return ok;
                    },
                    green: _green,
                  );
                }),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: () => Get.back(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: Text('Done'.tr, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
        ),
      );
    }),
    isScrollControlled: true,
  );
}
