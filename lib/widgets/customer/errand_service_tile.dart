import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../errands/errand_form_widgets.dart';
import '../../core/dynamic_translator.dart';

/// Picture shown on each service tile.
const kErrandServiceArt = <String, String>{
  'market_shopping': '🧺',
  'personal_shopping': '🛍️',
  'store_pickup': '🏪',
  'tailor': '🧵',
  'documents': '📄',
  'pharmacy': '💊',
  'parcel': '🎁',
  'pick_drop': '🛵',
  'custom': '✨',
};

/// An animated service tile: a gradient card whose picture gently floats,
/// popping in after [index] earlier tiles and shrinking a little when pressed.
/// Motion stops when the system asks for reduced animations.
class ErrandServiceTile extends StatefulWidget {
  final String serviceId;
  final IconData icon;
  final int index;
  final double size;
  final Color textColor;
  final VoidCallback onTap;

  const ErrandServiceTile({
    super.key,
    required this.serviceId,
    required this.icon,
    required this.index,
    required this.size,
    required this.textColor,
    required this.onTap,
  });

  @override
  State<ErrandServiceTile> createState() => _ErrandServiceTileState();
}

class _ErrandServiceTileState extends State<ErrandServiceTile> with TickerProviderStateMixin {
  late final AnimationController _float =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  // The stagger is built into the duration (see [_enterCurve]) so no timers are left pending.
  static const _enterMs = 520;
  static const _staggerMs = 70;
  late final AnimationController _enter = AnimationController(
      vsync: this, duration: Duration(milliseconds: _enterMs + _staggerMs * widget.index));
  late final Animation<double> _enterCurve = CurvedAnimation(
    parent: _enter,
    curve: Interval(_staggerMs * widget.index / (_enterMs + _staggerMs * widget.index), 1, curve: Curves.easeOutBack),
  );
  bool _pressed = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.of(context).disableAnimations) {
      _enter.value = 1;
      return;
    }
    // Each tile starts at a different point of the float so they don't move in step.
    _float.value = (widget.index * 0.17) % 1;
    _float.repeat();
    _enter.forward();
  }

  @override
  void dispose() {
    _float.dispose();
    _enter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = ErrandServiceStyle.of(widget.serviceId);
    final art = kErrandServiceArt[widget.serviceId] ?? '✨';
    final box = math.min(widget.size, 76.0);
    final dark = Get.isDarkMode;
    final top = errandTint(style.color, light: 0.70);
    final bottom = errandTint(style.color, light: 0.90);

    final enter = _enterCurve;

    return Semantics(
      button: true,
      label: style.shortTitle.trd,
      excludeSemantics: true,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedBuilder(
          animation: enter,
          builder: (context, child) => Opacity(
            opacity: enter.value.clamp(0.0, 1.0),
            child: Transform.scale(scale: 0.6 + 0.4 * enter.value, child: child),
          ),
          child: AnimatedScale(
            scale: _pressed ? 0.92 : 1,
            duration: const Duration(milliseconds: 120),
            child: Column(children: [
              Container(
                width: box,
                height: box,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [top, bottom],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: style.color.withValues(alpha: dark ? 0.35 : 0.18)),
                  boxShadow: [
                    BoxShadow(
                      color: style.color.withValues(alpha: dark ? 0.0 : 0.18),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Stack(children: [
                    // Soft light circle behind the picture.
                    Positioned(
                      right: -box * 0.18,
                      top: -box * 0.18,
                      child: Container(
                        width: box * 0.7,
                        height: box * 0.7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withValues(alpha: dark ? 0.06 : 0.45),
                        ),
                      ),
                    ),
                    Center(
                      child: AnimatedBuilder(
                        animation: _float,
                        builder: (context, child) {
                          final t = _float.value * 2 * math.pi;
                          return Transform.translate(
                            offset: Offset(0, math.sin(t) * 3.5),
                            child: Transform.rotate(angle: math.sin(t + 1) * 0.07, child: child),
                          );
                        },
                        child: Text(art, style: TextStyle(fontSize: box * 0.46, height: 1)),
                      ),
                    ),
                    // Small service icon badge in the corner.
                    Positioned(
                      left: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(color: style.color, borderRadius: BorderRadius.circular(8)),
                        child: Icon(widget.icon, size: 11, color: Colors.white),
                      ),
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                style.gridLabel.trd,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: widget.textColor, fontSize: 11, fontWeight: FontWeight.w700, height: 1.2),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
