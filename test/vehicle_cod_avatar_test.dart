import 'package:flutter/material.dart';
import 'package:flutter_application_1/controllers/current_user_controller.dart';
import 'package:flutter_application_1/core/order_presentation.dart';
import 'package:flutter_application_1/services/financial_service.dart';
import 'package:flutter_application_1/widgets/order/rider_vehicle_details.dart';
import 'package:flutter_application_1/widgets/user_avatar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  group('COD settlement (existing commission rule, delivery fee only)', () {
    const cfg = FeeConfig(companyCommissionPercent: 10, riderSharePercent: 90);

    test('server-calculated commission is used as stored', () {
      final s = FinancialService.summarizeCod([
        {
          'order_status': 'delivered', 'payment_method': 'cod', 'payment_status': 'paid',
          'amount': 1500, 'fare': 200, 'rider_earning': 180, 'company_commission': 20,
          'commission_status': 'calculated',
        },
      ], config: cfg);
      expect(s.codOrders, 1);
      expect(s.cashCollected, 1500);
      expect(s.riderEarnings, 180);
      expect(s.companyCommission, 20);
      expect(s.payableToCompany, 1320); // items + service fee + commission
    });

    test('not yet calculated → same rule as computeCommissionBreakdown', () {
      final s = FinancialService.summarizeCod([
        {'order_status': 'delivered', 'payment_method': null, 'amount': 1000, 'delivery_fee': 150},
      ], config: cfg);
      expect(s.riderEarnings, 135);
      expect(s.companyCommission, 15);
      expect(s.payableToCompany, 865);
    });

    test('cancelled, undelivered, refunded and non-COD orders are excluded; no double counting', () {
      final s = FinancialService.summarizeCod([
        {'order_status': 'delivered', 'payment_method': 'cod', 'amount': 500, 'fare': 100},
        {'order_status': 'cancelled', 'payment_method': 'cod', 'amount': 900, 'fare': 100},
        {'order_status': 'on_the_way', 'payment_method': 'cod', 'amount': 700, 'fare': 100},
        {'order_status': 'delivered', 'payment_method': 'cod', 'payment_status': 'refunded', 'amount': 800, 'fare': 100},
        {'order_status': 'delivered', 'payment_method': 'card', 'amount': 600, 'fare': 100},
      ], config: cfg);
      expect(s.codOrders, 1);
      expect(s.cashCollected, 500);
      expect(s.riderEarnings, 90);
      expect(s.payableToCompany, 410);
    });

    test('no orders → zeros', () {
      final s = FinancialService.summarizeCod(const [], config: cfg);
      expect(s.codOrders, 0);
      expect(s.payableToCompany, 0);
    });
  });

  group('rider vehicle presentation', () {
    test('type, model, colour and an upper-case number plate', () {
      final r = {
        'vehicle_type': 'Motorbike', 'vehicle_model': 'Honda CD 70', 'vehicle_color': 'Red',
        'vehicle_registration': 'lea-1234',
      };
      expect(OrderPresentation.vehicleText(r), 'Motorbike · Honda CD 70 · Red · LEA-1234');
      expect(OrderPresentation.plateOf(r), 'LEA-1234');
      expect(OrderPresentation.hasVehicle(r), isTrue);
    });

    test('incomplete details never crash and show only what exists', () {
      expect(OrderPresentation.vehicleText({'vehicle_type': 'Bicycle', 'vehicle_color': 'Black'}), 'Bicycle · Black');
      expect(OrderPresentation.hasVehicle({'name': 'Ali'}), isFalse);
      expect(OrderPresentation.vehicleText(null), '');
      expect(OrderPresentation.plateOf({'plate_number': 'abc-9'}), 'ABC-9'); // legacy key
    });

    testWidgets('vehicle card shows the number plate clearly', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: RiderVehicleDetails(rider: {
            'vehicle_type': 'Motorbike',
            'vehicle_model': 'Honda',
            'vehicle_color': 'Red',
            'vehicle_registration': 'LEA-1234',
          }),
        ),
      ));
      expect(find.text('LEA-1234'), findsOneWidget);
      expect(find.text('Motorbike · Honda'), findsOneWidget);
      expect(find.text('Colour: Red'), findsOneWidget);
      expect(find.bySemanticsLabel('Number plate LEA-1234'), findsOneWidget);
    });
  });

  group('profile pictures', () {
    test('initials and URL validation', () {
      expect(UserAvatar.initialOf('ayesha khan'), 'A');
      expect(UserAvatar.initialOf('  '), '?');
      expect(UserAvatar.isUsableUrl(null), isFalse);
      expect(UserAvatar.isUsableUrl(''), isFalse);
      expect(UserAvatar.isUsableUrl('not a url'), isFalse);
      expect(UserAvatar.isUsableUrl('https://x.supabase.co/storage/v1/object/public/avatars/1/a.jpg'), isTrue);
    });

    testWidgets('no / invalid picture falls back to the first letter', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Row(children: [
          UserAvatar(imageUrl: null, name: 'Bilal'),
          UserAvatar(imageUrl: 'broken', name: 'Sara'),
        ])),
      ));
      expect(find.text('B'), findsOneWidget);
      expect(find.text('S'), findsOneWidget);
    });

    test('an upload is published to every screen without re-login', () {
      Get.testMode = true;
      final me = CurrentUserController(); // no Supabase in tests: stays empty, never throws
      me.setProfileImage(' https://x/avatars/1/new.jpg ');
      expect(me.profileImage.value, 'https://x/avatars/1/new.jpg');
      me.setProfileImage(null);
      expect(me.profileImage.value, '');
    });
  });
}
