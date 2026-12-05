import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/controllers/vendor_controller.dart';
import 'package:flutter_application_1/core/order_status.dart';
import 'package:flutter_application_1/services/financial_service.dart';
import 'package:flutter_application_1/widgets/order_progress_timeline.dart';

void main() {
  group('OrderStatus.normalize (legacy compatibility)', () {
    test('maps legacy values onto the v3 lifecycle', () {
      expect(OrderStatus.normalize('placed'), OrderStatus.pending);
      expect(OrderStatus.normalize(null), OrderStatus.pending);
      expect(OrderStatus.normalize(''), OrderStatus.pending);
      expect(OrderStatus.normalize('confirmed'), OrderStatus.accepted);
      expect(OrderStatus.normalize('ready'), OrderStatus.readyForPickup);
      expect(OrderStatus.normalize('in_transit'), OrderStatus.onTheWay);
      expect(OrderStatus.normalize(' On_The_Way '), OrderStatus.onTheWay);
    });
  });

  group('OrderStatus ranking and groups', () {
    test('happy path ranks are strictly increasing and match the 10 timeline stages', () {
      const path = [
        'pending', 'accepted', 'preparing', 'ready_for_pickup', 'waiting_for_rider',
        'rider_assigned', 'rider_at_vendor', 'picked_up', 'on_the_way', 'delivered',
      ];
      for (var i = 0; i < path.length; i++) {
        expect(OrderStatus.rank(path[i]), i, reason: path[i]);
        expect(OrderTimelineStage.stages[i].reachedAtRank, i);
      }
      expect(OrderTimelineStage.stages.length, 10);
    });

    test('side exits are not on the happy path', () {
      expect(OrderStatus.rank('rejected'), -1);
      expect(OrderStatus.rank('cancelled'), -1);
      expect(OrderStatus.rank('delivery_exception'), -1);
    });

    test('final / live-rider / in-transit groupings', () {
      expect(OrderStatus.isFinal('delivered'), isTrue);
      expect(OrderStatus.isFinal('rejected'), isTrue);
      expect(OrderStatus.isFinal('waiting_for_rider'), isFalse);
      expect(OrderStatus.hasLiveRider('rider_assigned'), isTrue);
      expect(OrderStatus.hasLiveRider('waiting_for_rider'), isFalse);
      expect(OrderStatus.isInTransit('picked_up'), isTrue);
      expect(OrderStatus.isInTransit('rider_at_vendor'), isFalse);
      expect(OrderStatus.isSearchingRider('ready_for_pickup'), isTrue);
    });
  });

  group('Customer messages match the specification', () {
    test('key stage messages', () {
      expect(OrderStatus.customerMessage('pending'),
          'Your order has been placed. Waiting for vendor confirmation.');
      expect(OrderStatus.customerMessage('accepted'),
          'Your order has been accepted by the vendor. Your order is now being prepared.');
      expect(OrderStatus.customerMessage('preparing'), 'Your order is being prepared.');
      expect(OrderStatus.customerMessage('ready_for_pickup'),
          'Your order is ready! We are now finding the nearest available rider to deliver your order.');
      expect(OrderStatus.customerMessage('rider_assigned', riderName: 'Ali'),
          'Your rider has been assigned! Ali will pick up your order shortly.');
      expect(OrderStatus.customerMessage('on_the_way'),
          'Your order has been picked up by your rider and is on its way!');
      expect(OrderStatus.customerMessage('delivered'),
          'Your order has been successfully delivered. Thank you for choosing Tez Rider!');
      expect(OrderStatus.customerMessage('rejected', reason: 'Out of stock'), contains('Out of stock'));
    });
  });

  group('VendorController.resolveEffectiveStatus', () {
    Map<String, dynamic> vo(String part, String master) => {
          'status': part,
          'orders': {'order_status': master},
        };

    test('own part drives the early stages', () {
      expect(VendorController.resolveEffectiveStatus(vo('placed', 'pending')), 'pending');
      // Prescription orders wait for the pharmacy's review before they can be accepted.
      expect(VendorController.resolveEffectiveStatus(vo('pending_prescription', 'pending')), 'pending_prescription');
      expect(VendorController.resolveEffectiveStatus(vo('accepted', 'accepted')), 'accepted');
      expect(VendorController.resolveEffectiveStatus(vo('preparing', 'preparing')), 'preparing');
      // multi-store: my part is ready, others are still preparing
      expect(VendorController.resolveEffectiveStatus(vo('ready', 'preparing')), 'ready');
    });

    test('master order drives the rider stages', () {
      expect(VendorController.resolveEffectiveStatus(vo('ready', 'waiting_for_rider')), 'waiting_for_rider');
      expect(VendorController.resolveEffectiveStatus(vo('ready', 'rider_assigned')), 'rider_assigned');
      expect(VendorController.resolveEffectiveStatus(vo('ready', 'rider_at_vendor')), 'rider_at_vendor');
      expect(VendorController.resolveEffectiveStatus(vo('on_the_way', 'on_the_way')), 'on_the_way');
      expect(VendorController.resolveEffectiveStatus(vo('on_the_way', 'delivered')), 'delivered');
    });

    test('rejections and cancellations', () {
      expect(VendorController.resolveEffectiveStatus(vo('cancelled', 'rejected')), 'rejected');
      expect(VendorController.resolveEffectiveStatus(vo('cancelled', 'cancelled')), 'cancelled');
      // my part rejected while another store continues the order
      expect(VendorController.resolveEffectiveStatus(vo('cancelled', 'preparing')), 'cancelled');
      expect(VendorController.resolveEffectiveStatus(vo('prescription_rejected', 'pending')), 'prescription_rejected');
    });

    test('vendor cannot mark ready before accepting (client hint)', () {
      expect(VendorController.canTransitionVendorOrder('pending', 'ready'), isFalse);
      expect(VendorController.canTransitionVendorOrder('pending', 'accepted'), isTrue);
      expect(VendorController.canTransitionVendorOrder('accepted', 'ready'), isTrue);
      expect(VendorController.canTransitionVendorOrder('preparing', 'ready'), isTrue);
      expect(VendorController.canTransitionVendorOrder('ready', 'delivered'), isFalse);
    });
  });

  test('rejected orders earn no commission', () {
    expect(FinancialService.isOrderEligibleForCommission(orderStatus: 'rejected'), isFalse);
    expect(FinancialService.isOrderEligibleForCommission(orderStatus: 'delivered'), isTrue);
  });

  group('OrderProgressTimeline', () {
    Future<void> pump(WidgetTester tester, Map<String, dynamic> order) => tester.pumpWidget(
          MaterialApp(home: Scaffold(body: SingleChildScrollView(child: OrderProgressTimeline(order: order)))),
        );

    testWidgets('shows all 10 stages and marks the current one', (tester) async {
      await pump(tester, {
        'order_status': 'rider_assigned',
        'created_at': '2026-11-30T10:00:00Z',
        'accepted_at': '2026-11-30T10:02:00Z',
        'rider_assigned_at': '2026-11-30T10:20:00Z',
      });
      for (final s in OrderTimelineStage.stages) {
        expect(find.text(s.title), findsOneWidget);
      }
      expect(find.text('In progress'), findsOneWidget);
    });

    testWidgets('rejected order shows the failure reason', (tester) async {
      await pump(tester, {
        'order_status': 'rejected',
        'created_at': '2026-11-30T10:00:00Z',
        'rejection_reason': 'Item(s) out of stock',
      });
      expect(find.text('Rejected'), findsOneWidget);
      expect(find.textContaining('Item(s) out of stock'), findsOneWidget);
      expect(find.text('In progress'), findsNothing);
    });

    testWidgets('delivered order has no in-progress stage', (tester) async {
      await pump(tester, {'order_status': 'delivered', 'created_at': '2026-11-30T10:00:00Z'});
      expect(find.text('In progress'), findsNothing);
      expect(find.byIcon(Icons.check_rounded), findsNWidgets(10));
    });
  });
}
