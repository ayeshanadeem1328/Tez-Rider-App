import 'package:flutter_application_1/services/local_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('saved rows come back on the next start', () async {
    await LocalCache.write('products', [
      {'id': 1, 'name': 'Biryani', 'price': 450, 'image_url': 'https://x/y.jpg'},
      {'id': 2, 'name': 'Naan', 'price': 40, 'image_url': null},
    ]);
    final rows = await LocalCache.readRows('products');
    expect(rows.length, 2);
    expect(rows.first['name'], 'Biryani');
    expect(rows.last['image_url'], isNull);
  });

  test('missing, too old or broken data gives nothing instead of an error', () async {
    expect(await LocalCache.readRows('nothing-here'), isEmpty);

    await LocalCache.write('old', [{'id': 1}]);
    expect(await LocalCache.readRows('old', maxAge: Duration.zero), isEmpty);

    SharedPreferences.setMockInitialValues({'tr_cache_v1_broken': 'not json {'});
    expect(await LocalCache.readRows('broken'), isEmpty);
  });
}
