import 'package:flutter_application_1/utils/otc_items.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('everyday pharmacy items need no prescription', () {
    for (final n in ['Surgical Mask (50 pcs)', 'Crepe Bandage 4"', 'Dettol Hand Sanitizer', 'Cotton Roll',
        'ORS Sachet', 'Always Sanitary Pad', 'Digital Thermometer', 'Glucometer Test Strip x50']) {
      expect(OtcItems.isOverTheCounter(n), isTrue, reason: n);
    }
  });

  test('medicines still need one', () {
    for (final n in ['Panadol 500mg tablet strip', 'Augmentin 625mg', 'Brufen Syrup 120ml', 'Insulin Injection',
        'Flagyl tablets', 'Doxycycline capsules']) {
      expect(OtcItems.isOverTheCounter(n), isFalse, reason: n);
    }
  });
}
