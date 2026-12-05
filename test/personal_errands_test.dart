import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/personal_errand_model.dart';
import 'package:flutter_application_1/services/category_service.dart';
import 'package:flutter_application_1/services/financial_service.dart';
import 'package:flutter_application_1/services/personal_errand_service.dart';

void main() {
  group('Personal Errands pricing & purchasing budget separation', () {
    test('calculates distance fare + extra stop and excludes purchasing budget from commission & service fee', () {
      const cfg = FeeConfig(
        companyCommissionPercent: 10.0,
        riderSharePercent: 90.0,
        submissionFeeMode: 'percentage',
        submissionFeeValue: 2.0,
      );

      // 2.0 km base (120) + 2.0 extra km * 25 (50) + extra stop (60) = 230 deliveryCharge
      // Service fee = 2% of 230 = 4.60 (NEVER includes purchasingBudget 2000)
      // Commission = 10% of 230 = 23.0, Rider earning = 90% of 230 = 207.0
      final quote = PersonalErrandService.computeFareQuote(
        distanceKm: 4.0,
        durationMin: 18,
        hasExtraStop: true,
        purchasingBudget: 2000.0,
        feeConfig: cfg,
      );

      expect(quote.deliveryCharge, 230.0);
      expect(quote.serviceFee, 4.6);
      expect(quote.purchasingBudget, 2000.0);
      expect(quote.companyCommission, 23.0);
      expect(quote.riderEarning, 207.0);
      expect(quote.totalPayable, 2234.6);
    });

    test('minimum base fare applies for short trips without extra stops', () {
      const cfg = FeeConfig(
        companyCommissionPercent: 15.0,
        riderSharePercent: 85.0,
        submissionFeeMode: 'fixed',
        submissionFeeValue: 20.0,
      );

      final quote = PersonalErrandService.computeFareQuote(
        distanceKm: 0.8,
        durationMin: 8,
        hasExtraStop: false,
        purchasingBudget: 0.0,
        feeConfig: cfg,
      );

      expect(quote.deliveryCharge, 120.0);
      expect(quote.serviceFee, 20.0);
      expect(quote.companyCommission, 18.0);
      expect(quote.riderEarning, 102.0);
      expect(quote.totalPayable, 140.0);
    });
  });

  group('Personal Errand status progression & model parsing', () {
    test('advances strictly through canonical errand lifecycle statuses', () {
      expect(ErrandStatuses.nextRiderStep(ErrandStatuses.requested), ErrandStatuses.accepted);
      expect(ErrandStatuses.nextRiderStep(ErrandStatuses.accepted), ErrandStatuses.onTheWayToPickup);
      expect(ErrandStatuses.nextRiderStep(ErrandStatuses.onTheWayToPickup), ErrandStatuses.itemCollected);
      expect(ErrandStatuses.nextRiderStep(ErrandStatuses.itemCollected), ErrandStatuses.inProgress);
      expect(ErrandStatuses.nextRiderStep(ErrandStatuses.inProgress), ErrandStatuses.onTheWayToDestination);
      expect(ErrandStatuses.nextRiderStep(ErrandStatuses.onTheWayToDestination), ErrandStatuses.completed);
      expect(ErrandStatuses.nextRiderStep(ErrandStatuses.completed), isNull);
      expect(ErrandStatuses.nextRiderStep(ErrandStatuses.cancelled), isNull);
    });

    test('parses JSON row including optional stop, proof URLs, and rejected rider IDs', () {
      final errand = PersonalErrand.fromJson({
        'id': 42,
        'customer_id': 7,
        'rider_id': 19,
        'title': 'Collect stitched suit from tailor',
        'description': 'Pick up from Master Tailor and deliver home',
        'category': 'Tailor',
        'pickup_address': 'Master Tailor, Saddar',
        'pickup_lat': 33.59,
        'pickup_lng': 73.05,
        'stop_address': 'Moti Bazaar',
        'stop_lat': 33.61,
        'stop_lng': 73.06,
        'dropoff_address': 'House 12, Chaklala',
        'dropoff_lat': 33.60,
        'dropoff_lng': 73.09,
        'delivery_charge': 200,
        'service_fee': 4,
        'purchasing_budget': 500,
        'total_payable': 704,
        'company_commission': 20,
        'rider_earning': 180,
        'status': 'ITEM_COLLECTED',
        'rejected_rider_ids': [3, 8],
        'pickup_proof_url': 'https://example.com/pickup.jpg',
      });

      expect(errand.id, '42');
      expect(errand.hasExtraStop, true);
      expect(errand.isLive, true);
      expect(errand.rejectedRiderIds, ['3', '8']);
      expect(errand.pickupProofUrl, 'https://example.com/pickup.jpg');
    });
  });

  group('Tailor category replacement & integration', () {
    test('replaces standalone Tailoring with Personal Errands without duplicates', () {
      final sanitized = CategoryService.sanitizeCustomerCategories(const [
        ShopCategory('Food', icon: '🍔'),
        ShopCategory('Tailoring', icon: '✂️'),
        ShopCategory('Personal Errands', icon: '🛵'),
      ]);

      expect(sanitized.any((c) => c.name == 'Tailoring'), false);
      expect(sanitized.where((c) => c.name == 'Personal Errands').length, 1);
      expect(ErrandCategories.all.contains('Tailor'), true);
    });
  });
}
