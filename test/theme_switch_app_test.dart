import 'package:flutter/material.dart';
import 'package:flutter_application_1/controllers/auth_controller.dart';
import 'package:flutter_application_1/controllers/current_user_controller.dart';
import 'package:flutter_application_1/controllers/language_controller.dart';
import 'package:flutter_application_1/controllers/theme_controller.dart';
import 'package:flutter_application_1/main.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Supabase.initialize(url: 'https://example.supabase.co', anonKey: 'test');
  });

  // Regression test: the whole app (splash -> login, voice button, GetX) must
  // switch light <-> dark without the red "GlobalKey ink renderer" error.
  testWidgets('real app: switching theme throws nothing', (tester) async {
    final errors = <String>[];
    final old = FlutterError.onError;
    FlutterError.onError = (d) {
      final s = d.exceptionAsString();
      if (!s.contains('google_fonts') && !s.contains('Poppins') && !s.contains('overflowed')) errors.add(s);
    };
    Get.put(AuthController(), permanent: true);
    Get.put(CurrentUserController(), permanent: true);
    Get.put(LanguageController(), permanent: true);
    final themes = Get.put(ThemeController(), permanent: true);

    await tester.pumpWidget(const MyApp());
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    for (final mode in [ThemeMode.dark, ThemeMode.light, ThemeMode.dark, ThemeMode.light]) {
      themes.setThemeMode(mode);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }
    FlutterError.onError = old;
    // ignore: avoid_print
    print('ROUTE=${Get.currentRoute} ERRORS=${errors.length}\n${errors.take(3).join('\n---\n')}');
    expect(errors, isEmpty);
  });
}
