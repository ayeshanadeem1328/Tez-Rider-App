import 'package:flutter_application_1/models/errand_tailor.dart';
import 'package:flutter_application_1/models/personal_errand_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const own = ErrandTailorChoice(source: ErrandTailorChoice.own);

  group('My Own Tailor', () {
    test('requires a full address and a map pin; name and phone are optional', () {
      expect(const ErrandTailorChoice().validate(), contains('Choose your own tailor'));
      expect(own.copyWith(address: 'Shop').validate(), contains('complete address'));
      expect(own.copyWith(address: 'Shop 12, Liberty Market, Lahore').validate(), contains('pin the tailor shop'));
      final ok = own.copyWith(address: 'Shop 12, Liberty Market, Lahore', lat: 31.51, lng: 74.34);
      expect(ok.validate(), isNull);
      expect(ok.copyWith(phone: 'abc').validate(), contains('valid'));
      expect(ok.copyWith(phone: '0300 1234567').validate(), isNull);
    });

    test('payload has no vendor id and keeps the instructions', () {
      final p = own
          .copyWith(name: ' Ali Tailors ', address: 'Shop 12, Liberty Market', lat: 1.5, lng: 2.5, instructions: 'Blue bag')
          .toPayload();
      expect(p['tailor_source'], 'own');
      expect(p['tailor_leg'], 'dropoff');
      expect(p.containsKey('tailor_vendor_id'), isFalse);
      expect(p['tailor_name'], 'Ali Tailors');
      expect(p['tailor_instructions'], 'Blue bag');
    });
  });

  group('Available Tailors', () {
    final shop = AvailableTailor.fromJson({
      'vendor_id': 42,
      'shop_name': 'Stitch House',
      'address': 'Gulberg III',
      'phone': '042-111',
      'lat': 31.52,
      'lng': 74.35,
      'rating': 4.6,
      'services': ['Shalwar Kameez', 'Alteration'],
    })!;

    test('a tailor without a real location is never offered', () {
      expect(AvailableTailor.fromJson({'vendor_id': 1, 'shop_name': 'X', 'lat': null, 'lng': 74}), isNull);
      expect(shop.services, ['Shalwar Kameez', 'Alteration']);
    });

    test('selecting a tailor keeps the direction and sends its id', () {
      final chosen = const ErrandTailorChoice(source: ErrandTailorChoice.registered, leg: ErrandTailorChoice.legPickup)
          .selectRegistered(shop);
      expect(chosen.validate(), isNull);
      final p = chosen.toPayload();
      expect(p['tailor_source'], 'registered');
      expect(p['tailor_leg'], 'pickup');
      expect(p['tailor_vendor_id'], 42);
      expect(chosen.address, 'Gulberg III');
    });

    test('registered option needs a selection', () {
      expect(const ErrandTailorChoice(source: ErrandTailorChoice.registered).validate(), contains('select a tailor'));
    });
  });

  test('database tailor errors become friendly messages', () {
    const raw = 'TAILOR_UNAVAILABLE: This tailor is fully booked on 05 Dec. Please choose another tailor.';
    expect(TailorErrors.isUnavailable(raw), isTrue);
    expect(TailorErrors.clean(raw), startsWith('This tailor is fully booked'));
    expect(TailorErrors.isUnavailable('Network error'), isFalse);
  });

  test('errand reads the tailor details for the rider and customer', () {
    final e = PersonalErrand.fromJson({
      'id': 7,
      'customer_id': 3,
      'title': 'Suit to tailor',
      'description': 'Take my suit for stitching',
      'category': 'Tailor',
      'status': 'REQUESTED',
      'pickup_address': 'Home',
      'pickup_lat': 31.5,
      'pickup_lng': 74.3,
      'dropoff_address': 'Gulberg III',
      'dropoff_lat': 31.52,
      'dropoff_lng': 74.35,
      'tailor_source': 'registered',
      'tailor_leg': 'dropoff',
      'tailor_vendor_id': 42,
      'tailor_name': 'Stitch House',
      'tailor_address': 'Gulberg III',
      'tailor_instructions': 'Ask for Ali',
    });
    expect(e.tailorSource, 'registered');
    expect(e.tailorVendorId, '42');
    expect(e.tailorName, 'Stitch House');
    expect(e.tailorInstructions, 'Ask for Ali');
  });
}
