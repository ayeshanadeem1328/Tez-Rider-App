import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

enum BiometricAvailability { available, notEnrolled, unsupported }

class BiometricService {
  BiometricService._();

  static final LocalAuthentication _auth = LocalAuthentication();
  static const _storage = FlutterSecureStorage();

  static const enabledKey = 'bio_enabled';
  static const emailKey = 'bio_email';

  static Future<BiometricAvailability> availability() async {
    try {
      if (!await _auth.isDeviceSupported()) return BiometricAvailability.unsupported;
      if (!await _auth.canCheckBiometrics) return BiometricAvailability.unsupported;
      final enrolled = await _auth.getAvailableBiometrics();
      return enrolled.isEmpty ? BiometricAvailability.notEnrolled : BiometricAvailability.available;
    } catch (e) {
      debugPrint('BiometricService.availability: $e');
      return BiometricAvailability.unsupported;
    }
  }

  static Future<String> label() async {
    try {
      final types = await _auth.getAvailableBiometrics();
      if (types.contains(BiometricType.face)) return 'Face ID';
      if (types.contains(BiometricType.fingerprint)) return 'Fingerprint';
    } catch (_) {}
    return 'Biometrics';
  }

  static Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(biometricOnly: true, stickyAuth: true, useErrorDialogs: true),
      );
    } catch (e) {
      debugPrint('BiometricService.authenticate: $e');
      return false;
    }
  }

  static String describe(BiometricAvailability a, String label, bool enabled) {
    switch (a) {
      case BiometricAvailability.unsupported:
        return 'Not available on this device — use your password.';
      case BiometricAvailability.notEnrolled:
        return 'No fingerprint or face is set up on this device. Add one in phone settings to use it.';
      case BiometricAvailability.available:
        return enabled
            ? '$label login is on for this device.'
            : 'Unlock Tez Rider with your $label instead of typing your password.';
    }
  }

  static Future<bool> isEnabled() async => (await _storage.read(key: enabledKey)) == 'true';

  static Future<String?> enabledFor() async => _storage.read(key: emailKey);

  static Future<void> enable(String email) async {
    await _storage.write(key: enabledKey, value: 'true');
    await _storage.write(key: emailKey, value: email.trim().toLowerCase());
  }

  static Future<void> disable() async {
    await _storage.write(key: enabledKey, value: 'false');
    await _storage.delete(key: emailKey);
  }
}
