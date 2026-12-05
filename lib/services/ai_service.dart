import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../controllers/product_controller.dart';
import '../core/feature_flags.dart';
import '../models/product_model.dart';
import 'category_service.dart';

class AiReply {
  final String text;
  final String? imagePrompt;

  final String? screen;
  const AiReply(this.text, [this.imagePrompt, this.screen]);
}

const Set<String> kVoiceScreens = {
  'orders', 'cart', 'profile', 'search', 'notifications', 'addresses',
  'stores', 'chats', 'help', 'about', 'map', 'tailoring', 'errands',
};

class AIService extends GetxService {
  String? _apiKey;
  final _supabase = Supabase.instance.client;

  String? _appContext;
  DateTime? _appContextTime;
  Future<String>? _appContextInFlight;

  /// Set once the tezrider-ai Edge Function answers 404 (not deployed), so
  /// later messages skip that wasted round trip and go straight to Groq.
  static bool _proxyMissing = false;

  static const _requestTimeout = Duration(seconds: 40);

  /// Starts loading the app context (and, when needed, the legacy key) in the
  /// background so the first question does not wait for these queries.
  void warmUp() {
    unawaited(_getAppContext().catchError((_) => ''));
    if ((_proxyMissing || !FeatureFlags.useAiProxy) && FeatureFlags.allowClientAiKeyFallback) {
      unawaited(_loadApiKey());
    }
  }

  Future<void> _loadApiKey() async {
    if (_apiKey != null) return;
    try {
      final response = await _supabase
          .from('app_settings')
          .select('setting_value')
          .eq('setting_key', 'groq_api_key')
          .maybeSingle();

      if (response != null && response['setting_value'] != null) {
        _apiKey = response['setting_value'];
      }
    } catch (e) {
      debugPrint('Failed to fetch API key from DB: $e');
    }
  }

  Future<Uint8List?> generateImage(String prompt) async {
    try {
      final res = await _supabase.functions.invoke(
        'generate-image',
        body: {'prompt': prompt},
      );
      final data = res.data;
      if (res.status == 200 && data is Map && data['image'] is String) {
        return base64Decode(data['image'] as String);
      }
      debugPrint('generateImage bad response: ${res.status} $data');
      return null;
    } catch (e) {
      debugPrint('generateImage exception: $e');
      return null;
    }
  }

  Future<String> _getAppContext() {
    final cached = _appContext;
    final t = _appContextTime;
    if (cached != null && t != null && DateTime.now().difference(t).inMinutes < 5) {
      return Future.value(cached);
    }
    return _appContextInFlight ??=
        _buildAppContext().whenComplete(() => _appContextInFlight = null);
  }

