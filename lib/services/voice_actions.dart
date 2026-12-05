import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:get/get.dart';

import '../controllers/cart_controller.dart';
import '../controllers/language_controller.dart';
import '../controllers/product_controller.dart';
import '../screens/customer/cart_screen.dart';
import '../screens/product_detail_screen.dart';
import '../screens/search_screen.dart';
import '../models/product_model.dart';
import 'product_matcher.dart';
import 'voice_intents.dart';

class VoiceIO {
  final Future<void> Function(String text) speak;
  final Future<void> Function() listen;
  final bool Function() isSpeaking;
  final void Function(String text) setTranscript;
  const VoiceIO({
    required this.speak,
    required this.listen,
    required this.isSpeaking,
    required this.setTranscript,
  });
}

class _Tap {
  final Element el;
  final String label;
  final String labelNorm;
  final Set<int> icons;
  final VoidCallback invoke;
  Rect rect = Rect.zero;
  _Tap(this.el, this.label, this.labelNorm, this.icons, this.invoke);
}

class _Field {
  final Element el;
  final EditableTextState st;
  final String kind;
  final bool singleChar;
  Rect rect = Rect.zero;
  _Field(this.el, this.st, this.kind, this.singleChar);
}

class _Pending {
  final String type;
  final Future<void> Function()? yes;
  final void Function()? no;
  final String? kind;
  final List<_Tap>? taps;
  _Pending.confirm(this.yes, this.no)
      : type = 'confirm',
        kind = null,
        taps = null;
  _Pending.value(this.kind)
      : type = 'value',
        yes = null,
        no = null,
        taps = null;
  _Pending.choose(this.taps)
      : type = 'choose',
        yes = null,
        no = null,
        kind = null;
}

class VoiceActions {
  VoiceActions._();
  static final VoiceActions instance = VoiceActions._();

  static bool allowSensitiveFields = true;

  _Pending? _pending;
  bool _busy = false;

  bool get hasPending => _pending != null;

  Future<void> addProductToCart(VoiceIO io, ProductModel p, {int quantity = 1}) async {
    VoiceContext.focus(p);
    Get.to(() => ProductDetailScreen(product: p.toJson()));
    await Future.delayed(const Duration(milliseconds: 1000));
    var added = 0;
    for (var i = 0; i < quantity.clamp(1, 20); i++) {
      final taps = _pick(
        _visibleTaps(),
        _labels(['add to cart', 'add another', 'in den warenkorb'], ['add_to_cart']),
      );
      if (taps.isEmpty) break;
      try {
        taps.first.invoke();
        added++;
      } catch (e) {
        debugPrint('add to cart tap failed: $e');
        break;
      }
      await Future.delayed(const Duration(milliseconds: 400));
    }
    if (added == 0) {
      await io.speak('${p.name} is open. Please choose any options and tap Add to Cart.');
      return;
    }
    await io.speak(
      'Added $added ${p.name} to your cart for PKR ${p.price.toStringAsFixed(0)} each. '
      'Say "open my cart" or "go to checkout" when you are ready.',
    );
  }

  /// Handles a request that names several products at once, such as
  /// "mujhe biryani aur coke order karna hai". Each product is found on its
  /// own. With [add] they all go into the cart; otherwise they are shown
  /// together. Returns false when the request names only one product, so
  /// the caller's single-product flow runs instead.
  Future<bool> handleMultipleItems(VoiceIO io, String text, {required bool add}) async {
    final pieces = ProductMatcher.splitItems(text);
    if (pieces.length < 2 || !Get.isRegistered<ProductController>()) return false;

    final productCtrl = ProductController.to;
    if (productCtrl.allProducts.isEmpty) await productCtrl.refreshProducts();
    final products = productCtrl.allProducts.where((p) => p.isAvailable).toList();
    final categories = products.map((p) => p.category).toSet();
    final preferred = VoiceContext.fresh ? VoiceContext.activeCategory : null;

    // A product whose own name has "and" in it, like "Fish and Chips".
    final whole = ProductMatcher.match(text, products, categoryNames: categories, preferredCategory: preferred);
    if (whole.isExact) return false;

    final found = <(ProductModel, int)>[];
    final missing = <String>[];
    for (final piece in pieces) {
      final r = ProductMatcher.match(piece, products, categoryNames: categories, preferredCategory: preferred);
      if (r.products.isEmpty) {
        final label = ProductMatcher.tokens(piece).where((w) => !ProductMatcher.numberWords.contains(w)).join(' ');
        missing.add(label.isEmpty ? piece : label);
        continue;
      }
      final p = r.products.first;
      if (found.any((f) => f.$1.id == p.id)) continue;
      found.add((p, ProductMatcher.quantityOf(piece)));
    }

    if (found.isEmpty) {
      await io.speak('Sorry, none of these are available right now: ${missing.join(', ')}.');
      return true;
    }

    final notFound = missing.isEmpty ? '' : ' ${missing.join(', ')} ${missing.length == 1 ? 'is' : 'are'} not available right now.';

    if (add && Get.isRegistered<CartController>()) {
      final cart = Get.find<CartController>();
      for (final (p, qty) in found) {
        for (var i = 0; i < qty; i++) {
          cart.addItem({
            'product_id': p.id,
            'name': p.name,
            'price': p.price,
            'image_url': p.imageUrl,
            'vendor_id': p.vendorId,
            'category': p.category,
            'requires_prescription': p.requiresPrescription,
          });
        }
      }
      final added = found.map((f) => '${f.$2} ${f.$1.name}').join(', ');
      VoiceContext.showResults([for (final f in found) f.$1]);
      Get.to(() => const CartScreen());
      await io.speak('Added $added to your cart.$notFound Say "go to checkout" when you are ready.');
      return true;
    }

    final items = [for (final f in found) f.$1];
    VoiceContext.showResults(items);
    Get.to(() => SearchScreen(
          initialQuery: items.map((p) => p.name).join(', '),
          voiceResults: items,
          voiceNote: 'Found ${items.length} of the items you asked for.${missing.isEmpty ? '' : ' Not available: ${missing.join(', ')}.'}',
          highlightId: items.first.id,
        ));
    await io.speak('I found ${items.map((p) => p.name).join(', ')}.$notFound Say "add to cart" with a name to add one.');
    return true;
  }

