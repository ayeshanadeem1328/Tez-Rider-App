import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_tts/flutter_tts.dart';
import '../services/ai_service.dart';
import '../controllers/language_controller.dart';
import 'customer/order_history_screen.dart';
import 'customer/cart_screen.dart';
import 'customer/profile_screen.dart';
import 'customer/notifications_screen.dart';
import 'customer/saved_addresses_screen.dart';
import 'customer/saved_stores_screen.dart';
import 'customer/help_center_screen.dart';
import 'customer/about_tezrider_screen.dart';
import 'customer/personal_errands_screen.dart';
import 'search_screen.dart';
import 'chat_rooms_screen.dart';
import 'map_screen.dart';

class AIAssistantScreen extends StatefulWidget {
  const AIAssistantScreen({super.key});

  @override
  State<AIAssistantScreen> createState() => _AIAssistantScreenState();
}

class _AIAssistantScreenState extends State<AIAssistantScreen> {
  // Kept alive for the whole session so the context/key caches survive
  // closing and reopening the assistant.
  final AIService aiService = Get.isRegistered<AIService>()
      ? Get.find<AIService>()
      : Get.put(AIService(), permanent: true);
  final TextEditingController _msgCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  final List<Map<String, dynamic>> _messages = [
    {
      'isBot': true,
      'text':
          "Welcome to TezRider AI Assistant 👋\n\n"
          "I can help you with:\n"
          "• Our categories: Food, Grocery, Pharmacy, Thrift, Preloved & Tailoring\n"
          "• Best-selling and popular products\n"
          "• Combo ideas\n"
          "• General questions: health, studies and more\n"
          "• Image generation\n"
          "• Voice help: tap the mic and say, for example, \"open my orders\"\n\n"
          "How may I assist you today?",
    },
  ];

  bool _isTyping = false;
  bool _generatingImage = false;
  DateTime? _lastImageRequest;

  static const int _cooldownSeconds = 5;

  final stt.SpeechToText _speech = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();
  bool _speechReady = false;
  bool _listening = false;
  bool _voiceReply = true;
  bool _urdu = false;

  String get _sttLocale => _urdu ? 'ur_PK' : 'en_US';
  String get _ttsLang => _urdu ? 'ur-PK' : 'en-US';

  @override
  void initState() {
    super.initState();
    _urdu =
        Get.isRegistered<LanguageController>() && LanguageController.to.isUrdu;
    _initVoice();
    aiService.warmUp();
  }

  Future<void> _initVoice() async {
    try {
      _speechReady = await _speech.initialize(
        onStatus: (s) {
          if ((s == 'done' || s == 'notListening') && mounted && _listening) {
            setState(() => _listening = false);
          }
        },
        onError: (e) {
          if (mounted) setState(() => _listening = false);
        },
      );
    } catch (_) {
      _speechReady = false;
    }
  }

