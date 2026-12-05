import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/core/translations/en.dart';
import 'package:flutter_application_1/core/translations/ur.dart';
import 'package:flutter_application_1/core/translations/de.dart';

void main() {
  test('Urdu and German contain every English translation key', () {
    final missingUrdu = enTranslations.keys.where((key) => !urTranslations.containsKey(key)).toList();
    final missingGerman = enTranslations.keys.where((key) => !deTranslations.containsKey(key)).toList();

    expect(missingUrdu, isEmpty, reason: 'Missing Urdu keys: $missingUrdu');
    expect(missingGerman, isEmpty, reason: 'Missing German keys: $missingGerman');
  });
}
