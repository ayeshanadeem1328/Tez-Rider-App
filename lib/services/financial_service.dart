import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

double _round2(double v) => (v * 100).roundToDouble() / 100.0;

double _toDouble(dynamic v, [double fallback = 0.0]) {
  if (v is num) return v.toDouble();
  return double.tryParse('${v ?? ''}') ?? fallback;
}

class FeeConfig {
  final double companyCommissionPercent;
  final double riderSharePercent;
  final String submissionFeeMode;
  final double submissionFeeValue;

  const FeeConfig({
    this.companyCommissionPercent = 10.0,
    this.riderSharePercent = 90.0,
    this.submissionFeeMode = 'percentage',
    this.submissionFeeValue = 2.0,
  });

  factory FeeConfig.fromJson(Map<String, dynamic> j) {
    final comp = _toDouble(j['company_commission_percent'], 10.0).clamp(0.0, 100.0);
    final rider = _round2(100.0 - comp);
    final modeRaw = (j['submission_fee_mode'] ?? 'percentage').toString().toLowerCase().trim();
    final mode = modeRaw == 'fixed' ? 'fixed' : 'percentage';
    final val = _toDouble(j['submission_fee_value'], 2.0).clamp(0.0, mode == 'percentage' ? 100.0 : 100000.0);
    return FeeConfig(
      companyCommissionPercent: _round2(comp),
      riderSharePercent: rider,
      submissionFeeMode: mode,
      submissionFeeValue: _round2(val),
    );
  }

  FeeConfig copyWith({
    double? companyCommissionPercent,
    double? riderSharePercent,
    String? submissionFeeMode,
    double? submissionFeeValue,
  }) {
    final comp = (companyCommissionPercent ?? this.companyCommissionPercent).clamp(0.0, 100.0);
    return FeeConfig(
      companyCommissionPercent: _round2(comp),
      riderSharePercent: _round2(riderSharePercent ?? (100.0 - comp)),
      submissionFeeMode: submissionFeeMode ?? this.submissionFeeMode,
      submissionFeeValue: _round2(submissionFeeValue ?? this.submissionFeeValue),
    );
  }

  String get submissionFeeLabel => submissionFeeMode == 'fixed'
      ? 'PKR ${submissionFeeValue.toStringAsFixed(submissionFeeValue.truncateToDouble() == submissionFeeValue ? 0 : 2)} fixed'
      : '${submissionFeeValue.toStringAsFixed(submissionFeeValue.truncateToDouble() == submissionFeeValue ? 0 : 1)}%';
}

class CommissionBreakdown {
  final double deliveryAmount;
  final double companyCommission;
  final double riderEarning;
  final double companyRate;
  final double riderRate;
  final String commissionStatus;
  final bool isEligible;

  const CommissionBreakdown({
    required this.deliveryAmount,
    required this.companyCommission,
    required this.riderEarning,
    required this.companyRate,
    required this.riderRate,
    required this.commissionStatus,
    required this.isEligible,
  });
}

class CodSettlementSummary {
  final int codOrders;
  final double cashCollected;
  final double riderEarnings;
  final double companyCommission;

  const CodSettlementSummary({
    this.codOrders = 0,
    this.cashCollected = 0,
    this.riderEarnings = 0,
    this.companyCommission = 0,
  });

  double get payableToCompany => _round2((cashCollected - riderEarnings).clamp(0.0, double.infinity));
}

class FinancialService {
  FinancialService._();

  static bool _isCod(dynamic method) {
    final m = (method ?? 'cod').toString().trim().toLowerCase();
    return m.isEmpty || m == 'cod' || m == 'cash' || m == 'cash_on_delivery';
  }

