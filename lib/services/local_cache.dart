import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Small on-device cache for data the app shows on every start (products,
/// stores, categories). Works on Android, iOS and web (browser storage).
///
/// Pattern used with it ("stale-while-revalidate"):
///   1. read the saved copy and show it at once (fast start, works offline);
///   2. fetch fresh data from Supabase in the background;
///   3. show the fresh data and save it for next time.
///
/// Only public catalogue data goes here: nothing private (orders, phone
/// numbers, addresses). Every method is safe: a cache problem never breaks
/// the app, it only means loading from the network as before.
class LocalCache {
  LocalCache._();

  static const _prefix = 'tr_cache_v1_';

  /// Saved copies older than this are ignored.
  static const defaultMaxAge = Duration(days: 7);

  /// Stops one huge list from filling the browser's ~5 MB storage.
  static const _maxBytes = 1500000;

  static Future<SharedPreferences?> _prefs() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (e) {
      debugPrint('LocalCache unavailable: $e');
      return null;
    }
  }

  /// Saves [value] (anything jsonEncode accepts) under [key].
  static Future<void> write(String key, Object? value) async {
    try {
      final prefs = await _prefs();
      if (prefs == null) return;
      final text = jsonEncode({'t': DateTime.now().millisecondsSinceEpoch, 'v': value});
      if (text.length > _maxBytes) return;
      await prefs.setString('$_prefix$key', text);
    } catch (e) {
      debugPrint('LocalCache write "$key" failed: $e');
    }
  }

  /// The saved value for [key], or null when missing, too old or unreadable.
  static Future<dynamic> read(String key, {Duration maxAge = defaultMaxAge}) async {
    try {
      final prefs = await _prefs();
      final text = prefs?.getString('$_prefix$key');
      if (text == null) return null;
      final data = jsonDecode(text);
      if (data is! Map) return null;
      final t = data['t'];
      if (t is! int) return null;
      final age = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(t));
      if (age > maxAge) return null;
      return data['v'];
    } catch (e) {
      debugPrint('LocalCache read "$key" failed: $e');
      return null;
    }
  }

  /// A saved list of JSON rows, or an empty list.
  static Future<List<Map<String, dynamic>>> readRows(String key, {Duration maxAge = defaultMaxAge}) async {
    final v = await read(key, maxAge: maxAge);
    if (v is! List) return const [];
    return v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }
}
