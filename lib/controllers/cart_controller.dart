import 'package:get/get.dart';
import '../models/addon_model.dart';

class CartController extends GetxController {
  RxList<Map<String, dynamic>> cartItems = <Map<String, dynamic>>[].obs;
  final double deliveryFee = 150.0;
  final double taxRate = 0.05;

  /// Same product in a different size / colour is a separate cart line.
  bool _sameLine(Map a, Map b) =>
      a['name'] == b['name'] &&
      a['selected_size'] == b['selected_size'] &&
      a['selected_color'] == b['selected_color'];

  void addItem(Map item) {
    final Map<String, dynamic> typedItem = Map<String, dynamic>.from(item);
    typedItem['product_id'] ??= typedItem['id'];
    final existing = cartItems.indexWhere((e) => _sameLine(e, typedItem));
    if (existing >= 0) {
      // Adds the requested quantity (1 unless the caller asks for more).
      final add = typedItem['qty'] is int && (typedItem['qty'] as int) > 0 ? typedItem['qty'] as int : 1;
      cartItems[existing] = {
        ...cartItems[existing],
        'qty': (cartItems[existing]['qty'] ?? 1) + add,
      };
    } else {
      cartItems.add({
        ...typedItem,
        'qty': typedItem['qty'] ?? 1,
        'selected_addons': typedItem['selected_addons'] ?? <Map<String, dynamic>>[],
      });
    }
  }

  void addItemWithAddons(Map<String, dynamic> item, List<SelectedAddon> addons) {
    cartItems.add({
      ...item,
      'product_id': item['product_id'] ?? item['id'],
      'qty': item['qty'] ?? 1,
      'selected_addons': addons.map((a) => a.toJson()).toList(),
    });
  }

  void removeItem(Map item) => cartItems.removeWhere((e) => _sameLine(e, item));

  void incrementQty(Map item) {
    final i = cartItems.indexWhere((e) => _sameLine(e, item));
    if (i >= 0) cartItems[i] = {...cartItems[i], 'qty': (cartItems[i]['qty'] ?? 1) + 1};
  }

  void decrementQty(Map item) {
    final i = cartItems.indexWhere((e) => _sameLine(e, item));
    if (i >= 0) {
      if ((cartItems[i]['qty'] ?? 1) <= 1) {
        cartItems.removeAt(i);
      } else {
        cartItems[i] = {...cartItems[i], 'qty': (cartItems[i]['qty'] ?? 1) - 1};
      }
    }
  }

  void addAddonToItem(int itemIndex, AddonOption option, String groupName) {
    if (itemIndex < 0 || itemIndex >= cartItems.length) return;
    final item = Map<String, dynamic>.from(cartItems[itemIndex]);
    final rawAddons = List<Map<String, dynamic>>.from(item['selected_addons'] ?? []);

    final existingIdx = rawAddons.indexWhere((a) => (a['option_id'] ?? a['id']) == option.id);
    if (existingIdx >= 0) {
      rawAddons[existingIdx] = {
        ...rawAddons[existingIdx],
        'qty': (rawAddons[existingIdx]['qty'] ?? 1) + 1,
      };
    } else {
      rawAddons.add({
        'option_id': option.id,
        'group_id': option.groupId,
        'group_name': groupName,
        'name': option.name,
        'price': option.price,
        'qty': 1,
      });
    }

    item['selected_addons'] = rawAddons;
    cartItems[itemIndex] = item;
  }

  void removeAddonFromItem(int itemIndex, String optionId) {
    if (itemIndex < 0 || itemIndex >= cartItems.length) return;
    final item = Map<String, dynamic>.from(cartItems[itemIndex]);
    final rawAddons = List<Map<String, dynamic>>.from(item['selected_addons'] ?? []);

    final existingIdx = rawAddons.indexWhere((a) => (a['option_id'] ?? a['id']) == optionId);
    if (existingIdx >= 0) {
      final currentQty = (rawAddons[existingIdx]['qty'] ?? 1) as int;
      if (currentQty <= 1) {
        rawAddons.removeAt(existingIdx);
      } else {
        rawAddons[existingIdx] = {
          ...rawAddons[existingIdx],
          'qty': currentQty - 1,
        };
      }
    }

    item['selected_addons'] = rawAddons;
    cartItems[itemIndex] = item;
  }

  int getAddonQtyForItem(int itemIndex, String optionId) {
    if (itemIndex < 0 || itemIndex >= cartItems.length) return 0;
    final rawAddons = (cartItems[itemIndex]['selected_addons'] as List?) ?? [];
    for (final a in rawAddons) {
      if ((a['option_id'] ?? a['id']) == optionId) {
        return (a['qty'] as num?)?.toInt() ?? 1;
      }
    }
    return 0;
  }

  List<SelectedAddon> getItemAddons(int itemIndex) {
    if (itemIndex < 0 || itemIndex >= cartItems.length) return [];
    final rawAddons = (cartItems[itemIndex]['selected_addons'] as List?) ?? [];
    return rawAddons.map((a) => SelectedAddon.fromJson(Map<String, dynamic>.from(a))).toList();
  }

  double getItemAddonsUnitTotal(Map item) {
    final rawAddons = (item['selected_addons'] as List?) ?? [];
    double total = 0.0;
    for (final a in rawAddons) {
      final price = (a['price'] as num?)?.toDouble() ?? 0.0;
      final qty = (a['qty'] as num?)?.toInt() ?? 1;
      total += price * qty;
    }
    return total;
  }

  double getItemSubtotal(Map item) {
    final basePrice = item['price'] is num
        ? (item['price'] as num).toDouble()
        : double.tryParse(item['price']?.toString() ?? '0') ?? 0.0;
    final addonsUnit = getItemAddonsUnitTotal(item);
    final qty = (item['qty'] as num?)?.toInt() ?? 1;
    return (basePrice + addonsUnit) * qty;
  }

  void clear() => cartItems.clear();

  double get totalPrice => cartItems.fold(0, (sum, item) => sum + getItemSubtotal(item));

  double get taxAmount => totalPrice * taxRate;

  double get effectiveDeliveryFee => cartItems.isEmpty ? 0.0 : deliveryFee;

  double get grandTotal => totalPrice + effectiveDeliveryFee + taxAmount;

  int get totalItems => cartItems.fold(0, (sum, item) => sum + ((item['qty'] as num?)?.toInt() ?? 1));
}