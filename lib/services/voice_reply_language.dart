class VoiceReplyLanguage {
  VoiceReplyLanguage._();

  static const _romanUrdu = <String>{
    'karo', 'kro', 'kar', 'kardo', 'krdo', 'dikhao', 'dikha', 'dikhaye', 'dikhayen',
    'kholo', 'khol', 'chahiye', 'chahye', 'chaiye', 'mujhe', 'mjhe', 'mera', 'meri',
    'mere', 'hai', 'hain', 'kya', 'kia', 'kaise', 'kese', 'kahan', 'kidhar', 'batao',
    'btao', 'mangwao', 'mangwa', 'wala', 'wali', 'aur', 'nahi', 'nai', 'kitna',
    'kitne', 'kitni', 'sasta', 'jao', 'chalo', 'hatao', 'nikalo', 'badhao', 'ghatao',
    'kam', 'zyada', 'abhi', 'yahan', 'wahan', 'sab', 'saare', 'dekhna', 'dekhao',
    'lao', 'do', 'de', 'ka', 'ki', 'ko', 'se', 'pe', 'par', 'mein', 'me',
  };

  static const _weak = <String>{'do', 'de', 'ka', 'ki', 'ko', 'se', 'pe', 'par', 'mein', 'me', 'kam', 'sab'};

  static final _urduScript = RegExp(r'[؀-ۿ]');

  static String detect(String spoken, {String appLanguage = 'en'}) {
    if (_urduScript.hasMatch(spoken)) return 'ur';
    final words = spoken.toLowerCase().split(RegExp(r'[^a-z]+')).where((w) => w.isNotEmpty).toList();
    final strong = words.where((w) => _romanUrdu.contains(w) && !_weak.contains(w)).length;
    final weak = words.where(_weak.contains).length;
    if (strong >= 1 && (strong + weak) >= 1) return 'ur';
    if (appLanguage == 'de') return 'de';
    return 'en';
  }

  static String? toUrdu(String english) {
    final t = english.trim();
    final exact = _urExact[t];
    if (exact != null) return exact;
    for (final (re, build) in _urPatterns) {
      final m = re.firstMatch(t);
      if (m != null) return build(m);
    }
    return null;
  }

  static const _urExact = <String, String>{
    'Opening your cart.': 'آپ کا کارٹ کھول رہا ہوں۔',
    'Opening your cart. Tap Proceed to Checkout when you are ready.':
        'آپ کا کارٹ کھول رہا ہوں۔ تیار ہوں تو چیک آؤٹ پر ٹیپ کریں۔',
    'Opening your orders.': 'آپ کے آرڈرز کھول رہا ہوں۔',
    'Opening your orders. Tap your active order to track it live.':
        'آپ کے آرڈرز کھول رہا ہوں۔ لائیو ٹریکنگ کے لیے اپنے موجودہ آرڈر پر ٹیپ کریں۔',
    'Opening your profile.': 'آپ کی پروفائل کھول رہا ہوں۔',
    'Opening Personal Services.': 'ذاتی سروسز کھول رہا ہوں۔',
    'Opening your notifications.': 'آپ کی اطلاعات کھول رہا ہوں۔',
    'Opening your saved addresses.': 'آپ کے محفوظ پتے کھول رہا ہوں۔',
    'Opening your saved stores.': 'آپ کی محفوظ دکانیں کھول رہا ہوں۔',
    'Opening your coupons.': 'آپ کے کوپن کھول رہا ہوں۔',
    'Opening the help center.': 'ہیلپ سینٹر کھول رہا ہوں۔',
    'Scrolling down.': 'نیچے جا رہا ہوں۔',
    'Scrolling up.': 'اوپر جا رہا ہوں۔',
    'Scrolled to the top.': 'سب سے اوپر پہنچ گئے۔',
    'No scrollable list found on this screen.': 'اس اسکرین پر کوئی فہرست نہیں ملی۔',
    'Your cart is empty.': 'آپ کا کارٹ خالی ہے۔',
    'Consulting TezRider AI Assistant...': 'تیز رائیڈر AI اسسٹنٹ سے پوچھ رہا ہوں...',
    'Please search for a product first, then tell me which one you want.':
        'پہلے کوئی چیز تلاش کریں، پھر بتائیں کون سی چاہیے۔',
    'I could not load the categories right now. Please check your connection.':
        'ابھی کیٹیگریز لوڈ نہیں ہو سکیں۔ براہ کرم انٹرنیٹ چیک کریں۔',
    'For your financial safety, voice commands cannot submit payments or cancel orders directly. Please tap the screen to confirm.':
        'آپ کی مالی حفاظت کے لیے آواز سے ادائیگی یا آرڈر منسوخ نہیں ہو سکتا۔ تصدیق کے لیے اسکرین پر ٹیپ کریں۔',
    'Passcodes and OTPs cannot be handled via voice.': 'پاس کوڈ اور OTP آواز سے نہیں بتائے جا سکتے۔',
    'Language changed to English.': 'زبان انگریزی میں تبدیل ہو گئی ہے۔',
  };

  static final List<(RegExp, String Function(RegExpMatch))> _urPatterns = [
    (RegExp(r'^(.+) is available for PKR (\d+)\. Opening it now\.$'),
        (m) => '${m[1]} دستیاب ہے، قیمت ${m[2]} روپے۔ کھول رہا ہوں۔'),
    (RegExp(r'^(.+), PKR (\d+)\. Opening it now\.$'), (m) => '${m[1]}، قیمت ${m[2]} روپے۔ کھول رہا ہوں۔'),
    (RegExp(r'^(.+) was removed from your cart\.$'), (m) => '${m[1]} کارٹ سے ہٹا دیا گیا۔'),
    (RegExp(r'^Increased quantity for (.+)\.$'), (m) => '${m[1]} کی تعداد بڑھا دی گئی۔'),
    (RegExp(r'^Decreased quantity for (.+)\.$'), (m) => '${m[1]} کی تعداد کم کر دی گئی۔'),
    (RegExp(r'^Which cart item should I (remove|update)\? Please say its name\.$'),
        (m) => 'کارٹ کی کون سی چیز ${m[1] == 'remove' ? 'ہٹاؤں' : 'تبدیل کروں'}؟ اس کا نام بتائیں۔'),
    (RegExp(r'^Sorry, "(.+)" is not available on TezRider right now\..*$'),
        (m) => 'معذرت، "${m[1]}" ابھی تیز رائیڈر پر دستیاب نہیں۔ کوئی اور نام آزمائیں۔'),
    (RegExp(r'^We have (\d+) categories: (.+)\. Which one would you like to open\?$'),
        (m) => 'ہمارے پاس ${m[1]} کیٹیگریز ہیں: ${m[2]}۔ کون سی کھولوں؟'),
    (RegExp(r'^Opening (.+)\. There are no products available in .+ right now\.$'),
        (m) => '${m[1]} کھول رہا ہوں۔ ابھی اس میں کوئی چیز دستیاب نہیں۔'),
    (RegExp(r'^Opening (.+)\. (\d+) products? (?:is|are) available\.$'),
        (m) => '${m[1]} کھول رہا ہوں۔ ${m[2]} چیزیں دستیاب ہیں۔'),
    (RegExp(r'^There (?:is only one result|are only (\d+) results)\. Please choose again\.$'),
        (m) => 'صرف ${m[1] ?? 'ایک'} نتیجے ہیں۔ دوبارہ انتخاب کریں۔'),
    (RegExp(r'^I found (\d+) matching products: (.+?)(, and more)?\. Which one should I add\? Say first, second or third\.$'),
        (m) => '${m[1]} چیزیں ملیں: ${m[2]}۔ کون سی شامل کروں؟ پہلی، دوسری یا تیسری کہیں۔'),
    (RegExp(r'^I found (\d+) matching products: (.+?)(, and more)?\. Say first, second or third to open one\.$'),
        (m) => '${m[1]} چیزیں ملیں: ${m[2]}۔ کھولنے کے لیے پہلی، دوسری یا تیسری کہیں۔'),
    (RegExp(r'^I could not find an exact match for (.+)\. The closest related products are: (.+)\.$'),
        (m) => '${m[1]} بالکل نہیں ملا۔ ملتی جلتی چیزیں یہ ہیں: ${m[2]}۔'),
    (RegExp(r'^Added (.+) to your cart\.(?: (.+) (?:is|are) not available right now\.)? Say "go to checkout" when you are ready\.$'),
        (m) => '${m[1]} کارٹ میں ڈال دیے گئے۔${m[2] != null ? ' ${m[2]} ابھی دستیاب نہیں۔' : ''} تیار ہوں تو "چیک آؤٹ" کہیں۔'),
    (RegExp(r'^Sorry, none of these are available right now: (.+)\.$'),
        (m) => 'معذرت، ان میں سے کوئی چیز ابھی دستیاب نہیں: ${m[1]}۔'),
    (RegExp(r'^I found (.+?)\.(?: (.+) (?:is|are) not available right now\.)? Say "add to cart" with a name to add one\.$'),
        (m) => 'یہ چیزیں ملیں: ${m[1]}۔${m[2] != null ? ' ${m[2]} ابھی دستیاب نہیں۔' : ''} کسی کو شامل کرنے کے لیے اس کا نام لے کر "کارٹ میں ڈالو" کہیں۔'),
  ];
}