  Future<String> _buildAppContext() async {
    // The three lookups are independent: run them in parallel.
    final results = await Future.wait<Object?>([
      _supabase
          .from('categories')
          .select('name')
          .order('sort_order')
          .then<Object?>((v) => v, onError: (_) => null),
      Get.isRegistered<ProductController>()
          ? Future<Object?>.value(null)
          : _supabase
              .from('products')
              .select('name, category, price, is_available')
              .eq('is_available', true)
              .limit(400)
              .then<Object?>((v) => v, onError: (_) => null),
      _supabase
          .from('order_items')
          .select('quantity, products(name)')
          .order('created_at', ascending: false)
          .limit(300)
          .then<Object?>((v) => v, onError: (_) => null),
    ]);

    var categories = <String>['Food', 'Grocery', 'Pharmacy', 'Ice Cream', 'Thrift', 'Preloved', 'Tailoring'];
    try {
      final data = results[0] as List;
      final names = data
          .map((e) => (e['name'] ?? '').toString())
          .where((n) => n.isNotEmpty && !CategoryService.isRemoved(n))
          .toList();
      if (names.isNotEmpty) {
        if (!names.any((n) => n.toLowerCase() == 'ice cream')) {
          names.add('Ice Cream');
        }
        categories = names;
      }
    } catch (_) {}

    var products = <ProductModel>[];
    if (Get.isRegistered<ProductController>()) {
      products = Get.find<ProductController>().products.toList();
    } else {
      try {
        final data = results[1] as List;
        products = data
            .map((e) => ProductModel.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {}
    }
    products = products.where((p) => p.isAvailable).toList();

    final buf = StringBuffer();
    buf.writeln('Categories: ${categories.join(', ')}');
    buf.writeln('Products by category:');
    final byCat = <String, List<ProductModel>>{};
    for (final p in products) {
      byCat.putIfAbsent(p.category, () => []).add(p);
    }
    byCat.forEach((cat, list) {
      final items = list
          .take(8)
          .map((p) => '${p.name} (PKR ${p.price.toStringAsFixed(0)})')
          .join(', ');
      buf.writeln('- $cat (${list.length} items): $items');
    });

    var best = <String>[];
    var bestLabel = 'Best-selling products';
    try {
      final items = results[2] as List;
      final qty = <String, int>{};
      for (final i in items) {
        final prod = i['products'];
        final name = prod is Map ? prod['name']?.toString() : null;
        if (name == null) continue;
        qty[name] = (qty[name] ?? 0) + ((i['quantity'] as num?)?.toInt() ?? 1);
      }
      final sorted = qty.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      best = sorted.take(5).map((e) => '${e.key} (${e.value} sold)').toList();
    } catch (_) {}
    if (best.isEmpty) {
      bestLabel = 'Popular products right now';
      best = products
          .take(5)
          .map((p) => '${p.name} (PKR ${p.price.toStringAsFixed(0)})')
          .toList();
    }
    buf.writeln('$bestLabel: ${best.join(', ')}');

    _appContext = buf.toString();
    _appContextTime = DateTime.now();
    return _appContext!;
  }

  Future<AiReply> askAssistant(
    String prompt,
    List<Map<String, String>> history, {
    String lang = 'en',
    bool voice = false,
  }) async {
    final appData = await _getAppContext();

    final langRule = lang == 'ur'
        ? '4. The user speaks Urdu. Always reply in simple, polite Urdu script (اردو).\n'
        : '4. Reply in the same language the user writes in (English, Urdu or Roman Urdu).\n';
    final voiceRule = voice
        ? '8. The user is using voice and your reply will be read aloud: keep it short (maximum 3 sentences), '
            'no bullet points, no emojis, and use simple words that elderly people can follow.\n'
        : '';

    final systemPrompt = 'You are TezRider AI, the official smart assistant of the TezRider delivery app '
        '(Pakistan). You are also a capable general-purpose assistant like ChatGPT or Meta AI.\n\n'
        'APP DATA (live from the app):\n$appData\n\n'
        'RULES:\n'
        '1. App questions (categories, products, prices, best sellers, what to order, combo ideas): '
        'answer using ONLY the APP DATA above. Never invent products or prices. If something is not in the '
        'data, say it is not available right now and suggest the closest available option. '
        'TezRider offers delivery, so you may suggest ordering from the app.\n'
        '2. Any other question (health, studies, coding, religion, general knowledge, advice): answer it '
        'fully and helpfully like a normal chatbot. Do not refuse normal questions.\n'
        '3. Medical questions: explain likely causes, home care and common medicines in simple words, then add '
        'ONE short line advising a doctor visit if symptoms are serious or last long. Never say "I am not a '
        'medical professional". If relevant, mention that the Pharmacy category is available in the app.\n'
        '$langRule'
        '5. Style: professional, polite and well organised. Short paragraphs, "•" bullet points, an optional '
        'short heading line. Do NOT use markdown symbols like ** or # or backticks. At most 2 emojis.\n'
        '6. Images: if the user asks for or wants an image/picture/photo/drawing (in any language), also '
        'write "image_prompt": a detailed English prompt describing exactly what they want '
        '(subject, colours, style, setting). Still write the full text answer in "reply" '
        '(for example meal ideas). If they only ask whether you can make images, say yes briefly and '
        'create a good sample image prompt. If no image is wanted, set "image_prompt" to null.\n\n'
        '7. Navigation: if the user asks to open or go to a screen (for example "open my orders", '
        '"mera cart kholo", "profile dikhao"), set "screen" to one of: orders, cart, profile, search, '
        'notifications, addresses, stores, chats, help, about, map, tailoring, and reply with a short '
        'confirmation such as "Opening your orders". For elderly or non-technical users, guide them step by step '
        'in simple words and open the screen they need. Never place, cancel or pay for an order yourself; guide '
        'the user to the right screen instead. If no screen is needed set "screen" to null.\n'
        '$voiceRule\n'
        'OUTPUT: respond ONLY with a valid JSON object, nothing else: '
        '{"reply": "<text for the user>", "image_prompt": "<English prompt or null>", "screen": "<screen id or null>"}';

    final messages = <Map<String, dynamic>>[
      {'role': 'system', 'content': systemPrompt},
      ...history,
      {'role': 'user', 'content': prompt},
    ];

    try {
      String? raw;
      var useLegacy = !FeatureFlags.useAiProxy || _proxyMissing;
      if (!useLegacy) {
        try {
          raw = await _completeViaProxy(messages);
        } on FunctionException catch (e) {
          if (e.status == 429) {
            return const AiReply('Too many requests. Please wait a moment and try again.');
          }
          if (e.status == 404) {
            _proxyMissing = true;
            useLegacy = true;
          } else {
            debugPrint('tezrider-ai error ${e.status}');
            return const AiReply('Sorry, I lost connection to the AI engine. Please try again.');
          }
        }
      }
      if (useLegacy && !FeatureFlags.allowClientAiKeyFallback) {
        return const AiReply(
            '⚠️ The AI assistant is not available right now. (Admin: deploy the tezrider-ai Edge Function.)');
      }
      if (useLegacy) {
        await _loadApiKey();
        if (_apiKey == null || _apiKey!.isEmpty) {
          return const AiReply(
              '⚠️ The AI is currently unavailable. (Admin: deploy the tezrider-ai Edge Function and set GROQ_API_KEY).');
        }
        raw = await _completeViaLegacyClientKey(messages);
      }

      if (raw == null || raw.trim().isEmpty) {
        return const AiReply("I'm having trouble answering right now. Please try again.");
      }
      return _parseReply(raw);
    } on TimeoutException {
      debugPrint('AI request timed out');
      return const AiReply('The AI is taking too long to answer. Please try again.');
    } catch (e) {
      debugPrint('AI exception: $e');
      return const AiReply('Sorry, I lost connection to the AI engine. Please try again.');
    }
  }

  /// Sends [messages] through the same route as the assistant (the
  /// tezrider-ai proxy, or the legacy key when allowed) and returns the raw
  /// JSON text. Returns null when the AI is unavailable or rate-limited.
  Future<String?> completeRaw(List<Map<String, dynamic>> messages) async {
    try {
      var useLegacy = !FeatureFlags.useAiProxy || _proxyMissing;
      if (!useLegacy) {
        try {
          return await _completeViaProxy(messages);
        } on FunctionException catch (e) {
          if (e.status != 404) return null;
          _proxyMissing = true;
          useLegacy = true;
        }
      }
      if (!FeatureFlags.allowClientAiKeyFallback) return null;
      await _loadApiKey();
      if (_apiKey == null || _apiKey!.isEmpty) return null;
      return await _completeViaLegacyClientKey(messages);
    } catch (e) {
      debugPrint('completeRaw failed: $e');
      return null;
    }
  }

  Future<String?> _completeViaProxy(List<Map<String, dynamic>> messages) async {
    final res = await _supabase.functions
        .invoke('tezrider-ai', body: {'messages': messages})
        .timeout(_requestTimeout);
    final data = res.data;
    if (data is Map && data['content'] is String) return data['content'] as String;
    return null;
  }

  Future<String?> _completeViaLegacyClientKey(List<Map<String, dynamic>> messages) async {
    final res = await http.post(
      Uri.parse('https://api.groq.com/openai/v1/chat/completions'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $_apiKey',
      },
      body: jsonEncode({
        'model': 'openai/gpt-oss-120b',
        'temperature': 0.6,
        // gpt-oss is a reasoning model: low effort keeps answers fast while
        // max_tokens bounds the worst-case generation time.
        'reasoning_effort': 'low',
        'max_completion_tokens': 1024,
        'response_format': {'type': 'json_object'},
        'messages': messages,
      }),
    ).timeout(_requestTimeout);
    if (res.statusCode != 200) {
      debugPrint('Groq API error ${res.statusCode}');
      throw Exception('Groq ${res.statusCode}');
    }
    final data = jsonDecode(utf8.decode(res.bodyBytes));
    return data['choices']?[0]?['message']?['content'] as String?;
  }

  AiReply _parseReply(String raw) {
    var s = raw.trim();
    if (s.startsWith('```')) {
      s = s.replaceAll(RegExp(r'^```(?:json)?'), '').replaceAll(RegExp(r'```$'), '').trim();
    }
    try {
      final j = jsonDecode(s);
      if (j is Map) {
        final reply = (j['reply'] ?? '').toString().trim();
        final ip = j['image_prompt'];
        final imagePrompt = (ip is String &&
                ip.trim().isNotEmpty &&
                ip.trim().toLowerCase() != 'null')
            ? ip.trim()
            : null;
        final sc = j['screen'];
        final screen = (sc is String && kVoiceScreens.contains(sc.trim().toLowerCase()))
            ? sc.trim().toLowerCase()
            : null;
        if (reply.isNotEmpty || imagePrompt != null || screen != null) {
          return AiReply(
            reply.isNotEmpty
                ? reply
                : (imagePrompt != null ? 'Here is your image:' : 'Done.'),
            imagePrompt,
            screen,
          );
        }
      }
    } catch (_) {}
    return AiReply(raw.trim());
  }
}