import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/services/financial_service.dart';

void main() {
  group('Customer & Rider FinancialService', () {
    test('computes percentage and fixed submission fee correctly', () {
      const pctCfg = FeeConfig(submissionFeeMode: 'percentage', submissionFeeValue: 2.0);
      expect(FinancialService.computeSubmissionFee(1000, pctCfg), 20.0);
      expect(FinancialService.computeSubmissionFee(0, pctCfg), 0.0);

      const fixCfg = FeeConfig(submissionFeeMode: 'fixed', submissionFeeValue: 30.0);
      expect(FinancialService.computeSubmissionFee(500, fixCfg), 30.0);
      expect(FinancialService.computeSubmissionFee(0, fixCfg), 0.0);
    });

    test('computes Rs. 200 delivery split as Rs. 20 company (10%) and Rs. 180 rider (90%)', () {
      final breakdown = FinancialService.computeCommissionBreakdown(
        deliveryAmount: 200,
        orderStatus: 'delivered',
        paymentStatus: 'paid',
      );
      expect(breakdown.isEligible, true);
      expect(breakdown.commissionStatus, 'calculated');
      expect(breakdown.companyCommission, 20.0);
      expect(breakdown.riderEarning, 180.0);
    });

    test('zeros commission and rider earning for cancelled, refunded, failed, and pending orders', () {
      for (final status in ['cancelled', 'refunded', 'failed', 'payment_failed', 'placed', 'on_the_way']) {
        final b = FinancialService.computeCommissionBreakdown(
          deliveryAmount: 200,
          orderStatus: status,
        );
        expect(b.isEligible, false);
        expect(b.companyCommission, 0.0);
        expect(b.riderEarning, 0.0);
      }

      final payFail = FinancialService.computeCommissionBreakdown(
        deliveryAmount: 200,
        orderStatus: 'delivered',
        paymentStatus: 'failed',
      );
      expect(payFail.isEligible, false);
      expect(payFail.commissionStatus, 'failed');
      expect(payFail.companyCommission, 0.0);
      expect(payFail.riderEarning, 0.0);
    });
  });
}