  int _quantityIn(String text) {
    for (final e in const {'one': 1, 'ek': 1, 'aik': 1, 'two': 2, 'three': 3, 'teen': 3, 'four': 4, 'char': 4, 'five': 5, 'panch': 5}.entries) {
      if (_has(text, [e.key])) return e.value;
    }
    final m = RegExp(r'(^|\s)(\d{1,2})(\s|$)').firstMatch(text);
    return (int.tryParse(m?.group(2) ?? '') ?? 1).clamp(1, 20);
  }

  static const Map<String, Map<String, String>> _phrases = {
    'done': {'en': 'Done.', 'ur': 'ہو گیا۔', 'de': 'Erledigt.'},
    'filled': {
      'en': 'has been filled.',
      'ur': 'لکھ دیا گیا ہے۔',
      'de': 'wurde eingetragen.'
    },
    'ask_value': {
      'en': 'Please say your {k}.',
      'ur': 'براہِ کرم اپنا {k} بولیں۔',
      'de': 'Bitte sagen Sie Ihre {k}.'
    },
    'no_field': {
      'en': 'I could not find that field on this screen.',
      'ur': 'اس اسکرین پر یہ خانہ نہیں ملا۔',
      'de': 'Dieses Feld gibt es auf diesem Bildschirm nicht.'
    },
    'no_button': {
      'en': 'I could not find that button on this screen.',
      'ur': 'اس اسکرین پر یہ بٹن نہیں ملا۔',
      'de': 'Diese Schaltfläche gibt es hier nicht.'
    },
    'opening_cart': {
      'en': 'Opening your cart.',
      'ur': 'آپ کا کارٹ کھول رہا ہوں۔',
      'de': 'Ich öffne Ihren Warenkorb.'
    },
    'going_checkout': {
      'en': 'Going to checkout.',
      'ur': 'چیک آؤٹ پر جا رہا ہوں۔',
      'de': 'Ich gehe zur Kasse.'
    },
    'confirm_order': {
      'en': 'Shall I place your order? Say yes or no, or tap a button.',
      'ur': 'کیا آرڈر دے دوں؟ ہاں یا نہیں بولیں، یا بٹن دبائیں۔',
      'de':
          'Soll ich die Bestellung aufgeben? Sagen Sie ja oder nein, oder tippen Sie auf eine Schaltfläche.'
    },
    'confirm_cancel': {
      'en': 'Do you want to cancel this order? Say yes or no.',
      'ur': 'کیا آپ یہ آرڈر منسوخ کرنا چاہتے ہیں؟ ہاں یا نہیں بولیں۔',
      'de': 'Möchten Sie diese Bestellung stornieren? Sagen Sie ja oder nein.'
    },
    'confirm_generic': {
      'en': 'Do you want me to continue? Say yes or no.',
      'ur': 'کیا میں آگے بڑھوں؟ ہاں یا نہیں بولیں۔',
      'de': 'Soll ich fortfahren? Sagen Sie ja oder nein.'
    },
    'title_order': {
      'en': 'Place order?',
      'ur': 'آرڈر دیں؟',
      'de': 'Bestellen?'
    },
    'title_cancel': {
      'en': 'Cancel order?',
      'ur': 'آرڈر منسوخ کریں؟',
      'de': 'Bestellung stornieren?'
    },
    'title_generic': {
      'en': 'Please confirm',
      'ur': 'تصدیق کریں',
      'de': 'Bitte bestätigen'
    },
    'yes': {'en': 'Yes', 'ur': 'ہاں', 'de': 'Ja'},
    'no': {'en': 'No', 'ur': 'نہیں', 'de': 'Nein'},
    'which_one': {
      'en': 'Which one? Say first, second or third.',
      'ur': 'کون سا؟ پہلا، دوسرا یا تیسرا بولیں۔',
      'de': 'Welches? Sagen Sie erstes, zweites oder drittes.'
    },
    'cancelled': {
      'en': 'Okay, cancelled.',
      'ur': 'ٹھیک ہے، منسوخ کر دیا۔',
      'de': 'Okay, abgebrochen.'
    },
    'cant_checkout': {
      'en': 'I could not complete checkout. Please check your cart.',
      'ur': 'چیک آؤٹ مکمل نہیں ہو سکا۔ براہِ کرم اپنا کارٹ دیکھیں۔',
      'de':
          'Die Kasse konnte nicht abgeschlossen werden. Bitte prüfen Sie Ihren Warenkorb.'
    },
    'item_not_found': {
      'en': 'I could not find that item.',
      'ur': 'یہ چیز نہیں ملی۔',
      'de': 'Diesen Artikel habe ich nicht gefunden.'
    },
    'sensitive_off': {
      'en': 'Passwords and codes can only be typed, not spoken.',
      'ur': 'پاس ورڈ اور کوڈ صرف ٹائپ کیے جا سکتے ہیں۔',
      'de': 'Passwörter und Codes können nur getippt werden.'
    },
    'open_orders': {
      'en': 'I could not find a cancel button here. Please open My Orders.',
      'ur': 'یہاں منسوخ کرنے کا بٹن نہیں ملا۔ براہِ کرم میرے آرڈرز کھولیں۔',
      'de':
          'Hier gibt es keine Stornieren-Schaltfläche. Bitte öffnen Sie Meine Bestellungen.'
    },
    'help': {
      'en':
          'You can say: write email, then your email. Write password. Add to cart. Checkout. Place order. Accept first order. Press login. Or ask me anything.',
      'ur':
          'آپ کہہ سکتے ہیں: ای میل لکھو۔ پاس ورڈ لکھو۔ کارٹ میں ڈالو۔ چیک آؤٹ۔ آرڈر کر دو۔ پہلا آرڈر قبول کرو۔ لاگ ان دباؤ۔ یا مجھ سے کچھ بھی پوچھیں۔',
      'de':
          'Sie können sagen: E-Mail schreiben, dann Ihre E-Mail. Passwort schreiben. In den Warenkorb. Zur Kasse. Bestellung aufgeben. Erste Bestellung annehmen. Anmelden drücken. Oder fragen Sie mich etwas.'
    },
  };

