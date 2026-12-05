import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/rider_controller.dart';
import '../../theme/app_theme.dart';
import 'rider_delivery_history.dart';

class RiderMetricTile extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;

  const RiderMetricTile({super.key, required this.label, required this.value, required this.valueColor});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(color: AppColors.bgSection, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10, color: AppColors.textSecondary, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: valueColor),
          ),
        ],
      ),
    );
  }
}

class RiderEarningsTab extends StatelessWidget {
  final RiderController riderCtrl;

  const RiderEarningsTab({super.key, required this.riderCtrl});

  @override
  Widget build(BuildContext context) => _earningsTab();

  Widget _miniMetricTile(String label, String value, Color valueColor) =>
      RiderMetricTile(label: label, value: value, valueColor: valueColor);

  Widget _codSettlementCard() {
    String pkr(double v) => 'PKR ${v.toStringAsFixed(0)}';
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 10)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.payments_rounded, color: AppColors.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Cash on Delivery Settlement'.tr,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                ),
              ),
              Text(
                '${riderCtrl.codOrders.value} COD orders',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _miniMetricTile('Cash Collected', pkr(riderCtrl.codCashCollected.value), AppColors.textPrimary),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _miniMetricTile('Your Earnings', pkr(riderCtrl.codRiderEarnings.value), AppColors.success),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _miniMetricTile(
                  'Payable to Tez Rider',
                  pkr(riderCtrl.codPayableToCompany.value),
                  AppColors.error,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Handed over: PKR ${riderCtrl.codSettled.value.toStringAsFixed(0)}  ·  '
            'Outstanding: PKR ${riderCtrl.codOutstanding.toStringAsFixed(0)}',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 8),
          Text(
            'Customers pay the full order amount in cash. You keep your delivery earning; the rest '
            '(store items, service fee and the company commission) is settled with Tez Rider.',
            style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary, height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _earningsTab() {
    return SafeArea(
      child: Obx(
        () => CustomScrollView(
          slivers: [
            SliverAppBar(
              backgroundColor: AppColors.bgLight,
              elevation: 0,
              floating: true,
              snap: true,
              automaticallyImplyLeading: false,
              title: Text(
                'My Earnings'.tr,
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: AppColors.textPrimary),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: AppColors.gradientDark,
                        begin: AlignmentDirectional.topStart,
                        end: AlignmentDirectional.bottomEnd,
                      ),
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.35),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Today's Balance",
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.70), fontSize: 13),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          riderCtrl.todayEarnings.value,
                          style: const TextStyle(color: Colors.white, fontSize: 38, fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 22),
                        const Divider(color: Colors.white24, height: 1),
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _earningsStat('Trips Today', riderCtrl.tripsToday.value.toString()),
                            _dividerLine(),
                            _earningsStat('All Time', riderCtrl.totalDeliveries.value.toString()),
                            _dividerLine(),
                            _earningsStat('This Week', riderCtrl.weeklyEarnings.value.replaceFirst('PKR ', 'PKR\n')),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  Row(
                    children: [
                      _earningsCard(
                        'Weekly Net',
                        riderCtrl.weeklyEarnings.value,
                        Icons.calendar_view_week_rounded,
                        AppColors.info,
                      ),
                      const SizedBox(width: 12),
                      _earningsCard(
                        'Monthly Net',
                        riderCtrl.monthlyEarnings.value,
                        Icons.calendar_month_rounded,
                        AppColors.catTailoring,
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),

                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 10)],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                'Commission & Delivery Summary'.tr,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Share ${riderCtrl.riderSharePercent.value.toStringAsFixed(0)}%',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _miniMetricTile(
                                'Gross Fares',
                                riderCtrl.grossDeliveryFares.value,
                                AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _miniMetricTile(
                                'Commission (${riderCtrl.companyCommissionPercent.value.toStringAsFixed(0)}%)',
                                '- ${riderCtrl.companyCommissionTotal.value}',
                                AppColors.error,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _miniMetricTile(
                                'All-Time Net',
                                riderCtrl.allTimeNetEarnings.value,
                                AppColors.success,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Divider(height: 1),
                        const SizedBox(height: 10),
                        Wrap(
                          alignment: WrapAlignment.spaceAround,
                          spacing: 12,
                          runSpacing: 6,
                          children: [
                            Text(
                              'Completed: ${riderCtrl.totalDeliveries.value}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.success,
                              ),
                            ),
                            Text(
                              'Pending: ${riderCtrl.pendingDeliveries.value}',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.info),
                            ),
                            Text(
                              'Cancelled: ${riderCtrl.cancelledDeliveries.value}',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.error),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),
                  _codSettlementCard(),

                  const SizedBox(height: 28),

                  Obx(() {
                    if (riderCtrl.totalDeliveries.value == 0) {
                      return Container(
                        padding: const EdgeInsets.symmetric(vertical: 40),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 8)],
                        ),
                        child: Column(
                          children: [
                            Container(
                              width: 64,
                              height: 64,
                              decoration: BoxDecoration(color: AppColors.bgSection, shape: BoxShape.circle),
                              child: const Icon(Icons.history_rounded, color: AppColors.textHint, size: 32),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              'No Data Available'.tr,
                              style: TextStyle(color: AppColors.textPrimary, fontSize: 15, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Completed deliveries and net payouts will appear here.'.tr,
                              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                            ),
                          ],
                        ),
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: EdgeInsets.only(bottom: 12),
                          child: Text(
                            'Recent Deliveries'.tr,
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                          ),
                        ),
                        const RiderDeliveryHistoryList(),
                      ],
                    );
                  }),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _earningsStat(String label, String val) {
    return Expanded(
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              val,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _dividerLine() => Container(width: 1, height: 32, color: Colors.white24);

  Widget _earningsCard(String title, String value, IconData icon, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 10)],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 12),
            Text(
              value,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.textPrimary),
            ),
            Text(title, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
