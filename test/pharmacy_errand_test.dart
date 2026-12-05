import 'package:flutter_application_1/models/checkout_models.dart';
import 'package:flutter_application_1/models/personal_errand_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('medicine errand: a rider buys medicines like a shopping errand', () {
    final s = ErrandServiceType.byId('pharmacy');
    expect(s.category, 'Pharmacy');
    expect(s.isPharmacy, isTrue);
    expect(s.isShoppingLike, isTrue); // items list + budget + receipt
    expect(ErrandCategories.all, contains('Pharmacy'));
    expect(ErrandCategories.emoji('Pharmacy'), '💊');
    expect(ErrandServiceType.forCategory('Pharmacy').id, 'pharmacy');
  });

  test('checkout asks for the medicine declaration in every medicine category', () {
    for (final c in ['Pharmacy', 'Medicines', 'Medical Store', 'Pharma', 'Health & Care', 'Dawai']) {
      expect(CheckoutMath.isMedicineCategory(c), isTrue, reason: c);
    }
    for (final c in ['Food', 'Grocery', 'Thrift', 'Ice Cream']) {
      expect(CheckoutMath.isMedicineCategory(c), isFalse, reason: c);
    }
  });

  test('only pharmacy errands are treated as medicine errands', () {
    expect(ErrandStatuses.isPharmacy('Pharmacy'), isTrue);
    expect(ErrandStatuses.isPharmacy(' pharmacy '), isTrue);
    expect(ErrandStatuses.isPharmacy('Shopping'), isFalse);
    expect(ErrandStatuses.isPharmacy(null), isFalse);
    expect(ErrandServiceType.byId('market_shopping').isPharmacy, isFalse);
  });
}