  static CodSettlementSummary summarizeCod(
    Iterable<Map<String, dynamic>> orders, {
    FeeConfig config = const FeeConfig(),
  }) {
    var count = 0;
    double cash = 0, earn = 0, comm = 0;
    for (final o in orders) {
      final os = (o['order_status'] ?? '').toString().toLowerCase().trim();
      final ps = (o['payment_status'] ?? 'pending').toString().toLowerCase().trim();
      if (os != 'delivered' || !_isCod(o['payment_method'])) continue;
      if (isOrderCancelledOrVoid(orderStatus: os, paymentStatus: ps)) continue;
      final amount = _toDouble(o['amount']);
      if (amount <= 0) continue;

      final delivery = _toDouble(o['fare']) > 0 ? _toDouble(o['fare']) : _toDouble(o['delivery_fee']);
      final stored = (o['commission_status'] ?? '').toString().toLowerCase() == 'calculated' &&
          _toDouble(o['rider_earning']) > 0;
      double rider, company;
      if (stored) {
        rider = _toDouble(o['rider_earning']);
        company = o['company_commission'] != null
            ? _toDouble(o['company_commission'])
            : _round2((delivery - rider).clamp(0.0, delivery));
      } else {
        final b = computeCommissionBreakdown(
          deliveryAmount: delivery,
          orderStatus: os,
          paymentStatus: ps,
          config: config,
        );
        rider = b.riderEarning;
        company = b.companyCommission;
      }
      count++;
      cash += amount;
      earn += rider;
      comm += company;
    }
    return CodSettlementSummary(
      codOrders: count,
      cashCollected: _round2(cash),
      riderEarnings: _round2(earn),
      companyCommission: _round2(comm),
    );
  }

  static final SupabaseClient _db = Supabase.instance.client;

  static const Set<String> _voidStatuses = {
    'cancelled',
    'rejected',
    'refunded',
    'failed',
    'payment_failed',
  };

  static bool isOrderEligibleForCommission({
    required String orderStatus,
    String paymentStatus = 'pending',
  }) {
    final os = orderStatus.toLowerCase().trim();
    final ps = paymentStatus.toLowerCase().trim();
    if (_voidStatuses.contains(os)) return false;
    if (ps == 'failed' || ps == 'refunded') return false;
    return os == 'delivered';
  }

  static bool isOrderCancelledOrVoid({
    required String orderStatus,
    String paymentStatus = 'pending',
  }) {
    final os = orderStatus.toLowerCase().trim();
    final ps = paymentStatus.toLowerCase().trim();
    return _voidStatuses.contains(os) || ps == 'failed' || ps == 'refunded';
  }

  static double computeSubmissionFee(double subtotal, FeeConfig config) {
    if (subtotal <= 0 || config.submissionFeeValue <= 0) return 0.0;
    if (config.submissionFeeMode == 'fixed') {
      return _round2(config.submissionFeeValue);
    }
    return _round2(subtotal * (config.submissionFeeValue / 100.0));
  }

  static CommissionBreakdown computeCommissionBreakdown({
    required double deliveryAmount,
    required String orderStatus,
    String paymentStatus = 'pending',
    FeeConfig config = const FeeConfig(),
  }) {
    final os = orderStatus.toLowerCase().trim();
    final ps = paymentStatus.toLowerCase().trim();

    if (os == 'refunded' || ps == 'refunded') {
      return CommissionBreakdown(
        deliveryAmount: _round2(deliveryAmount),
        companyCommission: 0,
        riderEarning: 0,
        companyRate: config.companyCommissionPercent,
        riderRate: config.riderSharePercent,
        commissionStatus: 'refunded',
        isEligible: false,
      );
    }
    if (os == 'failed' || os == 'payment_failed' || ps == 'failed') {
      return CommissionBreakdown(
        deliveryAmount: _round2(deliveryAmount),
        companyCommission: 0,
        riderEarning: 0,
        companyRate: config.companyCommissionPercent,
        riderRate: config.riderSharePercent,
        commissionStatus: 'failed',
        isEligible: false,
      );
    }
    if (os == 'cancelled') {
      return CommissionBreakdown(
        deliveryAmount: _round2(deliveryAmount),
        companyCommission: 0,
        riderEarning: 0,
        companyRate: config.companyCommissionPercent,
        riderRate: config.riderSharePercent,
        commissionStatus: 'voided',
        isEligible: false,
      );
    }
    if (os != 'delivered' || deliveryAmount <= 0) {
      return CommissionBreakdown(
        deliveryAmount: _round2(deliveryAmount),
        companyCommission: 0,
        riderEarning: 0,
        companyRate: config.companyCommissionPercent,
        riderRate: config.riderSharePercent,
        commissionStatus: 'pending',
        isEligible: false,
      );
    }

    final company = _round2(deliveryAmount * (config.companyCommissionPercent / 100.0));
    final rider = _round2((deliveryAmount - company).clamp(0.0, deliveryAmount));
    return CommissionBreakdown(
      deliveryAmount: _round2(deliveryAmount),
      companyCommission: company,
      riderEarning: rider,
      companyRate: config.companyCommissionPercent,
      riderRate: config.riderSharePercent,
      commissionStatus: 'calculated',
      isEligible: true,
    );
  }

