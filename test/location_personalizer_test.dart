import 'package:flutter_application_1/models/product_model.dart';
import 'package:flutter_application_1/services/location_personalizer.dart';
import 'package:flutter_test/flutter_test.dart';

ProductModel p(String id, String vendor) => ProductModel(
      id: id,
      vendorId: vendor,
      category: 'Food',
      name: 'Item $id',
      description: '',
      price: 100,
      imageUrl: '',
    );

void main() {
  // Lahore: Gulberg (customer) and stores at known distances.
  const home = DeliveryPoint(label: 'Home', address: 'Gulberg III', lat: 31.5204, lng: 74.3587);

  test('distance uses the closest store location and the vendor radius', () {
    final r = LocationPersonalizer.reach(
      lat: home.lat,
      lng: home.lng,
      storePoints: const [(31.4697, 74.2728), (31.5210, 74.3600)], // far branch, near branch
      radiusKm: 5,
    );
    expect(r.distanceKm, lessThan(0.5));
    expect(r.serves, isTrue);
  });

  test('outside the radius = does not deliver', () {
    final r = LocationPersonalizer.reach(
      lat: home.lat, lng: home.lng, storePoints: const [(31.4697, 74.2728)], radiusKm: 5); // ~10 km
    expect(r.distanceKm, greaterThan(5));
    expect(r.serves, isFalse);
  });

  test('no saved store location is never treated as delivering (no invented distance)', () {
    final r = LocationPersonalizer.reach(
      lat: home.lat, lng: home.lng, storePoints: const [(null, null), (0.0, 0.0)], radiusKm: 50);
    expect(r.known, isFalse);
    expect(r.serves, isFalse);
  });

  test('vendor without a custom radius uses the 10 km default', () {
    final r = LocationPersonalizer.reach(lat: home.lat, lng: home.lng, storePoints: const [(31.4697, 74.2728)]);
    expect(r.radiusKm, LocationPersonalizer.defaultRadiusKm);
  });

  test('personalize keeps only delivering vendors, nearest first', () {
    final products = [p('1', 'far'), p('2', 'near'), p('3', 'none'), p('4', 'mid'), p('5', 'near')];
    final reach = {
      'far': const VendorReach(distanceKm: 12, radiusKm: 10),
      'near': const VendorReach(distanceKm: 1.2, radiusKm: 10),
      'mid': const VendorReach(distanceKm: 4, radiusKm: 5),
      'none': const VendorReach(distanceKm: null, radiusKm: 10),
    };
    final out = LocationPersonalizer.personalize(products, at: home, reachOf: (v) => reach[v]);
    expect(out.map((e) => e.id).toList(), ['2', '5', '4']);
  });

  test('no delivery point = existing browsing (unchanged list)', () {
    final products = [p('1', 'a'), p('2', 'b')];
    final out = LocationPersonalizer.personalize(products, at: null, reachOf: (_) => null);
    expect(identical(out, products), isTrue);
  });

  test('prioritize keeps every product, delivering stores first', () {
    final products = [p('1', 'far'), p('2', 'near'), p('3', 'none')];
    final reach = {
      'far': const VendorReach(distanceKm: 12, radiusKm: 10),
      'near': const VendorReach(distanceKm: 1.2, radiusKm: 10),
    };
    final out = LocationPersonalizer.prioritize(products, at: home, reachOf: (v) => reach[v]);
    expect(out.map((e) => e.id).toList(), ['2', '1', '3']);
  });

  test('explains why Nearby is empty: no saved location vs too far', () {
    final msg = LocationPersonalizer.explainHidden([
      null,
      const VendorReach(distanceKm: null, radiusKm: 10),
      const VendorReach(distanceKm: 14.2, radiusKm: 10),
    ])!;
    expect(msg, contains('2 stores have not saved a store location yet'));
    expect(msg, contains('1 store is 14.2 km away (delivers up to 10 km)'));
    expect(LocationPersonalizer.explainHidden([const VendorReach(distanceKm: 2, radiusKm: 10)]), isNull);
  });
}
