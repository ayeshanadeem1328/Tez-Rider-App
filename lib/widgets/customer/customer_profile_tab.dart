import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import '../../screens/chat_rooms_screen.dart';
import '../../screens/customer/about_tezrider_screen.dart';
import '../../screens/customer/help_center_screen.dart';
import '../../screens/customer/order_history_screen.dart';
import '../../screens/customer/profile_screen.dart';
import '../../screens/customer/saved_addresses_screen.dart';
import '../../screens/customer/saved_stores_screen.dart';
import '../../core/dynamic_translator.dart';
import '../app_network_image.dart';

class CustomerProfileTab extends StatelessWidget {
  final String userName;
  final String email;
  final int ordersCount;
  final Color purple;
  final Color purpleLight;
  final Color pink;
  final Color teal;
  final Color saffron;
  final Color cardColor;
  final Color bgColor;
  final Color textColor;
  final Color textSubColor;
  final VoidCallback onRateApp;
  final VoidCallback onConfirmLogout;
  final String profileImageUrl;

  const CustomerProfileTab({
    super.key,
    required this.userName,
    required this.email,
    required this.ordersCount,
    required this.purple,
    required this.purpleLight,
    required this.pink,
    required this.teal,
    required this.saffron,
    required this.cardColor,
    required this.bgColor,
    required this.textColor,
    required this.textSubColor,
    required this.onRateApp,
    required this.onConfirmLogout,
    this.profileImageUrl = '',
  });

  @override
  Widget build(BuildContext context) {
    final name = userName == 'there' ? 'User' : userName;
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'U';

    return SafeArea(
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(32),
                gradient: LinearGradient(
                  colors: [const Color(0xFF0D3B12), purple, purpleLight],
                  begin: AlignmentDirectional.topStart,
                  end: AlignmentDirectional.bottomEnd,
                ),
                boxShadow: [
                  BoxShadow(
                    color: purple.withValues(alpha: 0.30),
                    blurRadius: 28,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  PositionedDirectional(
                    end: -20,
                    top: -20,
                    child: Container(
                      width: 110,
                      height: 110,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.07),
                      ),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 92,
                        height: 92,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withValues(alpha: 0.20),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.40),
                            width: 2,
                          ),
                        ),
                        child: Center(
                          child: ClipOval(
                            child: profileImageUrl.isNotEmpty
                                ? AppNetworkImage(
                                    key: ValueKey(profileImageUrl),
                                    imageUrl: profileImageUrl,
                                    width: 92,
                                    height: 92,
                                    memCacheWidth: 184,
                                    fit: BoxFit.cover,
                                    errorWidget: (_, __, ___) => Container(
                                      width: 92,
                                      height: 92,
                                      alignment: Alignment.center,
                                      child: Text(
                                        initial,
                                        style: const TextStyle(
                                          fontSize: 32,
                                          fontWeight: FontWeight.w900,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  )
                                : Text(
                                    initial,
                                    style: const TextStyle(
                                      fontSize: 32,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        name.trd,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        email,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Center(
                        child: GestureDetector(
                          onTap: () => Get.to(() => const ProfileScreen()),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.edit_rounded,
                                  color: Colors.white,
                                  size: 14,
                                ),
                                SizedBox(width: 6),
                                Text(
                                  'Edit Profile'.tr,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            _menuGroup('My Account', [
              _menuRow(
                '🕒',
                'Order History',
                purple,
                () => Get.to(() => const OrderHistoryScreen()),
              ),
              _menuRow(
                '📍',
                'Saved Addresses',
                teal,
                () => Get.to(() => const SavedAddressesScreen()),
              ),
              _menuRow(
                '❤️',
                'Saved Stores',
                pink,
                () => Get.to(() => const SavedStoresScreen()),
              ),
              _menuRow(
                '💬',
                'Inbox / Chat',
                teal,
                () => Get.to(() => const ChatRoomsScreen()),
              ),
            ]),
            const SizedBox(height: 16),
            _menuGroup('Support', [
              _menuRow(
                '💬',
                'Help Center',
                saffron,
                () => Get.to(() => const HelpCenterScreen()),
              ),
              _menuRow(
                'ℹ️',
                'About TezRider',
                teal,
                () => Get.to(() => const AboutTezRiderScreen()),
              ),
              _menuRow('⭐', 'Rate the App', purple, onRateApp),
            ]),
            const SizedBox(height: 28),
            GestureDetector(
              onTap: onConfirmLogout,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 16),
                decoration: BoxDecoration(
                  color: pink.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: pink.withValues(alpha: 0.25)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('🚪', style: TextStyle(fontSize: 18)),
                    const SizedBox(width: 10),
                    Text(
                      'Sign Out'.tr,
                      style: TextStyle(
                        color: pink,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _menuGroup(String title, List<Widget> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, bottom: 10),
          child: Text(
            title.trd.toUpperCase(),
            style: TextStyle(
              color: textSubColor,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.5,
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: purple.withValues(alpha: 0.07),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(children: items),
        ),
      ],
    );
  }

  Widget _menuRow(String emoji, String title, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: bgColor)),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: Text(emoji, style: const TextStyle(fontSize: 16)),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title.trd,
                style: TextStyle(
                  color: textColor,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Icon(
              Icons.arrow_forward_ios_rounded,
              color: textSubColor,
              size: 13,
            ),
          ],
        ),
      ),
    );
  }
}
