import 'package:flutter/material.dart';

class AppLanguage {
  final String code;
  final String countryCode;
  final String nativeName;
  final String englishName;
  final String flag;
  final bool isRtl;
  final String? fontFamily;
  final String sttLocale;
  final String ttsLocale;

  const AppLanguage({
    required this.code,
    required this.countryCode,
    required this.nativeName,
    required this.englishName,
    required this.flag,
    this.isRtl = false,
    this.fontFamily,
    required this.sttLocale,
    required this.ttsLocale,
  });

  Locale get locale => Locale(code, countryCode);

  TextDirection get textDirection =>
      isRtl ? TextDirection.rtl : TextDirection.ltr;

  static const AppLanguage english = AppLanguage(
    code: 'en',
    countryCode: 'US',
    nativeName: 'English',
    englishName: 'English',
    flag: '🇬🇧',
    isRtl: false,
    sttLocale: 'en_US',
    ttsLocale: 'en-US',
  );

  static const AppLanguage urdu = AppLanguage(
    code: 'ur',
    countryCode: 'PK',
    nativeName: 'اردو',
    englishName: 'Urdu',
    flag: '🇵🇰',
    isRtl: true,
    fontFamily: 'NotoNastaliqUrdu',
    sttLocale: 'ur_PK',
    ttsLocale: 'ur-PK',
  );

  static const AppLanguage german = AppLanguage(
    code: 'de',
    countryCode: 'DE',
    nativeName: 'Deutsch',
    englishName: 'German',
    flag: '🇩🇪',
    isRtl: false,
    sttLocale: 'de_DE',
    ttsLocale: 'de-DE',
  );

  static const List<AppLanguage> supported = [english, urdu, german];

  static AppLanguage fromCode(String code) {
    return supported.firstWhere(
      (l) => l.code.toLowerCase() == code.toLowerCase(),
      orElse: () => english,
    );
  }
}
