import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CurrentUserController extends GetxController {
  static CurrentUserController get to => Get.isRegistered<CurrentUserController>()
      ? Get.find<CurrentUserController>()
      : Get.put(CurrentUserController(), permanent: true);

  final profileImage = ''.obs;
  final name = ''.obs;
  final role = ''.obs;
  final appUserId = Rxn<Object>();

  String? _loadedFor;
  Future<void>? _loading;
  StreamSubscription<AuthState>? _authSub;

  SupabaseClient? get _db {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  @override
  void onInit() {
    super.onInit();
    _authSub = _db?.auth.onAuthStateChange.listen((state) {
      switch (state.event) {
        case AuthChangeEvent.signedOut:
          clear();
          break;
        case AuthChangeEvent.signedIn:
        case AuthChangeEvent.initialSession:
        case AuthChangeEvent.userUpdated:
          ensureLoaded(force: state.event != AuthChangeEvent.initialSession);
          break;
        default:
          break;
      }
    }, onError: (_) {});
    ensureLoaded();
  }

  @override
  void onClose() {
    _authSub?.cancel();
    super.onClose();
  }

  void clear() {
    _loadedFor = null;
    _loading = null;
    profileImage.value = '';
    name.value = '';
    role.value = '';
    appUserId.value = null;
  }

  Future<void> ensureLoaded({bool force = false}) {
    final email = _db?.auth.currentUser?.email?.trim().toLowerCase();
    if (email == null || email.isEmpty) {
      clear();
      return Future.value();
    }
    if (!force && _loadedFor == email) return _loading ?? Future.value();
    _loadedFor = email;
    return _loading = _load(email);
  }

  Future<void> _load(String email) async {
    final db = _db;
    if (db == null) return;
    try {
      final authEmail = db.auth.currentUser?.email?.trim() ?? email;
      List rows = const [];
      for (final query in <Future<dynamic> Function()>[
        () => db.from('users').select('id, name, role, profile_image').eq('email', authEmail),
        () => db.from('users').select('id, name, role, profile_image').ilike('email', email),
      ]) {
        try {
          rows = await query() as List;
          if (rows.isNotEmpty) break;
        } catch (e) {
          debugPrint('CurrentUserController: profile lookup failed — $e');
        }
      }
      debugPrint('CurrentUserController: ${rows.length} profile row(s) for signed-in user');
      if (rows.isEmpty || _loadedFor != email) return;
      final wantedRole = (db.auth.currentUser?.userMetadata?['role'] ?? '').toString().toLowerCase();
      final row = pickProfileRow(rows, wantedRole);
      appUserId.value = row['id'];
      name.value = (row['name'] ?? '').toString().trim();
      role.value = (row['role'] ?? '').toString();
      profileImage.value = (row['profile_image'] ?? '').toString().trim();
    } catch (e) {
      debugPrint('CurrentUserController load failed: $e');
      _loadedFor = null;
    }
  }

  void setProfileImage(String? url) => profileImage.value = (url ?? '').trim();

  static Map<String, dynamic> pickProfileRow(List rows, String wantedRole) {
    for (final r in rows) {
      if (r is Map && (r['role'] ?? '').toString().toLowerCase() == wantedRole) {
        return Map<String, dynamic>.from(r);
      }
    }
    return Map<String, dynamic>.from(rows.first as Map);
  }
}
