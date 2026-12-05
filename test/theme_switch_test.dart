import 'package:flutter/material.dart';
import 'package:flutter_application_1/controllers/theme_controller.dart';
import 'package:flutter_application_1/theme/app_theme.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

/// A screen like the real ones: colours picked with Get.isDarkMode, plus
/// Material / InkWell / buttons (the widgets that broke when switching theme).
class _Screen extends StatelessWidget {
  const _Screen();

  @override
  Widget build(BuildContext context) {
    final dark = Get.isDarkMode;
    return Scaffold(
      backgroundColor: dark ? Colors.black : Colors.white,
      appBar: AppBar(title: Text(dark ? 'dark-mode' : 'light-mode')),
      body: ListView(
        children: [
          for (var i = 0; i < 8; i++)
            Material(
              color: dark ? Colors.grey.shade900 : Colors.grey.shade100,
              child: InkWell(onTap: () {}, child: ListTile(title: Text('Row $i'))),
            ),
          ElevatedButton(onPressed: () {}, child: const Text('Button')),
          const Card(child: SizedBox(height: 40)),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    Get.reset();
  });

  testWidgets('switching light <-> dark repeatedly throws no errors and repaints screens', (tester) async {
    final themes = Get.put(ThemeController());
    await tester.pumpWidget(Obx(() => GetMaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: themes.themeMode.value,
          home: const _Screen(),
        )));
    expect(find.text('light-mode'), findsOneWidget);

    for (final mode in [ThemeMode.dark, ThemeMode.light, ThemeMode.dark, ThemeMode.light]) {
      // Not awaited: the real app doesn't wait either, and the controller
      // waits for the theme animation before refreshing open screens.
      themes.setThemeMode(mode);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(mode == ThemeMode.dark ? 'dark-mode' : 'light-mode'), findsOneWidget);
    }
  });
}
