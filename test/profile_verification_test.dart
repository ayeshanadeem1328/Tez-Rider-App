import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/services/profile_media_service.dart';
import 'package:flutter_application_1/services/verification_service.dart';
import 'package:flutter_application_1/widgets/profile/profile_widgets.dart';

void main() {
  group('AccountVerificationStatus.parse', () {
    test('maps server values', () {
      expect(AccountVerificationStatusX.parse('approved'), AccountVerificationStatus.approved);
      expect(AccountVerificationStatusX.parse('Verified'), AccountVerificationStatus.approved);
      expect(AccountVerificationStatusX.parse('pending'), AccountVerificationStatus.pending);
      expect(AccountVerificationStatusX.parse('rejected'), AccountVerificationStatus.rejected);
      expect(AccountVerificationStatusX.parse(null), AccountVerificationStatus.incomplete);
      expect(AccountVerificationStatusX.parse('incomplete'), AccountVerificationStatus.incomplete);
    });

    test('a blocked account is always suspended', () {
      expect(AccountVerificationStatusX.parse('approved', blocked: true), AccountVerificationStatus.suspended);
    });

    test('only approved accounts can operate', () {
      for (final s in AccountVerificationStatus.values) {
        expect(s.canOperate, s == AccountVerificationStatus.approved);
      }
    });
  });

  group('VerificationInfo.fromJson', () {
    test('reads missing items and history', () {
      final info = VerificationInfo.fromJson({
        'user_id': 7,
        'role': 'rider',
        'status': 'rejected',
        'rejection_reason': 'Blurry CNIC',
        'missing': ['cnic_back'],
        'history': [
          {'action': 'rejected', 'reason': 'Blurry CNIC'}
        ],
      });
      expect(info.status, AccountVerificationStatus.rejected);
      expect(info.rejectionReason, 'Blurry CNIC');
      expect(info.missing, ['cnic_back']);
      expect(info.history.single['action'], 'rejected');
    });
  });

  group('VerificationService helpers', () {
    test('CNIC must have 13 digits (dashes allowed)', () {
      expect(VerificationService.isValidCnic('35202-1234567-1'), isTrue);
      expect(VerificationService.isValidCnic('3520212345671'), isTrue);
      expect(VerificationService.isValidCnic('35202-123456'), isFalse);
      expect(VerificationService.isValidCnic(null), isFalse);
    });

    test('every vehicle type needs a number plate', () {
      expect(VerificationService.vehicleNeedsRegistration('Motorcycle'), isTrue);
      expect(VerificationService.vehicleNeedsRegistration('Car'), isTrue); // number plate compulsory for every type
      expect(VerificationService.vehicleNeedsRegistration(''), isFalse);
    });

    test('every server missing key has a readable label', () {
      const keys = [
        'full_name', 'phone', 'profile_picture', 'cnic_number', 'cnic_expired', 'cnic_front', 'cnic_back',
        'residential_address', 'emergency_contact', 'vehicle_registration', 'vehicle_model', 'store_name',
        'store_address', 'store_location', 'verification_documents',
      ];
      for (final k in keys) {
        expect(VerificationService.missingLabels.containsKey(k), isTrue, reason: k);
      }
      expect(VerificationService.labelFor('unknown_key'), 'unknown key');
    });

    test('customer photo is optional and does not lower completion', () {
      final items = VerificationService.customerChecklist(
          name: 'Ali', phone: '03001234567', hasPhoto: false, hasAddress: true);
      expect(VerificationService.allRequiredDone(items), isTrue);
      expect(VerificationService.completion(items), 1.0);
    });

    test('rider checklist requires photo, CNIC images and vehicle details', () {
      List<ProfileChecklistItem> rider({bool photo = true, bool back = true, String? reg = 'LEA-1234'}) =>
          VerificationService.riderChecklist(
            name: 'Ali',
            phone: '03001234567',
            hasPhoto: photo,
            cnic: '35202-1234567-1',
            hasCnicFront: true,
            hasCnicBack: back,
            residentialAddress: 'House 1, Lahore',
            emergencyContact: '03007654321',
            vehicleType: 'Motorcycle',
            vehicleRegistration: reg,
            vehicleModel: 'Honda CD 70',
            vehicleColor: 'Red',
          );
      expect(VerificationService.allRequiredDone(rider()), isTrue);
      expect(VerificationService.allRequiredDone(rider(photo: false)), isFalse);
      expect(VerificationService.allRequiredDone(rider(back: false)), isFalse);
      expect(VerificationService.allRequiredDone(rider(reg: '')), isFalse);
      expect(VerificationService.completion(rider(photo: false)), closeTo(5 / 6, 1e-9));
    });

    test('vendors need the owner CNIC but no business document', () {
      List<ProfileChecklistItem> vendor({
        bool photo = true,
        bool location = true,
        String cnic = '35202-1234567-1',
        bool front = true,
        bool back = true,
      }) =>
          VerificationService.vendorChecklist(
            name: 'Sara',
            phone: '03001234567',
            hasOwnerPhoto: photo,
            storeName: 'Sara Mart',
            storeAddress: 'Main Blvd',
            hasStoreLocation: location,
            cnic: cnic,
            hasCnicFront: front,
            hasCnicBack: back,
          );
      expect(VerificationService.allRequiredDone(vendor()), isTrue);
      expect(VerificationService.allRequiredDone(vendor(photo: false)), isFalse);
      expect(VerificationService.allRequiredDone(vendor(location: false)), isFalse);
      expect(VerificationService.allRequiredDone(vendor(cnic: '')), isFalse);
      expect(VerificationService.allRequiredDone(vendor(front: false)), isFalse);
      expect(VerificationService.allRequiredDone(vendor(back: false)), isFalse);
    });
  });

  group('ProfileMediaService.validateImage', () {
    final bytes = Uint8List.fromList(List.filled(10, 1));
    test('accepts JPG/PNG/WEBP within the limit', () {
      expect(ProfileMediaService.validateImage(bytes, 'a.jpeg', maxBytes: 100), isNull);
      expect(ProfileMediaService.validateImage(bytes, 'a.PNG', maxBytes: 100), isNull);
      expect(ProfileMediaService.validateImage(bytes, 'a.webp', maxBytes: 100), isNull);
    });
    test('rejects empty, oversized and unsupported files', () {
      expect(ProfileMediaService.validateImage(Uint8List(0), 'a.jpg', maxBytes: 100), isNotNull);
      expect(ProfileMediaService.validateImage(bytes, 'a.jpg', maxBytes: 5), isNotNull);
      expect(ProfileMediaService.validateImage(bytes, 'a.pdf', maxBytes: 100), isNotNull);
    });
  });

  group('profile widgets', () {
    Widget wrap(Widget w) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w)));

    testWidgets('ProfileCompletionCard shows percent and required/optional states', (tester) async {
      await tester.pumpWidget(wrap(const ProfileCompletionCard(items: [
        ProfileChecklistItem('a', 'Full name', done: true),
        ProfileChecklistItem('b', 'Delivery address', done: false),
        ProfileChecklistItem('c', 'Profile picture', done: false, required: false),
      ])));
      expect(find.text('50%'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('Required'), findsOneWidget);
      expect(find.text('Optional'), findsOneWidget);
    });

    testWidgets('VerificationStatusBadge shows the status label', (tester) async {
      await tester.pumpWidget(wrap(const VerificationStatusBadge(status: AccountVerificationStatus.pending)));
      expect(find.text('Verification Pending'), findsOneWidget);
      await tester.pumpWidget(wrap(const VerificationStatusBadge(status: AccountVerificationStatus.suspended)));
      expect(find.text('Account Suspended'), findsOneWidget);
    });
  });
}
