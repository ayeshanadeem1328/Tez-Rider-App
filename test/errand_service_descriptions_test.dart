import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/personal_errand_model.dart';

void main() {
  group('Service-specific descriptions', () {
    const required = {
      'market_shopping': ('Shopping', 'market'),
      'tailor': ('Tailor', 'tailor'),
      'documents': ('Documents', 'document'),
      'store_pickup': ('Store Pickup', 'shop or outlet'),
      'personal_shopping': ('Shopping', 'on my behalf'),
      'custom': ('Other', 'personal task'),
    };

    required.forEach((id, expected) {
      test('$id has its own card summary and suggested description', () {
        final s = ErrandServiceType.byId(id);
        expect(s.id, id);
        expect(s.category, expected.$1);
        expect(s.defaultDescription.toLowerCase(), contains(expected.$2));
        expect(s.summary, isNotEmpty);
        expect(s.titleHint, startsWith('e.g.'));
      });
    });

    test('every service has a distinct description (none reuse the tailor text)', () {
      final tailor = ErrandServiceType.byId('tailor').defaultDescription;
      final descs = ErrandServiceType.all.map((s) => s.defaultDescription).toSet();
      final summaries = ErrandServiceType.all.map((s) => s.summary).toSet();
      expect(descs.length, ErrandServiceType.all.length);
      expect(summaries.length, ErrandServiceType.all.length);
      for (final s in ErrandServiceType.all.where((s) => s.id != 'tailor')) {
        expect(s.defaultDescription, isNot(tailor));
        expect(s.defaultDescription.toLowerCase(), isNot(contains('tailor')));
      }
    });

    test('every service maps to a category the backend already accepts', () {
      for (final s in ErrandServiceType.all) {
        expect(ErrandCategories.all, contains(s.category), reason: s.id);
      }
    });

    test('opening the form with a category pre-selects the matching service', () {
      expect(ErrandServiceType.forCategory('Tailor').id, 'tailor');
      expect(ErrandServiceType.forCategory('tailoring').id, 'tailor');
      expect(ErrandServiceType.forCategory('Documents').id, 'documents');
      expect(ErrandServiceType.forCategory('Store Pickup').id, 'store_pickup');
      expect(ErrandServiceType.forCategory('Other').id, 'custom');
      expect(ErrandServiceType.forCategory(null).id, 'pick_drop');
      expect(ErrandServiceType.byId('unknown').id, 'custom');
    });

    test('shopping-like services enable the budget and item list', () {
      expect(ErrandServiceType.byId('market_shopping').isShoppingLike, isTrue);
      expect(ErrandServiceType.byId('personal_shopping').isShoppingLike, isTrue);
      expect(ErrandServiceType.byId('store_pickup').isShoppingLike, isTrue);
      expect(ErrandServiceType.byId('documents').isShoppingLike, isFalse);
    });
  });

  group('Editable description: customisation detection', () {
    final market = ErrandServiceType.byId('market_shopping').defaultDescription;

    test('untouched suggestion or empty field may be replaced on service change', () {
      expect(ErrandServiceType.isCustomized(market, market), isFalse);
      expect(ErrandServiceType.isCustomized('  $market  ', market), isFalse);
      expect(ErrandServiceType.isCustomized('', market), isFalse);
      expect(ErrandServiceType.isCustomized('   ', market), isFalse);
    });

    test('customer-written or edited text is treated as their own', () {
      expect(ErrandServiceType.isCustomized('Buy 2 kg tomatoes and onions', market), isTrue);
      expect(ErrandServiceType.isCustomized('$market Also get bread.', market), isTrue);
    });
  });

  test('"Moti Bazaar" no longer appears in the app source', () {
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      if (f.readAsStringSync().toLowerCase().contains('moti bazaar')) hits.add(f.path);
    }
    expect(hits, isEmpty);
  });
}
