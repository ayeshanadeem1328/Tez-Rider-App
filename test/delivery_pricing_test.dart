import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/services/delivery_pricing_service.dart';
import 'package:latlong2/latlong.dart';

void main() {
  group('DeliveryPricingService', () {
    test('1 rider vs 2 riders and exact toggle difference', () {
      final customer = const LatLng(33.6844, 73.0479);
      final vendors = const [
        LatLng(33.7008, 72.9682),
        LatLng(33.6940, 73.0200),
        LatLng(33.7100, 73.0550),
      ];

      final single = DeliveryPricingService.singleRider(vendors, customer);
      final two = DeliveryPricingService.twoRiders(vendors, customer);
      final subtotal = 1000.0;
      final tax = 50.0;

      final oneRiderTotal = subtotal + single.fee + tax;
      final twoRiderTotal = subtotal + two.fee + tax;

      expect(oneRiderTotal - twoRiderTotal, single.fee - two.fee);
      expect((oneRiderTotal - twoRiderTotal).round(),
          (single.fee - two.fee).round());
    });

    test('minimum fare is used for short routes', () {
      final fare = DeliveryPricingService.fareForDistance(0.1);
      expect(fare, DeliveryPricingService.minimumFare);
    });

    test('fare rounds consistently to nearest PKR 10', () {
      expect(DeliveryPricingService.roundPkr(343), 340);
      expect(DeliveryPricingService.roundPkr(345), 350);
      expect(DeliveryPricingService.roundPkr(280), 280);
    });

    test('single vendor has no two-rider split', () {
      final customer = const LatLng(33.6844, 73.0479);
      final vendor = const [LatLng(33.7008, 72.9682)];
      final single = DeliveryPricingService.singleRider(vendor, customer);
      final two = DeliveryPricingService.twoRiders(vendor, customer);
      expect(two.fee, single.fee);
    });
  });
}
