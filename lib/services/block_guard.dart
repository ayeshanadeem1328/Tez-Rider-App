import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class BlockGuard {
  BlockGuard._();

  static const _storage = FlutterSecureStorage();
  static StreamSubscription? _sub;
  static String? _email;

  static void watch() {
    final client = Supabase.instance.client;
    final email = client.auth.currentUser?.email;
    if (email == null || email.isEmpty) return;
    if (_sub != null && _email == email) return;
    _sub?.cancel();
    _email = email;
    _sub = client
        .from('users')
        .stream(primaryKey: ['id'])
        .eq('email', email)
        .listen((rows) {
      if (rows.isNotEmpty && rows.first['is_blocked'] == true) {
        kick(rows.first['blocked_reason']?.toString());
      }
    }, onError: (e) => debugPrint('BlockGuard stream error: $e'));
  }

  static void stop() {
    _sub?.cancel();
    _sub = null;
    _email = null;
  }

  static Future<void> kick(String? reason) async {
    stop();
    try {
      await _storage.delete(key: 'tr_refresh');
      await _storage.delete(key: 'tr_role');
      await _storage.write(key: 'user_logged_in', value: 'false');
      await Supabase.instance.client.auth.signOut();
    } catch (e) {
      debugPrint('BlockGuard.kick error: $e');
    }
    Get.offAllNamed('/blocked', arguments: {'reason': reason});
  }
}