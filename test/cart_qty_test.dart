import 'package:flutter_application_1/controllers/cart_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('adding with a quantity adds that many; without one adds a single item', () {
    final cart = CartController();
    cart.addItem({'name': 'Sweater', 'price': 1200, 'qty': 3});
    expect(cart.cartItems.single['qty'], 3);

    cart.addItem({'name': 'Sweater', 'price': 1200, 'qty': 2});
    expect(cart.cartItems.single['qty'], 5);

    cart.addItem({'name': 'Sweater', 'price': 1200});
    expect(cart.cartItems.single['qty'], 6);
  });

  test('a different size is a separate line with its own quantity', () {
    final cart = CartController();
    cart.addItem({'name': 'Sweater', 'price': 1200, 'selected_size': 'M', 'qty': 2});
    cart.addItem({'name': 'Sweater', 'price': 1200, 'selected_size': 'L', 'qty': 4});
    expect(cart.cartItems.length, 2);
    expect(cart.cartItems.map((e) => e['qty']), [2, 4]);
  });
}