  static const Map<String, Map<String, String>> _kindNames = {
    'email': {'en': 'email', 'ur': 'ای میل', 'de': 'E-Mail'},
    'password': {'en': 'password', 'ur': 'پاس ورڈ', 'de': 'Passwort'},
    'phone': {'en': 'phone number', 'ur': 'فون نمبر', 'de': 'Telefonnummer'},
    'name': {'en': 'name', 'ur': 'نام', 'de': 'Name'},
    'address': {'en': 'address', 'ur': 'پتہ', 'de': 'Adresse'},
    'otp': {'en': 'code', 'ur': 'کوڈ', 'de': 'Code'},
    'cnic': {'en': 'ID number', 'ur': 'شناختی کارڈ نمبر', 'de': 'Ausweisnummer'},
    'search': {'en': 'search', 'ur': 'تلاش', 'de': 'Suche'},
    'text': {'en': 'text', 'ur': 'ٹیکسٹ', 'de': 'Text'},
  };

  String _lang() {
    try {
      if (Get.isRegistered<LanguageController>()) {
        return LanguageController.to.currentLanguage.code;
      }
    } catch (_) {}
    return 'en';
  }

  String _t(String key) {
    final m = _phrases[key];
    if (m == null) return '';
    return m[_lang()] ?? m['en'] ?? '';
  }

  String _kindName(String kind) {
    final m = _kindNames[kind] ?? _kindNames['text']!;
    return m[_lang()] ?? m['en']!;
  }

  static const _yes = [
    'yes', 'yeah', 'yep', 'ok', 'okay', 'sure', 'confirm', 'confirmed',
    'haan', 'han', 'ha', 'ji', 'jee', 'ji haan', 'theek hai', 'thik hai',
    'kar do', 'kardo', 'karo', 'ja', 'jawohl', 'klar',
    'ہاں', 'جی', 'ٹھیک ہے', 'کر دو', 'کردو',
  ];
  static const _no = [
    'no', 'nope', 'cancel', 'stop', 'nahi', 'nahin', 'na', 'mat', 'ruko',
    'ruk', 'band', 'nein', 'abbrechen', 'stopp',
    'نہیں', 'نا', 'رکو', 'منع',
  ];
  static const _writeVerbs = [
    'write', 'type', 'enter', 'fill', 'likho', 'likh', 'likhein', 'likhna',
    'likhdo', 'likh do', 'schreibe', 'schreib', 'tippe', 'eingeben',
    'لکھو', 'لکھیں', 'لکھ دو', 'لکھ',
  ];
  static const _fillers = {
    'write', 'type', 'enter', 'fill', 'put', 'set', 'is', 'my', 'the',
    'please', 'plz', 'add', 'insert', 'it', 'as', 'to', 'a',
    'likho', 'likh', 'likhein', 'likhna', 'dalo', 'daalo', 'daal', 'dal',
    'do', 'de', 'dena', 'kar', 'karo', 'kro', 'mera', 'meri', 'mere', 'hai',
    'hain', 'ye', 'yeh', 'ka', 'ki', 'ko', 'mein', 'main', 'me', 'se',
    'bata', 'batao', 'abhi',
    'schreibe', 'schreib', 'eingeben', 'gib', 'ein', 'meine', 'ist',
    'bitte', 'tippe',
    'لکھو', 'لکھیں', 'لکھ', 'ڈالو', 'ڈالیں', 'ڈال', 'دو', 'دیں', 'میرا',
    'میری', 'ہے', 'یہ', 'کا', 'کی', 'کو', 'میں', 'سے',
  };

  static const Map<String, List<String>> _fieldWords = {
    'otp': [
      'otp', 'one time password', 'code', 'kod', 'pin', 'کوڈ', 'او ٹی پی'
    ],
    'email': [
      'email', 'e mail', 'e-mail', 'mail', 'imail', 'ای میل', 'ایمیل'
    ],
    'password': [
      'password', 'passwort', 'pass word', 'passcode', 'paswd', 'پاس ورڈ',
      'پاسورڈ'
    ],
    'cnic': ['cnic', 'id card number', 'شناختی کارڈ نمبر'],
    'phone': [
      'phone number', 'mobile number', 'phone', 'mobile', 'telephone',
      'telefon', 'handy', 'number', 'raqam', 'نمبر', 'فون', 'موبائل'
    ],
    'address': ['address', 'adresse', 'pata', 'پتہ', 'پتا'],
    'search': [
      'search bar', 'searchbox', 'search box', 'search field', 'search',
      'talaash', 'تلاش'
    ],
    'name': ['name', 'naam', 'نام'],
  };
  static const _kindOrder = [
    'search', 'otp', 'email', 'password', 'cnic', 'phone', 'address', 'name'
  ];

  static const Map<String, String> _numberWords = {
    'zero': '0', 'oh': '0', 'one': '1', 'two': '2', 'three': '3',
    'four': '4', 'five': '5', 'six': '6', 'seven': '7', 'eight': '8',
    'nine': '9',
    'sifar': '0', 'aik': '1', 'ek': '1', 'teen': '3', 'char': '4',
    'paanch': '5', 'panch': '5', 'chhe': '6', 'chay': '6', 'che': '6',
    'saat': '7', 'aath': '8', 'nau': '9',
    'null': '0', 'eins': '1', 'ein': '1', 'zwei': '2', 'drei': '3',
    'vier': '4', 'fünf': '5', 'fuenf': '5', 'sechs': '6', 'sieben': '7',
    'acht': '8', 'neun': '9',
    'صفر': '0', 'ایک': '1', 'دو': '2', 'تین': '3', 'چار': '4', 'پانچ': '5',
    'چھ': '6', 'سات': '7', 'آٹھ': '8', 'نو': '9',
  };

  static const Map<int, List<String>> _ordinals = {
    1: ['first', '1st', 'pehla', 'pehle', 'pehli', 'erste', 'ersten', 'erstes', 'پہلا', 'پہلے', 'پہلی'],
    2: ['second', '2nd', 'doosra', 'dusra', 'doosri', 'zweite', 'zweiten', 'zweites', 'دوسرا', 'دوسری'],
    3: ['third', '3rd', 'teesra', 'tisra', 'teesri', 'dritte', 'dritten', 'drittes', 'تیسرا', 'تیسری'],
    4: ['fourth', '4th', 'chautha', 'chauthi', 'vierte', 'vierten', 'چوتھا', 'چوتھی'],
    5: ['fifth', '5th', 'panchwa', 'fünfte', 'fuenfte', 'پانچواں'],
    -1: ['last', 'aakhri', 'akhri', 'letzte', 'letzten', 'آخری'],
  };

