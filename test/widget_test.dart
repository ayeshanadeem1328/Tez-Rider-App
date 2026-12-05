// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'package:flutter_application_1/controllers/auth_controller.dart';
import 'package:flutter_application_1/screens/splash_screen.dart';

void main() {
  testWidgets('App shows splash screen title', (WidgetTester tester) async {
    Get.testMode = true;
    Get.put(AuthController(), permanent: true);
    await tester.pumpWidget(
      const GetMaterialApp(
        home: SplashScreen(showCyclist: false, testMode: true),
      ),
    );

    await tester.pump(const Duration(milliseconds: 1200));

    expect(find.text('TEZRIDER'), findsOneWidget);
    expect(find.text('Delivering Excellence, Every Time'), findsOneWidget);
    expect(find.byIcon(Icons.two_wheeler_rounded), findsOneWidget);
  });
}
