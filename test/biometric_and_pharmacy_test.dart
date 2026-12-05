import 'package:flutter/material.dart';
import 'package:flutter_application_1/controllers/auth_controller.dart';
import 'package:flutter_application_1/models/checkout_models.dart';
import 'package:flutter_application_1/services/biometric_service.dart';
import 'package:flutter_application_1/widgets/auth/biometric_settings_card.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlutterSecureStorage.setMockInitialValues({});

  group('biometric settings', () {
    test('status text for each device state', () {
      expect(BiometricService.describe(BiometricAvailability.unsupported, 'Biometrics', false),
          contains('Not available on this device'));
      expect(BiometricService.describe(BiometricAvailability.notEnrolled, 'Fingerprint', false),
          contains('No fingerprint or face is set up'));
      expect(BiometricService.describe(BiometricAvailability.available, 'Face ID', true), 'Face ID login is on for this device.');
      expect(BiometricService.describe(BiometricAvailability.available, 'Fingerprint', false),
          contains('instead of typing your password'));
    });

    testWidgets('device without biometrics: switch is off and disabled, password stays', (tester) async {
      Get.testMode = true;
      Get.put(AuthController(), permanent: true);
      await tester.pumpWidget(const GetMaterialApp(home: Scaffold(body: BiometricSettingsCard())));
      await tester.pumpAndSettle();
      expect(find.textContaining('Not available on this device'), findsOneWidget);
      final sw = tester.widget<Switch>(find.byType(Switch));
      expect(sw.value, isFalse);
      expect(sw.onChanged, isNull);
      Get.reset();
    });

    test('preference is stored per account and can be turned off', () async {
      await BiometricService.enable('Sara@Example.com');
      expect(await BiometricService.isEnabled(), isTrue);
      expect(await BiometricService.enabledFor(), 'sara@example.com');
      await BiometricService.disable();
      expect(await BiometricService.isEnabled(), isFalse);
      expect(await BiometricService.enabledFor(), isNull);
    });
  });

  test('medicine items are recognised for the responsibility declaration', () {
    expect(CheckoutMath.isMedicineCategory('Pharmacy'), isTrue);
    expect(CheckoutMath.isMedicineCategory('Medicines'), isTrue);
    expect(CheckoutMath.isMedicineCategory('Food'), isFalse);
  });
}
