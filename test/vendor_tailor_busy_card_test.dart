import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_application_1/controllers/vendor_controller.dart';
import 'package:flutter_application_1/widgets/vendor/vendor_tailor_busy_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/shared_preferences'),
      (call) async => call.method == 'getAll' ? <String, Object>{} : true,
    );
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(),
        authFlowType: AuthFlowType.implicit,
        detectSessionInUri: false,
      ),
    );
  });

  for (final width in [320.0, 412.0]) {
    testWidgets('tailor busy card renders its title and Configure button at $width px', (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Get.testMode = true;
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(20),
            child: VendorTailorBusyCard(storeName: 'Stitch House', vendorCtrl: _FakeVendor()),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
      expect(find.text('Eid / Holiday Busy Mode'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Configure'), findsOneWidget);
    });
  }
}

class _FakeVendor extends VendorController {
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}
}
