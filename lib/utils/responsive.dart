import 'package:flutter/material.dart';

class R {
  R._();

  static double _w(BuildContext c) =>
      MediaQuery.sizeOf(c).width.clamp(280.0, 2560.0);
  static double _h(BuildContext c) =>
      MediaQuery.sizeOf(c).height.clamp(480.0, 1600.0);

  static bool isSmallPhone(BuildContext c) => _w(c) <= 360.0;
  static bool isPhone(BuildContext c) => _w(c) > 360.0 && _w(c) < 600.0;
  static bool isTablet(BuildContext c) => _w(c) >= 600.0 && _w(c) < 900.0;
  static bool isDesktop(BuildContext c) => _w(c) >= 900.0;

  static double w(BuildContext c, double px) =>
      (_w(c) / 390.0 * px).clamp(px * 0.70, px * 1.6);

  static double h(BuildContext c, double px) =>
      (_h(c) / 844.0 * px).clamp(px * 0.70, px * 1.6);

  static double sp(BuildContext c, double size) {
    final scale = MediaQuery.textScalerOf(c).scale(size) / size;
    final clampedScale = scale.clamp(0.85, 1.30);
    return (_w(c) / 390.0 * size * clampedScale).clamp(size * 0.85, size * 1.35);
  }

  static int gridColumns(BuildContext c) {
    final width = _w(c);
    if (width >= 1200) return 4;
    if (width >= 900) return 3;
    if (width >= 600) return 3;
    return 2;
  }

  static double pagePadding(BuildContext c) {
    if (isDesktop(c)) return 48.0;
    if (isTablet(c)) return 32.0;
    if (isSmallPhone(c)) return 14.0;
    return 20.0;
  }

  static double keyboardPadding(BuildContext c) =>
      MediaQuery.viewInsetsOf(c).bottom;

  static Size size(BuildContext c) => MediaQuery.sizeOf(c);
}