  static const _addVerbs = [
    'add', 'daal', 'daalo', 'dalo', 'dal', 'daaldo', 'daldo', 'shamil',
    'hinzufügen', 'hinzufuegen', 'lege', 'leg', 'ڈالو', 'ڈالیں', 'ڈال',
    'شامل',
  ];
  static const _cartWords = [
    'cart', 'kart', 'tokri', 'warenkorb', 'bag', 'basket', 'کارٹ', 'ٹوکری'
  ];
  static const _checkoutWords = [
    'checkout', 'check out', 'chekout', 'chek out', 'kasse', 'zur kasse',
    'چیک آؤٹ', 'چیک آوٹ',
  ];
  static const _placeWords = [
    'place order', 'order place', 'confirm order', 'order confirm',
    'buy now', 'bestellen', 'bestellung aufgeben', 'mangwa do', 'mangwao',
    'mangwa lo', 'آرڈر کریں', 'آرڈر کر دیں',
  ];
  static const _orderWord = ['order', 'آرڈر', 'bestellung'];
  static const _doWords = [
    'kar', 'karo', 'kro', 'kardo', 'karwa', 'karwado', 'confirm', 'do', 'de',
    'کر', 'کریں', 'کرو', 'کردو', 'دو', 'دیں',
  ];
  static const _acceptWords = [
    'accept', 'accepted', 'qabool', 'qubool', 'annehmen', 'select', 'le lo',
    'lelo', 'قبول', 'منتخب',
  ];
  static const _cancelOrderWords = [
    'cancel order', 'order cancel', 'cancel my order', 'order cancel kar',
    'bestellung stornieren', 'آرڈر منسوخ', 'آرڈر کینسل',
  ];
  static const _pressVerbs = [
    'press', 'click', 'tap', 'push', 'dabao', 'dabayein', 'dabana',
    'klick', 'klicke', 'drücke', 'druecke', 'دبائیں', 'دباؤ', 'دبانا',
  ];
  static const _buttonWords = ['button', 'batan', 'knopf', 'بٹن'];
  static const _helpWords = [
    'kya bol', 'kya keh', 'what can i say', 'what can you do', 'kya kar sakte',
    'kya kar sakta', 'voice help', 'was kann ich sagen', 'کیا بول',
    'کیا کر سکتے',
  ];

  static const List<List<List<String>>> _quick = [
    [
      ['login', 'log in', 'sign in', 'anmelden', 'لاگ ان'],
      ['login', 'log in', 'sign in', 'anmelden'],
      ['login'],
    ],
    [
      ['sign up', 'signup', 'register', 'registrieren', 'رجسٹر'],
      ['sign up', 'register', 'create account', 'registrieren'],
      ['register', 'Create Account'],
    ],
    [
      ['next', 'continue', 'aage', 'agay', 'weiter', 'آگے'],
      ['continue', 'next', 'weiter', 'proceed'],
      ['continue', 'next', 'Continue'],
    ],
    [
      ['verify', 'verification', 'tasdeeq', 'bestätigen', 'تصدیق'],
      ['verify', 'confirm'],
      ['verify', 'Verify OTP & Complete', 'Verify & Complete Delivery', 'Verify & Approve'],
    ],
    [
      ['resend', 'dobara bhejo', 'phir bhejo', 'erneut senden'],
      ['resend'],
      ['resend', 'Resend OTP to customer'],
    ],
    [
      ['submit', 'send', 'bhejo', 'senden'],
      ['submit', 'send'],
      ['submit', 'send', 'Submit Review', 'Submit Rating', 'Submit for Review', 'Send request', 'Send Link'],
    ],
    [
      ['save', 'mehfooz', 'speichern', 'محفوظ'],
      ['save'],
      ['save', 'Save', 'Save Changes', 'Save changes'],
    ],
  ];

