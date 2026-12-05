import '../widgets/profile/profile_completion_banner.dart';
import '../widgets/auth/biometric_settings_card.dart';
import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import '../web/web_shell.dart';
import '../widgets/engaging_ui.dart';
import '../widgets/portal_charts.dart';
import '../controllers/current_user_controller.dart';
import '../controllers/notification_controller.dart';
import '../controllers/auth_controller.dart';
import '../controllers/language_controller.dart';
import '../controllers/rider_controller.dart';
import '../controllers/theme_controller.dart';
import '../core/order_status.dart';
import '../models/personal_errand_model.dart';
import '../services/errand_workflow_service.dart';
import '../theme/app_theme.dart';
import '../services/verification_service.dart';
import '../widgets/tab_entrance.dart';
import '../widgets/app_network_image.dart';
import '../widgets/profile/profile_widgets.dart';
import 'account_verification_screen.dart';
import '../widgets/errands/rider_errand_widgets.dart';
import '../widgets/errands/rider_errand_completion_sheet.dart';
import '../widgets/rider/cash_change_banner.dart';
import '../widgets/rider/rider_delivery_verification_sheet.dart';
import '../widgets/rider/rider_earnings_tab.dart';
import '../widgets/rider/rider_payout_sheet.dart';
import '../widgets/rider/rider_request_cards.dart';
import 'splash_screen.dart';
import 'chat_rooms_screen.dart';
import 'customer/help_center_screen.dart';
import 'customer/profile_screen.dart';

String _shortId(dynamic id, [int len = 6]) {
  final s = id?.toString() ?? '------';
  return s.length < len ? s : s.substring(0, len);
}

class RiderDashboard extends StatefulWidget {
  const RiderDashboard({super.key});
  @override
  State<RiderDashboard> createState() => _RiderDashboardState();
}

class _RiderDashboardState extends State<RiderDashboard> {
  int _tab = 0;
  final _supabase = Supabase.instance.client;
  final AuthController authController = Get.find<AuthController>();
  final RiderController riderCtrl     = Get.put(RiderController());

  LatLng? _currentLocation;

  LatLng? get _here {
    final f = riderCtrl.lastFix.value;
    return f != null ? LatLng(f.$1, f.$2) : _currentLocation;
  }

