import 'package:flutter_application_1/models/checkout_models.dart';
import 'package:flutter_application_1/services/delivery_pricing_service.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> item(String vendor, double price, {int qty = 1, List addons = const []}) =>
    {'vendor_id': vendor, 'product_id': '$vendor-$price', 'price': price, 'qty': qty, 'selected_addons': addons};

void main() {
  test('groups cart items by vendor', () {
    final g = CheckoutMath.groupByVendor([item('a', 100), item('b', 50), item('a', 20)]);
    expect(g.keys, ['a', 'b']);
    expect(g['a']!.length, 2);
  });

  test('subtotal includes add-ons × quantity', () {
    final s = CheckoutMath.itemsSubtotal([
      item('a', 100, qty: 2, addons: [
        {'price': 30, 'qty': 1}
      ]),
      item('a', 50),
    ]);
    expect(s, (100 + 30) * 2 + 50);
  });

  final groups = CheckoutMath.groupByVendor([item('a', 500), item('b', 300)]);
  const plan = DeliveryPlan([
    RiderLeg(stores: [1], km: 4, etaMinutes: 20, fee: 120),
    RiderLeg(stores: [0], km: 6, etaMinutes: 25, fee: 150),
  ]);

  test('two-rider plan splits stores per rider (plan indices → vendor ids)', () {
    final split = CheckoutMath.riderGroups(groups, plan, ['a', 'b']);
    expect(split.map((g) => g.keys.toList()).toList(), [
      ['b'],
      ['a'],
    ]);
    // one rider / no plan: everything in one order
    expect(CheckoutMath.riderGroups(groups, null, ['a', 'b']).length, 1);
  });

  test('bill allocation: own route each, extras once, totals match checkout', () {
    final split = CheckoutMath.riderGroups(groups, plan, ['a', 'b']);
    final shares = CheckoutMath.allocate(
      groups: split,
      plan: plan,
      selectedDeliveryFee: 270,
      speedFee: 90,
      serviceFee: 16,
      couponDiscount: 50,
      grandTotal: 800 + 270 + 90 + 16 - 50,
      minimumFare: 100,
    );
    expect(shares.length, 2);
    expect(shares[0].deliveryFee, 120 + 90); // rider 1 route + express once
    expect(shares[1].deliveryFee, 150);
    expect(shares[0].serviceFee, 16);
    expect(shares[1].serviceFee, 0);
    expect(shares[0].discount, 50);
    expect(shares.map((s) => s.routeKm), [4, 6]);
    final total = shares.fold(0.0, (s, x) => s + x.amount);
    expect(total, 800 + 270 + 90 + 16 - 50); // same as the checkout total
  });

  test('single order keeps the checkout total and the whole route', () {
    final shares = CheckoutMath.allocate(
      groups: [groups],
      plan: const DeliveryPlan([RiderLeg(stores: [0, 1], km: 9, etaMinutes: 40, fee: 200)]),
      selectedDeliveryFee: 200,
      speedFee: 0,
      serviceFee: 16,
      couponDiscount: 0,
      grandTotal: 1016,
      minimumFare: 100,
    );
    expect(shares.single.amount, 1016);
    expect(shares.single.routeKm, 9);
  });
}
