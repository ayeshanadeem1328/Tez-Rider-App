import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import '../utils/app_refresh.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/ai_service.dart';

/// `.trd` translates text that is not in the app's translation files —
/// product, shop and category names, descriptions, coupon titles, the user's
/// name — into the current language.
///
/// It returns the app's own translation when there is one (like `.tr`), else
/// a cached machine translation, else the original text while a translation
/// is fetched in the background. When a batch arrives the screen refreshes.
/// In English it returns the text unchanged. Emails, links, prices, numbers
/// and promo codes are never translated.
extension DynamicTr on String {
  String get trd => DynamicTranslator.translate(this);
}

class DynamicTranslator {
  DynamicTranslator._();

  static const _storage = FlutterSecureStorage();
  static const _maxCacheEntries = 4000;
  static const _maxBatchItems = 25;
  static const _maxBatchChars = 900;
  static const _maxTextLength = 800;
  static const _maxAttempts = 3;
  static const _cacheRevision = '2';

  /// lang code -> source text -> translation.
  static final Map<String, Map<String, String>> _cache = {};
  static final Set<String> _loadedLangs = {};
  static final Map<String, Set<String>> _pending = {};
  static final Map<String, int> _attempts = {};

  static Timer? _flushTimer;
  static Timer? _saveTimer;
  static Timer? _refreshTimer;
  static bool _flushing = false;

  static final _hasLatin = RegExp(r'[A-Za-z]');
  static final _hasArabicScript = RegExp(r'[؀-ۿ]');
  static final _email = RegExp(r'^[\w.+-]+@[\w-]+(\.[\w-]+)+$');
  static final _url = RegExp(r'^(https?://|www\.)', caseSensitive: false);
  static final _code = RegExp(r'^[A-Z0-9_-]{3,}$');
  static final _hasDigit = RegExp(r'\d');
  static final _price = RegExp(r'^(PKR|Rs\.?|Rs)\s*[\d,.]+$', caseSensitive: false);

  static String translate(String text) {
    final lang = Get.locale?.languageCode ?? 'en';
    if (lang == 'en') return text;
    final key = text.trim();
    if (key.isEmpty || !_shouldTranslate(key, lang)) return text;

    // The app's own translation files win.
    final own = key.tr;
    if (own != key) return own;

    _ensureLoaded(lang);
    final cached = _cache[lang]?[key];
    if (cached != null) return cached;

    _enqueue(lang, key);
    return text;
  }

  static bool _shouldTranslate(String s, String lang) {
    if (s.length > _maxTextLength) return false;
    if (!_hasLatin.hasMatch(s)) return false;
    if (lang == 'ur' && _hasArabicScript.hasMatch(s)) return false;
    if (_email.hasMatch(s) || _url.hasMatch(s) || _price.hasMatch(s)) return false;
    if (_code.hasMatch(s) && _hasDigit.hasMatch(s)) return false;
    return true;
  }

  static void _ensureLoaded(String lang) {
    if (_loadedLangs.contains(lang)) return;
    _loadedLangs.add(lang);
    _cache.putIfAbsent(lang, () => {});
    unawaited(() async {
      try {
        final raw = await _storage.read(key: 'tr_dyn_$lang');
        if (raw == null || raw.isEmpty) return;
        final map = (jsonDecode(raw) as Map).map((k, v) => MapEntry(k.toString(), v.toString()));
        // Once after the product-name rule was added: texts that came back
        // unchanged (e.g. "Chicken Biryani" in German) are asked again.
        if (await _storage.read(key: 'tr_dyn_rev_$lang') != _cacheRevision) {
          map.removeWhere((k, v) => k.trim() == v.trim());
          await _storage.write(key: 'tr_dyn_rev_$lang', value: _cacheRevision);
          _scheduleSave(lang);
        }
        _cache[lang] = {...map, ..._cache[lang]!};
        _pending[lang]?.removeAll(map.keys);
        _scheduleRefresh();
      } catch (e) {
        debugPrint('DynamicTranslator: cache load failed: $e');
      }
    }());
  }

  static void _enqueue(String lang, String key) {
    final attemptKey = '$lang|$key';
    if ((_attempts[attemptKey] ?? 0) >= _maxAttempts) return;
    final set = _pending.putIfAbsent(lang, () => <String>{});
    if (set.length >= 600 || !set.add(key)) return;
    _flushTimer ??= Timer(const Duration(milliseconds: 400), _flush);
  }