  Future<void> _initLocation() async {
    try {
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) return;
      final pos = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high);
      if (mounted) setState(() => _currentLocation = LatLng(pos.latitude, pos.longitude));
    } catch (_) {}
  }

  String? _riderName;
  String? _riderPhoto;
  dynamic _riderUserId;
  AccountVerificationStatus _verification = AccountVerificationStatus.approved;

  Future<void> _loadRiderProfile() async {
    try {
      final email = _supabase.auth.currentUser?.email;
      if (email == null) return;
      final rows = await _supabase
          .from('users')
          .select('*')
          .ilike('email', email) as List;
      if (rows.isEmpty) return;
      // Same account the orders / earnings use when the e-mail has several rows.
      final workingId = await riderCtrl.resolveRiderId();
      final match = rows.firstWhereOrNull(
          (r) => workingId != null && r is Map && r['id'].toString() == workingId.toString());
      final u = match != null
          ? Map<String, dynamic>.from(match as Map)
          : CurrentUserController.pickProfileRow(rows, 'rider');
      if (!mounted) return;
      setState(() {
        _riderUserId = u['id'];
        _riderName = u['name']?.toString();
        _riderPhoto = u['profile_image']?.toString();
        _verification = AccountVerificationStatusX.parse(u['verification_status'], blocked: u['is_blocked'] == true);
      });
    } catch (e) {
      debugPrint('Rider profile load failed: $e');
    }
  }

  Future<void> _openVerification() async {
    await Get.to(() => const AccountVerificationScreen());
    _loadRiderProfile();
  }

  @override
  void initState() {
    super.initState();
    _initLocation();
    _loadRiderProfile();
    if (!Get.isRegistered<NotificationController>()) {
      Get.put(NotificationController());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted) {
          Get.snackbar(
            'Welcome back! 🏍️'.tr, 'Ready to hit the road?'.tr,
            duration: const Duration(seconds: 2),
            snackPosition: SnackPosition.TOP,
            backgroundColor: Colors.white,
            colorText: AppColors.textPrimary,
            margin: const EdgeInsets.all(16),
            borderRadius: 16,
            boxShadows: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.12), blurRadius: 16, offset: const Offset(0, 4))],
            icon: const Icon(Icons.two_wheeler_rounded, color: AppColors.primary),
          );
        }
      });
    });
  }

  /// Opens a tab; the map tab always re-reads the rider's deliveries first,
  /// so orders changed on the server show at once (no app restart needed).
  void _goToTab(int i) {
    setState(() => _tab = i);
    if (i == 1) riderCtrl.checkCurrentOrder();
  }

  Future<void> _acceptOrder(Map<String, dynamic> order) async {
    await riderCtrl.acceptOrder(order);
    if (riderCtrl.currentOrder.value != null) setState(() => _tab = 1);
  }

  Future<void> _acceptTailoring(Map<String, dynamic> request) async {
    await riderCtrl.acceptTailoring(request);
    if (riderCtrl.currentOrder.value != null) setState(() => _tab = 1);
  }

  Future<void> _acceptErrand(PersonalErrand errand) async {
    await riderCtrl.acceptErrand(errand);
    if (riderCtrl.currentOrder.value != null) setState(() => _tab = 1);
  }

  Future<void> _handleErrandStep(PersonalErrand errand) async {
    final next = ErrandStatuses.nextRiderStep(errand.status);
    if (next == null) return;

    if (next == ErrandStatuses.completed) {
      _showErrandCompletionSheet(errand);
      return;
    }

    double? lat;
    double? lng;
    if (next == ErrandStatuses.itemCollected) {
      XFile? picked;
      try {
        picked = await ImagePicker().pickImage(
          source: kIsWeb ? ImageSource.gallery : ImageSource.camera,
          maxWidth: 1600,
          imageQuality: 85,
        );
      } catch (_) {}
      if (picked == null) {
        Get.snackbar('Photo Required'.tr, 'Take a pickup photo before marking the item collected.'.tr,
            backgroundColor: AppColors.error, colorText: Colors.white);
        return;
      }
      try {
        final pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high)
            .timeout(const Duration(seconds: 15));
        lat = pos.latitude;
        lng = pos.longitude;
      } catch (_) {}
      final up = await ErrandWorkflowService.uploadImage(
        errandId: errand.id,
        kind: 'pickup_proof',
        bytes: await picked.readAsBytes(),
        nameOrExt: picked.name,
      );
      if (!up.success) {
        Get.snackbar('Upload Failed'.tr, up.message, backgroundColor: AppColors.error, colorText: Colors.white);
        return;
      }
    }

    await riderCtrl.advanceErrandStatus(nextStatus: next, lat: lat, lng: lng);
  }

  void _showErrandCompletionSheet(PersonalErrand errand) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => RiderErrandCompletionSheet(
        riderCtrl: riderCtrl,
        errand: errand,
        onSuccess: () {
          Get.back();
          setState(() => _tab = 0);
          Get.snackbar('Errand Completed 🎉'.tr, 'Verified with photo proof & customer OTP.'.tr,
              backgroundColor: AppColors.success, colorText: Colors.white);
        },
      ),
    );
  }

  Future<void> _markDelivered() async {
    await riderCtrl.markDelivered();
    if (riderCtrl.currentOrder.value == null) setState(() => _tab = 0);
  }

  void _showOtpSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => RiderDeliveryVerificationSheet(
        riderCtrl: riderCtrl,
        onSuccess: () {
          Get.back();
          setState(() => _tab = 0);
          Get.snackbar(
            'Delivery Complete!'.tr, 'Order verified with photo proof & OTP.'.tr,
            backgroundColor: AppColors.success,
            colorText: Colors.white,
            snackPosition: SnackPosition.TOP,
            margin: const EdgeInsets.all(16),
            borderRadius: 16,
            icon: const Icon(Icons.check_circle_rounded, color: Colors.white),
            duration: const Duration(seconds: 3),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = IndexedStack(index: _tab, children: TabEntrance.wrapAll(_tab, [
      _homeTab(),
      _mapTab(),
      RiderEarningsTab(riderCtrl: riderCtrl),
      _profileTab(),
    ]));
    if (isWideLayout(context)) {
      return Scaffold(
        backgroundColor: kPortalTopColor,
        body: Obx(() => WebShell(
              title: (_riderName ?? '').trim().isEmpty ? 'TezRider Partner' : _riderName!,
              subtitle: 'Rider portal'.tr,
              index: _tab,
              onSelect: _goToTab,
              liveStatusText: riderCtrl.currentOrder.value != null
                  ? '1 active delivery'
                  : (riderCtrl.isOnline.value ? 'Online' : 'Offline'),
              badges: {if (riderCtrl.pendingDeliveries.value > 0) 0: riderCtrl.pendingDeliveries.value},
              headerActions: [
                _portalHeaderButton(Icons.chat_bubble_outline_rounded, 'Messages / Inbox',
                    () => Get.to(() => const ChatRoomsScreen())),
                const SizedBox(width: 8),
                _portalHeaderButton(Icons.refresh_rounded, 'Refresh', () {
                  riderCtrl.loadEarnings();
                  riderCtrl.checkCurrentOrder();
                  _loadRiderProfile();
                }),
              ],
              items: const [
                WebNavItem(Icons.grid_view_outlined, Icons.grid_view_rounded, 'Dashboard'),
                WebNavItem(Icons.map_outlined, Icons.map_rounded, 'Map'),
                WebNavItem(Icons.account_balance_wallet_outlined, Icons.account_balance_wallet_rounded, 'Earnings'),
                WebNavItem(Icons.person_outline_rounded, Icons.person_rounded, 'Profile'),
              ],
              child: content,
            )),
      );
    }
    return Scaffold(
      backgroundColor: kPortalTopColor,
      body: DecoratedBox(decoration: const BoxDecoration(gradient: kPortalBgGradient), child: content),
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  Widget _portalHeaderButton(IconData icon, String tooltip, VoidCallback onTap) => Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: kPortalSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Icon(icon, size: 19, color: AppColors.primary),
          ),
        ),
      );

  Widget _riderOverview() {
    final active = riderCtrl.currentOrder.value != null;
    final delivered = riderCtrl.totalDeliveries.value;
    final pending = riderCtrl.pendingDeliveries.value;
    final cancelled = riderCtrl.cancelledDeliveries.value;
    final finished = delivered + cancelled;
    final completion = finished == 0 ? 0.0 : delivered / finished;
    final load = (pending + delivered) == 0 ? 0.0 : pending / (pending + delivered);

    final hero = Column(children: [const ProfileCompletionBanner(), _riderHeroBanner(active, delivered)]);
    final kpis = LayoutBuilder(builder: (context, c) {
      final cards = <Widget>[
        MetricStatCard(
          label: "Today's Earnings",
          value: riderCtrl.todayEarnings.value,
          icon: Icons.account_balance_wallet_rounded,
          color: AppColors.success,
          pillText: 'NET',
          onTap: () => setState(() => _tab = 2),
        ),
        MetricStatCard(
          label: 'Trips Today'.tr,
          value: '${riderCtrl.tripsToday.value}',
          icon: Icons.two_wheeler_rounded,
          cornerIcon: Icons.bolt_rounded,
          color: AppColors.primary,
        ),
        MetricStatCard(
          label: 'Delivered Orders'.tr,
          value: '$delivered',
          icon: Icons.verified_rounded,
          color: AppColors.info,
        ),
        MetricStatCard(
          label: 'COD Payable'.tr,
          value: 'PKR ${riderCtrl.codPayableToCompany.value.toStringAsFixed(0)}',
          icon: Icons.payments_rounded,
          color: AppColors.accent,
          onTap: () => setState(() => _tab = 2),
        ),
      ];
      final perRow = c.maxWidth > 700 ? 4 : 2;
      final w = (c.maxWidth - 12 * (perRow - 1)) / perRow;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [for (final card in cards) SizedBox(width: w, child: card)],
      );
    });
    final quick = PortalSurfaceCard(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Quick Actions'.tr,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
        const SizedBox(height: 4),
        Text('Frequently used rider tools'.tr,
            style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
        const SizedBox(height: 16),
        Wrap(spacing: 16, runSpacing: 14, children: [
          QuickCircleAction(
            icon: Icons.map_rounded,
            label: 'Live Map'.tr,
            color: AppColors.primary,
            onTap: () => _goToTab(1),
          ),
          QuickCircleAction(
            icon: Icons.bar_chart_rounded,
            label: 'Earnings'.tr,
            color: AppColors.info,
            onTap: () => setState(() => _tab = 2),
          ),
          QuickCircleAction(
            icon: Icons.chat_bubble_rounded,
            label: 'Inbox'.tr,
            color: AppColors.pastelLavenderInk,
            onTap: () => Get.to(() => const ChatRoomsScreen()),
          ),
          QuickCircleAction(
            icon: Icons.verified_user_rounded,
            label: 'Documents'.tr,
            color: AppColors.success,
            onTap: _openVerification,
          ),
          QuickCircleAction(
            icon: Icons.support_agent_rounded,
            label: 'Help'.tr,
            color: AppColors.accent,
            onTap: () => Get.to(() => const HelpCenterScreen()),
          ),
        ]),
      ]),
    );
    final performance = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: EdgeInsetsDirectional.only(start: 4, bottom: 10),
        child: Text('Rider Performance'.tr,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
      ),
      DonutGaugeCard(
        title: 'Completion Rate'.tr,
        subtitle: '$delivered of $finished finished deliveries completed',
        progress: completion,
        color: AppColors.pastelMintInk,
        tintBackground: AppColors.pastelMint.withValues(alpha: 0.45),
        icon: Icons.verified_rounded,
      ),
      const SizedBox(height: 10),
      DonutGaugeCard(
        title: 'Pending Load'.tr,
        subtitle: '$pending deliveries still in progress',
        progress: load,
        color: AppColors.pastelPeachInk,
        tintBackground: AppColors.pastelPeach.withValues(alpha: 0.55),
        icon: Icons.local_fire_department_rounded,
        onTap: () => _goToTab(1),
      ),
    ]);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: LayoutBuilder(builder: (context, c) {
        if (c.maxWidth > 900) {
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 3, child: Column(children: [hero, const SizedBox(height: 16), kpis])),
            const SizedBox(width: 16),
            Expanded(flex: 2, child: Column(children: [quick, const SizedBox(height: 16), performance])),
          ]);
        }
        return Column(children: [
          hero,
          const SizedBox(height: 14),
          kpis,
          const SizedBox(height: 14),
          quick,
          const SizedBox(height: 14),
          performance,
        ]);
      }),
    );
  }

  Widget _locationChip() {
    final st = riderCtrl.locationStatus.value;
    final (String label, IconData icon, Color color) = switch (st) {
      'active' => ('Location Active', Icons.my_location_rounded, const Color(0xFF7BF1A8)),
      'permission' => ('Location Permission Required', Icons.location_disabled_rounded, const Color(0xFFFFC56B)),
      'disabled' => ('GPS Disabled', Icons.gps_off_rounded, const Color(0xFFFFC56B)),
      'unavailable' => ('Location Unavailable', Icons.location_searching_rounded, const Color(0xFFFFC56B)),
      'offline' => ('Offline · location paused', Icons.pause_circle_outline_rounded, Colors.white70),
      _ => ('Checking location…', Icons.location_searching_rounded, Colors.white70),
    };
    final needsAction = st == 'permission' || st == 'disabled' || st == 'unavailable';
    return Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 6, children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w700)),
        ]),
      ),
      if (needsAction)
        InkWell(
          onTap: riderCtrl.refreshLocation,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text('Retry'.tr, style: TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800, decoration: TextDecoration.underline, decorationColor: Colors.white)),
          ),
        ),
    ]);
  }

  Widget _riderHeroBanner(bool active, int delivered) {
    final online = riderCtrl.isOnline.value;
    final name = (_riderName ?? '').trim().isEmpty ? 'TezRider Partner' : _riderName!;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: kPortalHeroGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(color: const Color(0xFF145C38).withValues(alpha: 0.20), blurRadius: 24, offset: const Offset(0, 10)),
        ],
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.delivery_dining_rounded, color: Color(0xFF7BF1A8), size: 14),
                const SizedBox(width: 6),
                Text('RIDER OVERVIEW'.tr,
                    style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.92),
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5)),
              ]),
            ),
            const SizedBox(height: 10),
            Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.4)),
            const SizedBox(height: 5),
            Text(
              '${active ? '1 active delivery' : (online ? 'Online · waiting for requests' : 'Offline')} · $delivered orders delivered',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 12.5),
            ),
            const SizedBox(height: 10),
            _locationChip(),
            const SizedBox(height: 14),
            Wrap(spacing: 10, runSpacing: 8, children: [
              ElevatedButton.icon(
                onPressed: () => riderCtrl.setOnlineStatus(!online),
                icon: Icon(online ? Icons.pause_circle_rounded : Icons.play_circle_rounded, size: 16),
                label: Text(online ? 'Go Offline' : 'Go Online', style: const TextStyle(fontSize: 12.5)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: Colors.white,
                  minimumSize: Size.zero,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => setState(() => _tab = 2),
                icon: const Icon(Icons.account_balance_wallet_rounded, size: 16),
                label: Text('Earnings'.tr, style: TextStyle(fontSize: 12.5)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.35)),
                  minimumSize: Size.zero,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ]),
          ]),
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
      ]),
    );
  }

  Widget _buildBottomNav() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.07), blurRadius: 24, offset: const Offset(0, -4))],
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            _navItem(0, Icons.dashboard_rounded,              Icons.dashboard_outlined,             'Home'),
            _navItem(1, Icons.map_rounded,                    Icons.map_outlined,                   'Map'),
            _navItem(2, Icons.account_balance_wallet_rounded, Icons.account_balance_wallet_outlined,'Earnings'),
            _navItem(3, Icons.person_rounded,                 Icons.person_outline_rounded,         'Profile'),
          ]),
        ),
      ),
    );
  }

  Widget _navItem(int index, IconData activeIcon, IconData defaultIcon, String label) {
    final isSel = _tab == index;
    return GestureDetector(
      onTap: () => _goToTab(index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 280),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: isSel ? AppColors.primarySurface : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(children: [
          Icon(isSel ? activeIcon : defaultIcon,
              color: isSel ? AppColors.primary : AppColors.textHint, size: 22),
          if (isSel) ...[
            const SizedBox(width: 7),
            Text(label, style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700, fontSize: 12)),
          ],
        ]),
      ),
    );
  }

  Widget _homeTab() {
    final wide = isWideLayout(context);
    return SafeArea(child: Obx(() => CustomScrollView(slivers: [
      if (!wide)
      SliverAppBar(
        backgroundColor: kPortalTopColor,
        elevation: 0, floating: true, snap: true,
        automaticallyImplyLeading: false,
        title: Text('Rider Dashboard'.tr,
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: AppColors.textPrimary)),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 16),
            child: Row(children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: riderCtrl.isOnline.value
                      ? AppColors.success.withValues(alpha: 0.12)
                      : AppColors.bgSection,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(children: [
                  Container(
                    width: 8, height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: riderCtrl.isOnline.value ? AppColors.success : AppColors.textHint,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(riderCtrl.isOnline.value ? 'Online' : 'Offline',
                      style: TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 12,
                        color: riderCtrl.isOnline.value ? AppColors.success : AppColors.textHint,
                      )),
                ]),
              ),
              const SizedBox(width: 6),
              Switch.adaptive(
                value: riderCtrl.isOnline.value,
                onChanged: riderCtrl.setOnlineStatus,
                activeThumbColor: AppColors.success,
                activeTrackColor: AppColors.success.withValues(alpha: 0.35),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ]),
          ),
        ],
      ),

      SliverToBoxAdapter(child: _riderOverview()),

      if (riderCtrl.locationWarning.value.isNotEmpty && riderCtrl.isOnline.value)
        SliverToBoxAdapter(child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
            ),
            child: Row(children: [
              const Icon(Icons.location_off_rounded, color: AppColors.warning),
              const SizedBox(width: 10),
              Expanded(child: Text(riderCtrl.locationWarning.value,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary))),
            ]),
          ),
        )),

      if (riderCtrl.currentOrder.value != null)
        SliverToBoxAdapter(child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: GestureDetector(
            onTap: () => _goToTab(1),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: AppColors.gradientDark,
                    begin: AlignmentDirectional.topStart, end: AlignmentDirectional.bottomEnd),
                borderRadius: BorderRadius.circular(22),
                boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.35),
                    blurRadius: 20, offset: const Offset(0, 8))],
              ),
              child: Row(children: [
                Container(
                  width: 50, height: 50,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.15), shape: BoxShape.circle),
                  child: const Icon(Icons.delivery_dining_rounded, color: Colors.white, size: 26),
                ),
                const SizedBox(width: 16),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Active Delivery'.tr, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                  SizedBox(height: 4),
                  Text('Tap to view map & complete'.tr, style: TextStyle(color: Colors.white70, fontSize: 12)),
                ])),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
                  child: const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white, size: 14),
                ),
              ]),
            ),
          ),
        )),

      SliverToBoxAdapter(child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
        child: Row(children: [
          Text('Available Requests'.tr,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: AppColors.primarySurface, borderRadius: BorderRadius.circular(20)),
            child: Obx(() => Text(
              '${riderCtrl.availableOrders.length + riderCtrl.availableTailoring.length + riderCtrl.availableErrands.length} new',
              style: const TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w700),
            )),
          ),
        ]),
      )),

      if (!riderCtrl.isOnline.value)
        SliverFillRemaining(hasScrollBody: false, child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 80, height: 80,
              decoration: BoxDecoration(color: AppColors.bgSection, shape: BoxShape.circle),
              child: const Icon(Icons.wifi_off_rounded, color: AppColors.textHint, size: 40)),
          const SizedBox(height: 16),
          Text('You are offline'.tr, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          const SizedBox(height: 6),
          Text('Toggle the switch to go online'.tr, style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
        ])))
      else if (riderCtrl.availableOrders.isEmpty &&
          riderCtrl.availableTailoring.isEmpty &&
          riderCtrl.availableErrands.isEmpty)
        SliverFillRemaining(hasScrollBody: false, child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 80, height: 80,
              decoration: BoxDecoration(color: AppColors.primarySurface, shape: BoxShape.circle),
              child: const Icon(Icons.search_rounded, color: AppColors.primary, size: 40)),
          const SizedBox(height: 16),
          Text('Searching for orders...'.tr, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          const SizedBox(height: 6),
          Text('New requests will appear here'.tr, style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
        ])))
      else
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
          sliver: SliverList(delegate: SliverChildListDelegate([
            ...riderCtrl.availableErrands.map((e) => RiderErrandRequestCard(
                  key: ValueKey('errand_offer_${e.id}'),
                  errand: e,
                  currentLocation: _here,
                  offer: riderCtrl.errandOffers[e.id],
                  busy: riderCtrl.respondingOffers
                      .contains(riderCtrl.errandOffers[e.id]?['assignment_id']?.toString()),
                  onAccept: () => _acceptErrand(e),
                  onReject: () => riderCtrl.rejectErrand(e),
                )),
            ...riderCtrl.availableOrders.map((o) => RiderDeliveryOfferCard(
                  key: ValueKey('offer_${o['assignment_id']}'),
                  offer: o,
                  busy: riderCtrl.respondingOffers.contains(o['assignment_id'].toString()),
                  onAccept: () => _acceptOrder(o),
                  onReject: () => riderCtrl.rejectOffer(o),
                )),
            ...riderCtrl.availableTailoring.map((o) => RiderTailoringRequestCard(request: o, shortId: _shortId(o['id']), onAccept: () => _acceptTailoring(o))),
          ])),
        ),
    ])));
  }

  /// Chips for every delivery the rider holds; tapping one opens it.
  Widget _deliveriesInProgressRow(Map<String, dynamic> current) {
    final list = riderCtrl.activeDeliveries;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${'Deliveries in progress'.tr} (${list.length})',
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final o in list)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: ChoiceChip(
                  label: Text('#${o['id']} · ${OrderStatus.label(o['order_status'])}'),
                  selected: o['id'].toString() == current['id'].toString(),
                  selectedColor: AppColors.primarySurface,
                  labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  onSelected: (_) => riderCtrl.switchToDelivery(o),
                ),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _mapTab() {
    return Obx(() {
      final order = riderCtrl.currentOrder.value;
      if (order == null) {
        // No delivery yet: the live map still opens (rider position + the
        // pickup points of open requests), with the hint card on top.
        final here = _here;
        final pickups = [
          for (final o in riderCtrl.availableOrders)
            if (_latLng(o['pickup_lat'], o['pickup_lng']) != null) _latLng(o['pickup_lat'], o['pickup_lng'])!,
        ];
        return Stack(children: [
          FlutterMap(
            options: MapOptions(
              initialCenter: here ?? (pickups.isNotEmpty ? pickups.first : const LatLng(30.3753, 69.3451)),
              initialZoom: (here != null || pickups.isNotEmpty) ? 14.0 : 5.0,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.tezrider.app',
              ),
              MarkerLayer(markers: [
                if (here != null)
                  Marker(
                    point: here, width: 60, height: 60,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white, shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.20), blurRadius: 12)],
                      ),
                      child: const Center(child: Icon(Icons.motorcycle_rounded, color: AppColors.primary, size: 30)),
                    ),
                  ),
                for (final p in pickups)
                  Marker(point: p, width: 40, height: 40,
                      child: const Icon(Icons.storefront_rounded, color: AppColors.accent, size: 32)),
              ]),
            ],
          ),
          PositionedDirectional(
            bottom: 0, start: 0, end: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
                boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 24, offset: Offset(0, -6))],
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('No Active Delivery'.tr,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                const SizedBox(height: 6),
                Text('Accept an order to see the route on the map.'.tr,
                    textAlign: TextAlign.center, style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => setState(() => _tab = 0),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary, foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), elevation: 0),
                    child: Text('Find Orders'.tr, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ]),
            ),
          ),
        ]);
      }

      final isErrand = order['type'] == 'errand';
      final PersonalErrand? activeErrand =
          isErrand ? PersonalErrand.fromJson(order) : null;
      final here = _here;
      final pickupPoint = _latLng(order['pickup_lat'], order['pickup_lng']);

      return Stack(children: [
        FlutterMap(
          options: MapOptions(
            initialCenter: activeErrand != null
                ? LatLng(activeErrand.pickupLat, activeErrand.pickupLng)
                : (here ?? pickupPoint ?? const LatLng(30.3753, 69.3451)),
            initialZoom: (activeErrand != null || here != null || pickupPoint != null) ? 14.0 : 5.0,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.tezrider.app',
            ),
            if (activeErrand != null)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: [
                      LatLng(activeErrand.pickupLat, activeErrand.pickupLng),
                      if (activeErrand.hasExtraStop)
                        LatLng(activeErrand.stopLat!, activeErrand.stopLng!),
                      LatLng(activeErrand.dropoffLat, activeErrand.dropoffLng),
                    ],
                    color: const Color(0xFF0F766E),
                    strokeWidth: 4,
                  ),
                ],
              ),
            MarkerLayer(markers: [
              if (here != null)
              Marker(
                point: here, width: 60, height: 60,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white, shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.20), blurRadius: 12)],
                  ),
                  child: const Center(child: Icon(Icons.motorcycle_rounded, color: AppColors.primary, size: 30)),
                ),
              ),
              if (order['type'] == 'order' && _latLng(order['pickup_lat'], order['pickup_lng']) != null)
                Marker(
                  point: _latLng(order['pickup_lat'], order['pickup_lng'])!,
                  width: 40,
                  height: 40,
                  child: const Icon(Icons.storefront_rounded, color: AppColors.accent, size: 32),
                ),
              // The rider's other deliveries in progress (tap the list below to switch).
              if (order['type'] == 'order')
                for (final other in riderCtrl.activeDeliveries)
                  if (other['id'].toString() != order['id'].toString() &&
                      _latLng(other['delivery_lat'], other['delivery_lng']) != null)
                    Marker(
                      point: _latLng(other['delivery_lat'], other['delivery_lng'])!,
                      width: 34,
                      height: 34,
                      child: GestureDetector(
                        onTap: () => riderCtrl.switchToDelivery(other),
                        child: Icon(Icons.flag_rounded, color: AppColors.textSecondary.withValues(alpha: 0.85), size: 26),
                      ),
                    ),
              if (order['type'] == 'order' && _latLng(order['delivery_lat'], order['delivery_lng']) != null)
                Marker(
                  point: _latLng(order['delivery_lat'], order['delivery_lng'])!,
                  width: 40,
                  height: 40,
                  child: const Icon(Icons.flag_rounded, color: AppColors.error, size: 30),
                ),
              if (activeErrand != null) ...[
                Marker(
                  point: LatLng(activeErrand.pickupLat, activeErrand.pickupLng),
                  width: 40,
                  height: 40,
                  child: const Icon(Icons.radio_button_checked,
                      color: AppColors.primary, size: 30),
                ),
                if (activeErrand.hasExtraStop)
                  Marker(
                    point: LatLng(activeErrand.stopLat!, activeErrand.stopLng!),
                    width: 40,
                    height: 40,
                    child: const Icon(Icons.add_location_alt_rounded,
                        color: Color(0xFFD97706), size: 32),
                  ),
                Marker(
                  point: LatLng(activeErrand.dropoffLat, activeErrand.dropoffLng),
                  width: 40,
                  height: 40,
                  child: const Icon(Icons.flag_rounded,
                      color: AppColors.error, size: 30),
                ),
              ],
            ]),
          ],
        ),

        PositionedDirectional(
          top: 50, start: 20,
          child: GestureDetector(
            onTap: () => setState(() => _tab = 0),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white, shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 12)],
              ),
              child: const Icon(Icons.arrow_back_rounded, color: AppColors.textPrimary, size: 20),
            ),
          ),
        ),

        PositionedDirectional(
          bottom: 0, start: 0, end: 0,
          child: Container(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
              boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 24, offset: Offset(0, -6))],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 36, height: 4,
                  decoration: BoxDecoration(color: AppColors.divider, borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 16),
              if (activeErrand != null)
                RiderActiveErrandSheet(
                  errand: activeErrand,
                  onAdvanceStep: () => _handleErrandStep(activeErrand),
                  onNavigate: () => _navigateTo(_errandBeforePickup(activeErrand)
                      ? LatLng(activeErrand.pickupLat, activeErrand.pickupLng)
                      : LatLng(activeErrand.dropoffLat, activeErrand.dropoffLng)),
                  onCall: () => _errandBeforePickup(activeErrand)
                      ? _call(activeErrand.pickupContactPhone ?? activeErrand.dropoffContactPhone, 'Contact')
                      : _call(activeErrand.dropoffContactPhone ?? activeErrand.pickupContactPhone, 'Receiver'),
                )
              else if (order['type'] == 'order') ...[
                if (riderCtrl.activeDeliveries.length > 1) _deliveriesInProgressRow(order),
                _activeOrderSheet(order),
              ]
              else ...[
              Row(children: [
                Container(
                  width: 46, height: 46,
                  decoration: BoxDecoration(color: AppColors.primarySurface, shape: BoxShape.circle),
                  child: const Icon(Icons.pin_drop_rounded, color: AppColors.primary, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    order['type'] == 'tailoring' ? 'Tailoring Pickup/Dropoff' : 'Delivering to',
                    style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                  ),
                  const SizedBox(height: 3),
                  Text(order['delivery_address'] ?? 'Customer Location',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.textPrimary),
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                ])),
              ]),
              if (order['type'] != 'tailoring') ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppColors.primarySurface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.fastfood_rounded, size: 16, color: AppColors.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          order['items_summary']?.toString().isNotEmpty == true
                              ? order['items_summary'].toString().replaceAll(', ', '\n')
                              : 'Check package: includes all ordered items & meal extras',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Row(children: [
                Expanded(child: OutlinedButton.icon(
                  onPressed: () async {
                    final phone = order['customer_phone'] ?? order['phone'];
                    if (phone != null && phone.toString().isNotEmpty) {
                      final uri = Uri.parse('tel:${phone.toString()}');
                      try { await launchUrl(uri); } catch (_) {}
                    } else {
                      Get.snackbar('Contact'.tr, 'Customer number not available.'.tr,
                          snackPosition: SnackPosition.BOTTOM,
                          backgroundColor: AppColors.bgSection,
                          colorText: AppColors.textPrimary,
                          margin: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                          borderRadius: 14);
                    }
                  },
                  icon: const Icon(Icons.call_rounded, size: 18),
                  label: Text('Call'.tr),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.success,
                    side: const BorderSide(color: AppColors.success),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                )),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: ElevatedButton(
                  onPressed: order['type'] == 'tailoring'
                      ? _markDelivered
                      : _showOtpSheet,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary, foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), elevation: 0,
                  ),
                  child: Text(
                    order['type'] == 'tailoring' ? 'Complete Step' : 'Take Delivery Photo & Verify',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                )),
              ]),
              ],
            ]),
          ),
        ),
      ]);
    });
  }

  static bool _errandBeforePickup(PersonalErrand e) =>
      e.status == ErrandStatuses.accepted || e.status == ErrandStatuses.onTheWayToPickup;

  static LatLng? _latLng(dynamic lat, dynamic lng) {
    final a = lat is num ? lat.toDouble() : double.tryParse(lat?.toString() ?? '');
    final b = lng is num ? lng.toDouble() : double.tryParse(lng?.toString() ?? '');
    if (a == null || b == null || (a == 0 && b == 0)) return null;
    return LatLng(a, b);
  }

  Future<void> _navigateTo(LatLng? target) async {
    if (target == null) {
      Get.snackbar('Location unavailable'.tr, 'This stop has no saved map location.'.tr);
      return;
    }
    final uri = Uri.parse(
        'https://www.google.com/maps/dir/?api=1&destination=${target.latitude},${target.longitude}&travelmode=driving');
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      Get.snackbar('Navigation'.tr, 'Could not open the maps app.'.tr);
    }
  }

  Future<void> _call(dynamic phone, String who) async {
    final p = phone?.toString() ?? '';
    if (p.isEmpty) {
      Get.snackbar('Contact'.tr, '$who phone number is not available.');
      return;
    }
    try {
      await launchUrl(Uri(scheme: 'tel', path: p));
    } catch (_) {}
  }

  Widget _activeOrderSheet(Map<String, dynamic> order) {
    final status = OrderStatus.normalize(order['order_status']);
    final beforePickup = status == OrderStatus.riderAssigned || status == OrderStatus.riderAtVendor;
    final pickup = _latLng(order['pickup_lat'], order['pickup_lng']);
    final drop = _latLng(order['delivery_lat'], order['delivery_lng']);
    final busy = riderCtrl.isUpdatingStage.value;

    Widget stop(IconData icon, Color color, String label, String title, String? sub) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 42, height: 42,
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: Icon(icon, color: color, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(color: AppColors.textSecondary, fontSize: 11.5)),
              const SizedBox(height: 2),
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.textPrimary)),
              if (sub != null && sub.isNotEmpty)
                Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
            ])),
          ],
        );

    final pendingAuto = riderCtrl.pendingAutoAssignment;
    final awaitingConfirm = pendingAuto != null && pendingAuto['order_id'].toString() == order['id'].toString();
    final arrivedAtCustomer = order['rider_arrived_customer_at'] != null;
    final distM = riderCtrl.distanceToCustomerM.value;
    final primaryLabel = awaitingConfirm
        ? 'Confirm Assignment'
        : status == OrderStatus.riderAssigned
            ? 'Reached Pickup Location'
            : status == OrderStatus.riderAtVendor
                ? 'Picked Up — Start Delivery'
                : !arrivedAtCustomer
                    ? (distM == null ? "I've Arrived at the Customer" : "I've Arrived (${distM.round()} m away)")
                    : 'Take Delivery Photo & Verify OTP';
    final VoidCallback? primaryAction = busy
        ? null
        : awaitingConfirm
            ? () => riderCtrl.confirmAutoAssignment(pendingAuto)
            : status == OrderStatus.riderAssigned
                ? riderCtrl.markArrivedAtVendor
                : status == OrderStatus.riderAtVendor
                    ? riderCtrl.confirmPickup
                    : !arrivedAtCustomer
                        ? riderCtrl.arriveAtCustomer
                        : _showOtpSheet;

    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: OrderStatus.color(status).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(OrderStatus.label(status),
              style: TextStyle(color: OrderStatus.color(status), fontWeight: FontWeight.w800, fontSize: 12)),
        ),
        const Spacer(),
        Text('Order #${order['id']}',
            style: const TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w700, fontSize: 12)),
      ]),
      const SizedBox(height: 14),
      if (beforePickup)
        stop(Icons.storefront_rounded, AppColors.accent, 'Pick up from',
            (order['pickup_name'] ?? 'Store').toString(), order['pickup_address']?.toString())
      else
        stop(Icons.location_on_rounded, AppColors.error, 'Deliver to',
            (order['customer_name'] ?? 'Customer').toString(), order['delivery_address']?.toString()),
      if ((order['items_summary'] ?? '').toString().isNotEmpty) ...[
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: AppColors.primarySurface, borderRadius: BorderRadius.circular(10)),
          child: Row(children: [
            const Icon(Icons.shopping_bag_rounded, size: 16, color: AppColors.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(order['items_summary'].toString().replaceAll(', ', '\n'),
                maxLines: 8, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary))),
          ]),
        ),
      ],
      if (order['type'] == 'order') ...[
        const SizedBox(height: 10),
        CashChangeBanner(order: order),
      ],
      const SizedBox(height: 14),
      Row(children: [
        Expanded(child: OutlinedButton.icon(
          onPressed: () => _navigateTo(beforePickup ? pickup : drop),
          icon: const Icon(Icons.navigation_rounded, size: 18),
          label: Text('Navigate'.tr),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.info,
            side: const BorderSide(color: AppColors.info),
            padding: const EdgeInsets.symmetric(vertical: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        )),
        const SizedBox(width: 10),
        Expanded(child: OutlinedButton.icon(
          onPressed: () => beforePickup
              ? _call(order['pickup_phone'], 'Store')
              : _call(order['customer_phone'] ?? order['recipient_phone'], 'Customer'),
          icon: const Icon(Icons.call_rounded, size: 18),
          label: Text(beforePickup ? 'Call Store' : 'Call Customer'),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.success,
            side: const BorderSide(color: AppColors.success),
            padding: const EdgeInsets.symmetric(vertical: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        )),
      ]),
      const SizedBox(height: 10),
      SizedBox(
        height: 52,
        child: ElevatedButton(
          onPressed: primaryAction,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary, foregroundColor: Colors.white, elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
              : Text(primaryLabel, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        ),
      ),
      if (beforePickup)
        TextButton(
          onPressed: busy ? null : () async {
            final ok = await Get.dialog<bool>(AlertDialog(
              title: Text('Release this delivery?'.tr),
              content: Text('The order will be offered to the next nearest rider.'.tr),
              actions: [
                TextButton(onPressed: () => Get.back(result: false), child: Text('Keep it'.tr)),
                TextButton(onPressed: () => Get.back(result: true),
                    child: Text('Release'.tr, style: TextStyle(color: AppColors.error))),
              ],
            ));
            if (ok == true) await riderCtrl.cancelCurrentAssignment(reason: 'Released by rider');
          },
          child: const Text("Can't make this pickup", style: TextStyle(color: AppColors.error, fontSize: 12.5)),
        ),
    ]);
  }

  Widget _miniMetricTile(String label, String value, Color valueColor) =>
      RiderMetricTile(label: label, value: value, valueColor: valueColor);

  Widget _profileTab() {
    final user  = _supabase.auth.currentUser;
    final email = user?.email ?? 'rider@tezrider.com';
    final initial = email.isNotEmpty ? email[0].toUpperCase() : 'R';

    return SafeArea(child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
      child: Column(children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: AppColors.gradientDark,
                begin: AlignmentDirectional.topStart, end: AlignmentDirectional.bottomEnd),
            borderRadius: BorderRadius.circular(28),
            boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.30), blurRadius: 20, offset: const Offset(0, 8))],
          ),
          child: Row(children: [
            Semantics(
              button: true,
              label: 'Rider photo. Open profile and verification'.tr,
              child: GestureDetector(
                onTap: _openVerification,
                child: Container(
                  width: 66, height: 66,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.15),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.25), width: 2),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Obx(() {
                    final shared = CurrentUserController.to.profileImage.value;
                    final photo = shared.isNotEmpty ? shared : (_riderPhoto ?? '');
                    return photo.isNotEmpty
                        ? AppNetworkImage(
                            key: ValueKey(photo),
                            imageUrl: photo,
                            width: 66,
                            height: 66,
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) => Center(child: Text(initial,
                                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white))),
                          )
                        : Center(child: Text(initial,
                            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)));
                  }),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text((_riderName ?? '').trim().isEmpty ? 'TezRider Partner' : _riderName!,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
              const SizedBox(height: 2),
              Text(_riderUserId != null ? 'Rider ID: TR-$_riderUserId' : email,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 12)),
              const SizedBox(height: 8),
              VerificationStatusBadge(status: _verification, onDark: true),
              const SizedBox(height: 8),
              Obx(() => Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: riderCtrl.isOnline.value
                      ? AppColors.success.withValues(alpha: 0.25)
                      : Colors.white.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 6, height: 6, decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: riderCtrl.isOnline.value ? AppColors.success : Colors.white70,
                  )),
                  const SizedBox(width: 6),
                  Text(riderCtrl.isOnline.value ? 'Online' : 'Offline',
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                ]),
              )),
            ])),
          ]),
        ),

        const SizedBox(height: 24),

        _profileSection('Rider Details', [
          _profileTile(Icons.verified_user_outlined, 'Profile & Verification Documents', AppColors.info, _openVerification),
          _profileTile(Icons.directions_bike_rounded, 'Vehicle Details', AppColors.primary, _openVerification),
          _profileTile(Icons.payments_rounded, 'Earnings & Cash Collection', AppColors.success, _showCodSettlementSheet),
          _profileTile(Icons.account_balance_rounded, 'Payout Account & Settlement', AppColors.primary, () {
            if (_riderUserId == null) {
              Get.snackbar('Please wait'.tr, 'Your rider profile is still loading.'.tr);
              return;
            }
            RiderPayoutSheet.show(_riderUserId);
          }),
          _profileTile(Icons.star_outline_rounded, 'Ratings & Reviews', AppColors.warning, _showRatingsSheet),
        ]),
        const SizedBox(height: 14),
        _profileSection('Support', [
          _profileTile(Icons.chat_bubble_outline_rounded, 'Inbox / Chat', AppColors.primary, () {
            Get.to(() => const ChatRoomsScreen());
          }),
          _profileTile(Icons.help_outline_rounded, 'Help & Support', AppColors.info, () {
            Get.to(() => const HelpCenterScreen());
          }),
          _profileTile(Icons.settings_outlined, 'Settings', AppColors.textHint, _showRiderSettingsSheet),
        ]),
        const SizedBox(height: 14),
        const BiometricSettingsCard(accent: AppColors.primary),

        const SizedBox(height: 24),

        SizedBox(
          width: double.infinity, height: 52,
          child: ElevatedButton.icon(
            onPressed: () => _confirmLogout(),
            icon: const Icon(Icons.logout_rounded, color: Colors.white, size: 20),
            label: Text('Log Out'.tr, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error, foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), elevation: 0),
          ),
        ),
      ]),
    ));
  }

  void _confirmLogout() {
    Get.dialog(Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 60, height: 60,
            decoration: BoxDecoration(color: AppColors.error.withValues(alpha: 0.10), shape: BoxShape.circle),
            child: const Icon(Icons.logout_rounded, color: AppColors.error, size: 28)),
          const SizedBox(height: 14),
          Text('Log Out?'.tr, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text('You will need to sign in again.'.tr, textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
          const SizedBox(height: 24),
          Row(children: [
            Expanded(child: OutlinedButton(
              onPressed: () => Get.back(),
              style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textSecondary, side: const BorderSide(color: AppColors.divider),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(vertical: 12)),
              child: Text('Cancel'.tr, style: TextStyle(fontWeight: FontWeight.w600)),
            )),
            const SizedBox(width: 12),
            Expanded(child: ElevatedButton(
              onPressed: () async {
                Get.back();
                await authController.logout(navigate: false);
                Get.offAll(() => const SplashScreen(showCyclist: false), transition: Transition.fadeIn);
              },
              style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.error, foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(vertical: 12), elevation: 0),
              child: Text('Log Out'.tr, style: TextStyle(fontWeight: FontWeight.w700)),
            )),
          ]),
        ]),
      ),
    ));
  }

  Widget _profileSection(String title, List<Widget> tiles) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsetsDirectional.only(start: 4, bottom: 10),
        child: Text(title.toUpperCase(),
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800,
                color: AppColors.textHint, letterSpacing: 1.2)),
      ),
      Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 10)]),
        child: Column(children: tiles),
      ),
    ]);
  }

  Widget _profileTile(IconData icon, String title, Color color, VoidCallback onTap) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: Container(width: 36, height: 36,
          decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(10)),
          child: Icon(icon, color: color, size: 18)),
      title: Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
      trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 13, color: AppColors.textHint),
      onTap: onTap,
    );
  }


  Future<void> _showRatingsSheet() async {
    double avgRating = 4.9;
    List<Map<String, dynamic>> reviews = [];
    try {
      final email = _supabase.auth.currentUser?.email;
      if (email != null) {
        final u = await _supabase.from('users').select('id').eq('email', email).maybeSingle();
        if (u != null) {
          final rows = await _supabase
              .from('reviews')
              .select('rating, comment, created_at')
              .eq('rider_id', u['id'])
              .order('created_at', ascending: false)
              .limit(20) as List;
          reviews = rows.cast<Map<String, dynamic>>();
          if (reviews.isNotEmpty) {
            final sum = reviews.fold<double>(0, (s, r) => s + ((r['rating'] as num?)?.toDouble() ?? 0));
            avgRating = sum / reviews.length;
          }
        }
      }
    } catch (_) {}

    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(22, 16, 22, 28),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text('Rider Ratings & Reviews'.tr,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.star_rounded, color: AppColors.warning, size: 16),
                      const SizedBox(width: 4),
                      Text(avgRating.toStringAsFixed(1),
                          style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (reviews.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text(
                    'Total Deliveries: ${riderCtrl.totalDeliveries.value} • No customer review comments yet.',
                    style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: reviews.length,
                  separatorBuilder: (_, __) => const Divider(height: 12),
                  itemBuilder: (_, i) {
                    final r = reviews[i];
                    final stars = (r['rating'] as num?)?.toInt() ?? 5;
                    final comment = (r['comment'] ?? '').toString().trim();
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: AppColors.warning.withValues(alpha: 0.14),
                        child: Text('$stars★',
                            style: const TextStyle(color: AppColors.warning, fontWeight: FontWeight.w800, fontSize: 13)),
                      ),
                      title: Text(comment.isEmpty ? 'Rated $stars stars' : comment,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showRiderSettingsSheet() async {
    final themeCtrl = Get.isRegistered<ThemeController>() ? Get.find<ThemeController>() : null;
    final langCtrl = Get.isRegistered<LanguageController>() ? Get.find<LanguageController>() : null;

    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(22, 16, 22, 28),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 16),
            Text('Rider Settings'.tr,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
            const SizedBox(height: 12),
            Obx(() => SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Available for Deliveries'.tr, style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(riderCtrl.isOnline.value ? 'Online — receiving auto-assigned orders' : 'Offline'),
                  activeTrackColor: AppColors.primary,
                  value: riderCtrl.isOnline.value,
                  onChanged: riderCtrl.setOnlineStatus,
                )),
            if (themeCtrl != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.brightness_6_rounded, color: AppColors.primary),
                title: Text('Toggle Dark / Light Theme'.tr, style: TextStyle(fontWeight: FontWeight.w600)),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  themeCtrl.setThemeMode(Get.isDarkMode ? ThemeMode.light : ThemeMode.dark);
                  Navigator.pop(ctx);
                },
              ),
            if (langCtrl != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.language_rounded, color: AppColors.info),
                title: Text('Switch Language (English / Urdu)'.tr, style: TextStyle(fontWeight: FontWeight.w600)),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () async {
                  await langCtrl.toggle();
                  if (ctx.mounted) Navigator.pop(ctx);
                },
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.person_outline_rounded, color: AppColors.success),
              title: Text('Edit Name & Phone Number'.tr, style: TextStyle(fontWeight: FontWeight.w600)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () {
                Navigator.pop(ctx);
                Get.to(() => const ProfileScreen());
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCodSettlementSheet() async {
    await riderCtrl.loadEarnings();
    if (!mounted) return;

    String pkr(double value) => 'PKR ${value.toStringAsFixed(0)}';

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(ctx).viewInsets.bottom,
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 28),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Earnings & Cash Collection'.tr,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'COD settlement summary calculated from your delivered orders.'.tr,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 16),
              Obx(() => Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: _miniMetricTile(
                        'COD Orders',
                        '${riderCtrl.codOrders.value}',
                        AppColors.textPrimary,
                      )),
                      const SizedBox(width: 8),
                      Expanded(child: _miniMetricTile(
                        'Cash Collected',
                        pkr(riderCtrl.codCashCollected.value),
                        AppColors.textPrimary,
                      )),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: _miniMetricTile(
                        'Your Earnings',
                        pkr(riderCtrl.codRiderEarnings.value),
                        AppColors.success,
                      )),
                      const SizedBox(width: 8),
                      Expanded(child: _miniMetricTile(
                        'Payable to Tez Rider',
                        pkr(riderCtrl.codPayableToCompany.value),
                        AppColors.error,
                      )),
                    ],
                  ),
                ],
              ),
              ),
              const SizedBox(height: 14),
              Text(
                'Customers pay the full order amount in cash. Your delivery earning is retained; the remaining collected amount is settled with Tez Rider according to the COD settlement record.'.tr,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 11.5,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    'Close'.tr,
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

