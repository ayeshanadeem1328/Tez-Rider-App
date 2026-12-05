import 'package:flutter/material.dart';
import 'package:flutter_application_1/models/product_model.dart';
import 'package:flutter_application_1/services/complementary_matcher.dart';
import 'package:flutter_application_1/services/delivery_pricing_service.dart';
import 'package:flutter_application_1/widgets/checkout/available_coupons_list.dart';
import 'package:flutter_application_1/widgets/checkout/delivery_options_card.dart';
import 'package:flutter_test/flutter_test.dart';

const cfg = DeliveryPricingConfig(baseFare: 0, ratePerKm: 20, minimumFare: 100, expressSurcharge: 90, fromServer: true);

/// Road distance matrix: stores 0..n-1, customer last.
DistanceMatrix road(List<List<double>> km) => DistanceMatrix(km, road: true);

ProductModel prod(String id, String name, String cat, {String vendor = 'v1', bool rx = false, bool available = true}) =>
    ProductModel(
      id: id,
      vendorId: vendor,
      category: cat,
      name: name,
      description: '',
      price: 100,
      imageUrl: '',
      isAvailable: available,
      requiresPrescription: rx,
    );

void main() {
  group('per-km pricing', () {
    test('charge = route km × admin rate, never below the minimum', () {
      expect(cfg.fare(10), 200); // 10 km × 20
      expect(cfg.fare(2), 100); // minimum
      const withBase = DeliveryPricingConfig(baseFare: 50, ratePerKm: 20, minimumFare: 0, expressSurcharge: 0);
      expect(withBase.fare(10), 250);
    });

    test('server values are used; missing rate falls back to existing defaults (flagged)', () {
      final c = DeliveryPricingConfig.fromJson({'rate_per_km': '25', 'base_fare': '0', 'minimum_fare': '80'});
      expect(c.ratePerKm, 25);
      expect(c.fromServer, isTrue);
      final d = DeliveryPricingConfig.fromJson({'rate_per_km': null});
      expect(d.fromServer, isFalse);
      expect(d.ratePerKm, DeliveryPricingConfig.existingDefaults.ratePerKm);
    });
  });

  group('one rider vs two riders', () {
    // Two stores in opposite directions, 10 km from the customer, 20 km apart.
    final opposite = road([
      [0, 20, 10],
      [20, 0, 10],
      [10, 10, 0],
    ]);
    // Two stores next to each other, 10 km from the customer.
    final together = road([
      [0, 1, 10],
      [1, 0, 10],
      [10, 10, 0],
    ]);

    test('one rider: combined route through both stores', () {
      final one = DeliveryPricingService.planOneRider(2, opposite, cfg);
      expect(one.riders, 1);
      expect(one.totalKm, 30); // store → store (20) → customer (10)
      expect(one.totalFee, 600);
    });

    test('two riders: each charged for their own route only, no extra fee', () {
      final two = DeliveryPricingService.planTwoRiders(2, opposite, cfg)!;
      expect(two.riders, 2);
      expect(two.legs.map((l) => l.km), [10, 10]);
      expect(two.totalFee, 400); // 200 + 200
    });

    test('two riders are recommended only when actually cheaper', () {
      final one = DeliveryPricingService.planOneRider(2, opposite, cfg);
      final two = DeliveryPricingService.planTwoRiders(2, opposite, cfg)!;
      expect(deliveryRecommendation(one, two), contains('PKR 200'));
      expect(deliveryRecommendation(one, two), contains('two nearby riders'));

      final one2 = DeliveryPricingService.planOneRider(2, together, cfg); // 11 km → 220
      final two2 = DeliveryPricingService.planTwoRiders(2, together, cfg)!; // 200 + 200
      expect(one2.totalFee, lessThan(two2.totalFee));
      expect(deliveryRecommendation(one2, two2), startsWith('One rider is the more economical'));
    });

    Widget card(DistanceMatrix m, {bool two = false, int? riders, ValueChanged<bool>? onSelect}) => MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DeliveryOptionsCard(
                pricing: cfg,
                onePlan: DeliveryPricingService.planOneRider(2, m, cfg),
                twoPlan: DeliveryPricingService.planTwoRiders(2, m, cfg),
                storeNames: const ['Store A', 'Store B'],
                roadDistances: true,
                useTwoRiders: two,
                onSelectTwoRiders: onSelect ?? (_) {},
                loading: false,
                ridersAvailable: riders,
                notice: null,
                green: Colors.green,
              ),
            ),
          ),
        );

    testWidgets('2 stores far apart: suggests 2 riders with the saving and switches', (tester) async {
      bool? picked;
      await tester.pumpWidget(card(opposite, onSelect: (v) => picked = v));
      expect(find.text('Save PKR 200 with 2 riders'), findsOneWidget);
      await tester.tap(find.text('Switch to 2 riders'));
      expect(picked, isTrue);
    });

    testWidgets('no 2-rider suggestion when one rider is cheaper, already chosen, or riders are short',
        (tester) async {
      await tester.pumpWidget(card(together));
      expect(find.text('Switch to 2 riders'), findsNothing);
      await tester.pumpWidget(card(opposite, two: true));
      expect(find.text('Switch to 2 riders'), findsNothing);
      await tester.pumpWidget(card(opposite, riders: 1));
      expect(find.text('Switch to 2 riders'), findsNothing);
    });

    test('single store: no two-rider option', () {
      expect(DeliveryPricingService.planTwoRiders(1, road([[0, 5], [5, 0]]), cfg), isNull);
    });

    test('best store order for one rider (3 stores)', () {
      // customer index 3; visiting 2 → 0 → 1 → customer is shortest
      final m = road([
        [0, 2, 3, 2],
        [2, 0, 5, 1],
        [3, 5, 0, 9],
        [2, 1, 9, 0],
      ]);
      final leg = DeliveryPricingService.planOneRider(3, m, cfg).legs.first;
      expect(leg.stores, [2, 0, 1]);
      expect(leg.km, 6);
    });
  });

  group('coupon eligibility (display)', () {
    test('locked, first-order, minimum and eligible states', () {
      expect(CouponEligibility.of({'unlocked': false, 'required_orders': 2}, subtotal: 999, orderCount: 1).canApply, isFalse);
      expect(CouponEligibility.of({'first_order_only': true}, subtotal: 999, orderCount: 3).status, 'First order only');
      expect(CouponEligibility.of({'minimum_order_amount': 600}, subtotal: 450, orderCount: 0).status, 'Add PKR 150 more to use');
      expect(CouponEligibility.of({'minimum_order_amount': 300}, subtotal: 450, orderCount: 0).canApply, isTrue);
      expect(
          CouponEligibility.of({'expires_at': '2000-01-01T00:00:00Z'}, subtotal: 450, orderCount: 0).status, 'Expired');
    });
    test('discount labels', () {
      expect(CouponEligibility.discountLabel({'discount_type': 'percentage', 'discount_value': 15, 'maximum_discount_amount': 300}),
          '15% OFF (up to PKR 300)');
      expect(CouponEligibility.discountLabel({'discount_type': 'fixed', 'discount_value': 50}), 'PKR 50 OFF');
      expect(CouponEligibility.discountLabel({'discount_type': 'free_delivery'}), 'Free delivery');
    });
  });

  group('complementary items', () {
    test('food main → drinks, sides and desserts from the same restaurant only', () {
      final main = prod('1', 'Zinger Burger', 'Food');
      final picks = ComplementaryMatcher.pick(main, [
        main,
        prod('2', 'French Fries', 'Food'),
        prod('3', 'Pepsi 500ml', 'Food'),
        prod('4', 'Chocolate Brownie', 'Food'),
        prod('5', 'Coca Cola', 'Food', vendor: 'other'), // other restaurant
        prod('6', 'T-shirt', 'Shopping'), // unrelated category
        prod('7', 'Mango Juice', 'Food', available: false),
      ]).map((p) => p.id).toList();
      expect(picks, containsAll(['2', '3', '4']));
      expect(picks, isNot(contains('1')));
      expect(picks, isNot(contains('5')));
      expect(picks, isNot(contains('6')));
      expect(picks, isNot(contains('7')));
    });

    test('clothing → accessories first', () {
      final main = prod('1', 'Printed T-shirt', 'Thrift');
      final picks = ComplementaryMatcher.pick(main, [
        prod('2', 'Leather Belt', 'Thrift'),
        prod('3', 'Denim Jeans', 'Thrift'),
        prod('4', 'Burger', 'Food'),
      ]).map((p) => p.id).toList();
      expect(picks.first, '2');
      expect(picks, contains('3'));
      expect(picks, isNot(contains('4')));
    });

    test('electronics device → compatible accessories, not other devices', () {
      final main = prod('1', 'Dell laptop', 'Electronics');
      final picks = ComplementaryMatcher.pick(main, [
        prod('2', 'Wireless Mouse', 'Electronics'),
        prod('3', 'Laptop Charger 65W', 'Electronics'),
        prod('4', 'Apple Watch', 'Electronics'),
      ]).map((p) => p.id).toList();
      expect(picks, containsAll(['2', '3']));
      expect(picks, isNot(contains('4')));
    });

    test('pharmacy never suggests prescription items', () {
      final main = prod('1', 'Panadol', 'Pharmacy');
      final picks = ComplementaryMatcher.pick(main, [
        prod('2', 'Bandages', 'Pharmacy'),
        prod('3', 'Antibiotic', 'Pharmacy', rx: true),
      ]).map((p) => p.id).toList();
      expect(picks, ['2']);
    });

    test('no relevant items → empty (nothing forced in)', () {
      expect(ComplementaryMatcher.pick(prod('1', 'Gift box', 'Gifts'), [prod('2', 'Burger', 'Food')]), isEmpty);
      expect(ComplementaryMatcher.pick(prod('1', 'Thing', 'Unknown'), [prod('2', 'Thing 2', 'Unknown')]), isEmpty);
    });
  });
}
