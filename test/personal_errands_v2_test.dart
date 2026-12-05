import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/personal_errand_model.dart';
import 'package:flutter_application_1/services/errand_workflow_service.dart';

void main() {
  group('Errand v2 statuses', () {
    test('AWAITING_RIDER_ACCEPTANCE is a recognised, live, rider-seeking status', () {
      const s = ErrandStatuses.awaitingAcceptance;
      expect(ErrandStatuses.normalize('awaiting_rider_acceptance'), s);
      expect(ErrandStatuses.isLive(s), isTrue);
      expect(ErrandStatuses.isSeekingRider(s), isTrue);
      expect(ErrandStatuses.isSeekingRider(ErrandStatuses.requested), isTrue);
      expect(ErrandStatuses.isSeekingRider(ErrandStatuses.accepted), isFalse);
      expect(ErrandStatuses.label(s), 'Waiting for Rider to Accept');
      // Waiting sits between submission and assignment in the timeline.
      final order = ErrandStatuses.progressionOrder;
      expect(order.indexOf(s), order.indexOf(ErrandStatuses.requested) + 1);
      expect(order.indexOf(s), order.indexOf(ErrandStatuses.accepted) - 1);
    });

    test('receipt is required for shopping or when a purchase budget exists', () {
      expect(ErrandStatuses.needsReceipt('Shopping', 0), isTrue);
      expect(ErrandStatuses.needsReceipt('Documents', 500), isTrue);
      expect(ErrandStatuses.needsReceipt('Documents', 0), isFalse);
      expect(ErrandStatuses.needsReceipt('Store Pickup', 0), isFalse);
    });

    test('Store Pickup is an offered category', () {
      expect(ErrandCategories.all, contains('Store Pickup'));
      expect(ErrandCategories.emoji('Store Pickup'), '🏬');
    });
  });

  group('ErrandItem shopping list', () {
    test('round-trips and skips invalid rows', () {
      final items = ErrandItem.listFromJson([
        {'name': 'White lace', 'quantity': 2, 'note': '2 metres'},
        {'name': '  ', 'quantity': 1},
        {'quantity': 3},
        'not a map',
        {'name': 'Buttons', 'quantity': 0},
      ]);
      expect(items.length, 2);
      expect(items.first.toJson(), {'name': 'White lace', 'quantity': 2, 'note': '2 metres'});
      expect(items.first.toString(), '2× White lace');
      expect(items.last.quantity, 1); // clamped to at least 1
      expect(ErrandItem.listFromJson(null), isEmpty);
    });
  });

  group('PersonalErrand v2 parsing', () {
    test('reads contacts, items, offer and pricing state', () {
      final e = PersonalErrand.fromJson({
        'id': 5,
        'customer_id': 9,
        'title': 'Collect parcel',
        'description': 'From the courier office',
        'category': 'Store Pickup',
        'pickup_address': 'Courier office',
        'pickup_lat': 31.5,
        'pickup_lng': 74.3,
        'dropoff_address': 'Home',
        'dropoff_lat': 31.52,
        'dropoff_lng': 74.35,
        'status': 'AWAITING_RIDER_ACCEPTANCE',
        'offered_rider_id': 44,
        'offer_expires_at': '2026-11-30T10:01:00Z',
        'assignment_mode': 'auto',
        'pricing_status': 'confirmed',
        'pickup_contact_phone': '03001234567',
        'shopping_items': [
          {'name': 'Parcel #A12', 'quantity': 1}
        ],
      });
      expect(e.status, ErrandStatuses.awaitingAcceptance);
      expect(e.offeredRiderId, '44');
      expect(e.offerExpiresAt, isNotNull);
      expect(e.assignmentMode, 'auto');
      expect(e.pricingStatus, 'confirmed');
      expect(e.pickupContactPhone, '03001234567');
      expect(e.pickupContactName, isNull);
      expect(e.shoppingItems.single.name, 'Parcel #A12');
    });

    test('missing coordinates are never replaced by a default city', () {
      final e = PersonalErrand.fromJson({'id': 1, 'customer_id': 2});
      expect(e.pickupLat, 0);
      expect(e.dropoffLng, 0);
    });
  });

  group('Errand picture validation', () {
    test('accepts JPG/PNG/WEBP up to 5 MB', () {
      final small = Uint8List(1024);
      expect(ErrandWorkflowService.validateImage(small, 'photo.JPEG'), isNull);
      expect(ErrandWorkflowService.validateImage(small, 'scan.png'), isNull);
      expect(ErrandWorkflowService.validateImage(small, 'x.webp'), isNull);
    });

    test('rejects empty, oversized and unsupported files', () {
      expect(ErrandWorkflowService.validateImage(Uint8List(0), 'a.jpg'), isNotNull);
      expect(ErrandWorkflowService.validateImage(Uint8List(5 * 1024 * 1024 + 1), 'a.jpg'), isNotNull);
      expect(ErrandWorkflowService.validateImage(Uint8List(10), 'doc.pdf'), isNotNull);
      expect(ErrandWorkflowService.validateImage(Uint8List(10), 'anim.gif'), isNotNull);
    });

    test('normalises extensions', () {
      expect(ErrandWorkflowService.normalizeExt('IMG_1.JPEG'), 'jpg');
      expect(ErrandWorkflowService.normalizeExt('png'), 'png');
    });
  });
}
