import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../controllers/cart_controller.dart';

/// Result of putting a past order back in the cart.
class ReorderResult {
  final int added;
  final List<String> unavailable;
  final bool failed;
  const ReorderResult({this.added = 0, this.unavailable = const [], this.failed = false});
}

/// "Order again": puts the items of a past order back in the cart at today's
/// prices. Items that are no longer sold are skipped and named in the result.
class ReorderService {
  ReorderService._();

  /// Turns one row of get_reorder_items into a cart line, or null when the
  /// product can't be bought any more. Kept separate so it can be tested.
  static Map<String, dynamic>? cartLineFrom(Map<String, dynamic> row) {
    final product = row['product'];
    if (product is! Map) return null;
    final p = Map<String, dynamic>.from(product);
    if (p['is_available'] == false) return null;
    final price = p['price'] is num ? (p['price'] as num).toDouble() : double.tryParse('${p['price']}');
    if (price == null) return null;
    final qty = row['quantity'] is num ? (row['quantity'] as num).toInt() : 1;
    return {
      'product_id': p['id'],
      'name': (p['name'] ?? 'Item').toString(),
      'price': price,
      'image_url': p['image_url'],
      'vendor_id': p['vendor_id']?.toString(),
      'category': p['category'],
      'requires_prescription': p['requires_prescription'] == true,
      'selected_addons': (row['selected_addons'] as List?)
              ?.whereType<Map>()
              .map((a) => Map<String, dynamic>.from(a))
              .toList() ??
          <Map<String, dynamic>>[],
      if (row['selected_size'] != null) 'selected_size': row['selected_size'],
      if (row['selected_color'] != null) 'selected_color': row['selected_color'],
      'qty': qty < 1 ? 1 : qty,
    };
  }

  static Future<ReorderResult> reorder(dynamic orderId) async {
    final id = int.tryParse(orderId?.toString() ?? '');
    if (id == null) return const ReorderResult(failed: true);
    try {
      final res = await Supabase.instance.client.rpc('get_reorder_items', params: {'p_order_id': id});
      final rows = (res as List? ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e));
      final cart = Get.isRegistered<CartController>() ? Get.find<CartController>() : Get.put(CartController());
      var added = 0;
      final unavailable = <String>[];
      for (final row in rows) {
        final line = cartLineFrom(row);
        if (line == null) {
          final name = (row['product'] is Map ? (row['product'] as Map)['name'] : null)?.toString();
          if (name != null) unavailable.add(name);
          continue;
        }
        cart.addItem(line);
        added++;
      }
      return ReorderResult(added: added, unavailable: unavailable);
    } catch (e) {
      debugPrint('Reorder failed: $e');
      return const ReorderResult(failed: true);
    }
  }
}
