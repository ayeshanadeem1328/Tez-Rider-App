import '../rider/rider_payout_sheet.dart';
import '../auth/biometric_settings_card.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../controllers/current_user_controller.dart';
import '../../screens/account_verification_screen.dart';
import '../../screens/chat_rooms_screen.dart';
import '../../screens/customer/help_center_screen.dart';
import '../../screens/vendor/vendor_account_screen.dart';
import '../../screens/vendor/vendor_addons_screen.dart';
import '../../screens/vendor/vendor_earnings_screen.dart';
import '../../screens/vendor/vendor_reviews_screen.dart';
import '../../screens/vendor/vendor_store_settings_screen.dart';
import '../../services/verification_service.dart';
import '../../theme/app_theme.dart';
import '../app_network_image.dart';
import '../profile/profile_widgets.dart';
import '../engaging_ui.dart';
import '../vendor_store_status.dart';

class VendorProfileTab extends StatelessWidget {
  final String storeName;
  final String email;
  final ValueChanged<String> onStoreNameUpdated;
  final VoidCallback onConfirmLogout;

  const VendorProfileTab({
    super.key,
    required this.storeName,
    required this.email,
    required this.onStoreNameUpdated,
    required this.onConfirmLogout,
  });

  @override
  Widget build(BuildContext context) {
    final initial = email.isNotEmpty ? email[0].toUpperCase() : 'V';

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFF144819),
                    Color(0xFF1B5E20),
                    Color(0xFF2E7D32),
                  ],
                  begin: AlignmentDirectional.topStart,
                  end: AlignmentDirectional.bottomEnd,
                ),
                borderRadius: BorderRadius.circular(26),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primaryDark.withValues(alpha: 0.25),
                    blurRadius: 22,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: _VendorHeader(storeName: storeName, email: email, initial: initial),
            ),
            const SizedBox(height: 20),
            const VendorStoreStatusCard(),
            const SizedBox(height: 16),
            _profileSection('Store Management', [
              _profileTile(
                Icons.verified_user_outlined,
                'Owner Profile & Verification',
                AppColors.info,
                () => Get.to(() => const AccountVerificationScreen()),
              ),
              _profileTile(
                Icons.account_balance_wallet_outlined,
                'Payout Account',
                AppColors.success,
                () {
                  final id = CurrentUserController.to.appUserId.value;
                  if (id != null) RiderPayoutSheet.show(id, forVendor: true);
                },
              ),
              _profileTile(
                Icons.store_rounded,
                'Store Settings',
                AppColors.primary,
                () async {
                  final r = await Get.to(
                    () => const VendorStoreSettingsScreen(),
                  );
                  if (r is String) onStoreNameUpdated(r);
                },
              ),
              _profileTile(
                Icons.add_circle_outline_rounded,
                'Add-ons & Suggestions',
                AppColors.catGrocery,
                () => Get.to(() => const VendorAddonsScreen()),
              ),
              _profileTile(
                Icons.payments_rounded,
                'Payment & Earnings',
                AppColors.success,
                () => Get.to(() => const VendorEarningsScreen()),
              ),
              _profileTile(
                Icons.star_rounded,
                'Reviews & Ratings',
                AppColors.warning,
                () => Get.to(() => const VendorReviewsScreen()),
              ),
            ]),
            const SizedBox(height: 14),
            _profileSection('Support & Security', [
              _profileTile(
                Icons.chat_bubble_rounded,
                'Inbox / Chat',
                AppColors.pastelLavenderInk,
                () => Get.to(() => const ChatRoomsScreen()),
              ),
              _profileTile(
                Icons.help_outline_rounded,
                'Help Center',
                AppColors.info,
                () => Get.to(() => const HelpCenterScreen()),
              ),
              _profileTile(
                Icons.settings_rounded,
                'Account Settings',
                AppColors.textSecondary,
                () => Get.to(() => const VendorAccountScreen()),
              ),
            ]),
            const SizedBox(height: 14),
            const BiometricSettingsCard(accent: AppColors.primary),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton.icon(
                onPressed: onConfirmLogout,
                icon: const Icon(
                  Icons.logout_rounded,
                  color: Colors.white,
                  size: 20,
                ),
                label: Text(
                  'Sign Out'.tr,
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.error,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  elevation: 0,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _profileSection(String title, List<Widget> tiles) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, bottom: 10),
          child: Text(
            title.toUpperCase(),
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: AppColors.textHint,
              letterSpacing: 1.2,
            ),
          ),
        ),
        PortalSurfaceCard(
          padding: EdgeInsets.zero,
          radius: 20,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Column(children: tiles),
          ),
        ),
      ],
    );
  }

  Widget _profileTile(
    IconData icon,
    String title,
    Color color,
    VoidCallback onTap,
  ) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: EngagingIconBadge(
        icon: icon,
        color: color,
        size: 38,
        iconSize: 18,
      ),
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
        ),
      ),
      trailing: const Icon(
        Icons.arrow_forward_ios_rounded,
        size: 13,
        color: AppColors.textHint,
      ),
      onTap: onTap,
    );
  }
}

class _VendorHeader extends StatefulWidget {
  final String storeName;
  final String email;
  final String initial;
  const _VendorHeader({required this.storeName, required this.email, required this.initial});

  @override
  State<_VendorHeader> createState() => _VendorHeaderState();
}

class _VendorHeaderState extends State<_VendorHeader> {
  String? _ownerPhoto;
  String? _logo;
  AccountVerificationStatus? _status;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = Supabase.instance.client;
    final email = db.auth.currentUser?.email;
    if (email == null) return;
    try {
      final rows = await db
          .from('users')
          .select('*')
          .ilike('email', email) as List;
      if (rows.isEmpty) return;
      final u = CurrentUserController.pickProfileRow(rows, 'vendor');
      String? logo;
      try {
        final v = await db.from('vendors').select('logo_url').eq('user_id', u['id']).maybeSingle();
        logo = v?['logo_url']?.toString();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _ownerPhoto = u['profile_image']?.toString();
        _logo = logo;
        _status = AccountVerificationStatusX.parse(u['verification_status'], blocked: u['is_blocked'] == true);
      });
    } catch (_) {}
  }

  Widget _circle(String? url, double size, Widget fallback) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withValues(alpha: 0.16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.6), width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: (url ?? '').isNotEmpty ? AppNetworkImage(imageUrl: url!, width: size, height: size, fit: BoxFit.cover) : fallback,
      );

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      SizedBox(
        width: 70,
        height: 70,
        child: Stack(children: [
          Obx(() {
            final shared = CurrentUserController.to.profileImage.value;
            return _circle(
              shared.isNotEmpty ? shared : _ownerPhoto,
              64,
              Center(
                child: Text(widget.initial,
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white)),
              ),
            );
          }),
          if ((_logo ?? '').isNotEmpty)
            PositionedDirectional(end: 0, bottom: 0, child: _circle(_logo, 30, const SizedBox())),
        ]),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.storeName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
          const SizedBox(height: 4),
          Text(widget.email, style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 12)),
          const SizedBox(height: 10),
          if (_status != null) VerificationStatusBadge(status: _status!, onDark: true),
        ]),
      ),
    ]);
  }
}