  static Future<void> _flush() async {
    _flushTimer = null;
    if (_flushing) return;
    final lang = Get.locale?.languageCode ?? 'en';
    final queue = _pending[lang];
    if (lang == 'en' || queue == null || queue.isEmpty) return;
    // The AI proxy only answers signed-in users.
    if (Supabase.instance.client.auth.currentSession == null) return;

    final batch = <String>[];
    var chars = 0;
    for (final s in queue) {
      if (batch.isNotEmpty && (batch.length >= _maxBatchItems || chars + s.length > _maxBatchChars)) break;
      batch.add(s);
      chars += s.length;
    }
    queue.removeAll(batch);
    for (final s in batch) {
      _attempts['$lang|$s'] = (_attempts['$lang|$s'] ?? 0) + 1;
    }

    _flushing = true;
    var ok = false;
    try {
      final result = await _request(lang, batch);
      if (result != null) {
        final store = _cache.putIfAbsent(lang, () => {});
        for (var i = 0; i < batch.length; i++) {
          final t = result[i].trim();
          if (t.isNotEmpty) store[batch[i]] = t;
        }
        ok = true;
        _scheduleSave(lang);
        _scheduleRefresh();
      }
    } finally {
      _flushing = false;
    }

    if (!ok) {
      // Unavailable or rate-limited: put them back and wait before retrying.
      for (final s in batch) {
        if ((_attempts['$lang|$s'] ?? 0) < _maxAttempts) queue.add(s);
      }
      if (queue.isNotEmpty) _flushTimer = Timer(const Duration(seconds: 20), _flush);
      return;
    }
    if (queue.isNotEmpty) _flushTimer = Timer(const Duration(milliseconds: 300), _flush);
  }

  static Future<List<String>?> _request(String lang, List<String> texts) async {
    final language = switch (lang) { 'ur' => 'Urdu', 'de' => 'German', _ => lang };
    final rules = lang == 'ur'
        ? 'Write everything in Urdu script. Translate words that have a common Urdu word. '
            'Transliterate into Urdu script anything that does not: people\'s names, shop and brand names, '
            'product model names and English words Pakistanis use as they are '
            '(e.g. "Sara Khan" -> "سارا خان", "Vendor1" -> "وینڈر1", "Electronics" -> "الیکٹرانکس").'
        : 'Translate product, dish and category names into natural $language '
            '(e.g. "Chicken Biryani" -> "Hähnchen-Biryani", "Chocolate Ice Cream" -> "Schokoladeneis", '
            '"Men\'s Shirt" -> "Herrenhemd"); keep a dish\'s own name such as Biryani or Karahi. '
            'Keep only people\'s names and brand or shop names as they are.';
    final system = 'You translate short texts from a delivery app in Pakistan from English into $language. '
        '$rules Keep numbers, prices, currency codes, emails, links, promo codes and emoji unchanged. '
        'Keep it short and natural, like app interface text. '
        'Respond ONLY with JSON: {"t": [<translations>]} with exactly one string per input, in the same order.';

    final ai = Get.isRegistered<AIService>() ? Get.find<AIService>() : Get.put(AIService(), permanent: true);
    final raw = await ai.completeRaw([
      {'role': 'system', 'content': system},
      {'role': 'user', 'content': jsonEncode({'texts': texts})},
    ]);
    if (raw == null) return null;
    try {
      var s = raw.trim();
      if (s.startsWith('```')) {
        s = s.replaceAll(RegExp(r'^```(?:json)?'), '').replaceAll(RegExp(r'```$'), '').trim();
      }
      final j = jsonDecode(s);
      final list = j is Map ? j['t'] : null;
      if (list is! List || list.length != texts.length) return null;
      return list.map((e) => e?.toString() ?? '').toList();
    } catch (_) {
      return null;
    }
  }

  static void _scheduleSave(String lang) {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () async {
      final map = _cache[lang];
      if (map == null) return;
      if (map.length > _maxCacheEntries) {
        final drop = map.keys.take(map.length - _maxCacheEntries).toList();
        drop.forEach(map.remove);
      }
      try {
        await _storage.write(key: 'tr_dyn_$lang', value: jsonEncode(map));
      } catch (e) {
        debugPrint('DynamicTranslator: cache save failed: $e');
      }
    });
  }

  /// Rebuilds the screen once new translations are in, the same way a
  /// language change does.
  static void _scheduleRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer(const Duration(milliseconds: 250), () {
      if ((Get.locale?.languageCode ?? 'en') != 'en') AppRefresh.rebuildOpenScreens();
    });
  }
}
