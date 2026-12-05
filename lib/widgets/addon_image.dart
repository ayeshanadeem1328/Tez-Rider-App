import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'app_network_image.dart';

/// Picture for an add-on option: the vendor's uploaded photo when there is
/// one, otherwise drawn artwork — a soft-drink bottle in the flavour's colour,
/// a water bottle, a glass for fresh drinks, or a food icon — so no add-on
/// is ever blank. No brand logos are drawn.
class AddonImage extends StatelessWidget {
  final String name;
  final String groupName;
  final String? imageUrl;
  final double width;
  final double height;
  final double radius;
  /// Light tile behind the artwork (off when the parent already has one).
  final bool background;
  /// 0..1 — how tall the drawn bottle is (bigger sizes draw bigger bottles).
  final double fill;

  const AddonImage({
    super.key,
    required this.name,
    this.groupName = '',
    this.imageUrl,
    this.width = double.infinity,
    this.height = 70,
    this.radius = 10,
    this.background = true,
    this.fill = 0.86,
  });

  /// Bundled product photo for the menu add-ons (Coca-Cola, Mirinda, 7Up,
  /// Mineral Water, Raita, White Sauce); null for anything else.
  static String? assetFor(String name) {
    final n = name.toLowerCase();
    if (n.contains('coca') || n.contains('coke')) return 'assets/images/drink_coca_cola.png';
    if (n.contains('mirinda')) return 'assets/images/drink_mirinda.png';
    if (n.contains('7up') || n.contains('7 up') || n.contains('seven up')) return 'assets/images/drink_7up.png';
    if (n.contains('water') || n.contains('aquafina')) return 'assets/images/drink_mineral_water.png';
    if (n.contains('raita')) return 'assets/images/side_raita.png';
    if (n.contains('white sauce') || n.contains('mayo')) return 'assets/images/side_white_sauce.png';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final url = imageUrl?.trim() ?? '';
    final art = AddonArt(name: name, groupName: groupName, fill: fill, background: background);
    final asset = assetFor(name);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        height: height,
        child: url.isEmpty
            ? (asset == null
                ? art
                : asset.contains('/side_')
                    // Food photos fill the tile.
                    ? Image.asset(asset, width: width, height: height, fit: BoxFit.cover, cacheWidth: 240,
                        errorBuilder: (_, __, ___) => art)
                    // Bottles on white are shown whole.
                    : ColoredBox(
                        color: Colors.white,
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Image.asset(asset, fit: BoxFit.contain, cacheWidth: 240, errorBuilder: (_, __, ___) => art),
                        ),
                      ))
            : AppNetworkImage(
                imageUrl: url,
                width: width,
                height: height,
                fit: BoxFit.cover,
                memCacheWidth: 300,
                placeholder: (_, __) => art,
                errorWidget: (_, __, ___) => art,
              ),
      ),
    );
  }
}

enum _Kind { soda, water, glass, food }

class _Style {
  final _Kind kind;
  final Color color;
  final IconData icon;
  const _Style(this.kind, this.color, [this.icon = Icons.add_circle_outline_rounded]);
}

/// Drawn artwork for an add-on (no network needed).
class AddonArt extends StatelessWidget {
  final String name;
  final String groupName;
  final double fill;
  final bool background;
  const AddonArt({super.key, required this.name, this.groupName = '', this.fill = 0.86, this.background = true});

  /// True for drinks (soft drinks, water, fresh drinks) — the only add-ons
  /// that get a picture in the add-on list.
  static bool isDrink(String name, [String groupName = '']) =>
      AddonArt(name: name, groupName: groupName)._style().kind != _Kind.food;

  static const _flavours = <String, Color>{
    'coca-cola': Color(0xFFD32F2F),
    'coke': Color(0xFFD32F2F),
    'cola': Color(0xFF5D2E1A),
    'pepsi': Color(0xFF1565C0),
    'sprite': Color(0xFF2E9E4F),
    '7up': Color(0xFF43A047),
    'fanta': Color(0xFFFF8F00),
    'mirinda': Color(0xFFF57C00),
    'mountain dew': Color(0xFF9AAE1C),
    'dew': Color(0xFF9AAE1C),
    'lime': Color(0xFF8BC34A),
    'lemonade': Color(0xFFFDD835),
    'lemon': Color(0xFFFDD835),
    'mint': Color(0xFF4DB6AC),
    'margarita': Color(0xFF4DB6AC),
    'juice': Color(0xFFFB8C00),
    'shake': Color(0xFFBCAAA4),
    'lassi': Color(0xFFEFEBE9),
    'tea': Color(0xFF8D6E63),
    'chai': Color(0xFF8D6E63),
    'coffee': Color(0xFF5D4037),
  };

