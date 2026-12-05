import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_application_1/services/category_service.dart';
import 'package:flutter_application_1/widgets/customer/customer_categories_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  testWidgets('Food in the category bar shows the bundled picture, not the fork-and-knife icon', (tester) async {
    await tester.pumpWidget(GetMaterialApp(
      home: Scaffold(
        body: CustomerCategoriesBar(
          categories: const [
            {'name': 'All', 'image_url': null},
            {'name': 'Food', 'image_url': null},
          ],
          selectedIndex: 1,
          onSelectIndex: (_) {},
          purple: Colors.green,
          cardSubColor: Colors.white,
          textColor: Colors.black,
          textSubColor: Colors.grey,
        ),
      ),
    ));
    // Let the asset load and decode.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();

    final assets = tester
        .widgetList<Image>(find.byType(Image))
        .map((i) => i.image)
        .whereType<ResizeImage>()
        .map((r) => r.imageProvider)
        .whereType<AssetImage>()
        .map((a) => a.assetName);
    expect(assets, contains('assets/images/category_food.webp'));
    expect(find.byIcon(Icons.restaurant_rounded), findsNothing);
  });

  test('categories with bundled pictures use them; others keep their icons', () {
    expect(CategoryService.localIconAsset('Thrift'), 'assets/images/category_thrift.jpg');
    expect(CategoryService.localIconAsset('Food'), 'assets/images/category_food.webp');
    expect(CategoryService.localIconAsset('Pharmacy'), 'assets/images/category_pharmacy.webp');
    expect(CategoryService.localIconAsset('Medicines'), 'assets/images/category_pharmacy.webp');
    for (final name in ['Preloved', 'Pre-loved', 'pre loved']) {
      expect(CategoryService.localIconAsset(name), 'assets/images/category_preloved.webp', reason: name);
    }
    for (final name in ['Ice Cream', 'Ice-Cream', 'IceCream']) {
      expect(CategoryService.localIconAsset(name), 'assets/images/category_icecream.webp', reason: name);
    }
    expect(CategoryService.localIconAsset('Shopping'), 'assets/images/category_shopping.jpg');
    for (final name in ['Grocery', 'Groceries', 'Mart']) {
      expect(CategoryService.localIconAsset(name), 'assets/images/category_grocery.jpg', reason: name);
    }
    for (final name in ['Electronics', 'Electronic', 'Gadgets']) {
      expect(CategoryService.localIconAsset(name), 'assets/images/category_electronics.jpg', reason: name);
    }
    for (final name in ['Personal Errands', 'Errands']) {
      expect(CategoryService.localIconAsset(name), 'assets/images/category_errands.jpg', reason: name);
    }
    for (final other in ['All', 'Bakery']) {
      expect(CategoryService.localIconAsset(other), isNull, reason: other);
    }
  });

  test('bundled category pictures exist in the app', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final a in [
      'assets/images/category_food.webp',
      'assets/images/category_thrift.jpg',
      'assets/images/category_pharmacy.webp',
      'assets/images/category_preloved.webp',
      'assets/images/category_icecream.webp',
      'assets/images/category_shopping.jpg',
      'assets/images/category_grocery.jpg',
      'assets/images/category_electronics.jpg',
      'assets/images/category_errands.jpg',
    ]) {
      final data = await rootBundle.load(a);
      expect(data.lengthInBytes, greaterThan(1000), reason: a);
    }
  });
}
