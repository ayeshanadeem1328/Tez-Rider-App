import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import '../../services/coupon_service.dart';
import '../../theme/app_theme.dart';
import '../../core/dynamic_translator.dart';

class CouponsScreen extends StatefulWidget {
  const CouponsScreen({super.key});

  @override
  State<CouponsScreen> createState() => _CouponsScreenState();
}

class _CouponsScreenState extends State<CouponsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _coupons = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final coupons = await CouponService.getActiveCoupons();
      if (mounted) setState(() => _coupons = coupons);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _discountText(Map<String, dynamic> coupon) {
    final type = coupon['discount_type']?.toString();
    final value = (coupon['discount_value'] as num?)?.toDouble() ?? 0;
    if (type == 'percentage') {
      return '${value.toStringAsFixed(value % 1 == 0 ? 0 : 2)}% OFF';
    }
    if (type == 'free_delivery') return 'FREE DELIVERY';
    return 'PKR ${value.toStringAsFixed(0)} OFF';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Coupons & Offers'.tr),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? ListView(
                children: [
                  const SizedBox(height: 120),
                  Icon(Icons.error_outline, size: 48, color: AppColors.error),
                  const SizedBox(height: 12),
                  Text(_error!, textAlign: TextAlign.center),
                ],
              )
            : _coupons.isEmpty
            ? ListView(
                children: [
                  SizedBox(height: 120),
                  Icon(
                    Icons.local_offer_outlined,
                    size: 48,
                    color: Colors.grey,
                  ),
                  SizedBox(height: 12),
                  Text(
                    'No active coupons available'.tr,
                    textAlign: TextAlign.center,
                  ),
                ],
              )
            : ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: _coupons.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final coupon = _coupons[index];
                  final code = coupon['code']?.toString() ?? '';
                  final expiry = coupon['expires_at']?.toString();
                  final unlocked = coupon['unlocked'] != false;
                  final isLoyalty = coupon['is_loyalty'] == true;
                  final orderCount =
                      (coupon['order_count'] as num?)?.toInt() ?? 0;
                  final requiredOrders =
                      (coupon['required_orders'] as num?)?.toInt() ?? 2;
                  final minimum =
                      (coupon['minimum_order_amount'] as num?)?.toDouble() ?? 0;
                  return Card(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: isLoyalty && unlocked
                          ? const BorderSide(color: AppColors.primary, width: 1.5)
                          : BorderSide.none,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _discountText(coupon),
                                  style: TextStyle(
                                    color: unlocked
                                        ? AppColors.primary
                                        : AppColors.textSecondary,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 18,
                                  ),
                                ),
                              ),
                              if (isLoyalty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: unlocked
                                        ? AppColors.pastelMint
                                        : AppColors.pastelPeach,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    unlocked
                                        ? '★ Regular Customer ($orderCount orders)'
                                        : '$orderCount / $requiredOrders orders',
                                    style: TextStyle(
                                      color: unlocked
                                          ? AppColors.primary
                                          : AppColors.accent,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            (coupon['title']?.toString() ?? '').trd,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          if ((coupon['description']?.toString() ?? '')
                              .isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                coupon['description'].toString().trd,
                                style: const TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          if (isLoyalty && unlocked)
                            Padding(
                              padding: EdgeInsets.only(top: 6),
                              child: Text(
                                'Sent to your email & notifications — type this code at checkout!'.tr,
                                style: TextStyle(
                                  color: AppColors.success,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          if (minimum > 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                'Minimum order: PKR ${minimum.toStringAsFixed(0)}',
                              ),
                            ),
                          if (expiry != null)
                            Text(
                              'Expires: ${expiry.split('T').first}',
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: unlocked
                                ? () async {
                                    await Clipboard.setData(
                                      ClipboardData(text: code),
                                    );
                                    Get.snackbar(
                                      'Copied'.tr,
                                      '$code copied! Paste or type it at checkout.',
                                      snackPosition: SnackPosition.BOTTOM,
                                    );
                                  }
                                : null,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(140, 44),
                            ),
                            icon: Icon(
                              unlocked
                                  ? Icons.copy_rounded
                                  : Icons.lock_outline_rounded,
                            ),
                            label: Text(
                              unlocked
                                  ? 'Copy Code: $code'
                                  : 'Locked ($orderCount/$requiredOrders orders)',
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
