import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/push_service.dart';

import '../services/biometric_service.dart';

class AuthController extends GetxController {
  final _storage = const FlutterSecureStorage();

  RxBool isBioSupported = false.obs;
  RxBool isBioEnabled = false.obs;
  RxBool isLoading = false.obs;

  final bioAvailability = BiometricAvailability.unsupported.obs;
  final bioLabel = 'Biometrics'.obs;

  final bioEmail = RxnString();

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
    refreshBiometricStatus();
    _loadBioPreference();
    _authSub = _db?.auth.onAuthStateChange.listen((s) async {
      if (s.event == AuthChangeEvent.tokenRefreshed || s.event == AuthChangeEvent.signedIn) {
        final email = s.session?.user.email?.toLowerCase();
        final token = s.session?.refreshToken;
        if (isBioEnabled.value && email != null && email == bioEmail.value && token != null && token.isNotEmpty) {
          await _storage.write(key: 'tr_refresh', value: token);
        }
      }
    }, onError: (_) {});
  }

  @override
  void onClose() {
    _authSub?.cancel();
    super.onClose();
  }

  Future<void> refreshBiometricStatus() async {
    final a = await BiometricService.availability();
    bioAvailability.value = a;
    isBioSupported.value = a == BiometricAvailability.available;
    if (a != BiometricAvailability.unsupported) bioLabel.value = await BiometricService.label();
  }

  Future<void> _loadBioPreference() async {
    try {
      isBioEnabled.value = await BiometricService.isEnabled();
      bioEmail.value = await BiometricService.enabledFor();
    } catch (_) {}
  }

  Future<void> setBioPreference(bool val) async {
    if (!val) return disableBiometric();
    isBioEnabled.value = val;
  }

  Future<void> onPasswordLogin(String email) async {
    final saved = bioEmail.value;
    if (isBioEnabled.value && saved != null && saved != email.trim().toLowerCase()) {
      await disableBiometric();
    }
  }

  Future<({bool ok, String message})> enableBiometric() async {
    await refreshBiometricStatus();
    switch (bioAvailability.value) {
      case BiometricAvailability.unsupported:
        return (ok: false, message: 'This device does not support fingerprint or Face ID. Keep using your password.');
      case BiometricAvailability.notEnrolled:
        return (ok: false, message: 'No fingerprint or face is set up on this device. Add one in your phone settings first.');
      case BiometricAvailability.available:
        break;
    }
    final session = _db?.auth.currentSession;
    final email = session?.user.email;
    if (session == null || email == null) {
      return (ok: false, message: 'Please sign in with your password first.');
    }
    final passed = await BiometricService.authenticate('Confirm to enable ${bioLabel.value} login for Tez Rider');
    if (!passed) return (ok: false, message: '${bioLabel.value} was not confirmed. Biometric login is still off.');
    await BiometricService.enable(email);
    if ((session.refreshToken ?? '').isNotEmpty) await _storage.write(key: 'tr_refresh', value: session.refreshToken!);
    isBioEnabled.value = true;
    bioEmail.value = email.toLowerCase();
    return (ok: true, message: '${bioLabel.value} login is on. Use it next time you open Tez Rider.');
  }

  Future<void> disableBiometric() async {
    await BiometricService.disable();
    isBioEnabled.value = false;
    bioEmail.value = null;
  }

  Future<bool> authenticateWithBiometrics() =>
      BiometricService.authenticate('Unlock Tez Rider with ${bioLabel.value}');

  Future<bool> canUnlockWithBiometrics() async {
    if (!isBioEnabled.value || !isBioSupported.value) return false;
    final hasSaved = (await _storage.read(key: 'tr_refresh'))?.isNotEmpty == true;
    return hasSaved || _db?.auth.currentSession != null;
  }

  Future<({String? email, String? error})> unlockWithBiometrics() async {
    if (!await canUnlockWithBiometrics()) {
      return (email: null, error: 'Biometric login is not set up. Please sign in with your password.');
    }
    if (!await authenticateWithBiometrics()) return (email: null, error: null);
    final auth = _db!.auth;
    try {
      if (auth.currentSession != null) {
        await auth.refreshSession();
      } else {
        final saved = await _storage.read(key: 'tr_refresh');
        await auth.setSession(saved!);
      }
    } catch (e) {
      debugPrint('Biometric unlock: session invalid — $e');
      await _storage.delete(key: 'tr_refresh');
      return (email: null, error: 'Your session has expired. Please sign in with your password.');
    }
    final session = auth.currentSession;
    final email = session?.user.email?.toLowerCase();
    if (session == null || email == null || email != bioEmail.value) {
      await auth.signOut();
      await _storage.delete(key: 'tr_refresh');
      return (email: null, error: 'Please sign in with your password.');
    }
    await _storage.write(key: 'tr_refresh', value: session.refreshToken ?? '');
    return (email: email, error: null);
  }

  Future<void> logout({bool navigate = true}) async {
    // Stop this phone's pushes while the session can still prove who we are.
    await PushService.unregister();
    try { await Supabase.instance.client.auth.signOut(); } catch (_) {}
    await _storage.delete(key: 'tr_refresh');
    await _storage.delete(key: 'tr_role');
    await _storage.write(key: 'user_logged_in', value: 'false');
    if (navigate) Get.offAllNamed('/login');
  }
}