  _Style _style() {
    final t = '${name.toLowerCase()} ${groupName.toLowerCase()}';
    Color? c;
    for (final e in _flavours.entries) {
      if (t.contains(e.key)) {
        c = e.value;
        break;
      }
    }
    if (t.contains('water')) return const _Style(_Kind.water, Color(0xFF4FC3F7));
    if (t.contains('lime') || t.contains('lemon') || t.contains('mint') || t.contains('margarita') ||
        t.contains('juice') || t.contains('shake') || t.contains('lassi') || t.contains('tea') ||
        t.contains('chai') || t.contains('coffee') || t.contains('fresh')) {
      return _Style(_Kind.glass, c ?? const Color(0xFF8BC34A));
    }
    if (c != null || t.contains('drink') || t.contains('soda') || t.contains('beverage')) {
      return _Style(_Kind.soda, c ?? const Color(0xFF7B1FA2));
    }
    if (t.contains('fries')) return const _Style(_Kind.food, Color(0xFFFFB300), Icons.fastfood_rounded);
    if (t.contains('raita') || t.contains('salad') || t.contains('chutney') || t.contains('sauce') ||
        t.contains('dip') || t.contains('mayo') || t.contains('ketchup')) {
      return const _Style(_Kind.food, Color(0xFF66BB6A), Icons.rice_bowl_rounded);
    }
    if (t.contains('dessert') || t.contains('cake') || t.contains('ice cream') || t.contains('brownie')) {
      return const _Style(_Kind.food, Color(0xFFEC407A), Icons.icecream_rounded);
    }
    if (t.contains('naan') || t.contains('roti') || t.contains('bread')) {
      return const _Style(_Kind.food, Color(0xFFD7A86E), Icons.bakery_dining_rounded);
    }
    if (t.contains('cheese')) return const _Style(_Kind.food, Color(0xFFFFC107), Icons.lunch_dining_rounded);
    return const _Style(_Kind.food, Color(0xFF1B5E20), Icons.restaurant_rounded);
  }

  @override
  Widget build(BuildContext context) {
    final s = _style();
    final bg = Color.lerp(s.color, Colors.white, 0.86)!;
    return Container(
      decoration: background
          ? BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [bg, Color.lerp(bg, Colors.white, 0.5)!],
              ),
            )
          : null,
      child: s.kind == _Kind.food
          ? LayoutBuilder(
              builder: (_, c) => Center(
                child: Icon(s.icon, color: s.color, size: c.biggest.shortestSide * 0.55),
              ),
            )
          : CustomPaint(painter: _DrinkPainter(s.kind, s.color, fill.clamp(0.3, 1.0)), size: Size.infinite),
    );
  }
}

