import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/core/models/app_language.dart';
import 'package:flutter_application_1/core/translations/en.dart';
import 'package:flutter_application_1/core/translations/ur.dart';
import 'package:flutter_application_1/core/translations/de.dart';

void main() {
  group('Phase 1A: Multilingual Key Parity & Language Tests', () {
    test('Urdu translations contain all keys present in English', () {
      final missingKeysInUrdu = <String>[];
      for (final key in enTranslations.keys) {
        if (!urTranslations.containsKey(key)) {
          missingKeysInUrdu.add(key);
        }
      }
      expect(
        missingKeysInUrdu,
        isEmpty,
        reason: 'Urdu is missing keys: $missingKeysInUrdu',
      );
    });

    test('German translations contain all keys present in English', () {
      final missingKeysInGerman = <String>[];
      for (final key in enTranslations.keys) {
        if (!deTranslations.containsKey(key)) {
          missingKeysInGerman.add(key);
        }
      }
      expect(
        missingKeysInGerman,
        isEmpty,
        reason: 'German is missing keys: $missingKeysInGerman',
      );
    });

    test('AppLanguage correctly detects RTL for Urdu and LTR for English/German', () {
      expect(AppLanguage.urdu.isRtl, isTrue);
      expect(AppLanguage.urdu.textDirection, equals(TextDirection.rtl));

      expect(AppLanguage.english.isRtl, isFalse);
      expect(AppLanguage.english.textDirection, equals(TextDirection.ltr));

      expect(AppLanguage.german.isRtl, isFalse);
      expect(AppLanguage.german.textDirection, equals(TextDirection.ltr));
    });

    test('AppLanguage lookup fromCode correctly returns requested language with fallback', () {
      expect(AppLanguage.fromCode('ur').code, equals('ur'));
      expect(AppLanguage.fromCode('de').code, equals('de'));
      expect(AppLanguage.fromCode('en').code, equals('en'));
      expect(AppLanguage.fromCode('unknown').code, equals('en'));
    });
  });
}
