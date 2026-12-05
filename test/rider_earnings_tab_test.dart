import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_application_1/controllers/rider_controller.dart';
import 'package:flutter_application_1/widgets/rider/rider_earnings_tab.dart';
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

  testWidgets('metric tile shows label and value in the given colour', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: RiderMetricTile(label: 'Cash Collected', value: 'PKR 900', valueColor: Colors.red)),
    ));
    expect(find.text('Cash Collected'), findsOneWidget);
    expect(tester.widget<Text>(find.text('PKR 900')).style?.color, Colors.red);
  });

  for (final width in [320.0, 412.0]) {
    testWidgets('earnings tab shows live controller values at $width px', (tester) async {
      tester.view.physicalSize = Size(width, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Get.testMode = true;
      final ctrl = _FakeRider()
        ..todayEarnings.value = 'PKR 1250'
        ..tripsToday.value = 4
        ..weeklyEarnings.value = 'PKR 5400'
        ..monthlyEarnings.value = 'PKR 21000'
        ..codOrders.value = 3
        ..codCashCollected.value = 4500;
      await tester.pumpWidget(GetMaterialApp(home: Scaffold(body: RiderEarningsTab(riderCtrl: ctrl))));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('My Earnings'), findsOneWidget);
      expect(find.text('PKR 1250'), findsOneWidget);
      expect(find.text('3 COD orders'), findsOneWidget);
      expect(find.text('PKR 4500'), findsOneWidget);

      ctrl.todayEarnings.value = 'PKR 1500';
      await tester.pump();
      expect(find.text('PKR 1500'), findsOneWidget);
    });
  }
}

class _FakeRider extends RiderController {
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}
}
