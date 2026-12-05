import 'package:flutter_application_1/models/product_model.dart';
import 'package:flutter_application_1/services/product_matcher.dart';
import 'package:flutter_application_1/services/voice_intents.dart';
import 'package:flutter_test/flutter_test.dart';

ProductModel p(String id, String name, String category,
        {String description = '', double price = 1000, bool available = true}) =>
    ProductModel(
      id: id,
      vendorId: 'v$id',
      category: category,
      name: name,
      description: description,
      price: price,
      imageUrl: 'https://x/storage/v1/object/$id.jpg',
      isAvailable: available,
    );

void main() {
  final products = [
    p('1', 'Hummus Cream', 'Food', description: 'Creamy chickpea dip'),
    p('2', 'Hummus Plate', 'Food'),
    p('3', 'Cord Set', 'Thrift', description: 'Two piece co-ord'),
    p('4', 'Linen Cord Set', 'Thrift'),
    p('5', 'Long Tail Frock', 'Thrift', description: 'Maroon long tail frock'),
    p('6', 'Short Frock', 'Thrift'),
    p('7', 'Long Tail Frock Black', 'Preloved'),
    p('8', 'Panadol', 'Pharmacy'),
    p('9', 'Cream Biscuit', 'Food'),
    p('10', 'Long Tail Frock Pink', 'Thrift', available: false),
    p('11', 'Cord Suit', 'Thrift'),
  ];
  const categories = ['Food', 'Grocery', 'Pharmacy', 'Thrift', 'Preloved', 'Personal Errands', 'Ice Cream'];

  List<String> names(ProductMatchResult r) => r.products.map((e) => e.name).toList();

  group('ProductMatcher — accuracy', () {
    test('Hummus Cream finds Hummus Cream first, never Cream Biscuit', () {
      final r = ProductMatcher.match('hummus cream', products, categoryNames: categories);
      expect(r.isExact, isTrue);
      expect(names(r).first, 'Hummus Cream');
      expect(names(r), isNot(contains('Cream Biscuit')));
      expect(names(r), isNot(contains('Hummus Plate')));
    });

    test('Cord Set and the misheard "CRD set" find cord sets, not a cord suit', () {
      for (final q in ['cord set', 'crd set', 'cord sets', 'Coord set']) {
        final r = ProductMatcher.match(q, products, categoryNames: categories);
        expect(r.isExact, isTrue, reason: q);
        expect(names(r).toSet(), {'Cord Set', 'Linen Cord Set'}, reason: q);
      }
    });

    test('Long Tail Frock shows every available long tail frock, not other frocks', () {
      final r = ProductMatcher.match('long tail frocks', products, categoryNames: categories);
      expect(names(r).toSet(), {'Long Tail Frock', 'Long Tail Frock Black'});
      expect(names(r), isNot(contains('Short Frock')));
      expect(names(r), isNot(contains('Long Tail Frock Pink')), reason: 'unavailable');
    });

    test('"long tail dresses" is understood as long tail frocks', () {
      final r = ProductMatcher.match('I want to see long tail dresses', products, categoryNames: categories);
      expect(names(r).toSet(), {'Long Tail Frock', 'Long Tail Frock Black'});
    });

    test('slightly wrong pronunciation still finds the product', () {
      expect(names(ProductMatcher.match('humus cream', products)).first, 'Hummus Cream');
      expect(names(ProductMatcher.match('panadoll', products)), ['Panadol']);
    });

    test('a category word restricts results to that category', () {
      final r = ProductMatcher.match('preloved long tail frock', products, categoryNames: categories);
      expect(names(r), ['Long Tail Frock Black']);
    });

    test('naming only a category is a category request, not a product', () {
      final r = ProductMatcher.match('pharmacy', products, categoryNames: categories);
      expect(r.category, 'Pharmacy');
      expect(r.isEmpty, isTrue);
    });

    test('unrelated products are never returned', () {
      expect(ProductMatcher.match('laptop charger', products).isEmpty, isTrue);
      expect(ProductMatcher.match('frock', products).products.every((x) => x.name.contains('Frock')), isTrue);
    });

    test('no exact match → only genuinely related alternatives, flagged as not exact', () {
      final r = ProductMatcher.match('long tail frock red', products);
      expect(r.isExact, isFalse);
      expect(names(r).toSet(), {'Long Tail Frock', 'Long Tail Frock Black'});
    });

    test('browsing context ranks the current category first', () {
      final r = ProductMatcher.match('long tail frock', products, preferredCategory: 'Preloved');
      expect(names(r).first, 'Long Tail Frock Black');
    });
  });

  group('VoiceIntentParser', () {
    VoiceIntent parse(String s) => VoiceIntentParser.parse(s, categoryNames: categories);

    test('product requests in English and Roman Urdu', () {
      for (final s in [
        'Mujhe long tail frock dikhao',
        'Long tail frock show karo',
        'show me long tail frocks',
      ]) {
        final i = parse(s);
        expect(i.type, VoiceIntentType.productSearch, reason: s);
        expect(i.query, 'long tail frock', reason: s);
      }
      expect(parse('Cord set available hai?').query, 'cord set');
      expect(parse('Show me Hummus Cream').query, 'hummus cream');
    });

    test('categories', () {
      expect(parse('Show me all categories').type, VoiceIntentType.showCategories);
      expect(parse('What categories are available?').type, VoiceIntentType.showCategories);
      expect(parse('Meri sari categories dikhao').type, VoiceIntentType.showCategories);
      final food = parse('Mujhe food category open karke do');
      expect(food.type, VoiceIntentType.openCategory);
      expect(food.category, 'Food');
      expect(parse('Open Pharmacy').category, 'Pharmacy');
      expect(parse('dawai dikhao').category, 'Pharmacy');
    });

    test('screens are never mistaken for products', () {
      expect(parse('Show me my cart').type, VoiceIntentType.cart);
      expect(parse('Show me my previous orders').type, VoiceIntentType.orders);
      expect(parse('Open my profile').type, VoiceIntentType.profile);
      expect(parse('Show me personal services').type, VoiceIntentType.personalServices);
      expect(parse('Checkout tak le chalo').type, VoiceIntentType.checkout);
    });

    test('"how do I …" questions are explained, not executed', () {
      expect(parse('How can I place an order?').topic, 'order');
      expect(parse('How do I order this product?').type, VoiceIntentType.howTo);
      expect(parse('How can I go to checkout?').topic, 'checkout');
      expect(parse('How do I track my order?').topic, 'track');
      expect(parse('How can I add something to my cart?').topic, 'cart');
      expect(parse('order kaise karte hain').type, VoiceIntentType.howTo);
    });

    test('choosing from shown results', () {
      expect(parse('second one').type, VoiceIntentType.chooseResult);
      expect(parse('doosra wala').position, 2);
      expect(parse('the last one').position, -1);
      expect(parse('show me second hand frocks').type, isNot(VoiceIntentType.chooseResult));
    });

    test('guides cover the whole flow and promise confirmation before placing', () {
      final steps = VoiceIntentParser.guideSteps('order').join(' ').toLowerCase();
      expect(steps, contains('cart'));
      expect(steps, contains('checkout'));
      expect(steps, contains('cash on delivery'));
      expect(steps, contains('confirm'));
    });
  });

  group('VoiceContext', () {
    test('a single result becomes the focused product for "add this"', () {
      VoiceContext.showResults([products.first], category: 'Food');
      expect(VoiceContext.focusedProduct?.name, 'Hummus Cream');
      expect(VoiceContext.activeCategory, 'Food');
      expect(VoiceContext.fresh, isTrue);
      VoiceContext.clear();
      expect(VoiceContext.fresh, isFalse);
    });
  });
}
