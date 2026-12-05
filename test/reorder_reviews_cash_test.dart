import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/app_translations.dart';
import 'package:flutter_application_1/services/product_review_service.dart';
import 'package:flutter_application_1/services/reorder_service.dart';
import 'package:flutter_application_1/widgets/rider/cash_change_banner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  group('Order again', () {
    test('a past line becomes a cart line at today\'s price', () {
      final line = ReorderService.cartLineFrom({
        'product': {'id': 7, 'name': 'Zinger Burger', 'price': 650, 'vendor_id': 3, 'is_available': true},
        'quantity': 2,
        'selected_addons': [
          {'option_id': 'a1', 'name': 'Cheese', 'price': 50, 'qty': 1},
        ],
        'selected_size': 'Large',
      });
      expect(line, isNotNull);
      expect(line!['product_id'], 7);
      expect(line['price'], 650.0);
      expect(line['qty'], 2);
      expect(line['vendor_id'], '3');
      expect(line['selected_size'], 'Large');
      expect(line.containsKey('selected_color'), isFalse);
      expect((line['selected_addons'] as List).length, 1);
    });

    test('products no longer sold are skipped', () {
      expect(
        ReorderService.cartLineFrom({
          'product': {'id': 1, 'name': 'Old item', 'price': 100, 'is_available': false},
          'quantity': 1,
        }),
        isNull,
      );
      expect(ReorderService.cartLineFrom({'quantity': 1}), isNull);
    });
  });

  group('Cash on delivery change', () {
    test('change is the note minus the order amount', () {
      expect(CashChangeBanner.changeFor({'amount': 1350, 'cash_change_for': 5000}), 3650);
    });

    test('no change when the note is missing or not bigger', () {
      expect(CashChangeBanner.changeFor({'amount': 1350}), isNull);
      expect(CashChangeBanner.changeFor({'amount': 1350, 'cash_change_for': 1350}), isNull);
    });

    testWidgets('rider sees amount to collect and change to bring', (tester) async {
      await tester.pumpWidget(GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('en', 'US'),
        home: const Scaffold(
          body: CashChangeBanner(order: {'amount': 1350, 'cash_change_for': 5000}),
        ),
      ));
      expect(find.text('Collect PKR 1350 in cash'), findsOneWidget);
      expect(find.text('Customer will pay with PKR 5000: bring PKR 3650 change'), findsOneWidget);
    });
  });

  group('Product reviews', () {
    test('review rows are read safely', () {
      final r = ProductReview.fromJson({
        'id': 4,
        'rating': 5,
        'comment': '  Very fresh  ',
        'created_at': '2026-12-01T10:00:00Z',
        'reviewer_name': 'Ayesha',
        'is_mine': true,
      });
      expect(r.rating, 5);
      expect(r.comment, 'Very fresh');
      expect(r.isMine, isTrue);
      expect(ProductReview.fromJson({'id': 1, 'rating': 3, 'comment': '   '}).comment, isNull);
    });

    test('summary defaults to no reviews', () {
      final s = ProductReviewSummary.fromJson({'average': 4.5, 'count': 2, 'can_review': true});
      expect(s.average, 4.5);
      expect(s.count, 2);
      expect(s.canReview, isTrue);
      expect(const ProductReviewSummary().count, 0);
    });
  });
}