  String _norm(String s) {
    final t = s
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}@._\- ]', unicode: true), ' ');
    return t.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  bool _has(String text, List<String> phrases) {
    final padded = ' $text ';
    for (final p in phrases) {
      if (padded.contains(' ${_norm(p)} ')) return true;
    }
    return false;
  }

  String _remove(String text, List<String> phrases) {
    var padded = ' $text ';
    final sorted = [...phrases]..sort((a, b) => b.length.compareTo(a.length));
    for (final p in sorted) {
      final n = ' ${_norm(p)} ';
      while (padded.contains(n)) {
        padded = padded.replaceFirst(n, ' ');
      }
    }
    return padded.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  String _trimFillers(String text) {
    final tokens = text.split(' ').where((e) => e.isNotEmpty).toList();
    while (tokens.isNotEmpty && _fillers.contains(tokens.first)) {
      tokens.removeAt(0);
    }
    while (tokens.isNotEmpty && _fillers.contains(tokens.last)) {
      tokens.removeLast();
    }
    return tokens.join(' ');
  }

  int? _ordinal(String text) {
    for (final e in _ordinals.entries) {
      if (_has(text, e.value)) return e.key;
    }
    return null;
  }

  String _digits(String text) {
    final b = StringBuffer();
    for (final tok in text.split(' ')) {
      if (tok.isEmpty) continue;
      if (RegExp(r'^[0-9]+$').hasMatch(tok)) {
        b.write(tok);
      } else if (_numberWords.containsKey(tok)) {
        b.write(_numberWords[tok]);
      }
    }
    return b.toString();
  }

  String _emailFrom(String text) {
    var t = ' $text ';
    for (final p in [' at the rate of ', ' at the rate ', ' at sign ']) {
      t = t.replaceAll(p, ' @ ');
    }
    final b = StringBuffer();
    for (final tok in t.split(' ')) {
      if (tok.isEmpty) continue;
      if (tok == 'at' || tok == 'ایٹ' || tok == 'ad') {
        b.write('@');
      } else if (tok == 'dot' ||
          tok == 'point' ||
          tok == 'punkt' ||
          tok == 'ڈاٹ') {
        b.write('.');
      } else if (tok == 'underscore') {
        b.write('_');
      } else if (tok == 'dash' || tok == 'hyphen' || tok == 'minus') {
        b.write('-');
      } else if (_numberWords.containsKey(tok) && tok != 'do' && tok != 'ein') {
        b.write(_numberWords[tok]);
      } else {
        b.write(tok);
      }
    }
    return b.toString();
  }

  void _walk(Element root, void Function(Element e) f) {
    void visit(Element e) {
      f(e);
      e.visitChildren(visit);
    }

    visit(root);
  }

  String _textOf(Element root, {int maxLen = 160}) {
    final b = StringBuffer();
    void visit(Element e) {
      final w = e.widget;
      if (w is Text) {
        b.write(' ${w.data ?? w.textSpan?.toPlainText() ?? ''}');
      }
      if (b.length < maxLen) e.visitChildren(visit);
    }

    visit(root);
    return b.toString().trim();
  }

  Set<int> _iconsOf(Element root) {
    final out = <int>{};
    void visit(Element e) {
      final w = e.widget;
      if (w is Icon && w.icon != null) out.add(w.icon!.codePoint);
      e.visitChildren(visit);
    }

    visit(root);
    return out;
  }

  Rect? _onTopRect(Element el) {
    try {
      final ro = el.renderObject;
      if (ro is! RenderBox || !ro.attached || !ro.hasSize) return null;
      final size = ro.size;
      if (size.isEmpty) return null;
      final topLeft = ro.localToGlobal(Offset.zero);
      final center = ro.localToGlobal(size.center(Offset.zero));
      final view = WidgetsBinding.instance.platformDispatcher.implicitView;
      if (view == null) return null;
      final logical = view.physicalSize / view.devicePixelRatio;
      if (center.dx < 0 ||
          center.dy < 0 ||
          center.dx > logical.width ||
          center.dy > logical.height) {
        return null;
      }
      final result = HitTestResult();
      WidgetsBinding.instance.hitTestInView(result, center, view.viewId);
      for (final entry in result.path) {
        if (identical(entry.target, ro)) return topLeft & size;
      }
    } catch (e) {
      debugPrint('VoiceActions hit-test error: $e');
    }
    return null;
  }

  List<_Tap> _collectTaps() {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return [];
    final out = <_Tap>[];

    void add(Element e, String label, VoidCallback cb, {Set<int>? icons}) {
      out.add(_Tap(e, label, _norm(label), icons ?? _iconsOf(e), cb));
    }

    void visit(Element e, bool inBtn) {
      final w = e.widget;
      var nowIn = inBtn;
      if (w is ButtonStyleButton) {
        final cb = w.onPressed;
        if (cb != null) add(e, _textOf(e), cb);
        nowIn = true;
      } else if (w is IconButton) {
        final cb = w.onPressed;
        if (cb != null) add(e, w.tooltip ?? '', cb);
        nowIn = true;
      } else if (w is FloatingActionButton) {
        final cb = w.onPressed;
        if (cb != null && w.heroTag != 'global_voice_fab') {
          add(e, '${w.tooltip ?? ''} ${_textOf(e)}', cb);
        }
        nowIn = true;
      } else if (!inBtn && w is InkWell && w.onTap != null) {
        final label = _textOf(e, maxLen: 60);
        if (label.length <= 45) add(e, label, w.onTap!);
      } else if (!inBtn && w is GestureDetector && w.onTap != null) {
        final label = _textOf(e, maxLen: 60);
        if (label.length <= 45) add(e, label, w.onTap!);
      }
      e.visitChildren((c) => visit(c, nowIn));
    }

    visit(root, false);
    return out;
  }

  List<_Tap> _visibleTaps() {
    final res = <_Tap>[];
    for (final t in _collectTaps()) {
      final r = _onTopRect(t.el);
      if (r != null) {
        t.rect = r;
        res.add(t);
      }
    }
    res.sort((a, b) {
      final c = a.rect.top.compareTo(b.rect.top);
      return c != 0 ? c : a.rect.left.compareTo(b.rect.left);
    });
    return res;
  }

  List<String> _labels(List<String> en, List<String> trKeys) {
    final out = [...en];
    for (final k in trKeys) {
      final tr = k.tr;
      if (tr != k) out.add(tr);
    }
    return out;
  }

  List<_Tap> _pick(List<_Tap> taps, List<String> labels) {
    final keys = labels.map(_norm).where((e) => e.isNotEmpty).toList();
    return taps
        .where((t) => keys.any((k) => t.labelNorm.contains(k)))
        .toList();
  }

  /// Buttons that spend money or destroy data, as English translation keys.
  /// Their on-screen text follows the app language, so each is checked in
  /// the current language as well as by the English phrases below.
  static const _moneyKeys = [
    'place_order', 'Place Order (Cash on Delivery)', 'Pay Securely',
    'Cancel Order', 'Delete', 'Reject Order', 'Confirm Reject',
  ];

  bool _isMoney(String labelNorm) {
    final padded = ' $labelNorm ';
    for (final k in _moneyKeys) {
      final t = _norm(k.tr);
      if (t.isNotEmpty && labelNorm.contains(t)) return true;
    }
    return padded.contains('place order') ||
        padded.contains('confirm order') ||
        padded.contains(' pay ') ||
        padded.contains('pay securely') ||
        padded.contains('cancel order') ||
        padded.contains(' delete ') ||
        padded.contains('bestellung aufgeben') ||
        padded.contains('stornieren');
  }

  List<_Field> _collectFields() {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return [];
    final out = <_Field>[];
    _walk(root, (e) {
      if (e is StatefulElement && e.state is EditableTextState) {
        final st = e.state as EditableTextState;
        if (st.widget.readOnly) return;
        final tf = e.findAncestorWidgetOfExactType<TextField>();
        out.add(_Field(e, st, _fieldKind(st, tf), tf?.maxLength == 1));
      }
    });
    return out;
  }

  String _fieldKind(EditableTextState st, TextField? tf) {
    final w = st.widget;
    if (w.obscureText) return 'password';
    if (w.keyboardType == TextInputType.emailAddress) return 'email';
    if (w.keyboardType == TextInputType.phone) return 'phone';
    final deco = tf?.decoration;
    final sig = '${deco?.labelText ?? ''} ${deco?.hintText ?? ''}'
        .toLowerCase();
    if (sig.contains('email') || sig.contains('@')) return 'email';
    if (sig.contains('password')) return 'password';
    if (sig.contains('cnic')) return 'cnic';
    if (sig.contains('phone') || sig.contains('mobile') || sig.contains('03')) {
      return 'phone';
    }
    if (sig.contains('address') || sig.contains('street')) return 'address';
    if (sig.contains('search') || sig.contains('talaash')) return 'search';
    if (sig.contains('otp') || sig.contains('code')) return 'otp';
    if (sig.contains('name')) return 'name';
    final icon = deco?.prefixIcon;
    if (icon is Icon && icon.icon != null) {
      final cp = icon.icon!.codePoint;
      bool isIn(List<IconData> l) => l.any((i) => i.codePoint == cp);
      if (isIn([Icons.search, Icons.search_rounded])) {
        return 'search';
      }
      if (isIn([Icons.email_outlined, Icons.email, Icons.mail_outline])) {
        return 'email';
      }
      if (isIn([Icons.lock_outline, Icons.lock, Icons.lock_outlined])) {
        return 'password';
      }
      if (isIn([Icons.phone_outlined, Icons.phone, Icons.call])) {
        return 'phone';
      }
      if (isIn([
        Icons.person_outline,
        Icons.person,
        Icons.person_outline_rounded
      ])) {
        return 'name';
      }
      if (isIn([
        Icons.location_on_outlined,
        Icons.location_on,
        Icons.home_outlined
      ])) {
        return 'address';
      }
    }
    return 'text';
  }

  List<_Field> _visibleFields() {
    final res = <_Field>[];
    for (final f in _collectFields()) {
      final r = _onTopRect(f.el);
      if (r != null) {
        f.rect = r;
        res.add(f);
      }
    }
    res.sort((a, b) {
      final c = a.rect.top.compareTo(b.rect.top);
      return c != 0 ? c : a.rect.left.compareTo(b.rect.left);
    });
    return res;
  }

  _Field? _focusedField(List<_Field> fields) {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return null;
    final st = ctx.findAncestorStateOfType<EditableTextState>();
    if (st == null) return null;
    for (final f in fields) {
      if (identical(f.st, st)) return f;
    }
    return null;
  }

  void _setText(_Field f, String v) {
    final c = f.st.widget.controller;
    c.value = TextEditingValue(
      text: v,
      selection: TextSelection.collapsed(offset: v.length),
    );
    try {
      f.st.widget.onChanged?.call(v);
    } catch (_) {}
    try {
      Scrollable.ensureVisible(f.el, duration: const Duration(milliseconds: 250));
    } catch (_) {}
  }

  Future<void> _speakWait(VoiceIO io, String text) async {
    await io.speak(text);
    for (var i = 0; i < 60 && io.isSpeaking(); i++) {
      await Future.delayed(const Duration(milliseconds: 250));
    }
    await Future.delayed(const Duration(milliseconds: 250));
  }

  Future<void> _ask(VoiceIO io, String text, _Pending pending) async {
    _pending = pending;
    await _speakWait(io, text);
    await io.listen();
  }

  Future<void> _confirm(
    VoiceIO io, {
    required String spoken,
    required String title,
    required Future<void> Function() onYes,
  }) async {
    var done = false;
    Future<void> yes() async {
      if (done) return;
      done = true;
      _pending = null;
      if (Get.isDialogOpen == true) Get.back();
      await Future.delayed(const Duration(milliseconds: 250));
      await onYes();
    }

    void no() {
      if (done) return;
      done = true;
      _pending = null;
      if (Get.isDialogOpen == true) Get.back();
    }

    Get.dialog(
      AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
        ),
        content: Text(
          spoken,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18),
        ),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
        actions: [
          SizedBox(
            height: 56,
            width: 120,
            child: OutlinedButton(
              onPressed: () {
                no();
                io.speak(_t('cancelled'));
              },
              child: Text(_t('no'), style: const TextStyle(fontSize: 20)),
            ),
          ),
          SizedBox(
            height: 56,
            width: 120,
            child: ElevatedButton(
              onPressed: yes,
              child: Text(_t('yes'), style: const TextStyle(fontSize: 20)),
            ),
          ),
        ],
      ),
      barrierDismissible: false,
    );

    _pending = _Pending.confirm(yes, no);
    await _speakWait(io, spoken);
    await io.listen();
  }

  Future<bool> handle(VoiceIO io, String raw) async {
    if (_busy) return false;
    _busy = true;
    try {
      return await _handle(io, raw);
    } catch (e, s) {
      debugPrint('VoiceActions error: $e\n$s');
      return false;
    } finally {
      _busy = false;
    }
  }

  Future<bool> _handle(VoiceIO io, String raw) async {
    final text = _norm(raw);
    if (text.isEmpty) return false;

    final p = _pending;
    if (p != null) {
      _pending = null;
      if (await _handlePending(io, p, raw, text)) return true;
    }

    if (_has(text, _helpWords)) {
      await io.speak(_t('help'));
      return true;
    }

    if (await _tryDictation(io, raw, text)) return true;
    if (await _tryOrderFlow(io, text)) return true;
    if (await _tryAddToCart(io, text)) return true;
    if (await _tryCancelOrder(io, text)) return true;
    if (await _tryAccept(io, text)) return true;
    if (await _tryQuick(io, text)) return true;
    if (await _tryPress(io, text)) return true;
    return false;
  }

  Future<bool> _handlePending(
      VoiceIO io, _Pending p, String raw, String text) async {
    switch (p.type) {
      case 'confirm':
        if (_has(text, _yes)) {
          await p.yes!();
          return true;
        }
        p.no!();
        if (_has(text, _no)) {
          await io.speak(_t('cancelled'));
          return true;
        }
        return false;
      case 'value':
        if (_has(text, _no) && text.split(' ').length <= 2) {
          await io.speak(_t('cancelled'));
          return true;
        }
        await _fillKind(io, p.kind!, raw, text);
        return true;
      case 'choose':
        if (_has(text, _no) && text.split(' ').length <= 2) {
          await io.speak(_t('cancelled'));
          return true;
        }
        final o = _ordinal(text);
        final taps = p.taps ?? const <_Tap>[];
        if (o != null && taps.isNotEmpty) {
          final t = o == -1
              ? taps.last
              : (o - 1 < taps.length ? taps[o - 1] : null);
          if (t != null) {
            await _invokeTap(io, t);
            return true;
          }
        }
        return false;
    }
    return false;
  }

  Future<void> _invokeTap(VoiceIO io, _Tap t) async {
    if (_isMoney(t.labelNorm)) {
      final isCancel = t.labelNorm.contains('cancel') ||
          t.labelNorm.contains('stornieren');
      await _confirm(
        io,
        spoken: _t(isCancel ? 'confirm_cancel' : 'confirm_order'),
        title: _t(isCancel ? 'title_cancel' : 'title_order'),
        onYes: () async {
          try {
            t.invoke();
          } catch (e) {
            debugPrint('tap failed: $e');
          }
          await io.speak(_t('done'));
        },
      );
      return;
    }
    try {
      t.invoke();
    } catch (e) {
      debugPrint('tap failed: $e');
    }
    await io.speak(_t('done'));
  }

  Future<void> _tapFrom(VoiceIO io, List<_Tap> matches, String text) async {
    if (matches.isEmpty) {
      await io.speak(_t('no_button'));
      return;
    }
    final o = _ordinal(text);
    if (o != null) {
      final t = o == -1
          ? matches.last
          : (o - 1 < matches.length ? matches[o - 1] : null);
      if (t == null) {
        await io.speak(_t('no_button'));
        return;
      }
      await _invokeTap(io, t);
      return;
    }
    if (matches.length == 1) {
      await _invokeTap(io, matches.first);
      return;
    }
    await _ask(io, _t('which_one'), _Pending.choose(matches));
  }

  Future<bool> _tryDictation(VoiceIO io, String raw, String text) async {
    String? kind;
    for (final k in _kindOrder) {
      if (_has(text, _fieldWords[k]!)) {
        kind = k;
        break;
      }
    }
    final hasVerb = _has(text, _writeVerbs);
    final trimmed = _trimFillers(text);

    if (_has(text, [
      'forgot', 'forget', 'forgotten', 'bhool', 'bhul', 'bhool gaya',
      'bhul gaya', 'vergessen', 'reset', 'بھول'
    ])) {
      return false;
    }

    if (kind != null) {
      final words = _fieldWords[kind]!;
      final starts = words.any((w) {
        final n = _norm(w);
        return trimmed == n || trimmed.startsWith('$n ');
      });
      if (!hasVerb && !starts) return false;
      await _fillKind(io, kind, raw, text);
      return true;
    }

    if (hasVerb) {
      final value = _trimFillers(_remove(text, _writeVerbs));
      if (value.isEmpty) return false;
      final fields = _visibleFields();
      final f = _focusedField(fields);
      if (f == null) {
        await io.speak(_t('no_field'));
        return true;
      }
      if ((f.kind == 'password' || f.kind == 'otp') &&
          !allowSensitiveFields) {
        await io.speak(_t('sensitive_off'));
        return true;
      }
      _setText(f, _valueFor(f.kind, value));
      if (f.kind == 'password' || f.kind == 'otp') io.setTranscript('••••');
      await io.speak(_t('done'));
      return true;
    }
    return false;
  }

  String _valueFor(String kind, String value) {
    switch (kind) {
      case 'email':
        return _emailFrom(value);
      case 'password':
        return _emailFrom(value);
      case 'phone':
      case 'cnic':
      case 'otp':
        final d = _digits(value);
        return d.isEmpty ? value.replaceAll(' ', '') : d;
      case 'name':
        return value
            .split(' ')
            .where((w) => w.isNotEmpty)
            .map((w) => w[0].toUpperCase() + w.substring(1))
            .join(' ');
      default:
        return value.isEmpty ? value : value[0].toUpperCase() + value.substring(1);
    }
  }

  Future<void> _fillKind(
      VoiceIO io, String kind, String raw, String text) async {
    final sensitive = kind == 'password' || kind == 'otp';
    if (sensitive && !allowSensitiveFields) {
      await io.speak(_t('sensitive_off'));
      return;
    }

    var value = _remove(text, [..._fieldWords[kind]!, ..._writeVerbs]);
    value = _trimFillers(value);

    if (value.isEmpty) {
      await _ask(
        io,
        _t('ask_value').replaceAll('{k}', _kindName(kind)),
        _Pending.value(kind),
      );
      return;
    }

    final fields = _visibleFields();

    if (kind == 'otp') {
      final boxes = fields.where((f) => f.singleChar).toList();
      if (boxes.length >= 2) {
        final d = _digits(value);
        for (var i = 0; i < boxes.length && i < d.length; i++) {
          _setText(boxes[i], d[i]);
        }
        io.setTranscript('••••');
        await io.speak('${_kindName(kind)} ${_t('filled')}');
        return;
      }
    }

    _Field? target;
    for (final f in fields) {
      if (f.kind == kind) {
        target = f;
        break;
      }
    }
    target ??= () {
      final focused = _focusedField(fields);
      if (focused != null && focused.kind == 'text') return focused;
      return null;
    }();
    if (target == null && kind == 'otp') {
      for (final f in fields) {
        if (f.kind == 'phone' || f.kind == 'text') {
          target = f;
          break;
        }
      }
    }

    if (target == null && kind == 'search') {
      await io.speak('Searching for $value.');
      Get.to(() => SearchScreen(initialQuery: value));
      return;
    }

    if (target == null) {
      await io.speak(_t('no_field'));
      return;
    }

    _setText(target, _valueFor(kind, value));
    if (sensitive) io.setTranscript('••••');
    await io.speak('${_kindName(kind)} ${_t('filled')}');
  }

  Future<bool> _tryAddToCart(VoiceIO io, String text) async {
    final isAdd = (_has(text, _addVerbs) && _has(text, _cartWords)) ||
        _has(text, ['add to cart', 'cart mein add', 'cart me add']);
    if (!isAdd) return false;

    final leftover = _trimFillers(_remove(text, [
      ..._addVerbs,
      ..._cartWords,
      'to',
      'in',
      'into',
      'mein',
      'me',
      'ko',
      'isko',
      'is',
      'ise',
      'yeh',
      'ye',
      'in den',
      'den',
    ]));

    if (await handleMultipleItems(io, leftover, add: true)) return true;

    final quantity = _quantityIn(text);
    final words = ProductMatcher.tokens(leftover)
        .where((w) => !_numberWords.containsKey(w) && int.tryParse(w) == null)
        .toList();

    if (words.isNotEmpty && Get.isRegistered<ProductController>()) {
      final products = ProductController.to.allProducts;
      final result = ProductMatcher.match(
        words.join(' '),
        products,
        categoryNames: products.map((p) => p.category).toSet(),
        preferredCategory: VoiceContext.fresh ? VoiceContext.activeCategory : null,
      );
      if (result.isExact && result.exact.length == 1) {
        await addProductToCart(io, result.exact.first, quantity: quantity);
        return true;
      }
      if (result.products.isNotEmpty) {
        final items = result.products;
        VoiceContext.showResults(items, category: result.category, addQuantity: quantity);
        Get.to(() => SearchScreen(
              initialQuery: result.query,
              voiceResults: items,
              voiceNote: result.isExact
                  ? 'Which one should I add? Say first, second or third.'
                  : 'No exact match for "${result.query}". Closest related products:',
              highlightId: items.first.id,
            ));
        await io.speak(
          '${result.isExact ? 'I found ${items.length} matching products' : 'No exact match. The closest related products are'}: '
          '${items.take(3).map((p) => p.name).join(', ')}. Which one should I add? Say first, second or third.',
        );
        return true;
      }
      if (words.length > 1 || leftover.length > 6) {
        await io.speak('Sorry, "${words.join(' ')}" is not available right now.');
        return true;
      }
    }

    final labels = _labels(
      ['add to cart', 'add another', 'in den warenkorb'],
      ['add_to_cart'],
    );
    var taps = _pick(_visibleTaps(), labels);
    if (taps.isEmpty) {
      final cartIcons = {
        Icons.add_shopping_cart.codePoint,
        Icons.add_shopping_cart_rounded.codePoint,
      };
      taps = _visibleTaps()
          .where((t) => t.icons.any(cartIcons.contains))
          .toList();
    }
    if (taps.isEmpty && VoiceContext.fresh && VoiceContext.focusedProduct != null) {
      await addProductToCart(io, VoiceContext.focusedProduct!, quantity: quantity);
      return true;
    }
    await _tapFrom(io, taps, text);
    return true;
  }

  Future<bool> _tryOrderFlow(VoiceIO io, String text) async {
    final isCheckout = _has(text, _checkoutWords);
    var isPlace = _has(text, _placeWords);
    if (!isPlace && _has(text, _orderWord) && _has(text, _doWords)) {
      final leftover = _trimFillers(_remove(text, [
        ..._orderWord,
        ..._doWords,
        'abhi',
        'ab',
        'isko',
        'ise',
        'mera',
        'میری',
        'please',
      ]));
      isPlace = leftover.isEmpty;
    }
    if (!isCheckout && !isPlace) return false;

    final placeLabels = _labels(
      ['place order', 'confirm order', 'bestellung aufgeben'],
      ['place_order', 'Place Order (Cash on Delivery)'],
    );
    final checkoutLabels = _labels(
      ['proceed to checkout', 'checkout', 'zur kasse'],
      ['checkout', 'Proceed to Checkout'],
    );

    var openedCart = false;
    var announced = false;
    for (var step = 0; step < 6; step++) {
      final taps = _visibleTaps();

      final place = _pick(taps, placeLabels);
      if (place.isNotEmpty) {
        if (isPlace) {
          await _invokeTap(io, place.first);
        } else {
          await io.speak(
            'You are at checkout. Check your delivery address and delivery speed. '
            'Payment is Cash on Delivery. Say "place order" when you are ready, and I will ask you to confirm.',
          );
        }
        return true;
      }

      final co = _pick(taps, checkoutLabels);
      if (co.isNotEmpty) {
        if (!announced) {
          announced = true;
          await io.speak(_t('going_checkout'));
        }
        try {
          co.first.invoke();
        } catch (_) {}
        await Future.delayed(const Duration(milliseconds: 1000));
        continue;
      }

      if (!openedCart) {
        openedCart = true;
        await io.speak(_t('opening_cart'));
        Get.to(() => const CartScreen());
        await Future.delayed(const Duration(milliseconds: 1000));
        continue;
      }
      break;
    }
    await io.speak(_t('cant_checkout'));
    return true;
  }

  Future<bool> _tryCancelOrder(VoiceIO io, String text) async {
    if (!_has(text, _cancelOrderWords)) return false;
    final taps = _pick(
      _visibleTaps(),
      _labels(['cancel order', 'bestellung stornieren'], ['Cancel Order']),
    );
    if (taps.isEmpty) {
      await io.speak(_t('open_orders'));
      return true;
    }
    await _tapFrom(io, taps, text);
    return true;
  }

  Future<bool> _tryAccept(VoiceIO io, String text) async {
    if (!_has(text, _acceptWords)) return false;
    final taps = _pick(
      _visibleTaps(),
      _labels(['accept order', 'accept job', 'accept', 'annehmen'],
          ['Accept Order', 'Accept Job', 'Accept Errand']),
    );
    if (taps.isEmpty) return false;
    await _tapFrom(io, taps, text);
    return true;
  }

  Future<bool> _tryQuick(VoiceIO io, String text) async {
    for (final q in _quick) {
      if (!_has(text, q[0])) continue;
      final leftover = _trimFillers(_remove(text, [...q[0], 'button', 'dabao']));
      if (leftover.isNotEmpty) continue;
      final taps = _pick(_visibleTaps(), _labels(q[1], q[2]));
      if (taps.isEmpty) continue;
      await _tapFrom(io, taps, text);
      return true;
    }
    return false;
  }

  Future<bool> _tryPress(VoiceIO io, String text) async {
    if (!_has(text, _pressVerbs)) return false;
    final label = _trimFillers(_remove(text, [..._pressVerbs, ..._buttonWords]));
    if (label.length < 2) return false;
    final taps = _visibleTaps()
        .where((t) => t.labelNorm.isNotEmpty && t.labelNorm.contains(label))
        .toList();
    if (taps.isEmpty) {
      await io.speak(_t('no_button'));
      return true;
    }
    await _tapFrom(io, taps, text);
    return true;
  }
}