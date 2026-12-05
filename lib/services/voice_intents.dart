import '../models/product_model.dart';
import 'product_matcher.dart';

enum VoiceIntentType {
  howTo,
  showCategories,
  openCategory,
  cart,
  checkout,
  orders,
  trackOrder,
  profile,
  personalServices,
  notifications,
  addresses,
  savedStores,
  coupons,
  helpCenter,
  chooseResult,
  productSearch,
  none,
}

class VoiceIntent {
  final VoiceIntentType type;

  final String? category;

  final String? query;

  final String? topic;

  final int? position;

  const VoiceIntent(this.type, {this.category, this.query, this.topic, this.position});

  @override
  String toString() => 'VoiceIntent($type, category: $category, query: $query, topic: $topic, position: $position)';
}

class VoiceContext {
  VoiceContext._();

  static List<ProductModel> lastResults = const [];
  static ProductModel? focusedProduct;
  static String? activeCategory;

  static int? pendingAddQuantity;
  static DateTime? _at;

  static void showResults(List<ProductModel> results, {String? category, int? addQuantity}) {
    lastResults = List.unmodifiable(results);
    activeCategory = category ?? activeCategory;
    pendingAddQuantity = addQuantity;
    focusedProduct = results.length == 1 ? results.first : null;
    _at = DateTime.now();
  }

  static void focus(ProductModel p) {
    focusedProduct = p;
    activeCategory = p.category;
    _at = DateTime.now();
  }

  static bool get fresh => _at != null && DateTime.now().difference(_at!) < const Duration(minutes: 10);

  static void clear() {
    lastResults = const [];
    focusedProduct = null;
    activeCategory = null;
    pendingAddQuantity = null;
    _at = null;
  }
}

class VoiceIntentParser {
  VoiceIntentParser._();

