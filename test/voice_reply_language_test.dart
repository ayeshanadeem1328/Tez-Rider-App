import 'package:flutter_application_1/core/translations/phrases.dart';
import 'package:flutter_application_1/services/voice_reply_language.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('reply language follows what the customer spoke', () {
    test('English stays English, even when the app is in Urdu', () {
      expect(VoiceReplyLanguage.detect('show me burgers', appLanguage: 'ur'), 'en');
      expect(VoiceReplyLanguage.detect('open my cart'), 'en');
      expect(VoiceReplyLanguage.detect('what do you have'), 'en'); // "do" alone is not Urdu
    });
    test('Roman Urdu and Urdu script reply in Urdu', () {
      expect(VoiceReplyLanguage.detect('biryani dikhao'), 'ur');
      expect(VoiceReplyLanguage.detect('mujhe pizza chahiye'), 'ur');
      expect(VoiceReplyLanguage.detect('cart kholo'), 'ur');
      expect(VoiceReplyLanguage.detect('میرا کارٹ کھولو'), 'ur');
    });
    test('German app keeps German for non-Urdu speech', () {
      expect(VoiceReplyLanguage.detect('zeig mir pizza', appLanguage: 'de'), 'de');
    });
  });

  group('Urdu replies', () {
    test('fixed sentences', () {
      expect(VoiceReplyLanguage.toUrdu('Opening your cart.'), 'آپ کا کارٹ کھول رہا ہوں۔');
      expect(VoiceReplyLanguage.toUrdu('Your cart is empty.'), isNotNull);
    });
    test('sentences with product names and prices', () {
      expect(VoiceReplyLanguage.toUrdu('Zinger Burger is available for PKR 450. Opening it now.'),
          'Zinger Burger دستیاب ہے، قیمت 450 روپے۔ کھول رہا ہوں۔');
      expect(VoiceReplyLanguage.toUrdu('Fries was removed from your cart.'), 'Fries کارٹ سے ہٹا دیا گیا۔');
      expect(
          VoiceReplyLanguage.toUrdu(
              'I found 3 matching products: Zinger, Broast, Fries. Say first, second or third to open one.'),
          contains('3 چیزیں ملیں'));
    });
    test('unknown sentence is left for the caller (English fallback)', () {
      expect(VoiceReplyLanguage.toUrdu('Something new.'), isNull);
    });
  });

  test('every Urdu Home phrase also has a German version', () {
    expect(dePhrases.keys.toSet(), urPhrases.keys.toSet());
  });
}
