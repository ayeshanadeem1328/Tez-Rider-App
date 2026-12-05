import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_tts/flutter_tts.dart';
import 'language_controller.dart';
import 'product_controller.dart';
import '../screens/customer/cart_screen.dart';
import '../screens/customer/order_history_screen.dart';
import '../screens/customer/profile_screen.dart';
import '../screens/customer/notifications_screen.dart';
import '../screens/customer/saved_addresses_screen.dart';
import '../screens/customer/saved_stores_screen.dart';
import '../screens/customer/coupons_screen.dart';
import '../screens/customer/help_center_screen.dart';
import '../screens/search_screen.dart';
import '../screens/ai_assistant_screen.dart';
import '../services/voice_actions.dart';
import '../controllers/cart_controller.dart';
import '../models/product_model.dart';
import '../screens/customer/personal_errands_screen.dart';
import '../models/personal_errand_model.dart';
import '../services/category_service.dart';
import '../services/product_matcher.dart';
import '../services/voice_reply_language.dart';
import '../services/voice_intents.dart';
import '../widgets/voice_guide_sheet.dart';
import '../screens/product_detail_screen.dart';

enum VoiceStatus { idle, listening, thinking, speaking, error }

class VoiceController extends GetxController {
  static VoiceController get to => Get.find();

  final status = VoiceStatus.idle.obs;
  final currentTranscript = ''.obs;
  final lastResponse = ''.obs;
  final isVoiceEnabled = true.obs;

  /// True while the customer home tab shows its own mic in the header; the
  /// floating mic hides there (it still shows on every other screen).
  final micInHeader = false.obs;

  final stt.SpeechToText _speech = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();
  bool _speechInitialized = false;

  ScrollController? _activeScrollController;

  @override
  void onInit() {
    super.onInit();
    _initTts();
  }

  void registerScrollController(ScrollController c) {
    _activeScrollController = c;
  }

  void unregisterScrollController(ScrollController c) {
    if (_activeScrollController == c) {
      _activeScrollController = null;
    }
  }

  Future<void> _initTts() async {
    try {
      await _tts.setPitch(1.0);
      await _tts.setSpeechRate(0.48);
      await _tts.setVolume(1.0);

      _tts.setStartHandler(() {
        status.value = VoiceStatus.speaking;
      });
      _tts.setCompletionHandler(() {
        if (status.value == VoiceStatus.speaking) {
          status.value = VoiceStatus.idle;
        }
      });
      _tts.setErrorHandler((msg) {
        debugPrint('TTS Error: $msg');
        status.value = VoiceStatus.idle;
      });
    } catch (e) {
      debugPrint('TTS init exception: $e');
    }
  }

  Future<bool> _initSpeech() async {
    if (_speechInitialized) return true;
    try {
      _speechInitialized = await _speech.initialize(
        onStatus: (s) {
          if ((s == 'done' || s == 'notListening') &&
              status.value == VoiceStatus.listening) {
            _onListeningDone();
          }
        },
        onError: (err) {
          debugPrint('STT Error: ${err.errorMsg}');
          status.value = VoiceStatus.error;
          Future.delayed(const Duration(seconds: 2), () {
            if (status.value == VoiceStatus.error) {
              status.value = VoiceStatus.idle;
            }
          });
        },
      );
      return _speechInitialized;
    } catch (e) {
      debugPrint('STT init error: $e');
      return false;
    }
  }

  Future<void> toggleListening() async {
    if (status.value == VoiceStatus.listening) {
      await stopListening();
    } else {
      await startListening();
    }
  }