  Future<void> _toggleLanguage() async {
    final nextIsUrdu = !_urdu;
    setState(() => _urdu = nextIsUrdu);
    try {
      if (Get.isRegistered<LanguageController>()) {
        await LanguageController.to.setLanguage(
          nextIsUrdu ? const Locale('ur', 'PK') : const Locale('en', 'US'),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _urdu = !nextIsUrdu);
      Get.snackbar('Language'.tr, 'Could not save language preference: $e');
      return;
    }
    if (_urdu) {
      try {
        final ok = await _tts.isLanguageAvailable(_ttsLang);
        if (ok != true) {
          Get.snackbar(
            'Urdu voice'.tr,
            'Urdu voice is not installed on this phone. Install it from Settings > Text-to-speech.'.tr,
            snackPosition: SnackPosition.BOTTOM,
          );
        }
      } catch (_) {}
    }
  }

  Future<void> _toggleListening() async {
    if (_isTyping) return;
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    await _tts.stop();
    if (!_speechReady) await _initVoice();
    if (!_speechReady) {
      Get.snackbar(
        'Microphone'.tr,
        'Voice input is not available. Please allow microphone permission and try again.'.tr,
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }

    String? localeId;
    try {
      final want = _sttLocale.toLowerCase();
      final match = (await _speech.locales()).where(
        (l) => l.localeId.replaceAll('-', '_').toLowerCase() == want,
      );
      if (match.isNotEmpty) localeId = match.first.localeId;
    } catch (_) {}

    setState(() => _listening = true);
    _msgCtrl.clear();
    await _speech.listen(
      listenOptions: stt.SpeechListenOptions(
        localeId: localeId,
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 3),
      ),
      onResult: (r) {
        if (!mounted) return;
        setState(() => _msgCtrl.text = r.recognizedWords);
        if (r.finalResult) {
          setState(() => _listening = false);
          _sendMessage(voice: true);
        }
      },
    );
  }

  Future<void> _speak(String text) async {
    try {
      await _tts.stop();
      await _tts.setLanguage(_ttsLang);
      await _tts.setSpeechRate(0.45);
      final clean = text
          .replaceAll('•', '')
          .replaceAll(
            RegExp(r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]', unicode: true),
            '',
          )
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (clean.isNotEmpty) await _tts.speak(clean);
    } catch (_) {}
  }

  void _openScreen(String id, {String? query}) {
    switch (id) {
      case 'orders':
        Get.to(() => const OrderHistoryScreen());
        break;
      case 'cart':
        Get.to(() => const CartScreen());
        break;
      case 'profile':
        Get.to(() => const ProfileScreen());
        break;
      case 'search':
        Get.to(() => SearchScreen(initialQuery: query));
        break;
      case 'notifications':
        Get.to(() => NotificationsScreen());
        break;
      case 'addresses':
        Get.to(() => const SavedAddressesScreen());
        break;
      case 'stores':
        Get.to(() => const SavedStoresScreen());
        break;
      case 'chats':
        Get.to(() => const ChatRoomsScreen());
        break;
      case 'help':
        Get.to(() => const HelpCenterScreen());
        break;
      case 'about':
        Get.to(() => const AboutTezRiderScreen());
        break;
      case 'map':
        Get.to(() => const MapScreen());
        break;
      case 'errands':
        Get.to(() => const PersonalErrandsScreen());
        break;
      case 'tailoring':
        Get.to(() => const PersonalErrandsScreen(initialCategory: 'Tailor'));
        break;
    }
  }

  @override
  void dispose() {
    _speech.cancel();
    _tts.stop();
    _msgCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendMessage({bool voice = false}) async {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty || _isTyping) return;

    final history = _messages
        .skip(1)
        .map(
          (m) => {
            'role': m['isBot'] == true ? 'assistant' : 'user',
            'content': (m['text'] ?? '').toString(),
          },
        )
        .toList();
    final recent = history.length > 8
        ? history.sublist(history.length - 8)
        : history;

    _msgCtrl.clear();
    setState(() {
      _messages.add({'isBot': false, 'text': text});
      _isTyping = true;
      _generatingImage = false;
    });
    _scrollToBottom();

    final intent = _resolveVoiceIntent(text);
    if (intent != null) {
      setState(() {
        _messages.add({'isBot': true, 'text': intent.response});
        _isTyping = false;
      });
      _scrollToBottom();
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (mounted) _openScreen(intent.screen, query: intent.query);
      return;
    }

    final reply = await aiService.askAssistant(
      text,
      recent,
      lang: _urdu ? 'ur' : 'en',
      voice: voice && _voiceReply,
    );
    if (!mounted) return;

    final botMsg = <String, dynamic>{'isBot': true, 'text': reply.text};
    final wantsImage = reply.imagePrompt != null;
    setState(() {
      _messages.add(botMsg);
      _isTyping = wantsImage;
      _generatingImage = wantsImage;
    });
    _scrollToBottom();

    if (voice && _voiceReply) _speak(reply.text);

    if (reply.screen != null && !wantsImage) {
      await Future.delayed(const Duration(milliseconds: 1200));
      if (mounted) _openScreen(reply.screen!);
    }
    if (!wantsImage) return;

    final now = DateTime.now();
    if (_lastImageRequest != null &&
        now.difference(_lastImageRequest!).inSeconds < _cooldownSeconds) {
      final wait =
          _cooldownSeconds - now.difference(_lastImageRequest!).inSeconds;
      setState(() {
        _isTyping = false;
        _generatingImage = false;
        botMsg['text'] =
            '${botMsg['text']}\n\n⏳ Please wait $wait seconds before generating another image.';
      });
      _scrollToBottom();
      return;
    }
    _lastImageRequest = now;

    final Uint8List? bytes = await aiService.generateImage(
      '${reply.imagePrompt}, high quality, detailed',
    );
    if (!mounted) return;

    setState(() {
      _isTyping = false;
      _generatingImage = false;
      if (bytes != null) {
        botMsg['imageBytes'] = bytes;
      } else {
        botMsg['text'] =
            '${botMsg['text']}\n\n⚠️ Sorry, the image could not be generated right now. Please try again.';
      }
    });
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  ({String screen, String response, String? query})? _resolveVoiceIntent(
    String input,
  ) {
    final text = input.trim().toLowerCase();
    if (text.isEmpty) return null;
    String response(String english, String urdu) => _urdu ? urdu : english;

    if (text.contains('tailor') ||
        text.contains('stitch') ||
        text.contains('درزی') ||
        text.contains('سلائی') ||
        text.contains('darzi')) {
      return (
        screen: 'tailoring',
        response: response(
          'Opening tailoring.',
          'درزی کی سہولت کھولی جا رہی ہے۔',
        ),
        query: null,
      );
    }
    if (text.contains('medicine') ||
        text.contains('pharmacy') ||
        text.contains('دوا') ||
        text.contains('ادویات') ||
        text.contains('dawai')) {
      return (
        screen: 'search',
        response: response(
          'Searching available pharmacy products.',
          'دستیاب ادویات تلاش کی جا رہی ہیں۔',
        ),
        query: 'Pharmacy',
      );
    }
    if (text.contains('previous order') ||
        text.contains('order history') ||
        text.contains('my orders') ||
        text.contains('mere order') ||
        text.contains('پچھلے آرڈر') ||
        text.contains('میرے آرڈر')) {
      return (
        screen: 'orders',
        response: response(
          'Opening your orders.',
          'آپ کے آرڈرز کھولے جا رہے ہیں۔',
        ),
        query: null,
      );
    }
    if (text.contains('track') ||
        text.contains('active order') ||
        text.contains('order status') ||
        text.contains('آرڈر ٹریک') ||
        text.contains('mera order track')) {
      return (
        screen: 'orders',
        response: response(
          'Opening your order status.',
          'آپ کے آرڈر کی صورتحال کھولی جا رہی ہے۔',
        ),
        query: null,
      );
    }
    if (text.contains('profile') ||
        text.contains('my account') ||
        text.contains('پروفائل') ||
        text.contains('profile kholo')) {
      return (
        screen: 'profile',
        response: response(
          'Opening your profile.',
          'آپ کا پروفائل کھولا جا رہا ہے۔',
        ),
        query: null,
      );
    }
    if (text.contains('cart') ||
        text.contains('basket') ||
        text.contains('ٹوکری')) {
      return (
        screen: 'cart',
        response: response(
          'Opening your cart.',
          'آپ کی ٹوکری کھولی جا رہی ہے۔',
        ),
        query: null,
      );
    }
    if (text.contains('notification') || text.contains('اطلاعات')) {
      return (
        screen: 'notifications',
        response: response(
          'Opening notifications.',
          'اطلاعات کھولی جا رہی ہیں۔',
        ),
        query: null,
      );
    }
    if (text.contains('near me') ||
        text.contains('nearby') ||
        text.contains('قریب') ||
        text.contains('qareeb')) {
      return (
        screen: 'map',
        response: response('Opening the map.', 'نقشہ کھولا جا رہا ہے۔'),
        query: null,
      );
    }

    final queryMatch = RegExp(
      r'^(?:please\s+)?(?:search(?:\s+for)?|find|look\s+for)\s+(.+)$',
    ).firstMatch(text);
    if (queryMatch != null) {
      final query = queryMatch.group(1)!.trim();
      return (
        screen: 'search',
        response: response(
          'Searching for $query.',
          '$query تلاش کیا جا رہا ہے۔',
        ),
        query: query,
      );
    }
    if (text.contains('تلاش')) {
      final query = text
          .replaceAll('براہ کرم', '')
          .replaceAll('تلاش کریں', '')
          .replaceAll('تلاش کرو', '')
          .replaceAll('کریں', '')
          .replaceAll('کرو', '')
          .trim();
      if (query.isNotEmpty) {
        return (
          screen: 'search',
          response: 'آپ کے لیے $query تلاش کیا جا رہا ہے۔',
          query: query,
        );
      }
    }
    if (text.contains('open search') ||
        text.contains('show products') ||
        text.contains('available products') ||
        text.contains('تلاش کریں')) {
      return (
        screen: 'search',
        response: response(
          'Opening product search.',
          'اشیاء کی تلاش کھولی جا رہی ہے۔',
        ),
        query: null,
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        backgroundColor: const Color(0xFF1B5E20),
        title: Row(
          children: [
            const Icon(Icons.auto_awesome, color: Colors.amber, size: 20),
            const SizedBox(width: 8),
            Text(
              'Smart Assistant'.tr,
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
          ],
        ),
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            color: Colors.white,
            size: 20,
          ),
          onPressed: () => Get.back(),
        ),
        actions: [
          TextButton(
            onPressed: _toggleLanguage,
            child: Text(
              _urdu ? 'اردو' : 'EN',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Voice replies'.tr,
            icon: Icon(
              _voiceReply ? Icons.volume_up_rounded : Icons.volume_off_rounded,
              color: Colors.white,
            ),
            onPressed: () {
              setState(() => _voiceReply = !_voiceReply);
              if (!_voiceReply) _tts.stop();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            height: 50,
            color: colors.surface,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              children: [
                _suggestionChip("What categories do you have?"),
                _suggestionChip("Best selling products"),
                _suggestionChip("Dinner combo ideas"),
                _suggestionChip("Open my orders"),
                _suggestionChip("Generate image of a bouquet"),
              ],
            ),
          ),

          Expanded(
            child: ListView.builder(
              controller: _scrollCtrl,
              padding: const EdgeInsets.all(16),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final msg = _messages[index];
                final isBot = msg['isBot'];

                return Align(
                  alignment: isBot
                      ? AlignmentDirectional.centerStart
                      : AlignmentDirectional.centerEnd,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.of(context).size.width * 0.8,
                    ),
                    decoration: BoxDecoration(
                      color: isBot
                          ? colors.surfaceContainerHighest
                          : const Color(0xFF1B5E20),
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(16),
                        topRight: const Radius.circular(16),
                        bottomLeft: isBot
                            ? const Radius.circular(4)
                            : const Radius.circular(16),
                        bottomRight: isBot
                            ? const Radius.circular(16)
                            : const Radius.circular(4),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.05),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          msg['text'],
                          style: TextStyle(
                            color: isBot ? colors.onSurface : Colors.white,
                            fontSize: 14,
                            height: 1.4,
                          ),
                        ),
                        if (msg['imageBytes'] != null) ...[
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.memory(
                              msg['imageBytes'] as Uint8List,
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                              errorBuilder: (_, err, __) {
                                debugPrint('AI IMG ERR: $err');
                                return Container(
                                  height: 120,
                                  color: const Color(0xFFF4F4F8),
                                  child: Center(
                                    child: Padding(
                                      padding: EdgeInsets.all(12),
                                      child: Text(
                                        'Image could not be displayed. Please try again.'.tr,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.black54,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          if (_listening)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Row(
                  children: [
                    const Icon(Icons.mic, color: Colors.red, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      _urdu
                          ? 'سن رہا ہوں... بولیں'
                          : 'Listening... please speak',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          if (_isTyping)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Row(
                  children: [
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFF1B5E20),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _generatingImage
                          ? "Generating image..."
                          : "AI is typing...",
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: colors.surface,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 10,
                  offset: const Offset(0, -4),
                ),
              ],
            ),
            child: SafeArea(
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _msgCtrl,
                      decoration: InputDecoration(
                        hintText: "Ask anything or request an image...",
                        hintStyle: const TextStyle(
                          color: Colors.grey,
                          fontSize: 14,
                        ),
                        filled: true,
                        fillColor: colors.surfaceContainerHighest,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                      ),
                      onSubmitted: (_) => _sendMessage(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _toggleListening,
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: _listening
                            ? Colors.red
                            : const Color(0xFFF59E0B),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _listening ? Icons.stop_rounded : Icons.mic_rounded,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _sendMessage,
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: const BoxDecoration(
                        color: Color(0xFF1B5E20),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.auto_awesome,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _suggestionChip(String text) {
    return InkWell(
      onTap: () {
        _msgCtrl.text = text;
        _sendMessage();
      },
      child: Container(
        margin: const EdgeInsetsDirectional.only(end: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF1B5E20).withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: const Color(0xFF1B5E20).withValues(alpha: 0.3),
          ),
        ),
        child: Text(
          text,
          style: const TextStyle(
            color: Color(0xFF1B5E20),
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}
