import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';

import '../utils/app_refresh.dart';

/// Light or dark only. The old "system default" option caused errors when the
/// phone switched brightness while screens were open, so it was removed;
/// anyone who had it saved starts in light mode.
class ThemeController extends GetxController {
  static const _storage = FlutterSecureStorage();
  static const _key = 'tr_theme_mode';

  final Rx<ThemeMode> themeMode = ThemeMode.light.obs;

  // Screens that colour themselves with Get.isDarkMode are refreshed by
  // AppRefresh once the theme animation is over (no Get.forceAppUpdate, which
  // caused red GlobalKey errors when switching light <-> dark).

  int _switchId = 0;

  Future<void> _refreshOpenScreens() async {
    final id = ++_switchId;
    // Wait until the theme animation has finished, so Get.isDarkMode already
    // reports the new theme when the screens rebuild.
    await Future.delayed(kThemeAnimationDuration + const Duration(milliseconds: 50));
    // A newer switch (quick double tap) will do its own refresh.
    if (id != _switchId) return;
    AppRefresh.rebuildOpenScreens();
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
    final changed = themeMode.value != next;
    // Switch first so the app reacts at once; saving can't block or break it.
    themeMode.value = next;
    if (changed) unawaited(_refreshOpenScreens());
    try {
      await _storage.write(key: _key, value: next == ThemeMode.dark ? 'dark' : 'light');
    } catch (e) {
      debugPrint('Saving theme failed: $e');
    }
  }
}