  Future<void> startListening() async {
    if (!isVoiceEnabled.value) return;

    if (status.value == VoiceStatus.speaking) {
      await _tts.stop();
    }

    final hasSpeech = await _initSpeech();
    if (!hasSpeech) {
      Get.snackbar(
        'voice_assistant'.tr,
        'Microphone or speech recognition is not available.'.tr,
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }

    currentTranscript.value = '';
    status.value = VoiceStatus.listening;

    final lang = Get.isRegistered<LanguageController>()
        ? LanguageController.to.currentLanguage
        : null;
    final localeId = await _sttLocaleFor(lang?.sttLocale ?? 'en_US');

    try {
      _alternates = const [];
      await _speech.listen(
        listenOptions: stt.SpeechListenOptions(
          localeId: localeId,
          listenFor: const Duration(seconds: 12),
          pauseFor: const Duration(seconds: 3),
        ),
        onResult: (res) {
          currentTranscript.value = res.recognizedWords;
          // Other guesses of the recogniser ("maths" / "mask" / "masks"), used
          // when the first guess matches no product.
          _alternates = res.alternates
              .map((a) => a.recognizedWords.trim())
              .where((w) => w.isNotEmpty && w != res.recognizedWords.trim())
              .toList();
          if (res.finalResult) {
            _onListeningDone();
          }
        },
      );
    } catch (e) {
      debugPrint('Error starting listening: $e');
      status.value = VoiceStatus.idle;
    }
  }

  List<String> _alternates = const [];
  List<String>? _deviceLocales;

  /// English speech is recognised with the Indian-English model when the
  /// phone has it: it understands Pakistani accents and Roman Urdu words
  /// ("order karo", "mangwao", "biryani") far better than US English, which
  /// heard "mask" as "maths". Other languages keep their own locale.
  Future<String> _sttLocaleFor(String wanted) async {
    if (!wanted.startsWith('en')) return wanted;
    try {
      _deviceLocales ??= (await _speech.locales()).map((l) => l.localeId.replaceAll('-', '_')).toList();
      for (final id in ['en_PK', 'en_IN']) {
        if (_deviceLocales!.contains(id)) return id;
      }
    } catch (e) {
      debugPrint('STT locales unavailable: $e');
    }
    return wanted;
  }

  Future<void> stopListening() async {
    if (status.value == VoiceStatus.listening) {
      await _speech.stop();
      _onListeningDone();
    }
  }

  void _onListeningDone() {
    if (status.value != VoiceStatus.listening) return;

    final query = currentTranscript.value.trim();
    if (query.isEmpty) {
      status.value = VoiceStatus.idle;
      return;
    }

    status.value = VoiceStatus.thinking;
    final alternates = _alternates;
    _alternates = const [];
    _pickTranscript(query, alternates).then((best) {
      if (best != query) currentTranscript.value = best;
      processVoiceCommand(best);
    });
  }

  /// The recogniser's first guess, unless it is a product search that finds
  /// nothing while another guess names a real product.
  Future<String> _pickTranscript(String primary, List<String> alternates) async {
    if (alternates.isEmpty) return primary;
    try {
      final names = await _categoryNames();
      final products = _availableProducts();
      bool usable(String s) {
        final i = VoiceIntentParser.parse(s, categoryNames: names);
        if (i.type != VoiceIntentType.productSearch) return i.type != VoiceIntentType.none;
        final q = i.category == null ? (i.query ?? '') : '${i.category} ${i.query}';
        return ProductMatcher.match(q, products, categoryNames: names).isExact;
      }

      if (usable(primary)) return primary;
      for (final a in alternates.take(4)) {
        if (usable(a)) return a;
      }
    } catch (e) {
      debugPrint('Voice alternates check failed: $e');
    }
    return primary;
  }

  String _replyLang = 'en';

  String get _appLangCode => Get.isRegistered<LanguageController>()
      ? LanguageController.to.currentLanguage.code
      : 'en';

  Future<void> speak(String text) async {
    var out = text;
    if (_replyLang == 'ur') out = VoiceReplyLanguage.toUrdu(text) ?? text;
    final ttsLocale = RegExp(r'[؀-ۿ]').hasMatch(out)
        ? 'ur-PK'
        : (_replyLang == 'de' ? 'de-DE' : 'en-US');

    lastResponse.value = out;
    status.value = VoiceStatus.speaking;

    try {
      await _tts.setLanguage(ttsLocale);
      await _tts.speak(out);
    } catch (e) {
      debugPrint('TTS speak failed: $e');
      status.value = VoiceStatus.idle;
    }
  }

  bool _checkSafetyGuards(String text) {
    final lower = text.toLowerCase();

    if (lower.contains('pay now') ||
        lower.contains('make payment') ||
        lower.contains('place order now') ||
        lower.contains('checkout now') ||
        lower.contains('cancel order') ||
        lower.contains('delete order') ||
        lower.contains('paisa bhejo') ||
        lower.contains('order cancel') ||
        lower.contains('jetzt bezahlen')) {
      speak(
        'For your financial safety, voice commands cannot submit payments or cancel orders directly. Please tap the screen to confirm.'
            .tr,
      );
      return false;
    }

    if (lower.contains('password') ||
        lower.contains('otp') ||
        lower.contains('credit card') ||
        lower.contains('cvv')) {
      speak('Passcodes and OTPs cannot be handled via voice.'.tr);
      return false;
    }

    return true;
  }

  Future<void> processVoiceCommand(String rawInput) async {
    final input = rawInput.trim();
    if (input.isEmpty) {
      status.value = VoiceStatus.idle;
      return;
    }

    _replyLang = VoiceReplyLanguage.detect(input, appLanguage: _appLangCode);

    final categoryNames = await _categoryNames();
    final intent = VoiceIntentParser.parse(input, categoryNames: categoryNames);
    debugPrint('[Voice] "$input" → $intent');

    if (intent.type == VoiceIntentType.howTo && !VoiceActions.instance.hasPending) {
      await _showGuide(intent.topic ?? 'order');
      return;
    }

    if (intent.type == VoiceIntentType.chooseResult &&
        !VoiceActions.instance.hasPending &&
        VoiceContext.fresh &&
        VoiceContext.lastResults.isNotEmpty) {
      await _chooseResult(intent.position!);
      return;
    }

    final handled = await VoiceActions.instance.handle(_io, input);
    if (handled) {
      if (status.value == VoiceStatus.thinking) status.value = VoiceStatus.idle;
      return;
    }

    if (!_checkSafetyGuards(input)) return;

    final lower = VoiceIntentParser.norm(input);

    if (_matches(lower, ['scroll down', 'neeche', 'niche', 'runter'])) {
      await _scrollBy(350, 'Scrolling down.');
      return;
    }
    if (_matches(lower, ['scroll up', 'upar', 'oopar', 'hoch'])) {
      await _scrollBy(-350, 'Scrolling up.');
      return;
    }
    if (_matches(lower, ['scroll to top', 'go to top', 'sabse upar', 'nach ganz oben'])) {
      final c = _activeScrollController;
      if (c != null && c.hasClients) {
        c.animateTo(0, duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
        await speak('Scrolled to the top.'.tr);
      } else {
        await speak('No scrollable list found on this screen.'.tr);
      }
      return;
    }

    if (_matches(lower, ['urdu karo', 'switch to urdu', 'urdu mein', 'urdu language'])) {
      if (Get.isRegistered<LanguageController>()) {
        await LanguageController.to.setUrdu();
        await speak('زبان اردو میں تبدیل ہو گئی ہے۔');
      }
      return;
    }
    if (_matches(lower, ['english karo', 'switch to english', 'english mein', 'english language'])) {
      if (Get.isRegistered<LanguageController>()) {
        await LanguageController.to.setEnglish();
        _replyLang = 'en';
        await speak('Language changed to English.');
      }
      return;
    }
    if (_matches(lower, ['german', 'deutsch', 'auf deutsch'])) {
      if (Get.isRegistered<LanguageController>()) {
        await LanguageController.to.setGerman();
        _replyLang = 'de';
        await speak('Sprache auf Deutsch geändert.');
      }
      return;
    }

    if (await _tryCartQuantity(lower)) return;

    switch (intent.type) {
      case VoiceIntentType.cart:
        await _go('Opening your cart.', () => const CartScreen());
        return;
      case VoiceIntentType.checkout:
        await _go('Opening your cart. Tap Proceed to Checkout when you are ready.', () => const CartScreen());
        return;
      case VoiceIntentType.orders:
        await _go('Opening your orders.', () => const OrderHistoryScreen());
        return;
      case VoiceIntentType.trackOrder:
        await _go('Opening your orders. Tap your active order to track it live.', () => const OrderHistoryScreen());
        return;
      case VoiceIntentType.profile:
        await _go('Opening your profile.', () => const ProfileScreen());
        return;
      case VoiceIntentType.personalServices:
        final serviceId = intent.topic;
        if (serviceId != null) {
          final title = ErrandServiceType.byId(serviceId).title;
          await _go('Opening $title. Tell the rider what you need.', () => PersonalErrandsScreen(initialServiceId: serviceId));
        } else {
          await _go('Opening Personal Services.', () => const PersonalErrandsScreen());
        }
        return;
      case VoiceIntentType.notifications:
        await _go('Opening your notifications.', () => NotificationsScreen());
        return;
      case VoiceIntentType.addresses:
        await _go('Opening your saved addresses.', () => const SavedAddressesScreen());
        return;
      case VoiceIntentType.savedStores:
        await _go('Opening your saved stores.', () => const SavedStoresScreen());
        return;
      case VoiceIntentType.coupons:
        await _go('Opening your coupons.', () => const CouponsScreen());
        return;
      case VoiceIntentType.helpCenter:
        await _go('Opening the help center.', () => const HelpCenterScreen());
        return;
      case VoiceIntentType.showCategories:
        await _showCategories(categoryNames);
        return;
      case VoiceIntentType.openCategory:
        await _openCategory(intent.category!);
        return;
      case VoiceIntentType.productSearch:
        await _handleVoiceSearch(intent.query ?? '', category: intent.category, raw: lower);
        return;
      case VoiceIntentType.chooseResult:
        await speak('Please search for a product first, then tell me which one you want.');
        return;
      case VoiceIntentType.howTo:
      case VoiceIntentType.none:
        break;
    }

    await speak('Consulting TezRider AI Assistant...'.tr);
    Get.to(() => const AIAssistantScreen());
  }

  VoiceIO get _io => VoiceIO(
        speak: speak,
        listen: startListening,
        isSpeaking: () => status.value == VoiceStatus.speaking,
        setTranscript: (text) => currentTranscript.value = text,
      );

  Future<void> _go(String spoken, Widget Function() page) async {
    speak(spoken);
    Get.to(page);
  }

  Future<void> _scrollBy(double delta, String spoken) async {
    final c = _activeScrollController;
    if (c == null || !c.hasClients) {
      await speak('No scrollable list found on this screen.'.tr);
      return;
    }
    final target = (c.offset + delta).clamp(0.0, c.position.maxScrollExtent);
    c.animateTo(target, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    await speak(spoken.tr);
  }

  Future<List<String>> _categoryNames() async {
    final names = <String>[];
    final seen = <String>{};
    try {
      for (final c in await CategoryService.load()) {
        if (seen.add(c.name.toLowerCase())) names.add(c.name);
      }
    } catch (_) {}
    if (Get.isRegistered<ProductController>()) {
      for (final p in ProductController.to.products) {
        final n = p.category.trim();
        if (n.isNotEmpty && !CategoryService.isRemoved(n) && seen.add(n.toLowerCase())) names.add(n);
      }
    }
    return names;
  }

  List<ProductModel> _availableProducts() => Get.isRegistered<ProductController>()
      ? ProductController.to.allProducts.where((p) => p.isAvailable).toList()
      : const <ProductModel>[];

  Future<void> _showGuide(String topic) async {
    final steps = VoiceIntentParser.guideSteps(topic);
    final title = VoiceIntentParser.guideTitle(topic);
    if (Get.isBottomSheetOpen != true) {
      Get.bottomSheet(
        VoiceGuideSheet(
          title: title,
          steps: steps,
          actions: [
            if (topic == 'track')
              VoiceGuideAction('My Orders', Icons.receipt_long_rounded, () => Get.to(() => const OrderHistoryScreen()))
            else ...[
              VoiceGuideAction('Open Cart', Icons.shopping_cart_rounded, () => Get.to(() => const CartScreen())),
              VoiceGuideAction('Browse Categories', Icons.grid_view_rounded, () => Get.to(() => const SearchScreen())),
            ],
          ],
        ),
        isScrollControlled: true,
      );
    }
    final spoken = StringBuffer('$title. ');
    for (var i = 0; i < steps.length; i++) {
      spoken.write('Step ${i + 1}: ${steps[i]} ');
    }
    await speak(spoken.toString());
  }

  Future<void> _showCategories(List<String> names) async {
    final visible = names.where((n) => n.trim().isNotEmpty).toList();
    if (visible.isEmpty) {
      await speak('I could not load the categories right now. Please check your connection.');
      return;
    }
    speak('We have ${visible.length} categories: ${visible.join(', ')}. Which one would you like to open?');
    Get.to(() => const SearchScreen());
  }

  Future<void> _openCategory(String category) async {
    final low = category.toLowerCase().trim();
    if (low == 'personal errands' || low == 'tailoring' || low == 'tailor') {
      await _go('Opening Personal Services.', () => const PersonalErrandsScreen());
      return;
    }
    final items = Get.isRegistered<ProductController>()
        ? ProductController.to.getProductsByCategory(category).where((p) => p.isAvailable).toList()
        : const <ProductModel>[];
    VoiceContext.showResults(items, category: category);
    speak(items.isEmpty
        ? 'Opening $category. There are no products available in $category right now.'
        : 'Opening $category. ${items.length} product${items.length == 1 ? ' is' : 's are'} available.');
    Get.to(() => SearchScreen(initialCategory: category));
  }

  Future<void> _chooseResult(int position) async {
    final list = VoiceContext.lastResults;
    final index = position == -1 ? list.length - 1 : position - 1;
    if (index < 0 || index >= list.length) {
      await speak('There ${list.length == 1 ? 'is only one result' : 'are only ${list.length} results'}. Please choose again.');
      return;
    }
    final p = list[index];
    final addQty = VoiceContext.pendingAddQuantity;
    VoiceContext.focus(p);
    VoiceContext.pendingAddQuantity = null;
    if (addQty != null) {
      await VoiceActions.instance.addProductToCart(_io, p, quantity: addQty);
      return;
    }
    speak('${p.name}, PKR ${p.price.toStringAsFixed(0)}. Opening it now.');
    Get.to(() => ProductDetailScreen(product: p.toJson()));
  }

  Future<bool> _tryCartQuantity(String lower) async {
    final inc = _matches(lower, ['increase', 'add one more', 'quantity badhao', 'zyada karo']);
    final dec = _matches(lower, ['decrease', 'reduce', 'kam karo', 'quantity ghatao']);
    final remove = _matches(lower, ['remove from cart', 'remove item', 'delete from cart', 'cart se hatao', 'cart se nikalo']);
    if (!inc && !dec && !remove) return false;
    if (!Get.isRegistered<CartController>()) return false;
    final cart = Get.find<CartController>();
    if (cart.cartItems.isEmpty) {
      await speak('Your cart is empty.');
      return true;
    }
    Map<String, dynamic>? item;
    final words = ProductMatcher.tokens(lower);
    if (words.isNotEmpty) {
      for (final c in cart.cartItems) {
        final name = ProductMatcher.tokens((c['name'] ?? '').toString(), dropStopWords: false);
        if (words.any((w) => name.any((n) => ProductMatcher.wordMatches(w, n)))) {
          item = c;
          break;
        }
      }
    }
    item ??= cart.cartItems.length == 1 ? cart.cartItems.first : null;
    if (item == null) {
      await speak('Which cart item should I ${remove ? 'remove' : 'update'}? Please say its name.');
      return true;
    }
    if (remove) {
      cart.removeItem(item);
      await speak('${item['name']} was removed from your cart.');
      return true;
    }
    final qty = _extractQuantity(lower);
    final increase = inc && !dec;
    for (var i = 0; i < qty; i++) {
      increase ? cart.incrementQty(item) : cart.decrementQty(item);
    }
    await speak('${increase ? 'Increased' : 'Decreased'} quantity for ${item['name']}.');
    return true;
  }

  bool _matches(String text, List<String> patterns) => VoiceIntentParser.has(text, patterns);

  int _extractQuantity(String text) {
    final lower = VoiceIntentParser.norm(text);
    const map = <String, int>{
      'one': 1, 'ek': 1, 'aik': 1, 'two': 2, 'three': 3, 'teen': 3, 'four': 4, 'char': 4,
      'five': 5, 'panch': 5, 'paanch': 5,
    };
    for (final e in map.entries) {
      if (VoiceIntentParser.has(lower, [e.key])) return e.value;
    }
    if (RegExp(r'(^|\s)do\s(?!$)').hasMatch(lower) && !RegExp(r'(kar|de|karke|kr)\sdo').hasMatch(lower)) {
      return 2;
    }
    final number = RegExp(r'(\d+)').firstMatch(lower);
    final parsed = number == null ? 1 : int.tryParse(number.group(1)!);
    return (parsed ?? 1).clamp(1, 20);
  }

  Future<void> _handleVoiceSearch(String term, {String? category, required String raw}) async {
    final prodCtrl = Get.isRegistered<ProductController>() ? ProductController.to : null;
    if (prodCtrl != null && prodCtrl.products.isEmpty) {
      await prodCtrl.refreshProducts();
    }
    final wantsAdd = _matches(raw, ['order', 'buy', 'add', 'chahiye', 'mangwao', 'mangwa do', 'khareedna',
        'آرڈر', 'منگواؤ', 'منگوا', 'چاہیے', 'چاہئے', 'خریدو']);
    if (await VoiceActions.instance.handleMultipleItems(_io, raw, add: wantsAdd)) return;

    final names = await _categoryNames();
    final request = category == null ? term : '$category $term';
    final result = ProductMatcher.match(
      request,
      _availableProducts(),
      categoryNames: names,
      preferredCategory: VoiceContext.fresh ? VoiceContext.activeCategory : null,
    );

    final quantity = _extractQuantity(raw);
    final label = result.query.isEmpty ? term : result.query;

    if (result.isEmpty) {
      if (result.category != null) {
        await _openCategory(result.category!);
        return;
      }
      VoiceContext.showResults(const []);
      speak('Sorry, "$label" is not available on TezRider right now. You can try a different name.');
      Get.to(() => SearchScreen(initialQuery: label));
      return;
    }

    final items = result.products;
    VoiceContext.showResults(items, category: result.category, addQuantity: wantsAdd && items.length > 1 ? quantity : null);

    if (items.length == 1 && result.isExact) {
      final p = items.first;
      VoiceContext.focus(p);
      if (wantsAdd) {
        await VoiceActions.instance.addProductToCart(_io, p, quantity: quantity);
        return;
      }
      speak('${p.name} is available for PKR ${p.price.toStringAsFixed(0)}. Opening it now.');
      Get.to(() => ProductDetailScreen(product: p.toJson()));
      return;
    }

    final note = result.isExact
        ? '${items.length} products match "$label".'
        : 'No exact match for "$label". Showing the closest related products.';
    final spokenNames = items.take(3).map((p) => p.name).join(', ');
    speak(result.isExact
        ? 'I found ${items.length} matching products: $spokenNames${items.length > 3 ? ', and more' : ''}. '
            '${wantsAdd ? 'Which one should I add? Say first, second or third.' : 'Say first, second or third to open one.'}'
        : 'I could not find an exact match for $label. The closest related products are: $spokenNames.');
    Get.to(() => SearchScreen(
          initialQuery: label,
          voiceResults: items,
          voiceNote: note,
          highlightId: items.first.id,
        ));
  }
}
