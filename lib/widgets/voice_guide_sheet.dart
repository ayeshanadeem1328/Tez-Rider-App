import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../theme/app_theme.dart';

class VoiceGuideAction {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  const VoiceGuideAction(this.label, this.icon, this.onTap);
}

class VoiceGuideSheet extends StatelessWidget {
  final String title;
  final List<String> steps;
  final List<VoiceGuideAction> actions;

  const VoiceGuideSheet({super.key, required this.title, required this.steps, this.actions = const []});

  Widget _actionButton(VoiceGuideAction a, {required bool primary}) {
    void tap() {
      Get.back();
      a.onTap();
    }

    final icon = Icon(a.icon, size: 18);
    final label = Text(a.label, style: const TextStyle(fontWeight: FontWeight.w700));
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    return primary
        ? ElevatedButton.icon(
            onPressed: tap,
            icon: icon,
            label: label,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: shape,
            ),
          )
        : OutlinedButton.icon(
            onPressed: tap,
            icon: icon,
            label: label,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primary,
              side: const BorderSide(color: AppColors.primary),
              shape: shape,
            ),
          );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final card = dark ? const Color(0xFF141F19) : Colors.white;
    final text = dark ? const Color(0xFFE5EEE8) : AppColors.textPrimary;
    final sub = dark ? const Color(0xFFADBCB1) : AppColors.textSecondary;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return SafeArea(
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        decoration: BoxDecoration(
          color: card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: sub.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 14),
          Row(children: [
            const Icon(Icons.record_voice_over_rounded, color: AppColors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(title, style: TextStyle(color: text, fontSize: 18, fontWeight: FontWeight.w800)),
            ),
          ]),
          const SizedBox(height: 14),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: steps.length,
              itemBuilder: (_, i) {
                final row = Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(color: AppColors.primarySurface, shape: BoxShape.circle),
                      child: Text('${i + 1}',
                          style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(steps[i], style: TextStyle(color: text, fontSize: 14, height: 1.4)),
                      ),
                    ),
                  ]),
                );
                if (reduceMotion) return row;
                return TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: Duration(milliseconds: 300 + i * 90),
                  curve: Curves.easeOutCubic,
                  builder: (_, t, child) => Opacity(
                    opacity: t,
                    child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child),
                  ),
                  child: row,
                );
              },
            ),
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(children: [
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(height: 48, child: _actionButton(actions[i], primary: i == 0)),
                ),
              ],
            ]),
          ],
        ]),
      ),
    );
  }
}
