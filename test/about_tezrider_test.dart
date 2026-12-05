import 'package:flutter/material.dart';
import 'package:flutter_application_1/screens/customer/about_tezrider_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  for (final width in [320.0, 412.0]) {
    testWidgets('About page shows real features and the website, no made-up stats ($width px)', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const GetMaterialApp(home: AboutTezRiderScreen()));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('How it works'), findsOneWidget);
      expect(find.text('Safe pharmacy', skipOffstage: false), findsOneWidget);
      expect(find.text('TezRider Official Website & Portal', skipOffstage: false), findsOneWidget);
      // Old placeholder numbers are gone.
      expect(find.text('500+', skipOffstage: false), findsNothing);
      expect(find.text('5 min', skipOffstage: false), findsNothing);
    });
  }
}
