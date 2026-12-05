import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../controllers/admin_controller.dart';
import '../models/user_model.dart';
import '../theme/app_theme.dart';

class AdminUsersTab extends StatefulWidget {
  const AdminUsersTab({super.key});

  @override
  State<AdminUsersTab> createState() => _AdminUsersTabState();
}

class _AdminUsersTabState extends State<AdminUsersTab> {
  final AdminController ctrl = Get.find<AdminController>();
  final _search = TextEditingController();
  String _filter = 'all';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<UserModel> _visible() {
    final q = _search.text.trim().toLowerCase();
    return ctrl.allUsers.where((u) {
      if (u.role == 'admin') return false;
      final okFilter = switch (_filter) {
        'blocked' => u.isBlocked,
        'all' => true,
        _ => u.role == _filter,
      };
      if (!okFilter) return false;
      if (q.isEmpty) return true;
      return u.name.toLowerCase().contains(q) ||
          u.email.toLowerCase().contains(q) ||
          (u.phone ?? '').contains(q);
    }).toList();
  }

  int _count(String f) => ctrl.allUsers.where((u) {
        if (u.role == 'admin') return false;
        return switch (f) {
          'blocked' => u.isBlocked,
          'all' => true,
          _ => u.role == f,
        };
      }).length;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(children: [
            Icon(Icons.people_alt_rounded, color: AppColors.primary),
            SizedBox(width: 10),
            Text('Users'.tr,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search name, email or phone'.tr,
              prefixIcon: const Icon(Icons.search_rounded),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(vertical: 0),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none),
            ),
          ),
        ),
        SizedBox(
          height: 52,
          child: Obx(() => ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                children: [
                  _chip('all', 'All'),
                  _chip('customer', 'Customers'),
                  _chip('rider', 'Riders'),
                  _chip('vendor', 'Vendors'),
                  _chip('blocked', 'Blocked'),
                ],
              )),
        ),
        Expanded(
          child: Obx(() {
            final list = _visible();
            if (list.isEmpty) {
              return Center(
                  child: Text('No users found.'.tr,
                      style: TextStyle(color: AppColors.textSecondary)));
            }
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
              itemCount: list.length,
              itemBuilder: (_, i) => _card(list[i]),
            );
          }),
        ),
      ]),
    );
  }

  Widget _chip(String key, String label) {
    final sel = _filter == key;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ChoiceChip(
        label: Text('$label (${_count(key)})',
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: sel ? Colors.white : AppColors.textPrimary)),
        selected: sel,
        selectedColor: key == 'blocked' ? AppColors.error : AppColors.primary,
        backgroundColor: Colors.white,
        showCheckmark: false,
        onSelected: (_) => setState(() => _filter = key),
      ),
    );
  }

  IconData _roleIcon(String r) => r == 'rider'
      ? Icons.two_wheeler_rounded
      : r == 'vendor'
          ? Icons.storefront_rounded
          : Icons.person_rounded;

  Widget _card(UserModel u) {
    final blocked = u.isBlocked;
    final (label, color) = blocked
        ? ('BLOCKED', AppColors.error)
        : u.verificationStatus == 'approved'
            ? ('ACTIVE', AppColors.success)
            : u.verificationStatus == 'rejected'
                ? ('REJECTED', AppColors.error)
                : ('PENDING', AppColors.warning);
    return GestureDetector(
      onTap: () => UserManageSheet.show(u),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 10)],
        ),
        child: Row(children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: AppColors.primarySurface,
            child: Icon(_roleIcon(u.role), color: AppColors.primary, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(u.name,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              Text('${u.role[0].toUpperCase()}${u.role.substring(1)} · ${u.email}',
                  style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20)),
            child: Text(label,
                style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w800)),
          ),
        ]),
      ),
    );
  }
}

class UserManageSheet extends StatefulWidget {
  final UserModel user;
  const UserManageSheet({super.key, required this.user});

  static Future<void> show(UserModel u) => Get.bottomSheet(
        UserManageSheet(user: u),
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
      );

  @override
  State<UserManageSheet> createState() => _UserManageSheetState();
}

class _UserManageSheetState extends State<UserManageSheet> {
  final ctrl = Get.find<AdminController>();
  final _reason = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    ctrl.lastError.value = null;
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _run(UserModel u, bool block) async {
    setState(() => _busy = true);
    final ok = await ctrl.setBlocked(u, blocked: block, reason: _reason.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      Get.back();
      Get.snackbar(block ? 'User blocked' : 'User unblocked',
          block ? '${u.name} can no longer use TezRider.' : '${u.name} can use TezRider again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = ctrl.allUsers.firstWhereOrNull((x) => x.id == widget.user.id) ?? widget.user;
    final isAdmin = u.role == 'admin';

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(
          20, 14, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(
            child: Container(
              width: 40, height: 4,
              decoration: BoxDecoration(
                  color: Colors.black12, borderRadius: BorderRadius.circular(4)),
            ),
          ),
          const SizedBox(height: 16),
          Text(u.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text(u.role.toUpperCase(),
              style: const TextStyle(fontSize: 11, color: AppColors.textSecondary, letterSpacing: 0.5)),
          const SizedBox(height: 12),
          _row(Icons.email_outlined, u.email),
          if ((u.phone ?? '').isNotEmpty) _row(Icons.phone_outlined, u.phone!),
          _row(Icons.verified_user_outlined, 'Verification: ${u.verificationStatus}'),
          const SizedBox(height: 12),
          if (u.isBlocked) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12)),
              child: Text(
                  'This account is blocked.${(u.blockedReason ?? '').isNotEmpty ? '\nReason: ${u.blockedReason}' : ''}',
                  style: const TextStyle(fontSize: 12, height: 1.4)),
            ),
            const SizedBox(height: 14),
            _error(),
            SizedBox(
              width: double.infinity, height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.success, foregroundColor: Colors.white),
                onPressed: _busy ? null : () => _run(u, false),
                child: _busy ? _spin() : Text('Unblock user'.tr),
              ),
            ),
          ] else if (isAdmin) ...[
            Text('Admin accounts cannot be blocked.'.tr,
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ] else ...[
            TextField(
              controller: _reason,
              maxLines: 2,
              decoration: InputDecoration(
                hintText: 'Reason for blocking (shown to the user)'.tr,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 10),
            _error(),
            SizedBox(
              width: double.infinity, height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.error, foregroundColor: Colors.white),
                onPressed: _busy ? null : () => _run(u, true),
                child: _busy ? _spin() : Text('Block user'.tr),
              ),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _error() => Obx(() => ctrl.lastError.value == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(ctrl.lastError.value!,
              style: const TextStyle(color: AppColors.error, fontSize: 12)),
        ));

  Widget _spin() => const SizedBox(
      width: 18, height: 18,
      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2));

  Widget _row(IconData i, String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          Icon(i, size: 16, color: AppColors.textSecondary),
          const SizedBox(width: 8),
          Expanded(child: Text(t, style: const TextStyle(fontSize: 13))),
        ]),
      );
}