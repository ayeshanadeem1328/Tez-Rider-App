import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/widgets/errand_location_picker_sheet.dart';

void main() {
  group('LocationSearchResult.fromNominatim', () {
    test('uses the exact coordinates of the selected result', () {
      final r = LocationSearchResult.fromNominatim({
        'lat': '31.5497',
        'lon': '74.3436',
        'name': 'Anarkali Bazaar',
        'display_name': 'Anarkali Bazaar, Lahore, Punjab, Pakistan',
      })!;
      expect(r.lat, 31.5497);
      expect(r.lng, 74.3436);
      expect(r.name, 'Anarkali Bazaar');
      expect(r.address, 'Anarkali Bazaar, Lahore, Punjab, Pakistan');
    });

    test('falls back to the first part of the address when no name is given', () {
      final r = LocationSearchResult.fromNominatim({
        'lat': 33.7,
        'lon': 73.05,
        'display_name': 'Street 5, F-7/2, Islamabad',
      })!;
      expect(r.name, 'Street 5');
    });

    test('rejects results without valid coordinates or address', () {
      expect(LocationSearchResult.fromNominatim({'display_name': 'Somewhere'}), isNull);
      expect(LocationSearchResult.fromNominatim({'lat': 'x', 'lon': '1', 'display_name': 'A'}), isNull);
      expect(LocationSearchResult.fromNominatim({'lat': '95', 'lon': '10', 'display_name': 'A'}), isNull);
      expect(LocationSearchResult.fromNominatim({'lat': '10', 'lon': '10', 'display_name': ' '}), isNull);
    });
  });
}