  static Future<FeeConfig> loadFeeConfig() async {
    try {
      final rpcRes = await _db.rpc('get_platform_fee_config');
      if (rpcRes is Map) {
        return FeeConfig.fromJson(Map<String, dynamic>.from(rpcRes));
      }
    } catch (_) {}

    try {
      final rows = await _db
          .from('app_settings')
          .select('setting_key, setting_value')
          .inFilter('setting_key', [
        'company_commission_percent',
        'rider_share_percent',
        'submission_fee_mode',
        'submission_fee_value',
      ]) as List;
      if (rows.isEmpty) return const FeeConfig();
      final map = <String, dynamic>{};
      for (final r in rows) {
        final k = (r['setting_key'] ?? '').toString();
        if (k.isNotEmpty) map[k] = r['setting_value'];
      }
      return FeeConfig.fromJson(map);
    } catch (e) {
      debugPrint('FinancialService.loadFeeConfig fallback: $e');
      return const FeeConfig();
    }
  }

  static Future<void> syncOrderFinancials({
    required dynamic orderId,
    required double deliveryFee,
    required String orderStatus,
    String paymentStatus = 'pending',
  }) async {
    try {
      final current = await _db
          .from('orders')
          .select('id, fare, order_status, payment_status, commission_status')
          .eq('id', orderId)
          .maybeSingle();
      if (current == null) return;

      final existingStatus = (current['commission_status'] ?? 'pending').toString().toLowerCase();
      final effectiveDelivery = deliveryFee > 0 ? deliveryFee : _toDouble(current['fare']);

      if (orderStatus.toLowerCase() == 'delivered' &&
          existingStatus == 'calculated' &&
          paymentStatus.toLowerCase() != 'failed' &&
          paymentStatus.toLowerCase() != 'refunded') {
        return;
      }

      final cfg = await loadFeeConfig();
      final b = computeCommissionBreakdown(
        deliveryAmount: effectiveDelivery,
        orderStatus: orderStatus,
        paymentStatus: paymentStatus,
        config: cfg,
      );

      final updateMap = <String, dynamic>{
        'company_commission': b.companyCommission,
        'rider_earning': b.riderEarning,
        'commission_rate_company': b.companyRate,
        'commission_rate_rider': b.riderRate,
        'commission_status': b.commissionStatus,
        'commission_calculated_at': b.isEligible ? DateTime.now().toUtc().toIso8601String() : null,
      };
      if (orderStatus.toLowerCase() == 'delivered' && paymentStatus == 'pending') {
        updateMap['payment_status'] = 'paid';
      } else if (paymentStatus == 'failed' || paymentStatus == 'refunded') {
        updateMap['payment_status'] = paymentStatus;
      }

      await _db.from('orders').update(updateMap).eq('id', orderId);
    } catch (_) {}
  }
}
