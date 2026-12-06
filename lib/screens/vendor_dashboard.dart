import '../widgets/profile/profile_completion_banner.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../controllers/notification_controller.dart';
import '../controllers/auth_controller.dart';
import '../controllers/vendor_controller.dart';
import '../services/user_lookup.dart';
import '../theme/app_theme.dart';
import '../web/web_shell.dart';
import '../widgets/user_avatar.dart';
import '../widgets/tab_entrance.dart';
import '../widgets/engaging_ui.dart';
import '../widgets/portal_charts.dart';
import '../widgets/vendor/vendor_order_card.dart';
import '../widgets/vendor/vendor_profile_tab.dart';
import '../widgets/vendor/vendor_tailor_busy_card.dart';
import '../widgets/vendor_store_status.dart';
import 'chat_rooms_screen.dart';
import 'splash_screen.dart';
import 'vendor/vendor_analytics_screen.dart';
import 'vendor/vendor_earnings_screen.dart';
import 'vendor/vendor_products_screen.dart';
import 'vendor/vendor_reviews_screen.dart';

String _shortId(dynamic id, [int len = 6]) {
  final s = id?.toString() ?? '------';
  return s.length < len ? s : s.substring(0, len);
}

class VendorDashboard extends StatefulWidget {
  const VendorDashboard({super.key});
  @override
  State<VendorDashboard> createState() => _VendorDashboardState();
}

class _VendorDashboardState extends State<VendorDashboard> {
  int _tab = 0;
  bool _chartBars = false;
  final _supabase = Supabase.instance.client;
  final AuthController authController = Get.find<AuthController>();
  final VendorController vendorCtrl = Get.put(VendorController());
  final RxBool _showOrderHistory = false.obs;
  String _storeName = 'My Store';

