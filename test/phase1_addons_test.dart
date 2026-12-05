import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:flutter_application_1/controllers/cart_controller.dart';
import 'package:flutter_application_1/models/addon_model.dart';

void main() {
  group('Phase 1: Cart Addons & Live Calculation Tests', () {
    late CartController cart;

    setUp(() {
      Get.testMode = true;
      cart = CartController();
    });

    test('Adding item with addons correctly computes unit price and subtotal', () {
      cart.addItem({
        'name': 'Chicken Biryani Special',
        'price': 450.0,
        'vendor_id': '10',
        'product_id': '101',
      });

      expect(cart.cartItems.length, 1);
      expect(cart.totalPrice, 450.0);

      // Add Raita (PKR 50) and Cold Drink (PKR 100)
      final raita = AddonOption(id: 'opt_raita', groupId: 'grp_sides', name: 'Zeera Raita', price: 50.0);
      final drink = AddonOption(id: 'opt_coke', groupId: 'grp_drinks', name: 'Cold Drink 500ml', price: 100.0);

      cart.addAddonToItem(0, raita, 'Sides');
      cart.addAddonToItem(0, drink, 'Beverages');

      // Unit price = 450 + 50 + 100 = 600. Qty = 1 -> Subtotal = 600.
      expect(cart.getItemAddonsUnitTotal(cart.cartItems[0]), 150.0);
      expect(cart.getItemSubtotal(cart.cartItems[0]), 600.0);
      expect(cart.totalPrice, 600.0);

      // Taxes & fees = 5% of 600 = 30.0. Delivery fee = 150.0.
      expect(cart.taxAmount, 30.0);
      expect(cart.effectiveDeliveryFee, 150.0);
      expect(cart.grandTotal, 780.0);
    });

    test('Addon quantity stepper increments and decrements correctly', () {
      cart.addItem({
        'name': 'Beef Biryani',
        'price': 500.0,
        'vendor_id': '10',
        'product_id': '102',
      });

      final salad = AddonOption(id: 'opt_salad', groupId: 'grp_sides', name: 'Fresh Salad', price: 40.0);

      // Add salad once
      cart.addAddonToItem(0, salad, 'Sides');
      expect(cart.getAddonQtyForItem(0, 'opt_salad'), 1);
      expect(cart.totalPrice, 540.0);

      // Increment salad to 2
      cart.addAddonToItem(0, salad, 'Sides');
      expect(cart.getAddonQtyForItem(0, 'opt_salad'), 2);
      expect(cart.totalPrice, 580.0); // 500 + (40 * 2)

      // Decrement salad back to 1
      cart.removeAddonFromItem(0, 'opt_salad');
      expect(cart.getAddonQtyForItem(0, 'opt_salad'), 1);
      expect(cart.totalPrice, 540.0);

      // Decrement salad to 0 (removes addon)
      cart.removeAddonFromItem(0, 'opt_salad');
      expect(cart.getAddonQtyForItem(0, 'opt_salad'), 0);
      expect(cart.totalPrice, 500.0);
    });

    test('Changing main item quantity scales attached addons sensibly', () {
      cart.addItem({
        'name': 'Chicken Pulao',
        'price': 400.0,
        'vendor_id': '10',
        'product_id': '103',
      });

      final raita = AddonOption(id: 'opt_raita', groupId: 'grp_sides', name: 'Raita', price: 50.0);
      cart.addAddonToItem(0, raita, 'Sides');

      // 1 item: (400 + 50) * 1 = 450
      expect(cart.totalPrice, 450.0);

      // Increment main item quantity to 2
      cart.incrementQty(cart.cartItems[0]);
      // 2 items: (400 + 50) * 2 = 900
      expect(cart.cartItems[0]['qty'], 2);
      expect(cart.totalPrice, 900.0);
    });

    test('Removing main item cleans up its addons from the cart', () {
      cart.addItem({
        'name': 'Mutton Karahi',
        'price': 1200.0,
        'vendor_id': '10',
        'product_id': '104',
      });

      final naan = AddonOption(id: 'opt_naan', groupId: 'grp_bread', name: 'Rogni Naan', price: 60.0);
      cart.addAddonToItem(0, naan, 'Breads');

      expect(cart.cartItems.length, 1);
      expect(cart.totalPrice, 1260.0);

      cart.removeItem(cart.cartItems[0]);
      expect(cart.cartItems.isEmpty, true);
      expect(cart.totalPrice, 0.0);
      expect(cart.effectiveDeliveryFee, 0.0);
      expect(cart.grandTotal, 0.0);
    });

    test('Selected addons JSON serialization produces historical snapshot', () {
      final addon = SelectedAddon(
        optionId: '101',
        groupId: '5',
        groupName: 'Beverages',
        name: 'Cold Drink 500ml',
        price: 80.0,
        qty: 2,
      );

      final json = addon.toJson();
      expect(json['option_id'], '101');
      expect(json['group_id'], '5');
      expect(json['group_name'], 'Beverages');
      expect(json['name'], 'Cold Drink 500ml');
      expect(json['price'], 80.0);
      expect(json['qty'], 2);

      final deserialized = SelectedAddon.fromJson(json);
      expect(deserialized.name, addon.name);
      expect(deserialized.price, addon.price);
      expect(deserialized.qty, addon.qty);
    });
  });
}
