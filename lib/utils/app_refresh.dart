import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Rebuilds every widget on screen after the current frame.
///
/// Many screens read colours with Get.isDarkMode and text with .tr, which
/// don't make them rebuild by themselves when the theme or language changes.
///
/// Use this instead of Get.forceAppUpdate() / Get.updateLocale(): those run
/// Flutter's hot-reload "reassemble" on the whole app, which caused the red
/// "A GlobalKey was used multiple times" and "check that it really is our
/// descendant" errors when switching light <-> dark (or language).
class AppRefresh {
  AppRefresh._();

  static bool _scheduled = false;

  static void rebuildOpenScreens() {
    if (_scheduled) return; // several calls in one frame = one rebuild
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      final root = WidgetsBinding.instance.rootElement;
      if (root == null) return;
      void mark(Element e) {
        e.markNeedsBuild();
        e.visitChildren(mark);
      }

      root.visitChildren(mark);
    });
    SchedulerBinding.instance.scheduleFrame();
  }
}
