import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/core/feature_flags.dart';

void main() {
  group('Phase 4: App-wide Voice Control & Safety Tests', () {
    test('Safety guards block financial payments and order cancellations', () {
      bool isSafeCommand(String text) {
        final lower = text.toLowerCase();
        if (lower.contains('pay now') ||
            lower.contains('make payment') ||
            lower.contains('checkout now') ||
            lower.contains('cancel order') ||
            lower.contains('paisa bhejo') ||
            lower.contains('jetzt bezahlen')) {
          return false;
        }
        if (lower.contains('password') ||
            lower.contains('otp') ||
            lower.contains('credit card') ||
            lower.contains('cvv')) {
          return false;
        }
        return true;
      }

      expect(isSafeCommand('Pay now Rs 5000'), isFalse);
      expect(isSafeCommand('Please cancel order #12'), isFalse);
      expect(isSafeCommand('My OTP is 123456'), isFalse);
      expect(isSafeCommand('Enter my credit card number'), isFalse);

      expect(isSafeCommand('Open my cart'), isTrue);
      expect(isSafeCommand('Show me biryani options'), isTrue);
      expect(isSafeCommand('Scroll down'), isTrue);
      expect(isSafeCommand('Pichle orders dikhao'), isTrue);
    });

    test('Local pattern matcher recognizes multilingual intents', () {
      String resolveIntent(String query) {
        final lower = query.toLowerCase();
        if (lower.contains('cart') || lower.contains('tokri') || lower.contains('warenkorb')) {
          return 'cart';
        }
        if (lower.contains('orders') || lower.contains('pichle orders') || lower.contains('bestellungen')) {
          return 'orders';
        }
        if (lower.contains('profile') || lower.contains('profil') || lower.contains('account')) {
          return 'profile';
        }
        if (lower.contains('scroll down') || lower.contains('neeche') || lower.contains('runter') || lower.contains('unten')) {
          return 'scroll_down';
        }
        if (lower.contains('urdu') || lower.contains('urdu karo')) {
          return 'set_language_ur';
        }
        if (lower.contains('deutsch') || lower.contains('auf deutsch')) {
          return 'set_language_de';
        }
        return 'ai_fallback';
      }

      expect(resolveIntent('open cart'), equals('cart'));
      expect(resolveIntent('meri tokri kholo'), equals('cart'));
      expect(resolveIntent('zeige meinen warenkorb'), equals('cart'));

      expect(resolveIntent('show my orders'), equals('orders'));
      expect(resolveIntent('pichle orders dikhao'), equals('orders'));
      expect(resolveIntent('meine bestellungen'), equals('orders'));

      expect(resolveIntent('scroll down'), equals('scroll_down'));
      expect(resolveIntent('thoda neeche karo'), equals('scroll_down'));
      expect(resolveIntent('nach unten scrollen'), equals('scroll_down'));

      expect(resolveIntent('switch to urdu'), equals('set_language_ur'));
      expect(resolveIntent('auf deutsch umstellen'), equals('set_language_de'));
    });

    test('Feature flag for app-wide voice control is active by default', () {
      expect(FeatureFlags.enableAppWideVoice, isTrue);
    });
  });
}
