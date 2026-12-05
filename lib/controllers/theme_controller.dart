import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';

/// Light or dark only. The old "system default" option caused errors when the
/// phone switched brightness while screens were open, so it was removed;
/// anyone who had it saved starts in light mode.
class ThemeController extends GetxController {
  static const _storage = FlutterSecureStorage();
  static const _key = 'tr_theme_mode';

  final Rx<ThemeMode> themeMode = ThemeMode.light.obs;

  // Many screens pick their colours with Get.isDarkMode, which does not make
  // them rebuild when the theme changes. Rebuild every open screen once the
  // theme animation has finished so the whole app switches, not only the
  // widgets built afterwards.
  Future<void> _refreshOpenScreens() async {
    await Future.delayed(kThemeAnimationDuration + const Duration(milliseconds: 50));
    await Get.forceAppUpdate();
  }

  Future<void> loadSaved() async {
    try {
      final saved = await _storage.read(key: _key);
      themeMode.value = saved == 'dark' ? ThemeMode.dark : ThemeMode.light;
    } catch (_) {
      themeMode.value = ThemeMode.light;
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    final next = mode == ThemeMode.dark ? ThemeMode.dark : ThemeMode.light;
    await _storage.write(
      key: _key,
      value: next == ThemeMode.dark ? 'dark' : 'light',
    );
    final changed = themeMode.value != next;
    themeMode.value = next;
    if (changed) await _refreshOpenScreens();
  }
}
