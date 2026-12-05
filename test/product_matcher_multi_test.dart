import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/product_model.dart';
import 'package:flutter_application_1/services/product_matcher.dart';
import 'package:flutter_application_1/services/voice_reply_language.dart';

ProductModel _p(String id, String name, String category) => ProductModel(
      id: id,
      vendorId: 'v1',
      category: category,
      name: name,
      description: '',
      price: 100,
      imageUrl: '',
    );

void main() {
  final products = [
    _p('1', 'Chicken Biryani', 'Food'),
    _p('2', 'Coca Cola 500ml', 'Food'),
    _p('3', 'Zinger Burger', 'Food'),
    _p('4', 'Fish and Chips', 'Food'),
    _p('5', 'Panadol', 'Pharmacy'),
    _p('6', 'Fresh Milk', 'Grocery'),
  ];
  const categories = ['Food', 'Pharmacy', 'Grocery', 'Ice Cream'];

  String? top(String piece) {
    final r = ProductMatcher.match(piece, products, categoryNames: categories);
    return r.products.isEmpty ? null : r.products.first.name;
  }

  test('splits two items joined by aur / and / or / comma', () {
    expect(ProductMatcher.splitItems('mujhe biryani aur coca cola order karna hai').length, 2);
    expect(ProductMatcher.splitItems('biryani or burger chahiye').length, 2);
    expect(ProductMatcher.splitItems('2 burgers, panadol and milk').length, 3);
    expect(ProductMatcher.splitItems('بریانی اور دودھ').length, 2);
  });

  test('single item stays one piece', () {
    expect(ProductMatcher.splitItems('mujhe biryani chahiye').length, 1);
  });

  test('each piece finds its own product', () {
    final pieces = ProductMatcher.splitItems('mujhe biryani aur coca cola order karna hai');
    expect(pieces.map(top).toList(), ['Chicken Biryani', 'Coca Cola 500ml']);
  });

  test('ordering words and quantities no longer block a match', () {
    expect(top('2 zinger burger order karna hai'), 'Zinger Burger');
    expect(top('do panadol chahiye'), 'Panadol');
  });

  test('quantity per piece', () {
    expect(ProductMatcher.quantityOf('2 biryani'), 2);
    expect(ProductMatcher.quantityOf('do burger'), 2);
    expect(ProductMatcher.quantityOf('three coke'), 3);
    expect(ProductMatcher.quantityOf('coke order kar do'), 1);
  });

  test('a product named with "and" still matches whole', () {
    final r = ProductMatcher.match('fish and chips', products, categoryNames: categories);
    expect(r.isExact, isTrue);
    expect(r.products.first.name, 'Fish and Chips');
  });

  test('multi-item replies have Urdu versions', () {
    expect(
      VoiceReplyLanguage.toUrdu('Added 2 Chicken Biryani, 1 Coca Cola 500ml to your cart. Say "go to checkout" when you are ready.'),
      contains('کارٹ میں ڈال دیے گئے'),
    );
    expect(
      VoiceReplyLanguage.toUrdu('Added 1 Panadol to your cart. pizza is not available right now. Say "go to checkout" when you are ready.'),
      contains('pizza ابھی دستیاب نہیں'),
    );
    expect(VoiceReplyLanguage.toUrdu('Sorry, none of these are available right now: pizza, shake.'), contains('pizza, shake'));
  });
}
