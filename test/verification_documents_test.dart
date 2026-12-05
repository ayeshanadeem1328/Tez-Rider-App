import 'package:flutter/material.dart';
import 'package:flutter_application_1/services/verification_service.dart';
import 'package:flutter_application_1/widgets/profile/document_status_card.dart';
import 'package:flutter_application_1/widgets/profile/profile_completion_banner.dart';
import 'package:flutter_application_1/widgets/rider/rider_payout_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> server({
  String status = 'pending_verification',
  List<String> missing = const [],
  List<Map<String, dynamic>> documents = const [],
  String payout = 'verified',
  bool ready = false,
}) =>
    {
      'user_id': 7,
      'role': 'rider',
      'status': status,
      'missing': missing,
      'documents': documents,
      'payout_status': payout,
      'ready': ready,
    };

void main() {
  test('new statuses from the server map correctly', () {
    expect(AccountVerificationStatusX.parse('pending_verification'), AccountVerificationStatus.pending);
    expect(AccountVerificationStatusX.parse('expired'), AccountVerificationStatus.expired);
    expect(AccountVerificationStatus.expired.label, 'Document Expired');
    expect(AccountVerificationStatus.expired.canOperate, isFalse);
  });

  test('documents, payout status and readiness are read from get_my_verification', () {
    final info = VerificationInfo.fromJson(server(documents: [
      {'doc_type': 'cnic', 'status': 'approved', 'expires_on': '2030-01-31', 'can_replace': false},
      {'doc_type': 'driving_licence', 'status': 'rejected', 'rejection_reason': 'Blurry', 'can_replace': true},
    ], payout: 'pending'));
    expect(info.document('cnic')!.canReplace, isFalse); // verified + valid → locked
    expect(info.document('cnic')!.label, 'CNIC (front & back)');
    expect(info.document('driving_licence')!.rejectionReason, 'Blurry');
    expect(info.payoutStatus, 'pending');
    expect(info.ready, isFalse);
  });

  test('profile completion list names what is missing, rejected, expired or waiting', () {
    final info = VerificationInfo.fromJson(server(
      missing: ['driving_licence_number', 'payout_account'],
      documents: [
        {'doc_type': 'profile_photo', 'status': 'approved'},
        {'doc_type': 'cnic', 'status': 'expired'},
        {'doc_type': 'driving_licence', 'status': 'missing'},
        {'doc_type': 'vehicle_registration', 'status': 'pending'},
      ],
      payout: 'rejected',
    ));
    final todo = ProfileCompletionBanner.todo(info);
    expect(todo, contains('Driving licence number'));
    expect(todo, contains('Payout account (bank / JazzCash / Easypaisa)'));
    expect(todo, contains('CNIC (front & back): expired — upload the renewed one'));
    expect(todo, contains('Driving licence: not submitted'));
    expect(todo, contains('Vehicle registration document: waiting for Admin verification'));
    expect(todo, contains('Payout account: rejected — please correct it'));
    expect(todo.any((t) => t.startsWith('Profile photograph')), isFalse); // approved → nothing to do
  });

  test('expiry is counted in days from today', () {
    final d = VerificationDocument(type: 'cnic', status: 'approved', expiresOn: DateTime(2026, 1, 11));
    expect(d.daysLeft(DateTime(2026, 1, 1, 18)), 10);
    expect(d.daysLeft(DateTime(2026, 1, 12)), -1);
    expect(DocumentStatusCard.styleFor('expired').$1, 'Expired');
    expect(DocumentStatusCard.styleFor('verified').$1, 'Verified');
  });

  test('payout details validation (bank IBAN or wallet number)', () {
    expect(RiderPayoutSheet.validate(method: 'bank', title: 'Ali Khan', number: 'PK36SCBL0000001123456702'), isNull);
    expect(RiderPayoutSheet.validate(method: 'jazzcash', title: 'Ali Khan', number: '03001234567'), isNull);
    expect(RiderPayoutSheet.validate(method: 'easypaisa', title: 'Ali', number: '12345'), isNotNull);
  });

  testWidgets('status card shows each document and the payout state (no account numbers)', (tester) async {
    final info = VerificationInfo.fromJson(server(documents: [
      {'doc_type': 'cnic', 'status': 'approved', 'expires_on': '2099-01-01'},
      {'doc_type': 'driving_licence', 'status': 'rejected', 'rejection_reason': 'Blurry photo'},
    ], payout: 'pending'));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DocumentStatusCard(info: info))));
    expect(find.text('CNIC (front & back)'), findsOneWidget);
    expect(find.text('Reason: Blurry photo'), findsOneWidget);
    expect(find.text('Payout account'), findsOneWidget);
    expect(find.text('Pending review'), findsOneWidget);
  });
}
