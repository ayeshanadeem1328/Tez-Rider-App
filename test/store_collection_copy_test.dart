import 'package:flutter_application_1/core/store_collection_copy.dart';
import 'package:flutter_application_1/services/category_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Same shape as rows loaded from Supabase `categories` (is_food flag).
  const cats = [
    ShopCategory('Food', isFood: true),
    ShopCategory('Fashion'),
    ShopCategory('Electronics'),
    ShopCategory('Pharmacy'),
    ShopCategory('Mart'),
    ShopCategory('Gifts'),
    ShopCategory('Flowers'),
    ShopCategory('Ice Cream'),
    ShopCategory('Grocery'),
  ];

  List<String> labels(StoreCollectionCopy c) => [
        c.allTitle,
        c.lowTitle,
        c.highTitle,
        c.allSubtitle(4, 1200),
        c.lowSubtitle(1200),
        c.highSubtitle(3000),
        c.allItemsHeader,
        c.searchHint('Store'),
        c.emptyTitle,
      ];

  test('Food stores get the food collections', () {
    final c = StoreCollectionCopy.forCategories(['Food', 'Food'], cats);
    expect(c.isFood, isTrue);
    expect([c.allTitle, c.lowTitle, c.highTitle], ['Main Menu', 'Express Picks', 'Chef\'s Specials']);
    expect(c.lowSubtitle(250), 'Quick prep · Starting Rs. 250');
  });

  for (final cat in ['Fashion', 'Electronics', 'Pharmacy', 'Mart', 'Gifts', 'Flowers', 'Ice Cream', 'Grocery']) {
    test('$cat stores never show food labels', () {
      final c = StoreCollectionCopy.forCategories([cat], cats);
      expect(c.isFood, isFalse);
      final text = labels(c).join(' | ').toLowerCase();
      for (final w in ['express', 'chef', 'quick prep', 'fresh items', 'menu', 'signature']) {
        expect(text.contains(w), isFalse, reason: '"$w" leaked into $cat');
      }
      expect([c.allTitle, c.lowTitle, c.highTitle], ['All Items', 'Best Value', 'Premium Picks']);
    });
  }

  test('future / unknown categories do not inherit food labels', () {
    expect(StoreCollectionCopy.forCategories(['Toys'], cats).isFood, isFalse);
    expect(StoreCollectionCopy.forCategories([''], cats).isFood, isFalse);
  });

  test('mixed food + non-food store stays neutral', () {
    expect(StoreCollectionCopy.forCategories(['Food', 'Fashion'], cats).isFood, isFalse);
  });

  test('categories not loaded yet: neutral (no food flash)', () {
    expect(StoreCollectionCopy.forCategories(['Food'], null).isFood, isFalse);
  });

  test('is_food is read from Supabase rows, with a safe default before migration', () {
    expect(CategoryService.isFoodRow({'name': 'Fashion', 'is_food': true}), isTrue); // admin opted in
    expect(CategoryService.isFoodRow({'name': 'Food', 'is_food': false}), isFalse); // admin opted out
    expect(CategoryService.isFoodRow({'name': 'Food'}), isTrue); // column not migrated yet
    expect(CategoryService.isFoodRow({'name': 'Electronics'}), isFalse);
    expect(CategoryService.isFoodCategory(' food ', cats), isTrue);
  });
}
