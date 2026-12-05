import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:flutter_application_1/controllers/language_controller.dart';
import 'package:flutter_application_1/core/app_translations.dart';
import 'package:flutter_application_1/core/models/app_language.dart';

/// Mirrors the GetMaterialApp setup in lib/main.dart so a language switch
/// is checked end to end: layout direction and translated text.
Widget _app(LanguageController language) => Obx(
      () => GetMaterialApp(
        translations: AppTranslations(),
        locale: language.locale,
        fallbackLocale: const Locale('en', 'US'),
        supportedLocales: const [
          Locale('en', 'US'),
          Locale('ur', 'PK'),
          Locale('de', 'DE'),
        ],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(children: [
              Text('dir:${Directionality.of(context).name}'),
              Text('key:${'home'.tr}'),
              Text('phrase:${'Home'.tr}'),
            ]),
          ),
        ),
      ),
    );

void main() {
  setUp(() {
    Get.reset();
    Get.testMode = true;
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('switching language flips direction and text', (tester) async {
    final language = Get.put(LanguageController());
    await tester.pumpWidget(_app(language));
    expect(find.text('dir:ltr'), findsOneWidget);
    expect(find.text('key:Home'), findsOneWidget);

    await language.setAppLanguage(AppLanguage.urdu);
    await tester.pumpAndSettle();
    expect(find.text('dir:rtl'), findsOneWidget);
    expect(find.text('key:ہوم'), findsOneWidget);
    expect(find.text('phrase:ہوم'), findsOneWidget);

    await language.setAppLanguage(AppLanguage.german);
    await tester.pumpAndSettle();
    expect(find.text('dir:ltr'), findsOneWidget);
    expect(find.text('key:${'home'.tr}'), findsOneWidget);
    expect('home'.tr, isNot('Home'), reason: 'German should not fall back to English');

    await language.setAppLanguage(AppLanguage.english);
    await tester.pumpAndSettle();
    expect(find.text('dir:ltr'), findsOneWidget);
    expect(find.text('key:Home'), findsOneWidget);
  });
}
