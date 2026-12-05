import 'package:flutter_application_1/services/product_mixer.dart';
import 'package:flutter_application_1/widgets/customer/customer_home_sections.dart';
import 'package:flutter_test/flutter_test.dart';

typedef P = ({String id, String cat});

List<P> make(String cat, int n) => [for (var i = 0; i < n; i++) (id: '$cat$i', cat: cat)];

void main() {
  test('All opens with food and clothing alternating, then every category appears', () {
    final items = [
      ...make('Food', 10), // food-heavy feed from the database
      ...make('Thrift', 3),
      ...make('Preloved', 2),
      ...make('Electronics', 2),
      ...make('Gifts', 1),
      ...make('Pharmacy', 1),
    ];
    final out = ProductMixer.mix(items, (p) => p.cat);
    expect(out.length, items.length); // nothing added or dropped
    expect(out.toSet().length, items.length);
    final first8 = out.take(8).map((p) => p.cat).toList();
    expect(first8.where((c) => c == 'Food').length, 4);
    expect(first8.where(ProductMixer.isFashion).length, 4);
    expect(first8.contains('Thrift') && first8.contains('Preloved'), isTrue);
    // Other categories show up early, not after all 10 food items.
    final firstTwelve = out.take(13).map((p) => p.cat).toSet();
    expect(firstTwelve, containsAll(['Electronics', 'Gifts', 'Pharmacy']));
  });

  test('each category keeps its incoming order (e.g. nearest store first)', () {
    final out = ProductMixer.mix([...make('Food', 4), ...make('Thrift', 4)], (p) => p.cat);
    expect(out.where((p) => p.cat == 'Food').map((p) => p.id).toList(), ['Food0', 'Food1', 'Food2', 'Food3']);
  });

  test('no clothing: no lead block, still round-robin across categories', () {
    final out = ProductMixer.mix([...make('Food', 3), ...make('Grocery', 3)], (p) => p.cat);
    expect(out.map((p) => p.cat).take(4).toList(), ['Food', 'Grocery', 'Food', 'Grocery']);
  });

  test('single category is returned unchanged', () {
    final items = make('Food', 3);
    expect(ProductMixer.mix(items, (p) => p.cat), items);
  });

  test('card picture stays compact and grows a little with width', () {
    expect(productTileImageHeight(156), 112);
    expect(productTileHeightFor(156), kProductTileHeight);
    expect(productTileImageHeight(240), greaterThan(170)); // wide cell: no thin strip
    expect(productTileImageHeight(1000), 200); // capped
    expect(productGridRowHeight(324), productTileHeightFor(156));
  });
}