  static String norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}\s]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static bool has(String text, Iterable<String> phrases) {
    final padded = ' $text ';
    for (final p in phrases) {
      if (padded.contains(' ${norm(p)} ')) return true;
    }
    return false;
  }

  static String remove(String text, Iterable<String> phrases) {
    var padded = ' $text ';
    final sorted = [...phrases]..sort((a, b) => b.length.compareTo(a.length));
    for (final p in sorted) {
      final n = ' ${norm(p)} ';
      while (padded.contains(n)) {
        padded = padded.replaceFirst(n, ' ');
      }
    }
    return padded.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static const _question = [
    'how', 'how do i', 'how can i', 'how to', 'kaise', 'kese', 'kaisay', 'kesay', 'kis tarah',
    'kya tareeqa', 'tareeqa', 'tarika', 'process', 'steps', 'guide me', 'samjhao', 'bataiye kaise',
    'کیسے', 'طریقہ',
    'wie', 'wie kann ich', 'wie geht',
  ];
  static const _categoryWords = [
    'category', 'categories', 'catagory', 'catagories', 'categry', 'section', 'sections', 'departments',
    'کیٹیگری', 'کیٹیگریز',
    'کیٹیگریاں', 'اقسام', 'kategorie', 'kategorien',
  ];
  static const _cartWords = ['cart', 'kart', 'tokri', 'basket', 'shopping bag', 'کارٹ', 'ٹوکری',
    'warenkorb', 'einkaufswagen',
  ];
  static const _checkoutWords = ['checkout', 'check out', 'chekout', 'چیک آؤٹ',
    'چیک آوٹ', 'kasse', 'zur kasse',
  ];
  static const _orderHistory = [
    'my orders', 'previous orders', 'previous order', 'past orders', 'order history', 'orders history',
    'old orders', 'purane orders', 'purane order', 'pichle orders', 'pichle order', 'mere orders',
    'meray orders', 'all orders', 'orders dikhao', 'recent orders', 'میرے آرڈر', 'پرانے آرڈر',
    'میرے آرڈرز', 'پچھلے آرڈر', 'پچھلے آرڈرز', 'پرانے آرڈرز', 'آرڈر ہسٹری', 'آرڈرز دکھاؤ', 'meine bestellungen', 'bestellverlauf', 'alte bestellungen', 'bestellungen',
  ];
  static const _track = ['track', 'tracking', 'where is my order', 'order kahan', 'kahan hai mera order', 'ٹریک',
    'ٹریکنگ', 'ٹریک کرو', 'کہاں ہے', 'کہاں پہنچا', 'verfolgen', 'sendungsverfolgung', 'wo ist meine bestellung', 'wo ist',
  ];
  static const _profile = ['profile', 'my account', 'mera account', 'account settings', 'settings', 'پروفائل',
    'میرا اکاؤنٹ', 'اکاؤنٹ', 'ترتیبات', 'سیٹنگز', 'سیٹنگ', 'profil', 'mein konto', 'konto', 'einstellungen',
  ];
  static const _personal = [
    'personal service', 'personal services', 'personal errand', 'personal errands', 'errands', 'errand',
    'pick and drop', 'shakhsi', 'personal sahulat',
    'ذاتی سروس', 'ذاتی سروسز', 'ذاتی کام', 'پک اینڈ ڈراپ', 'persönliche aufträge', 'persönlicher auftrag', 'besorgungen', 'botengang',
  ];
  static const _notifications = ['notifications', 'notification', 'alerts', 'inbox notifications',
    'نوٹیفیکیشن', 'نوٹیفیکیشنز', 'اطلاعات', 'benachrichtigungen', 'benachrichtigung', 'mitteilungen',
  ];
  static const _addresses = ['saved addresses', 'my addresses', 'address book', 'mere address', 'addresses',
    'محفوظ پتے', 'میرے پتے', 'پتے', 'adressen', 'meine adressen', 'gespeicherte adressen',
  ];
  static const _savedStores = ['saved stores', 'favourite stores', 'favorite stores', 'favourite vendors', 'favorite vendors', 'saved shops',
    'پسندیدہ دکانیں', 'محفوظ دکانیں', 'پسندیدہ', 'favoriten', 'lieblingsgeschäfte', 'gespeicherte geschäfte',
  ];
  static const _coupons = ['coupons', 'coupon', 'promo', 'promo code', 'discounts', 'vouchers',
    'کوپن', 'کوپنز', 'ڈسکاؤنٹ', 'رعایت', 'gutschein', 'gutscheine', 'rabatt', 'rabatte',
  ];
  static const _helpCenter = ['help center', 'help centre', 'support', 'customer support', 'contact support',
    'مدد مرکز', 'سپورٹ', 'ہیلپ سینٹر', 'hilfe', 'hilfe center', 'kundendienst',
  ];
  static const _navVerbs = [
    'show', 'show me', 'open', 'take me to', 'go to', 'display', 'see', 'view', 'list', 'browse',
    'dikhao', 'dikhado', 'dikhawo', 'dikha do', 'kholo', 'khol do', 'open karo', 'open karke do',
    'open kar do', 'le chalo', 'le jao', 'tak le chalo', 'par le chalo', 'pe le chalo', 'chalo',
    'دکھاؤ', 'دکھائیں', 'دکھا دو', 'دکھاو', 'کھولو', 'کھولیں', 'کھول دو', 'لے چلو', 'لے جاؤ', 'جاؤ', 'چلو', 'zeige', 'zeig', 'zeig mir', 'zeige mir', 'öffne', 'öffnen', 'gehe zu', 'geh zu', 'anzeigen',
  ];

  /// Words that ask for a particular personal errand (opens that service).
  static const errandServiceWords = <String, List<String>>{
    'documents': [
      'document', 'documents', 'kagaz', 'kaghaz', 'kaghzat', 'kagzat', 'papers', 'file deliver',
      'دستاویز', 'دستاویزات', 'کاغذات', 'کاغذ', 'dokumente', 'dokument',
    ],
    'parcel': [
      'gift', 'gifts', 'tohfa', 'tohfe', 'send parcel', 'send a parcel', 'parcel bhejna', 'parcel bhejo',
      'courier', 'تحفہ', 'تحفے', 'گفٹ', 'geschenk', 'paket senden',
    ],
    'tailor': ['tailor', 'darzi', 'silai', 'stitching', 'سلائی', 'درزی', 'ٹیلر', 'schneider'],
    'pick_drop': ['pick and drop', 'pick drop', 'پک اینڈ ڈراپ'],
    'market_shopping': ['bazaar', 'bazar', 'sabzi mandi', 'market shopping', 'بازار'],
    'store_pickup': ['store pickup', 'shop pickup', 'outlet pickup'],
  };

  static String? errandService(String text) {
    final t = norm(text);
    for (final e in errandServiceWords.entries) {
      if (has(t, e.value)) return e.key;
    }
    return null;
  }

  /// Urdu command words removed before an Urdu product name is romanised
  /// ("ماسک آرڈر کرو" → "ماسک" → "mask").
  static const _urduFillers = [
    'آرڈر', 'آڈر', 'کرو', 'کریں', 'کر', 'کردو', 'دو', 'دیں', 'دے', 'منگواؤ', 'منگوا', 'منگوانا',
    'منگوائیں', 'منگوا دو', 'چاہیے', 'چاہئے', 'میرے', 'لیے', 'لئے', 'مجھے', 'ہے', 'ہیں', 'کرنا',
    'بھی', 'ایک', 'پلیز', 'مہربانی', 'برائے', 'لا', 'لاؤ', 'خریدو', 'خرید',
  ];

  static const _categoryAliases = <String, List<String>>{
    'food': ['essen', 'کھانے', 'khana', 'khaana', 'meals', 'restaurant', 'restaurants', 'کھانا'],
    'pharmacy': ['دوا', 'دوائیں', 'apotheke', 'medikamente', 'medizin', 'medicine', 'medicines', 'dawai', 'dawa', 'davai', 'medical', 'دوائی'],
    'grocery': ['گروسری', 'سبزی', 'lebensmittel', 'groceries', 'grosri', 'kirana', 'sabzi', 'mart', 'سودا'],
    'ice cream': ['icecream', 'kulfi'],
    'personal errands': ['personal services', 'personal service'],
  };

  static const _ordinals = <int, List<String>>{
    1: ['first', '1st', 'first one', 'pehla', 'pehle', 'pehli', 'pehla wala', 'number one', 'پہلا', 'erste', 'ersten'],
    2: ['second', '2nd', 'second one', 'doosra', 'dusra', 'doosri', 'number two', 'دوسرا', 'zweite', 'zweiten'],
    3: ['third', '3rd', 'third one', 'teesra', 'tisra', 'teesri', 'number three', 'تیسرا', 'dritte', 'dritten'],
    4: ['fourth', '4th', 'chautha', 'chauthi', 'چوتھا', 'vierte'],
    5: ['fifth', '5th', 'panchwa', 'پانچواں', 'fünfte'],
    -1: ['last', 'last one', 'aakhri', 'akhri', 'آخری', 'letzte', 'letzten'],
  };

  static int? ordinal(String text) {
    final t = norm(text);
    for (final e in _ordinals.entries) {
      if (has(t, e.value)) {
        final rest = remove(t, [
          ...e.value, 'one', 'wala', 'wali', 'the', 'select', 'choose', 'open', 'add', 'this', 'please',
          'item', 'product', 'karo', 'kar do', 'do', 'cart', 'to', 'in', 'mein', 'me', 'ko', 'pick', 'lo', 'le lo',
        ]);
        if (rest.split(' ').where((w) => w.isNotEmpty).length <= 1) return e.key;
      }
    }
    return null;
  }

  static String? findCategory(String text, List<String> categoryNames) {
    final t = norm(text);
    final sorted = [...categoryNames]..sort((a, b) => b.length.compareTo(a.length));
    for (final c in sorted) {
      final n = norm(c);
      if (n.isEmpty) continue;
      final singular = ProductMatcher.singular(n);
      if (has(t, [n, '${singular}s', singular])) return c;
    }
    for (final e in _categoryAliases.entries) {
      if (!has(t, e.value)) continue;
      for (final c in categoryNames) {
        if (norm(c) == e.key) return c;
      }
    }
    return null;
  }

  static String? _howTopic(String t) {
    if (has(t, _track)) return 'track';
    if (has(t, _checkoutWords)) return 'checkout';
    if (has(t, [..._cartWords, 'add to cart', 'add'])) return 'cart';
    if (has(t, ['order', 'place', 'buy', 'purchase', 'aarder', 'آرڈر', 'mangwa', 'mangwana'])) return 'order';
    return null;
  }

  static VoiceIntent parse(String raw, {List<String> categoryNames = const []}) {
    final t = norm(raw);
    if (t.isEmpty) return const VoiceIntent(VoiceIntentType.none);

    if (has(t, _question)) {
      final topic = _howTopic(t);
      if (topic != null) return VoiceIntent(VoiceIntentType.howTo, topic: topic);
    }

    final pos = ordinal(t);
    if (pos != null) return VoiceIntent(VoiceIntentType.chooseResult, position: pos);

    if (has(t, _orderHistory)) return const VoiceIntent(VoiceIntentType.orders);
    if (has(t, _track) && has(t, ['order', 'orders', 'delivery', 'parcel', 'آرڈر', 'آرڈرز', 'ڈیلیوری', 'پارسل', 'bestellung', 'lieferung', 'paket'])) {
      return const VoiceIntent(VoiceIntentType.trackOrder);
    }
    if (has(t, _checkoutWords)) return const VoiceIntent(VoiceIntentType.checkout);
    if (has(t, _cartWords) && !has(t, ['add', 'daal', 'daalo', 'dalo', 'remove', 'hatao', 'nikalo'])) {
      return const VoiceIntent(VoiceIntentType.cart);
    }
    // A named errand ("documents bhejne hain", "gift bhejna hai", "darzi")
    // opens that service; "personal errands" alone opens the list.
    final service = errandService(t);
    if (service != null) return VoiceIntent(VoiceIntentType.personalServices, topic: service);
    if (has(t, _personal)) return const VoiceIntent(VoiceIntentType.personalServices);
    if (has(t, _savedStores)) return const VoiceIntent(VoiceIntentType.savedStores);
    if (has(t, _addresses)) return const VoiceIntent(VoiceIntentType.addresses);
    if (has(t, _notifications)) return const VoiceIntent(VoiceIntentType.notifications);
    if (has(t, _coupons)) return const VoiceIntent(VoiceIntentType.coupons);
    if (has(t, _helpCenter)) return const VoiceIntent(VoiceIntentType.helpCenter);
    if (has(t, _profile)) return const VoiceIntent(VoiceIntentType.profile);

    final category = findCategory(t, categoryNames);
    final rest = ProductMatcher.tokens(
      remove(t, [..._navVerbs, ..._categoryWords, if (category != null) category]),
    ).where((w) {
      if (category == null) return true;
      final ct = ProductMatcher.tokens(category, dropStopWords: false);
      return !ct.contains(w);
    }).where((w) {
      for (final e in _categoryAliases.entries) {
        if (category != null && norm(category) == e.key && e.value.map(norm).contains(w)) return false;
      }
      return true;
    }).toList();

    if (category == null && has(t, _categoryWords)) {
      return const VoiceIntent(VoiceIntentType.showCategories);
    }
    if (category != null && rest.isEmpty) {
      return VoiceIntent(VoiceIntentType.openCategory, category: category);
    }

    final productWords = ProductMatcher.tokens(t);
    if (productWords.isNotEmpty) {
      var query = (category != null ? rest : productWords).join(' ');
      // Urdu speech: drop the command words, then spell the product in
      // Roman letters so English product names still match.
      if (ProductMatcher.hasUrduScript(query)) {
        query = ProductMatcher.romanizeUrdu(remove(query, _urduFillers));
        if (query.isEmpty && category != null) {
          return VoiceIntent(VoiceIntentType.openCategory, category: category);
        }
      }
      if (query.isEmpty) return const VoiceIntent(VoiceIntentType.none);
      return VoiceIntent(
        VoiceIntentType.productSearch,
        category: category,
        query: query,
      );
    }
    return const VoiceIntent(VoiceIntentType.none);
  }

  static List<String> guideSteps(String topic) {
    switch (topic) {
      case 'track':
        return const [
          'Open My Orders — say "show my orders".',
          'Tap your active order to open live tracking.',
          'You will see each stage: accepted, preparing, rider assigned, picked up and on the way.',
          'When the rider arrives, share your delivery OTP to complete the delivery.',
        ];
      case 'cart':
        return const [
          'Find the product — say its name, for example "show me cord set".',
          'Open the product you want.',
          'Tap Add to Cart, or say "add this to cart". You can say a quantity like "add two".',
          'Say "open my cart" to review your items.',
        ];
      case 'checkout':
        return const [
          'Open your cart — say "open my cart".',
          'Check your items and quantities.',
          'Tap Proceed to Checkout, or say "go to checkout".',
          'Confirm your delivery address and delivery speed.',
          'Payment is Cash on Delivery.',
          'Tap Place Order. I always ask for your confirmation before placing it.',
        ];
      default:
        return const [
          'Find a product — say its name, for example "show me hummus cream".',
          'Pick the right product from the results and open it.',
          'Add it to your cart and choose the quantity.',
          'Open your cart and tap Proceed to Checkout.',
          'Confirm your address and delivery speed. Payment is Cash on Delivery.',
          'Tap Place Order. I will ask you to confirm before the order is placed.',
        ];
    }
  }

  static String guideTitle(String topic) => switch (topic) {
        'track' => 'How to track your order',
        'cart' => 'How to add items to your cart',
        'checkout' => 'How to check out',
        _ => 'How to place an order',
      };
}