class _DrinkPainter extends CustomPainter {
  final _Kind kind;
  final Color color;
  final double fill;
  _DrinkPainter(this.kind, this.color, this.fill);

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height * fill;
    final top = (size.height - h) / 2 + h * 0.02;
    final cx = size.width / 2;
    // Soft shadow under the drink.
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, top + h * 0.97), width: h * 0.42, height: h * 0.06),
      Paint()..color = Colors.black.withValues(alpha: 0.12),
    );
    if (kind == _Kind.glass) {
      _glass(canvas, cx, top, h);
    } else {
      _bottle(canvas, cx, top, h, water: kind == _Kind.water);
    }
  }

  void _bottle(Canvas canvas, double cx, double top, double h, {required bool water}) {
    final bw = h * 0.36; // body width
    final capH = h * 0.075;
    final neckW = bw * 0.36;
    final neckTop = top + capH;
    final neckBottom = neckTop + h * 0.13;
    final shoulder = neckBottom + h * 0.12;
    final bottom = top + h * 0.96;
    final r = bw * 0.18;

    final body = Path()
      ..moveTo(cx - neckW / 2, neckTop)
      ..lineTo(cx - neckW / 2, neckBottom)
      ..quadraticBezierTo(cx - bw / 2, neckBottom + h * 0.03, cx - bw / 2, shoulder)
      ..lineTo(cx - bw / 2, bottom - r)
      ..quadraticBezierTo(cx - bw / 2, bottom, cx - bw / 2 + r, bottom)
      ..lineTo(cx + bw / 2 - r, bottom)
      ..quadraticBezierTo(cx + bw / 2, bottom, cx + bw / 2, bottom - r)
      ..lineTo(cx + bw / 2, shoulder)
      ..quadraticBezierTo(cx + bw / 2, neckBottom + h * 0.03, cx + neckW / 2, neckBottom)
      ..lineTo(cx + neckW / 2, neckTop)
      ..close();
    final rect = Rect.fromLTRB(cx - bw / 2, neckTop, cx + bw / 2, bottom);

    if (water) {
      canvas.drawPath(
          body,
          Paint()
            ..shader = LinearGradient(colors: [
              const Color(0xFFE1F5FE),
              const Color(0xFFB3E5FC),
              const Color(0xFFE1F5FE),
            ]).createShader(rect));
      // Water level.
      canvas.save();
      canvas.clipPath(body);
      canvas.drawRect(Rect.fromLTRB(rect.left, shoulder + h * 0.04, rect.right, bottom),
          Paint()..color = const Color(0xFF81D4FA).withValues(alpha: 0.55));
      canvas.restore();
      canvas.drawPath(body, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = h * 0.012
        ..color = const Color(0xFF4FC3F7));
    } else {
      canvas.drawPath(
          body,
          Paint()
            ..shader = LinearGradient(colors: [
              Color.lerp(color, Colors.black, 0.25)!,
              color,
              Color.lerp(color, Colors.black, 0.35)!,
            ], stops: const [0, 0.45, 1]).createShader(rect));
    }

    // Label band.
    final labelTop = shoulder + (bottom - shoulder) * 0.22;
    final labelH = (bottom - shoulder) * 0.34;
    canvas.save();
    canvas.clipPath(body);
    final label = Rect.fromLTWH(rect.left, labelTop, bw, labelH);
    canvas.drawRect(label, Paint()..color = water ? const Color(0xFF0288D1) : Colors.white);
    final wave = Path()
      ..moveTo(label.left, label.center.dy + labelH * 0.12)
      ..cubicTo(label.left + bw * 0.3, label.top - labelH * 0.05, label.left + bw * 0.6,
          label.bottom + labelH * 0.05, label.right, label.center.dy - labelH * 0.12)
      ..lineTo(label.right, label.bottom)
      ..lineTo(label.left, label.bottom)
      ..close();
    canvas.drawPath(wave, Paint()..color = (water ? Colors.white : color).withValues(alpha: 0.85));
    // Shine.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(cx - bw * 0.36, shoulder + h * 0.02, bw * 0.1, (bottom - shoulder) * 0.8),
          Radius.circular(bw * 0.05)),
      Paint()..color = Colors.white.withValues(alpha: 0.35),
    );
    canvas.restore();

    // Cap.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(cx - neckW * 0.62, top, neckW * 1.24, capH), Radius.circular(capH * 0.3)),
      Paint()..color = water ? const Color(0xFF0277BD) : Color.lerp(color, Colors.black, 0.45)!,
    );
  }

  void _glass(Canvas canvas, double cx, double top, double h) {
    final wTop = h * 0.5;
    final wBottom = h * 0.38;
    final gTop = top + h * 0.14;
    final bottom = top + h * 0.96;
    final glass = Path()
      ..moveTo(cx - wTop / 2, gTop)
      ..lineTo(cx - wBottom / 2, bottom)
      ..lineTo(cx + wBottom / 2, bottom)
      ..lineTo(cx + wTop / 2, gTop)
      ..close();
    final rect = Rect.fromLTRB(cx - wTop / 2, gTop, cx + wTop / 2, bottom);

    // Straw behind the drink.
    canvas.drawLine(
      Offset(cx + wTop * 0.12, gTop + h * 0.25),
      Offset(cx + wTop * 0.42, top + h * 0.02),
      Paint()
        ..color = const Color(0xFFE53935)
        ..strokeWidth = h * 0.035
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawPath(glass, Paint()..color = Colors.white.withValues(alpha: 0.6));
    canvas.save();
    canvas.clipPath(glass);
    final liquidTop = gTop + h * 0.1;
    canvas.drawRect(
      Rect.fromLTRB(rect.left, liquidTop, rect.right, bottom),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.75), Color.lerp(color, Colors.black, 0.15)!],
        ).createShader(rect),
    );
    // Ice cubes.
    final ice = Paint()..color = Colors.white.withValues(alpha: 0.55);
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(cx - wTop * 0.3, liquidTop + h * 0.05, h * 0.12, h * 0.12),
            Radius.circular(h * 0.02)),
        ice);
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(cx + wTop * 0.02, liquidTop + h * 0.16, h * 0.11, h * 0.11),
            Radius.circular(h * 0.02)),
        ice);
    // Shine.
    canvas.drawRect(Rect.fromLTWH(cx - wTop * 0.38, gTop, wTop * 0.07, bottom - gTop),
        Paint()..color = Colors.white.withValues(alpha: 0.35));
    canvas.restore();
    canvas.drawPath(glass, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = h * 0.012
      ..color = Colors.white);

    // Lemon slice on the rim.
    final slice = Offset(cx - wTop * 0.42, gTop + h * 0.02);
    canvas.drawCircle(slice, h * 0.1, Paint()..color = const Color(0xFFFFEB3B));
    canvas.drawCircle(slice, h * 0.075, Paint()..color = const Color(0xFFFFF59D));
    final seg = Paint()
      ..color = const Color(0xFFFBC02D)
      ..strokeWidth = h * 0.008;
    for (var i = 0; i < 4; i++) {
      final a = i * math.pi / 4;
      final d = Offset(h * 0.075 * math.cos(a), h * 0.075 * math.sin(a));
      canvas.drawLine(slice - d, slice + d, seg);
    }
  }

  @override
  bool shouldRepaint(covariant _DrinkPainter old) =>
      old.kind != kind || old.color != color || old.fill != fill;
}
