import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Light/dark surface and text colours for screens that set their own
/// colours instead of reading them from the theme. Same values as the
/// customer dashboard uses, so every screen matches in dark mode.
class ThemeColors {
  ThemeColors._();

  static bool get dark => Get.isDarkMode;

  static Color get bg => dark ? const Color(0xFF0B1410) : const Color(0xFFF6F7FB);
  static Color get card => dark ? const Color(0xFF141F19) : Colors.white;
  static Color get cardSub => dark ? const Color(0xFF1B2C22) : const Color(0xFFF3F4F6);
  static Color get text => dark ? const Color(0xFFE5EEE8) : const Color(0xFF1A0533);
  static Color get textSub => dark ? const Color(0xFFADBCB1) : const Color(0xFF6B7280);
  static Color get border => dark ? const Color(0xFF263329) : Colors.black.withValues(alpha: 0.05);

  /// Soft amber note box (was a hardcoded 0xFFFFFBEB).
  static Color get note => dark ? const Color(0xFF2A2410) : const Color(0xFFFFFBEB);
}
