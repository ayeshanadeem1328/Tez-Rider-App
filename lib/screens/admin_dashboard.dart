import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../controllers/admin_controller.dart';
import '../models/user_model.dart';
import '../models/personal_errand_model.dart';
import '../widgets/tab_entrance.dart';
import '../widgets/app_drawer.dart';
import '../widgets/cnic_review_sheet.dart';
import '../widgets/admin_users_tab.dart';
import 'package:intl/intl.dart';
import 'chat_screen.dart';
import '../theme/app_theme.dart';

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key});
  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  int _tab = 0;
  int _disputeView = 0;
  final AdminController adminCtrl = Get.put(AdminController());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted) {
          Get.snackbar(
            'Welcome back! 🛡️'.tr, 'Let\'s review operations.'.tr,
            duration: const Duration(seconds: 2),
            snackPosition: SnackPosition.TOP,
            backgroundColor: Colors.white,
            colorText: AppColors.textPrimary,
            margin: const EdgeInsets.all(16),
            borderRadius: 16,
            boxShadows: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.12), blurRadius: 16, offset: const Offset(0, 4))],
            icon: const Icon(Icons.admin_panel_settings_rounded, color: AppColors.primary),
          );
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgLight,
      drawer: const AppDrawer(),
      body: Obx(() {
        if (adminCtrl.isLoading.value) {
          return const Center(child: CircularProgressIndicator(color: AppColors.primary, strokeWidth: 2));
        }
        return IndexedStack(index: _tab, children: TabEntrance.wrapAll(_tab, [
          _overviewTab(),
          _ridersTab(),
          _vendorsTab(),
          _disputesTab(),
          const AdminUsersTab(),
        ]));
      }),
      bottomNavigationBar: _buildBottomNav(),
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
            _navItem(0, Icons.analytics_rounded,      Icons.analytics_outlined,       'Overview'),
            _navItem(1, Icons.delivery_dining_rounded, Icons.delivery_dining_outlined, 'Riders'),
            _navItem(2, Icons.storefront_rounded,     Icons.storefront_outlined,      'Vendors'),
            _navItem(3, Icons.report_problem_rounded, Icons.report_problem_outlined,  'Disputes'),
            _navItem(4, Icons.people_alt_rounded,     Icons.people_alt_outlined,      'Users'),
          ]),
        ),
      ),
    );
  }

  Widget _navItem(int index, IconData activeIcon, IconData defaultIcon, String label) {
    final isSel = _tab == index;
    return GestureDetector(
      onTap: () => setState(() => _tab = index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 280),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: isSel ? AppColors.primarySurface : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(children: [
          Icon(isSel ? activeIcon : defaultIcon,
              color: isSel ? AppColors.primary : AppColors.textHint, size: 22),
          if (isSel) ...[
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700, fontSize: 11)),
          ],
        ]),
      ),
    );
  }

  Widget _overviewTab() {
    return CustomScrollView(slivers: [
      SliverAppBar(
        backgroundColor: AppColors.bgLight,
        elevation: 0, floating: true, snap: true,
        leading: Builder(builder: (ctx) => GestureDetector(
          onTap: () => Scaffold.of(ctx).openDrawer(),
          child: Container(
            margin: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 8)]),
            child: const Icon(Icons.menu_rounded, color: AppColors.textPrimary, size: 20),
          ),
        )),
        title: Text('Admin Panel'.tr,
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: AppColors.textPrimary)),
      ),

      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
        sliver: SliverList(delegate: SliverChildListDelegate([
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: AppColors.gradientDark,
                  begin: AlignmentDirectional.topStart, end: AlignmentDirectional.bottomEnd),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.32), blurRadius: 20, offset: const Offset(0, 8))],
            ),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Operations Control'.tr, style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 13)),
                const SizedBox(height: 4),
                Text('TezRider Admin'.tr, style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
                const SizedBox(height: 14),
                Obx(() {
                  final live = adminCtrl.orders.where((o) =>
                    o.orderStatus != 'delivered' && o.orderStatus != 'cancelled').length;
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.success.withValues(alpha: 0.20),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text('$live active orders right now',
                        style: const TextStyle(color: AppColors.success, fontSize: 12, fontWeight: FontWeight.w700)),
                  );
                }),
              ])),
              Container(
                width: 56, height: 56,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), shape: BoxShape.circle),
                child: const Icon(Icons.shield_rounded, color: Colors.white, size: 28),
              ),
            ]),
          ),

          const SizedBox(height: 20),

          Obx(() {
            final activeRiders = adminCtrl.riders.where((r) => r.verificationStatus == 'approved').length;
            final liveOrders   = adminCtrl.orders.where((o) =>
                o.orderStatus != 'delivered' && o.orderStatus != 'cancelled').length;
            final liveErrands  = adminCtrl.errands.where((e) => e.isLive).length;
            final openDisputes = adminCtrl.disputes.where((d) => d['status'] != 'Resolved').length;

            return GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1.12,
              children: [
                _statCard('Total Orders',  '${adminCtrl.orders.length}', Icons.receipt_long_rounded,     AppColors.primary),
                _statCard('Live Orders',   '$liveOrders',                Icons.local_shipping_rounded,   AppColors.info),
                _statCard('Active Riders', '$activeRiders',              Icons.moped_rounded,             AppColors.success),
                _statCard('Open Disputes', '$openDisputes',              Icons.warning_amber_rounded,     AppColors.error),
                _statCard('Errands (All)', '${adminCtrl.errands.length}', Icons.two_wheeler_rounded,     const Color(0xFF0F766E)),
                _statCard('Live Errands',  '$liveErrands',               Icons.track_changes_rounded,     AppColors.catTailoring),
              ],
            );
          }),

          const SizedBox(height: 24),

          Padding(
            padding: EdgeInsets.only(bottom: 14),
            child: Text('Awaiting Approval'.tr,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
          ),

          Obx(() {
            final pendingRiders  = adminCtrl.riders.where((r) => r.verificationStatus == 'pending').toList();
            final pendingVendors = adminCtrl.vendors.where((v) => v.verificationStatus == 'pending').toList();

            if (pendingRiders.isEmpty && pendingVendors.isEmpty) {
              return Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 8)]),
                child: Row(children: [
                  Container(width: 44, height: 44,
                      decoration: BoxDecoration(color: AppColors.success.withValues(alpha: 0.10), shape: BoxShape.circle),
                      child: const Icon(Icons.check_circle_rounded, color: AppColors.success, size: 22)),
                  const SizedBox(width: 14),
                  Text('No pending approvals'.tr, style: TextStyle(color: AppColors.textSecondary, fontSize: 14, fontWeight: FontWeight.w500)),
                ]),
              );
            }

            return Column(children: [
              ...pendingRiders.map((r)  => _pendingCard(r, 'Rider')),
              ...pendingVendors.map((v) => _pendingCard(v, 'Vendor')),
            ]);
          }),

          const SizedBox(height: 20),

          Obx(() {
            if (adminCtrl.errands.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text('Recent Personal Errands'.tr,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                ),
                ...adminCtrl.errands.take(6).map((e) => Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          Text(ErrandCategories.emoji(e.category), style: const TextStyle(fontSize: 20)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('#${e.id} · ${e.title}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                                Text('${e.category} · Fare PKR ${e.deliveryCharge.toStringAsFixed(0)} · Comm PKR ${e.companyCommission.toStringAsFixed(0)}',
                                    style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: ErrandStatuses.statusColor(e.status).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              ErrandStatuses.label(e.status),
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: ErrandStatuses.statusColor(e.status),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )),
              ],
            );
          }),
        ])),
      ),
    ]);
  }

  Widget _statCard(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
        Container(width: 40, height: 40,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: color, size: 20)),
        const SizedBox(height: 12),
        Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: AppColors.textPrimary)),
        Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
      ]),
    );
  }

  Widget _pendingCard(UserModel item, String type) {
    final isRider  = type == 'Rider';
    final color    = isRider ? AppColors.primary : AppColors.catFood;
    final icon     = isRider ? Icons.two_wheeler_rounded : Icons.storefront_rounded;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.30), width: 1.5),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 8)],
      ),
      child: Row(children: [
        Container(width: 44, height: 44,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.10), shape: BoxShape.circle),
            child: Icon(icon, color: color, size: 20)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(item.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.textPrimary)),
          Text('New $type · ${item.email}',
              style: const TextStyle(color: AppColors.textSecondary, fontSize: 11),
              maxLines: 1, overflow: TextOverflow.ellipsis),
          if (item.cnic != null && item.cnic!.isNotEmpty)
            Text('CNIC: ${item.cnic}',
                style: const TextStyle(color: AppColors.textSecondary, fontSize: 11, fontWeight: FontWeight.w600)),
        ])),
        const SizedBox(width: 8),
        if (isRider)
          _actionBtn('Review CNIC', AppColors.primary, () => CnicReviewSheet.show(item))
        else ...[
          _actionBtn('Approve', AppColors.success, () => adminCtrl.updateStatus('users', item.id, 'approved')),
          const SizedBox(width: 6),
          _actionBtn('Reject', AppColors.error, () => adminCtrl.updateStatus('users', item.id, 'rejected')),
        ],
      ]),
    );
  }

  Widget _ridersTab() {
    return CustomScrollView(slivers: [
      _tabSliverAppBar('Riders Management', Icons.moped_rounded),
      Obx(() => adminCtrl.riders.isEmpty
          ? SliverFillRemaining(child: _emptyState('No riders found.', Icons.delivery_dining_outlined))
          : SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
              sliver: SliverList(delegate: SliverChildBuilderDelegate(
                (_, i) => _userCard(adminCtrl.riders[i], isRider: true),
                childCount: adminCtrl.riders.length,
              )),
            )),
    ]);
  }

  Widget _vendorsTab() {
    return CustomScrollView(slivers: [
      _tabSliverAppBar('Vendor Partners', Icons.storefront_rounded),
      Obx(() => adminCtrl.vendors.isEmpty
          ? SliverFillRemaining(child: _emptyState('No vendors found.', Icons.store_outlined))
          : SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
              sliver: SliverList(delegate: SliverChildBuilderDelegate(
                (_, i) => _userCard(adminCtrl.vendors[i], isRider: false),
                childCount: adminCtrl.vendors.length,
              )),
            )),
    ]);
  }

  Widget _userCard(UserModel item, {required bool isRider}) {
    final statusColor = _statusColor(item.verificationStatus);
    final color = isRider ? AppColors.primary : AppColors.catFood;
    final icon  = isRider ? Icons.two_wheeler_rounded : Icons.storefront_rounded;

    return GestureDetector(
      onTap: isRider ? () => CnicReviewSheet.show(item) : null,
      child: Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 10)],
      ),
      child: Row(children: [
        Container(width: 44, height: 44,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.10), shape: BoxShape.circle),
            child: Icon(icon, color: color, size: 20)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(item.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.textPrimary)),
            if (item.verificationStatus == 'approved') ...[
              const SizedBox(width: 4),
              const Icon(Icons.verified_rounded, size: 14, color: AppColors.info),
            ],
          ]),
          Text(item.email, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
              maxLines: 1, overflow: TextOverflow.ellipsis),
        ])),
        _statusBadge(item.verificationStatus, statusColor),
      ]),
    ));
  }

  Widget _disputesTab() {
    return CustomScrollView(slivers: [
      _tabSliverAppBar('Dispute Resolution', Icons.report_problem_rounded),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Obx(() {
            final open = adminCtrl.disputes.where((d) => d['status'] != 'Resolved').length;
            final done = adminCtrl.disputes.length - open;
            return Row(children: [
              Expanded(child: _disputeToggle('Open ($open)', 0)),
              const SizedBox(width: 10),
              Expanded(child: _disputeToggle('History ($done)', 1)),
            ]);
          }),
        ),
      ),
      Obx(() {
        final wantOpen = _disputeView == 0;
        final list = adminCtrl.disputes
            .where((d) => (d['status'] != 'Resolved') == wantOpen)
            .toList();
        if (list.isEmpty) {
          return SliverFillRemaining(
            hasScrollBody: false,
            child: _emptyState(
              wantOpen ? 'No open disputes.' : 'No resolved disputes yet.',
              wantOpen ? Icons.check_circle_outline_rounded : Icons.history_rounded,
            ),
          );
        }
        return SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
          sliver: SliverList(delegate: SliverChildBuilderDelegate(
            (_, i) => _disputeCard(list[i]),
            childCount: list.length,
          )),
        );
      }),
    ]);
  }

  Widget _disputeToggle(String label, int idx) {
    final sel = _disputeView == idx;
    return GestureDetector(
      onTap: () => setState(() => _disputeView = idx),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: sel ? AppColors.primary : Colors.white,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(label,
            style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 12,
                color: sel ? Colors.white : AppColors.textPrimary)),
      ),
    );
  }

  String _fmtDate(dynamic iso) {
    final dt = DateTime.tryParse(iso?.toString() ?? '');
    if (dt == null) return '—';
    return DateFormat('d MMM y, h:mm a').format(dt.toLocal());
  }

  Widget _disputeCard(Map<String, dynamic> d) {
    final resolved = d['status'] == 'Resolved';
    final statusColor = resolved ? AppColors.success : AppColors.error;
    final raiser = adminCtrl.allUsers
        .firstWhereOrNull((u) => u.id == d['raised_by_id']?.toString());
    final who = raiser != null
        ? '${d['by'] ?? 'User'} · ${raiser.name}'
        : (d['by'] ?? 'Unknown').toString();
    final desc = (d['description'] ?? '').toString().trim();
    final note = (d['resolution_note'] ?? '').toString().trim();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: resolved ? null : Border.all(color: AppColors.error.withValues(alpha: 0.20), width: 1),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 10)],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 40, height: 40,
              decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(12)),
              child: Icon(resolved ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
                  color: statusColor, size: 20)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d['type'] ?? 'Dispute',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.textPrimary)),
            Text('Raised by $who',
                style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
          ])),
          _statusBadge(resolved ? 'Resolved' : 'Open', statusColor),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          const Icon(Icons.schedule_rounded, size: 14, color: AppColors.textSecondary),
          const SizedBox(width: 6),
          Text('Raised ${_fmtDate(d['created_at'])}',
              style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
        ]),
        if (resolved && d['resolved_at'] != null) ...[
          const SizedBox(height: 4),
          Row(children: [
            const Icon(Icons.task_alt_rounded, size: 14, color: AppColors.success),
            const SizedBox(width: 6),
            Text('Resolved ${_fmtDate(d['resolved_at'])}',
                style: const TextStyle(fontSize: 11, color: AppColors.success)),
          ]),
        ],
        if (desc.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(desc, style: const TextStyle(fontSize: 12, height: 1.4)),
        ],
        if (note.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Admin note: $note',
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.4)),
        ],
        const SizedBox(height: 14),
        const Divider(color: AppColors.divider, height: 1),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: _actionBtn(resolved ? 'View Chat History' : 'Open Chat', AppColors.info, () {
            final room = d['room_id'];
            if (room == null) {
              Get.snackbar('No chat'.tr, 'This dispute has no chat room linked.'.tr);
              return;
            }
            Get.to(() => ChatScreen(
                  roomId: room is int ? room : int.parse(room.toString()),
                  title: 'Dispute: ${d['type'] ?? ''}',
                  readOnly: resolved,
                ));
          })),
          if (!resolved) ...[
            const SizedBox(width: 10),
            Expanded(flex: 2, child: _actionBtn('Mark Resolved', AppColors.success, () => _confirmResolve(d))),
          ],
        ]),
      ]),
    );
  }

  Future<void> _confirmResolve(Map<String, dynamic> d) async {
    final noteCtrl = TextEditingController();
    final ok = await Get.dialog<bool>(AlertDialog(
      title: Text('Resolve dispute?'.tr),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('It will move to History. The chat stays available to read.'.tr,
            style: TextStyle(fontSize: 13)),
        const SizedBox(height: 12),
        TextField(
          controller: noteCtrl,
          maxLines: 2,
          decoration: InputDecoration(
              hintText: 'Resolution note (optional, sent to the user)'.tr,
              border: OutlineInputBorder()),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Get.back(result: false), child: Text('Cancel'.tr)),
        ElevatedButton(onPressed: () => Get.back(result: true), child: Text('Resolve'.tr)),
      ],
    ));
    if (ok != true) return;
    final done = await adminCtrl.resolveDispute(d, note: noteCtrl.text);
    if (done) {
      Get.snackbar('Dispute Resolved'.tr, 'Moved to History.'.tr,
          snackPosition: SnackPosition.BOTTOM, backgroundColor: AppColors.success,
          colorText: Colors.white, margin: const EdgeInsets.fromLTRB(16, 0, 16, 20), borderRadius: 14,
          icon: const Icon(Icons.check_circle_rounded, color: Colors.white));
    }
  }

  SliverAppBar _tabSliverAppBar(String title, IconData icon) {
    return SliverAppBar(
      backgroundColor: AppColors.bgLight,
      elevation: 0, floating: true, snap: true,
      automaticallyImplyLeading: false,
      title: Row(children: [
        Icon(icon, color: AppColors.primary, size: 22),
        const SizedBox(width: 10),
        Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: AppColors.textPrimary)),
      ]),
    );
  }

  Widget _statusBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Text(text.toUpperCase(), style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w800)),
    );
  }

  Color _statusColor(String s) {
    switch (s) {
      case 'approved': return AppColors.success;
      case 'pending':  return AppColors.warning;
      case 'rejected': return AppColors.error;
      default:         return AppColors.textHint;
    }
  }

  Widget _actionBtn(String label, Color color, VoidCallback onTap) {
    return SizedBox(
      height: 38,
      child: ElevatedButton(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: color.withValues(alpha: 0.10),
          foregroundColor: color,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          minimumSize: Size.zero,
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
        child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)),
      ),
    );
  }

  Widget _emptyState(String msg, IconData icon) {
    return Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Container(width: 80, height: 80,
          decoration: BoxDecoration(color: AppColors.primarySurface, shape: BoxShape.circle),
          child: Icon(icon, color: AppColors.primary, size: 38)),
      const SizedBox(height: 16),
      Text(msg, style: const TextStyle(color: AppColors.textSecondary, fontSize: 14)),
    ]));
  }
}