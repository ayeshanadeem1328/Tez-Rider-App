import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import '../core/models/app_language.dart';

class LanguageController extends GetxController {
  static LanguageController get to => Get.find();

  static const _storage = FlutterSecureStorage();
  static const _key = 'tr_language';

  final _currentLanguage = AppLanguage.english.obs;
  AppLanguage get currentLanguage => _currentLanguage.value;
  Locale get locale => _currentLanguage.value.locale;

  bool get isUrdu => _currentLanguage.value.code == 'ur';
  bool get isGerman => _currentLanguage.value.code == 'de';
  bool get isRtl => _currentLanguage.value.isRtl;

  String get languageLabel => _currentLanguage.value.nativeName;
  String get languageFlag => _currentLanguage.value.flag;

  List<AppLanguage> get supportedLanguages => AppLanguage.supported;

  Future<void> loadSaved() async {
    try {
      final saved = await _storage.read(key: _key);
      if (saved != null) {
        final lang = AppLanguage.fromCode(saved);
        _currentLanguage.value = lang;
        if (Get.key.currentState != null) {
          Get.updateLocale(lang.locale);
        }
      }
    } catch (e) {
      debugPrint('Failed to load saved language: $e');
    }
  }

  Future<void> setLanguage(Locale locale) async {
    final lang = AppLanguage.fromCode(locale.languageCode);
    await setAppLanguage(lang);
  }

  Future<void> setAppLanguage(AppLanguage lang) async {
    try {
      await _storage.write(key: _key, value: lang.code);
    } catch (_) {}
    _currentLanguage.value = lang;
    Get.updateLocale(lang.locale);
  }

  Future<void> setEnglish() => setAppLanguage(AppLanguage.english);
  Future<void> setUrdu() => setAppLanguage(AppLanguage.urdu);
  Future<void> setGerman() => setAppLanguage(AppLanguage.german);

  Future<void> toggle() {
    if (isUrdu) return setGerman();
    if (isGerman) return setEnglish();
    return setUrdu();
  }
}
