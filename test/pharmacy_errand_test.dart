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

  test('only pharmacy errands are treated as medicine errands', () {
    expect(ErrandStatuses.isPharmacy('Pharmacy'), isTrue);
    expect(ErrandStatuses.isPharmacy(' pharmacy '), isTrue);
    expect(ErrandStatuses.isPharmacy('Shopping'), isFalse);
    expect(ErrandStatuses.isPharmacy(null), isFalse);
    expect(ErrandServiceType.byId('market_shopping').isPharmacy, isFalse);
  });
}