  Future<void> _loadStoreName() async {
    try {
      final user = _supabase.auth.currentUser;
      if (user?.email == null) return;
      final rec = await UserLookup.byEmail(user!.email!, columns: 'id');
      if (rec == null) return;
      final v = await _supabase
          .from('vendors')
          .select('store_name')
          .eq('user_id', rec['id'])
          .maybeSingle();
      final name = v?['store_name']?.toString();
      if (name != null && name.isNotEmpty && mounted) {
        setState(() => _storeName = name);
      }
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    _loadStoreName();
    if (!Get.isRegistered<NotificationController>()) {
      Get.put(NotificationController());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted) {
          Get.snackbar(
            'Welcome back'.tr,
            'Your store analytics & live orders are ready.'.tr,
            duration: const Duration(seconds: 2),
            snackPosition: SnackPosition.TOP,
            backgroundColor: Colors.white,
            colorText: AppColors.textPrimary,
            margin: const EdgeInsets.all(16),
            borderRadius: 16,
            boxShadows: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.14),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
            icon: const Icon(Icons.storefront_rounded, color: AppColors.primary),
          );
        }
      });
    });
  }

  List<String> get _tabKeys => [
        'dash',
        'orders',
        if (vendorCtrl.isTailor.value) 'tailoring',
        'profile',
      ];

  int get _safeTab => _tab >= _tabKeys.length ? 0 : _tab;

  WebNavItem _webItem(String key) {
    switch (key) {
      case 'orders':
        return const WebNavItem(Icons.shopping_bag_outlined, Icons.shopping_bag_rounded, 'Orders');
      case 'tailoring':
        return const WebNavItem(Icons.checkroom_outlined, Icons.checkroom_rounded, 'Tailoring');
      case 'profile':
        return const WebNavItem(Icons.tune_outlined, Icons.tune_rounded, 'Profile');
      default:
        return const WebNavItem(Icons.grid_view_outlined, Icons.grid_view_rounded, 'Dashboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kPortalTopColor,
      body: Obx(() {
        final keys = _tabKeys;
        final tab = _safeTab;
        final content = _tabs(keys, tab);
        if (!isWideLayout(context)) {
          return DecoratedBox(decoration: const BoxDecoration(gradient: kPortalBgGradient), child: content);
        }

        final badges = <int, int>{};
        final ordersIdx = keys.indexOf('orders');
        if (ordersIdx != -1) badges[ordersIdx] = vendorCtrl.activeOrders.length;
        final tailorIdx = keys.indexOf('tailoring');
        if (tailorIdx != -1) badges[tailorIdx] = vendorCtrl.tailoringJobs.length;

        return WebShell(
          title: _storeName,
          subtitle: 'Vendor portal'.tr,
          index: tab,
          onSelect: (i) => setState(() => _tab = i),
          liveStatusText: '${vendorCtrl.activeOrders.length} active orders',
          badges: badges,
          headerActions: [
            Tooltip(
              message: 'Messages / Inbox',
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => Get.to(() => const ChatRoomsScreen()),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: kPortalSoft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: kPortalBorder),
                  ),
                  child: const Icon(Icons.chat_bubble_outline_rounded, size: 19, color: AppColors.primary),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: 'Refresh orders',
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () async {
                  await vendorCtrl.refreshOrders();
                  vendorCtrl.loadStats();
                },
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: kPortalSoft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: kPortalBorder),
                  ),
                  child: const Icon(Icons.refresh_rounded, size: 19, color: AppColors.primary),
                ),
              ),
            ),
          ],
          items: keys.map(_webItem).toList(),
          child: content,
        );
      }),
      bottomNavigationBar: isWideLayout(context) ? null : Obx(() => _buildBottomNav()),
    );
  }

  Widget _tabs(List<String> keys, int tab) => IndexedStack(
        index: tab,
        children: TabEntrance.wrapAll(tab, [
          for (final k in keys)
            if (k == 'dash')
              _dashTab()
            else if (k == 'orders')
              _ordersTab()
            else if (k == 'tailoring')
              _tailoringTab()
            else
              VendorProfileTab(
                storeName: _storeName,
                email: _supabase.auth.currentUser?.email ?? 'Vendor Account',
                onStoreNameUpdated: (r) => setState(() => _storeName = r),
                onConfirmLogout: _confirmLogout,
              ),
        ]),
      );

  Widget _buildBottomNav() {
    final keys = _tabKeys;
    Widget item(int i, String k) {
      switch (k) {
        case 'orders':
          return _navItem(i, Icons.shopping_bag_rounded, Icons.shopping_bag_outlined, 'Orders');
        case 'tailoring':
          return _navItem(i, Icons.checkroom_rounded, Icons.checkroom_outlined, 'Tailoring');
        case 'profile':
          return _navItem(i, Icons.tune_rounded, Icons.tune_outlined, 'Profile');
        default:
          return _navItem(i, Icons.grid_view_rounded, Icons.grid_view_outlined, 'Dashboard');
      }
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.07),
            blurRadius: 24,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (var i = 0; i < keys.length; i++) item(i, keys[i]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navItem(int index, IconData activeIcon, IconData defaultIcon, String label) {
    final isSel = _safeTab == index;
    return GestureDetector(
      onTap: () => setState(() => _tab = index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: isSel ? AppColors.primarySurface : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          children: [
            Icon(
              isSel ? activeIcon : defaultIcon,
              color: isSel ? AppColors.primary : AppColors.textHint,
              size: 21,
            ),
            if (isSel) ...[
              const SizedBox(width: 7),
              Text(
                label,
                style: const TextStyle(
                  color: AppColors.primaryDark,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _dashTab() {
    final user = _supabase.auth.currentUser;
    final email = user?.email ?? 'Vendor';
    final initial = email.isNotEmpty ? email[0].toUpperCase() : 'V';
    final wide = isWideLayout(context);

    return SafeArea(
      child: CustomScrollView(
        slivers: [
          if (!wide)
            SliverAppBar(
              backgroundColor: kPortalTopColor,
              elevation: 0,
              floating: true,
              snap: true,
              automaticallyImplyLeading: false,
              title: Row(
                children: [
                  const EngagingIconBadge(
                    icon: Icons.storefront_rounded,
                    color: AppColors.primary,
                    size: 36,
                    iconSize: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _storeName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 19,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 16),
                  child: MyAvatar(
                    size: 38,
                    fallbackName: initial,
                    background: AppColors.primary,
                    foreground: Colors.white,
                  ),
                ),
              ],
            ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(wide ? 20 : 16, wide ? 12 : 4, wide ? 20 : 16, 48),
            sliver: SliverToBoxAdapter(
              child: Obx(() {
                final active = vendorCtrl.activeOrders;
                final history = vendorCtrl.orderHistory;
                final allOrders = [...active, ...history];

                final pendingCount = allOrders
                    .where((o) {
                      final st = VendorController.resolveEffectiveStatus(o);
                      return st == 'pending' || st == 'placed' || st == 'pending_prescription';
                    })
                    .length;
                final acceptedCount = allOrders
                    .where((o) {
                      final st = VendorController.resolveEffectiveStatus(o);
                      return st == 'accepted' || st == 'preparing';
                    })
                    .length;
                final onTheWayCount = allOrders
                    .where((o) {
                      final st = VendorController.resolveEffectiveStatus(o);
                      return const {
                        'ready', 'ready_for_pickup', 'waiting_for_rider', 'rider_assigned',
                        'rider_at_vendor', 'picked_up', 'on_the_way',
                      }.contains(st);
                    })
                    .length;
                final deliveredCount = allOrders
                    .where((o) => VendorController.resolveEffectiveStatus(o) == 'delivered')
                    .length;
                final cancelledCount = allOrders
                    .where((o) {
                      final st = VendorController.resolveEffectiveStatus(o);
                      return st == 'cancelled' || st == 'rejected' || st == 'prescription_rejected';
                    })
                    .length;

                final totalOrders = allOrders.length;
                final fulfillmentRate = totalOrders == 0 ? 0.0 : deliveredCount / totalOrders;
                final activeRatio = totalOrders == 0 ? 0.0 : active.length / totalOrders;

                final dailyRevPoints = _buildVendorDailySeries(allOrders, revenue: true);
                final dailyCountPoints = _buildVendorDailySeries(allOrders, revenue: false);
                final spark = dailyCountPoints.map((e) => e.value).toList();

                final mainCol = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(children: [const ProfileCompletionBanner(), _storeHeroBanner(active.length, deliveredCount)]),
                    const SizedBox(height: 16),
                    // Quick controls on Home: store open / closed with hours, and
                    // for tailors the Busy / No more bookings mode.
                    const VendorStoreStatusCard(),
                    Obx(() => vendorCtrl.isTailor.value
                        ? Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: VendorTailorBusyCard(storeName: _storeName, vendorCtrl: vendorCtrl),
                          )
                        : const SizedBox.shrink()),
                    const SizedBox(height: 16),
                    _vendorKpiGrid(
                      wide: wide,
                      activeCount: active.length,
                      tailoringCount: vendorCtrl.tailoringJobs.length,
                      deliveredCount: deliveredCount,
                      spark: spark,
                    ),
                    const SizedBox(height: 18),
                    _vendorSalesChartCard(dailyRevPoints, dailyCountPoints, totalOrders),
                    const SizedBox(height: 16),
                    _vendorStatusDonutCard(
                      totalOrders: totalOrders,
                      pending: pendingCount,
                      accepted: acceptedCount,
                      onTheWay: onTheWayCount,
                      delivered: deliveredCount,
                      cancelled: cancelledCount,
                    ),
                  ],
                );

                final sideCol = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _quickActionsCard(),
                    const SizedBox(height: 16),
                    _vendorRingsCard(
                      fulfillmentRate: fulfillmentRate,
                      activeRatio: activeRatio,
                      delivered: deliveredCount,
                      totalOrders: totalOrders,
                      activeCount: active.length,
                    ),
                    const SizedBox(height: 16),
                    _liveQueueCard(active),
                  ],
                );

                if (wide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 7, child: mainCol),
                      const SizedBox(width: 18),
                      Expanded(flex: 4, child: sideCol),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    mainCol,
                    const SizedBox(height: 18),
                    sideCol,
                  ],
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  List<ChartPoint> _buildVendorDailySeries(
    List<Map<String, dynamic>> orders, {
    required bool revenue,
  }) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final pts = <ChartPoint>[];

    for (var i = 6; i >= 0; i--) {
      final d = today.subtract(Duration(days: i));
      final dayOrders = orders.where((o) {
        final raw = o['created_at']?.toString();
        final dt = raw == null ? null : DateTime.tryParse(raw)?.toLocal();
        if (dt == null) return false;
        return dt.year == d.year && dt.month == d.month && dt.day == d.day;
      }).toList();

      double val;
      if (revenue) {
        val = dayOrders
            .where((o) =>
                o['status'] != 'cancelled' &&
                o['status'] != 'rejected' &&
                o['status'] != 'prescription_rejected')
            .fold<double>(0, (s, o) {
          final st = o['sub_total'];
          return s + (st is num ? st.toDouble() : double.tryParse('$st') ?? 0);
        });
      } else {
        val = dayOrders.length.toDouble();
      }

      final tip = revenue
          ? '${names[d.weekday - 1]}: PKR ${val.toStringAsFixed(0)} (${dayOrders.length} orders)'
          : '${names[d.weekday - 1]}: ${dayOrders.length} order(s)';
      pts.add(ChartPoint(names[d.weekday - 1], val, tooltip: tip));
    }
    return pts;
  }

  Widget _storeHeroBanner(int activeCount, int deliveredCount) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: kPortalHeroGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF145C38).withValues(alpha: 0.20),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.storefront_rounded, color: Color(0xFF7BF1A8), size: 14),
                      const SizedBox(width: 6),
                      Text(
                        'STORE OVERVIEW'.tr,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.92),
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  _storeName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '$activeCount active orders in queue · $deliveredCount orders delivered',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 12.5),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      onPressed: () => setState(() => _tab = 1),
                      icon: const Icon(Icons.shopping_bag_rounded, size: 16),
                      label: Text('Manage Orders'.tr, style: TextStyle(fontSize: 12.5)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        foregroundColor: Colors.white,
                        minimumSize: Size.zero,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await Get.to(() => const VendorProductsScreen());
                        vendorCtrl.detectStoreKinds();
                      },
                      icon: const Icon(Icons.add_box_rounded, size: 16),
                      label: Text('Products'.tr, style: TextStyle(fontSize: 12.5)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(color: Colors.white.withValues(alpha: 0.35)),
                        minimumSize: Size.zero,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 66,
            height: 66,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
            ),
            child: const Icon(Icons.analytics_rounded, color: Colors.white, size: 32),
          ),
        ],
      ),
    );
  }

  Widget _vendorKpiGrid({
    required bool wide,
    required int activeCount,
    required int tailoringCount,
    required int deliveredCount,
    required List<double> spark,
  }) {
    final cards = <Widget>[
      MetricStatCard(
        label: 'Active Orders'.tr,
        value: '$activeCount',
        icon: Icons.shopping_bag_rounded,
        cornerIcon: Icons.bolt_rounded,
        color: AppColors.primary,
        sparkline: spark,
        onTap: () => setState(() => _tab = 1),
      ),
      MetricStatCard(
        label: 'Earnings'.tr,
        value: vendorCtrl.totalEarnings.value,
        icon: Icons.account_balance_wallet_rounded,
        color: AppColors.success,
        pillText: 'DELIVERED',
        onTap: () => Get.to(() => const VendorEarningsScreen()),
      ),
      MetricStatCard(
        label: 'Store Rating'.tr,
        value: vendorCtrl.averageRating.value,
        icon: Icons.star_rounded,
        color: AppColors.warning,
        onTap: () => Get.to(() => const VendorReviewsScreen()),
      ),
      if (vendorCtrl.isTailor.value)
        MetricStatCard(
          label: 'Tailoring Jobs'.tr,
          value: '$tailoringCount',
          icon: Icons.checkroom_rounded,
          color: AppColors.catTailoring,
          onTap: () {
            final idx = _tabKeys.indexOf('tailoring');
            if (idx != -1) setState(() => _tab = idx);
          },
        )
      else
        MetricStatCard(
          label: 'Delivered Orders'.tr,
          value: '$deliveredCount',
          icon: Icons.verified_rounded,
          color: AppColors.info,
          onTap: () {
            _showOrderHistory.value = true;
            setState(() => _tab = 1);
          },
        ),
    ];

    return LayoutBuilder(
      builder: (context, c) {
        const gap = 12.0;
        final cols = wide ? 4 : 2;
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: cards.map((e) => SizedBox(width: w, child: e)).toList(),
        );
      },
    );
  }

  Widget _vendorSalesChartCard(
    List<ChartPoint> revenuePoints,
    List<ChartPoint> countPoints,
    int totalOrders,
  ) {
    return PortalSurfaceCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const EngagingIconBadge(
                icon: Icons.insights_rounded,
                color: AppColors.primary,
                size: 40,
                iconSize: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _chartBars ? '7-Day Order Volume' : '7-Day Revenue Trend (PKR)',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      '$totalOrders total store orders tracked',
                      style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  _chartSwitchChip('Trend', !_chartBars, () => setState(() => _chartBars = false)),
                  const SizedBox(width: 6),
                  _chartSwitchChip('Bars', _chartBars, () => setState(() => _chartBars = true)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_chartBars)
            RoundedBarChart(points: countPoints, color: AppColors.primary, height: 185)
          else
            SmoothAreaChart(points: revenuePoints, color: AppColors.primary, height: 200),
        ],
      ),
    );
  }

  Widget _vendorStatusDonutCard({
    required int totalOrders,
    required int pending,
    required int accepted,
    required int onTheWay,
    required int delivered,
    required int cancelled,
  }) {
    final preparedCount = accepted + onTheWay + delivered;

    return PortalSurfaceCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PortalSectionHeader(
            title: 'Order Pipeline Breakdown'.tr,
            subtitle: 'Pending, prepared, on the way & completed'.tr,
            icon: Icons.donut_large_rounded,
            color: AppColors.pastelLavenderInk,
          ),
          const SizedBox(height: 16),
          MultiSegmentDonutChart(
            centerValue: '$totalOrders',
            centerLabel: 'All Orders',
            percentageDenominator: totalOrders > 0 ? totalOrders.toDouble() : null,
            segments: [
              DonutSegment('Delivered', delivered.toDouble(), AppColors.success),
              DonutSegment('Pending', pending.toDouble(), AppColors.warning),
              DonutSegment('Prepared', preparedCount.toDouble(), AppColors.info),
              DonutSegment('On the way', onTheWay.toDouble(), AppColors.accent),
              DonutSegment('Cancelled', cancelled.toDouble(), AppColors.error),
            ],
          ),
        ],
      ),
    );
  }

  Widget _quickActionsCard() {
    return PortalSurfaceCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Quick Actions'.tr,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 4),
          Text(
            'Frequently used store tools'.tr,
            style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 16,
            runSpacing: 14,
            children: [
              QuickCircleAction(
                icon: Icons.add_box_rounded,
                label: 'Products'.tr,
                color: AppColors.primary,
                onTap: () async {
                  await Get.to(() => const VendorProductsScreen());
                  vendorCtrl.detectStoreKinds();
                },
              ),
              QuickCircleAction(
                icon: Icons.bar_chart_rounded,
                label: 'Analytics'.tr,
                color: AppColors.info,
                onTap: () => Get.to(() => const VendorAnalyticsScreen()),
              ),
              QuickCircleAction(
                icon: Icons.payments_rounded,
                label: 'Earnings'.tr,
                color: AppColors.success,
                onTap: () => Get.to(() => const VendorEarningsScreen()),
              ),
              QuickCircleAction(
                icon: Icons.chat_bubble_rounded,
                label: 'Inbox'.tr,
                color: AppColors.pastelLavenderInk,
                onTap: () => Get.to(() => const ChatRoomsScreen()),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _vendorRingsCard({
    required double fulfillmentRate,
    required double activeRatio,
    required int delivered,
    required int totalOrders,
    required int activeCount,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.only(start: 4, bottom: 10),
          child: Text(
            'Store Performance'.tr,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
          ),
        ),
        DonutGaugeCard(
          title: 'Fulfillment Rate'.tr,
          subtitle: '$delivered of $totalOrders orders delivered',
          progress: fulfillmentRate,
          color: AppColors.pastelMintInk,
          tintBackground: AppColors.pastelMint.withValues(alpha: 0.45),
          icon: Icons.verified_rounded,
        ),
        const SizedBox(height: 10),
        DonutGaugeCard(
          title: 'Active Queue Load'.tr,
          subtitle: '$activeCount open orders needing action',
          progress: activeRatio,
          color: AppColors.pastelPeachInk,
          tintBackground: AppColors.pastelPeach.withValues(alpha: 0.55),
          icon: Icons.local_fire_department_rounded,
          onTap: () => setState(() => _tab = 1),
        ),
      ],
    );
  }

  Widget _liveQueueCard(List<Map<String, dynamic>> active) {
    return PortalSurfaceCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const EngagingIconBadge(
                icon: Icons.receipt_long_rounded,
                color: AppColors.primary,
                size: 36,
                iconSize: 18,
                showPulseDot: true,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Live Orders (${active.length})',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
              if (active.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() => _tab = 1),
                  child: Text('See all'.tr, style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (active.isEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: kPortalSoft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Icon(Icons.inbox_rounded, color: AppColors.textHint, size: 22),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'No active orders right now.'.tr,
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            )
          else
            ...active.take(5).map(_miniOrderCard),
        ],
      ),
    );
  }

  Widget _chartSwitchChip(String label, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: active ? AppColors.primaryDark : kPortalSoft,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? AppColors.primaryDark : AppColors.cardBorder),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _miniOrderCard(Map<String, dynamic> o) {
    final status = o['status'] ?? 'pending';
    return GestureDetector(
      onTap: () => setState(() => _tab = 1),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: kPortalSoft,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.cardBorder),
        ),
        child: Row(
          children: [
            EngagingIconBadge(
              icon: Icons.receipt_rounded,
              color: VendorOrderCard.statusColor(status),
              size: 36,
              iconSize: 17,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Order #${_shortId(o['id'])}',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.textPrimary),
                  ),
                  Text(
                    'PKR ${o['sub_total']}',
                    style: const TextStyle(color: AppColors.textSecondary, fontSize: 11.5),
                  ),
                ],
              ),
            ),
            StatusPillBadge(label: VendorOrderCard.statusLabel(status), color: VendorOrderCard.statusColor(status)),
          ],
        ),
      ),
    );
  }

  Widget _ordersTab() {
    return SafeArea(
      child: Column(
        children: [
          _tabHeader('Orders Queue', 'Manage incoming and past orders', Icons.shopping_bag_rounded),
          Obx(() => Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: _segBtn(
                        'Active (${vendorCtrl.activeOrders.length})',
                        !_showOrderHistory.value,
                        () => _showOrderHistory.value = false,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _segBtn(
                        'History (${vendorCtrl.orderHistory.length})',
                        _showOrderHistory.value,
                        () => _showOrderHistory.value = true,
                      ),
                    ),
                  ],
                ),
              )),
          Expanded(
            child: Obx(() {
              if (vendorCtrl.isLoadingOrders.value) {
                return const Center(
                  child: CircularProgressIndicator(color: AppColors.primary, strokeWidth: 2),
                );
              }
              final list = _showOrderHistory.value ? vendorCtrl.orderHistory : vendorCtrl.activeOrders;
              if (list.isEmpty) {
                return Center(
                  child: _emptyCard(
                    _showOrderHistory.value ? 'No past orders yet.' : 'No active orders right now.',
                    Icons.shopping_bag_outlined,
                  ),
                );
              }
              return RefreshIndicator(
                color: AppColors.primary,
                onRefresh: () async {
                  await vendorCtrl.refreshOrders();
                  vendorCtrl.loadStats();
                  vendorCtrl.detectStoreKinds();
                },
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                  itemCount: list.length,
                  itemBuilder: (_, i) => VendorOrderCard(
                    order: list[i],
                    vendorCtrl: vendorCtrl,
                    shortId: _shortId(list[i]['id']),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _segBtn(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryDark : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: selected ? AppColors.primaryDark : AppColors.cardBorder),
          boxShadow: selected ? AppShadow.soft : null,
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
            color: selected ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _tailoringTab() {
    return SafeArea(
      child: Column(
        children: [
          _tabHeader('Tailoring Jobs', 'Track stitching & Eid/Holiday availability', Icons.checkroom_rounded),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: VendorTailorBusyCard(storeName: _storeName, vendorCtrl: vendorCtrl),
          ),
          Expanded(
            child: Obx(() => vendorCtrl.tailoringJobs.isEmpty
                ? Center(child: _emptyCard('No active tailoring jobs.', Icons.checkroom_outlined))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                    itemCount: vendorCtrl.tailoringJobs.length,
                    itemBuilder: (_, i) => _tailoringCard(vendorCtrl.tailoringJobs[i]),
                  )),
          ),
        ],
      ),
    );
  }


  Widget _tailoringCard(Map<String, dynamic> o) {
    final date = o['created_at'] != null ? DateTime.tryParse(o['created_at']) : null;
    final status = (o['status']?.toString() ?? 'pending').toLowerCase();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PortalSurfaceCard(
        padding: const EdgeInsets.all(18),
        radius: 20,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const EngagingIconBadge(
                      icon: Icons.checkroom_rounded,
                      color: AppColors.catTailoring,
                      size: 40,
                      iconSize: 19,
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Job #${_shortId(o['id'])}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
                StatusPillBadge(label: status.replaceAll('_', ' '), color: AppColors.catTailoring),
              ],
            ),
            if (o['instructions'] != null) ...[
              const SizedBox(height: 10),
              Text(
                o['instructions'],
                style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
            ],
            const SizedBox(height: 8),
            if (date != null)
              Text(
                timeago.format(date),
                style: const TextStyle(color: AppColors.textHint, fontSize: 11, fontWeight: FontWeight.w500),
              ),
            if (status == 'pending' || status == 'awaiting_tailor') ...[
              const SizedBox(height: 14),
              const Divider(color: AppColors.divider, height: 1),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _actionBtn(
                      'Accept & Pickup',
                      AppColors.primary,
                      true,
                      () => vendorCtrl.updateTailoringStatus(o['id'], 'pickup_requested'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _actionBtn(
                      'Decline',
                      AppColors.error,
                      false,
                      () => vendorCtrl.updateTailoringStatus(o['id'], 'rejected'),
                    ),
                  ),
                ],
              ),
            ] else if (status == 'picked_up_from_customer') ...[
              const SizedBox(height: 14),
              const Divider(color: AppColors.divider, height: 1),
              const SizedBox(height: 14),
              _actionBtn(
                'Cloth Received — Start Stitching',
                AppColors.catTailoring,
                true,
                () => vendorCtrl.updateTailoringStatus(o['id'], 'delivered_to_tailor'),
              ),
            ] else if (status == 'delivered_to_tailor') ...[
              const SizedBox(height: 14),
              const Divider(color: AppColors.divider, height: 1),
              const SizedBox(height: 14),
              _actionBtn(
                'Mark Ready for Customer',
                AppColors.catTailoring,
                true,
                () => vendorCtrl.updateTailoringStatus(o['id'], 'ready_for_customer'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _confirmLogout() {
    Get.dialog(Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const EngagingIconBadge(
              icon: Icons.logout_rounded,
              color: AppColors.error,
              size: 60,
              iconSize: 28,
              circle: true,
            ),
            const SizedBox(height: 14),
            Text('Sign Out?'.tr, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(
              'You will need to sign in again.'.tr,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Get.back(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textSecondary,
                      side: const BorderSide(color: AppColors.divider),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: Text('Cancel'.tr, style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () async {
                      Get.back();
                      await authController.logout(navigate: false);
                      Get.offAll(() => const SplashScreen(showCyclist: false), transition: Transition.fadeIn);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.error,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      elevation: 0,
                    ),
                    child: Text('Sign Out'.tr, style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ));
  }

  Widget _tabHeader(String title, String subtitle, IconData icon) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
      child: PortalSectionHeader(title: title, subtitle: subtitle, icon: icon),
    );
  }

  Widget _actionBtn(String label, Color color, bool filled, VoidCallback onTap) {
    return SizedBox(
      width: double.infinity,
      height: 44,
      child: filled
          ? ElevatedButton(
              onPressed: onTap,
              style: ElevatedButton.styleFrom(
                backgroundColor: color,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                minimumSize: Size.zero,
                padding: EdgeInsets.zero,
              ),
              child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            )
          : OutlinedButton(
              onPressed: onTap,
              style: OutlinedButton.styleFrom(
                foregroundColor: color,
                side: BorderSide(color: color),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                minimumSize: Size.zero,
                padding: EdgeInsets.zero,
              ),
              child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            ),
    );
  }

  Widget _emptyCard(String msg, IconData icon) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          EngagingIconBadge(
            icon: icon,
            color: AppColors.primary,
            size: 76,
            iconSize: 34,
            circle: true,
          ),
          const SizedBox(height: 16),
          Text(
            msg,
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 14),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
