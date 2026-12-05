import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../theme/app_theme.dart';

const authBrandPalette = <Color>[
  AppColors.primarySurface,
  AppColors.primaryLight,
  AppColors.primary,
];

class AuthBackground extends StatelessWidget {
  final Widget child;
  const AuthBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final size = MediaQuery.sizeOf(context);
    final waveH = (size.height * 0.2).clamp(120.0, 190.0);
    return ColoredBox(
      color: AppColors.bgLight,
      child: Stack(children: [
        PositionedDirectional(
          start: 0,
          end: 0,
          bottom: 0,
          height: waveH,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: keyboard ? 0 : 1,
              duration: const Duration(milliseconds: 200),
              child: const _Waves(),
            ),
          ),
        ),
        Positioned.fill(child: child),
      ]),
    );
  }
}

class _Waves extends StatelessWidget {
  const _Waves();

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 600),
      builder: (context, t, child) => CustomPaint(
        painter: _WavePainter(colors: authBrandPalette, reveal: Curves.easeOut.transform(t)),
      ),
    );
  }
}

class _WavePainter extends CustomPainter {
  final List<Color> colors;
  final double reveal;
  _WavePainter({required this.colors, required this.reveal});

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final bands = <(Color, double, double)>[
      (colors[0], 0.10, h * 0.22),
      (colors[1].withValues(alpha: 0.22), 0.38, h * 0.20),
      (colors[2].withValues(alpha: 0.85), 0.66, h * 0.16),
    ];
    for (final (color, dy, thick) in bands) {
      final p = Paint()
        ..color = color.withValues(alpha: color.a * (0.35 + 0.65 * reveal))
        ..style = PaintingStyle.stroke
        ..strokeWidth = thick
        ..strokeCap = StrokeCap.round;
      final y = h * dy + thick / 2;
      final path = Path()
        ..moveTo(-thick, y + h * 0.55)
        ..cubicTo(w * 0.12, y + h * 0.05, w * 0.30, y - h * 0.10, w * 0.46, y + h * 0.18)
        ..cubicTo(w * 0.60, y + h * 0.42, w * 0.74, y + h * 0.48, w * 0.86 * (0.85 + 0.15 * reveal), y + h * 0.90);
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) => old.reveal != reveal || old.colors != colors;
}

class AuthBrandMark extends StatelessWidget {
  final Color color;
  const AuthBrandMark({super.key, required this.color});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Tez Rider'.tr,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          width: 62,
          height: 62,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            border: Border.all(color: AppColors.primarySurface, width: 3),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 16, offset: const Offset(0, 6))],
          ),
          child: const Icon(Icons.delivery_dining_rounded, color: AppColors.primary, size: 32),
        ),
        const SizedBox(height: 8),
        RichText(
          text: TextSpan(
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: 0.5),
            children: [
              const TextSpan(text: 'Tez', style: TextStyle(color: AppColors.primaryDark)),
              TextSpan(text: 'Rider', style: TextStyle(color: color)),
            ],
          ),
        ),
        Text(
          'fast local delivery'.tr,
          style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary, letterSpacing: 0.6),
        ),
      ]),
    );
  }
}

class AuthHeading extends StatelessWidget {
  final String greeting;
  final String title;
  final Color color;
  const AuthHeading({super.key, required this.greeting, required this.title, required this.color});

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(greeting, style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      Text(title,
          style: const TextStyle(
              color: AppColors.textPrimary, fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
    ]);
  }
}

class AuthInput extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final Color accent;
  final TextInputType type;
  final bool obscure;
  final Widget? suffix;
  final TextInputAction? action;
  final ValueChanged<String>? onSubmitted;
  final Iterable<String>? autofill;

  const AuthInput({
    super.key,
    required this.controller,
    required this.hint,
    required this.icon,
    required this.accent,
    this.type = TextInputType.text,
    this.obscure = false,
    this.suffix,
    this.action,
    this.onSubmitted,
    this.autofill,
  });

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder border(Color c, [double w = 1.2]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: c, width: w),
        );
    return TextField(
      controller: controller,
      keyboardType: type,
      obscureText: obscure,
      textInputAction: action,
      onSubmitted: onSubmitted,
      autofillHints: autofill,
      cursorColor: accent,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.textPrimary),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: AppColors.textHint, fontSize: 14),
        prefixIcon: Icon(icon, color: accent, size: 20),
        suffixIcon: suffix,
        filled: true,
        fillColor: Colors.white,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 15, horizontal: 12),
        border: border(AppColors.divider),
        enabledBorder: border(AppColors.divider),
        focusedBorder: border(accent, 1.6),
      ),
    );
  }
}

class AuthFieldShell extends StatelessWidget {
  final Widget child;
  const AuthFieldShell({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.divider, width: 1.2),
        ),
        child: child,
      );
}

class AuthPillButton extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback? onPressed;
  final bool loading;

  const AuthPillButton({super.key, required this.label, required this.color, this.onPressed, this.loading = false});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 190),
        child: SizedBox(
          height: 48,
          child: ElevatedButton(
            onPressed: loading ? null : onPressed,
            style: ElevatedButton.styleFrom(
              backgroundColor: color,
              foregroundColor: Colors.white,
              disabledBackgroundColor: color.withValues(alpha: 0.55),
              disabledForegroundColor: Colors.white,
              elevation: 2,
              shadowColor: Colors.black.withValues(alpha: 0.25),
              padding: const EdgeInsets.symmetric(horizontal: 34),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: loading
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                : Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    );
  }
}

class AuthRoundIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback? onPressed;

  const AuthRoundIconButton({super.key, required this.icon, required this.tooltip, required this.color, this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: Material(
          color: Colors.white,
          shape: const CircleBorder(side: BorderSide(color: AppColors.divider, width: 1.2)),
          elevation: 1,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox(width: 50, height: 50, child: Icon(icon, color: color, size: 26)),
          ),
        ),
      ),
    );
  }
}
