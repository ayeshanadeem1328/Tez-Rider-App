import 'package:flutter/material.dart';

/// Plays an entrance animation each time a tab becomes active: fade in,
/// slide in from the side of the tab you came from (right when moving to a
/// later tab, left when moving back), and a soft top-to-bottom reveal.
/// Tab state is kept (works inside an IndexedStack).
class TabEntrance extends StatefulWidget {
  final bool active;
  final Widget child;
  final Duration duration;

  /// This tab's position and the currently active tab's position. Used only
  /// to pick the slide direction; both may be left null.
  final int? index;
  final int? activeIndex;

  const TabEntrance({
    super.key,
    required this.active,
    required this.child,
    this.duration = const Duration(milliseconds: 650),
    this.index,
    this.activeIndex,
  });

  static List<Widget> wrapAll(int active, List<Widget> tabs) => [
        for (var i = 0; i < tabs.length; i++)
          TabEntrance(
            key: ValueKey('tab-entrance-$i'),
            active: i == active,
            index: i,
            activeIndex: active,
            child: tabs[i],
          ),
      ];

  @override
  State<TabEntrance> createState() => _TabEntranceState();
}

class _TabEntranceState extends State<TabEntrance> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(vsync: this, duration: widget.duration);

  /// -1 = slide in from the left, 1 = from the right, 0 = no sideways slide.
  double _dir = 0;

  @override
  void initState() {
    super.initState();
    if (widget.active) _ctrl.forward();
  }

  @override
  void didUpdateWidget(covariant TabEntrance old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      final me = widget.index;
      final prev = old.activeIndex;
      _dir = (me == null || prev == null || me == prev) ? 0 : (me > prev ? 1 : -1);
      _ctrl.forward(from: 0);
    } else if (!widget.active && old.active) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return widget.child;
    return AnimatedBuilder(
      animation: _ctrl,
      child: widget.child,
      builder: (context, child) {
        if (_ctrl.isCompleted || !widget.active) return child!;
        final t = _ctrl.value;
        final ease = Curves.easeOutCubic.transform(t);
        final fade = Curves.easeOut.transform((t / 0.55).clamp(0.0, 1.0));
        final edge = -0.3 + 1.6 * Curves.easeOut.transform(t);
        return Opacity(
          opacity: fade,
          child: Transform.translate(
            offset: Offset(48 * _dir * (1 - ease), (_dir == 0 ? 26 : 12) * (1 - ease)),
            child: Transform.scale(
              scale: 0.985 + 0.015 * ease,
              alignment: Alignment.topCenter,
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (rect) => LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: const [Colors.white, Colors.transparent],
                  stops: [edge.clamp(0.0, 1.0), (edge + 0.3).clamp(0.0, 1.0)],
                ).createShader(rect),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}
