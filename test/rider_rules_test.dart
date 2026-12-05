import 'package:flutter_application_1/services/verification_service.dart';
import 'package:flutter_application_1/widgets/rider/rider_payout_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('number plate (same rule as the server tez_valid_plate)', () {
    test('valid plates', () {
      for (final p in ['LEA-1234', 'lea 1234', 'ICT-123', 'LEB-17-1234', 'ABC1234']) {
        expect(VerificationService.isValidPlate(p), isTrue, reason: p);
      }
    });
    test('empty / fake / invalid plates are rejected', () {
      for (final p in [null, '', '   ', '1234', 'ABCD', 'A1', 'LEA-1234-XYZ-999', 'LEA@1234']) {
        expect(VerificationService.isValidPlate(p), isFalse, reason: '$p');
      }
    });
    test('bike, car and scooter all need a plate', () {
      for (final t in ['Motorbike', 'Car', 'Scooter', 'Rickshaw']) {
        expect(VerificationService.vehicleNeedsRegistration(t), isTrue, reason: t);
      }
    });
  });

  test('rider vehicle item needs type, model, colour and a valid plate', () {
    List<ProfileChecklistItem> items({String? plate = 'LEA-1234', String? color = 'Red'}) =>
        VerificationService.riderChecklist(
          name: 'Ali', phone: '03001234567', hasPhoto: true, cnic: '3520212345671',
          hasCnicFront: true, hasCnicBack: true, residentialAddress: 'Lahore', emergencyContact: '03007654321',
          vehicleType: 'Car', vehicleRegistration: plate, vehicleModel: 'Corolla', vehicleColor: color,
        );
    expect(VerificationService.allRequiredDone(items()), isTrue);
    expect(VerificationService.allRequiredDone(items(plate: '')), isFalse);
    expect(VerificationService.allRequiredDone(items(plate: 'XXXX')), isFalse);
    expect(VerificationService.allRequiredDone(items(color: '')), isFalse);
  });

  test('payout account validation', () {
    expect(RiderPayoutSheet.validate(method: 'jazzcash', title: 'Ali Khan', number: '03001234567'), isNull);
    expect(RiderPayoutSheet.validate(method: 'easypaisa', title: 'Ali Khan', number: '12345'), isNotNull);
    expect(RiderPayoutSheet.validate(method: 'bank', title: 'Ali Khan', number: 'PK36SCBL0000001123456702'), isNull);
    expect(RiderPayoutSheet.validate(method: 'bank', title: 'A', number: 'PK36SCBL0000001123456702'), isNotNull);
    expect(RiderPayoutSheet.validate(method: 'paypal', title: 'Ali Khan', number: '03001234567'), isNotNull);
  });
}
