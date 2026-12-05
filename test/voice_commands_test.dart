import 'package:flutter_application_1/models/product_model.dart';
import 'package:flutter_application_1/services/product_matcher.dart';
import 'package:flutter_application_1/services/voice_intents.dart';
import 'package:flutter_test/flutter_test.dart';

ProductModel _p(String id, String name, String cat) =>
    ProductModel.fromJson({'id': id, 'vendor_id': '1', 'name': name, 'category': cat, 'price': 100});

/// What a spoken sentence finds, the same way the voice assistant does it.
List<String> _found(String said, List<ProductModel> products, List<String> cats) {
  final intent = VoiceIntentParser.parse(said, categoryNames: cats);
  expect(intent.type, VoiceIntentType.productSearch, reason: said);
  final q = intent.category == null ? intent.query! : '${intent.category} ${intent.query}';
  return ProductMatcher.match(q, products, categoryNames: cats).products.map((p) => p.name).toList();
}

void main() {
  final products = [
    _p('1', 'Face Mask (Pack of 50)', 'Pharmacy'),
    _p('2', 'Surgical Mask', 'Pharmacy'),
    _p('3', 'Chicken Biryani', 'Food'),
    _p('4', 'Panadol', 'Pharmacy'),
    _p('5', 'Zinger Burger', 'Food'),
  ];
  const cats = ['Food', 'Grocery', 'Pharmacy', 'Thrift', 'Preloved', 'Personal Errands', 'Ice Cream'];

  test('ordering products in Roman Urdu and English', () {
    for (final said in ['mask order karo', 'Mask order kar do', 'mask mangwao', 'order masks']) {
      expect(_found(said, products, cats), containsAll(['Surgical Mask', 'Face Mask (Pack of 50)']), reason: said);
    }
    expect(_found('biryani order karo mere liye', products, cats), ['Chicken Biryani']);
    expect(_found('chicken biryani order karo', products, cats), ['Chicken Biryani']);
    expect(_found('panadol chahiye', products, cats), ['Panadol']);
  });

  test('ordering products in Urdu script', () {
    expect(_found('ماسک آرڈر کرو', products, cats), contains('Surgical Mask'));
    expect(_found('مجھے ماسک چاہیے', products, cats), contains('Face Mask (Pack of 50)'));
    expect(_found('بریانی منگواؤ', products, cats), ['Chicken Biryani']);
  });

  test('named errands open the right personal service', () {
    final cases = {
      'documents bhejne hain': 'documents',
      'mujhe kisi ko gift bhejna hai': 'parcel',
      'darzi se kapre lane hain': 'tailor',
      'pick and drop chahiye': 'pick_drop',
    };
    cases.forEach((said, service) {
      final intent = VoiceIntentParser.parse(said, categoryNames: cats);
      expect(intent.type, VoiceIntentType.personalServices, reason: said);
      expect(intent.topic, service, reason: said);
    });
    final plain = VoiceIntentParser.parse('personal errand', categoryNames: cats);
    expect(plain.type, VoiceIntentType.personalServices);
    expect(plain.topic, isNull);
  });

  test('navigation commands still work', () {
    expect(VoiceIntentParser.parse('show my orders').type, VoiceIntentType.orders);
    expect(VoiceIntentParser.parse('cart kholo').type, VoiceIntentType.cart);
  });

  test('Urdu letters are spelled in Roman letters', () {
    expect(ProductMatcher.romanizeUrdu('ماسک'), 'mask');
    expect(ProductMatcher.hasUrduScript('ماسک'), isTrue);
    expect(ProductMatcher.hasUrduScript('mask'), isFalse);
  });
}
