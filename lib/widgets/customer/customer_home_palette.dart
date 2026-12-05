import 'package:flutter/material.dart';
import 'package:get/get.dart';

class CustomerHomePalette {
  CustomerHomePalette._();

  // Emerald + mint + peach scheme.
  static const green = Color(0xFF1E7A4C);
  static const greenDark = Color(0xFF145C38);
  static const greenLight = Color(0xFF2E9E66);
  static const saffron = Color(0xFFF59E0B);
  static const orange = Color(0xFFF2994A);
  static const berry = Color(0xFFE5876F);
  static const cream = Color(0xFFFFE6D6);

  /// Light-mode page background: mint at the top fading to peach at the bottom.
  static const bgGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFE3F3E8), Color(0xFFF8FBF8), Color(0xFFFCE7DE)],
    stops: [0.0, 0.5, 1.0],
  );

  static const _tints = <Color>[
    Color(0xFFD3EEDC), // mint
    Color(0xFFFFE0D0), // peach
    Color(0xFFFBDCE0), // blush
    Color(0xFFDDF0E5), // pale mint
    Color(0xFFFFEBD6), // apricot
    Color(0xFFFFDCC8), // soft coral
  ];

  static const _accents = <Color>[
    Color(0xFFF2994A), // peach-orange
    Color(0xFFE5876F), // coral
    Color(0xFFEFA25C), // apricot
    Color(0xFF2E9E66), // green
    Color(0xFFE27D6A), // terracotta
  ];

  static Color tint(int i) {
    final c = _tints[i % _tints.length];
    return Get.isDarkMode ? Color.lerp(c, const Color(0xFF141F19), 0.82)! : c;
  }

  static Color softTint(int i) {
    final c = _tints[i % _tints.length];
    return Get.isDarkMode ? Color.lerp(c, const Color(0xFF141F19), 0.88)! : Color.lerp(c, Colors.white, 0.55)!;
  }

  static Color accent(int i) => _accents[i % _accents.length];

  /// The three colours category tiles cycle through: emerald, orange, coral.
  static const _categoryColors = <Color>[
    Color(0xFF1E7A4C),
    Color(0xFFF2994A),
    Color(0xFFE5676F),
  ];

  /// Strong colour for category tile [i] (ring and selected label).
  static Color categoryColor(int i) => _categoryColors[i % _categoryColors.length];

  /// Soft background for category tile [i], darkened in dark mode.
  static Color categoryTint(int i) {
    final c = categoryColor(i);
    return Get.isDarkMode
        ? Color.lerp(c, const Color(0xFF141F19), 0.70)!
        : Color.lerp(c, Colors.white, 0.80)!;
  }

  static Color get highlight => Get.isDarkMode ? saffron.withValues(alpha: 0.30) : cream;
}
