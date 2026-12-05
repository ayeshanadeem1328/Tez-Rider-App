import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../controllers/auth_controller.dart';
import '../core/dynamic_translator.dart';
import '../controllers/language_controller.dart';
import '../controllers/theme_controller.dart';
import '../screens/splash_screen.dart';
import '../screens/customer/saved_stores_screen.dart';
import '../screens/customer/help_center_screen.dart';
import '../screens/customer/about_tezrider_screen.dart';
import '../screens/customer/order_history_screen.dart';
import '../screens/chat_rooms_screen.dart';
import '../screens/customer/coupons_screen.dart';
import '../screens/customer/personal_errands_screen.dart';
import 'auth/biometric_settings_card.dart';
import 'user_avatar.dart';

const _kGreen = Color(0xFF1B5E20);
const _kGreenL = Color(0xFF388E3C);

class AppDrawer extends StatelessWidget {
  const AppDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    final authController = Get.find<AuthController>();
    final languageController = Get.find<LanguageController>();
    final themeController = Get.find<ThemeController>();
    final user = Supabase.instance.client.auth.currentUser;
    final name = user?.userMetadata?['name'] as String? ?? 'User';
    final email = user?.email ?? 'No email';
    final role = user?.userMetadata?['role'] as String? ?? 'customer';

    return Drawer(
      backgroundColor: Theme.of(context).colorScheme.surface,
      child: Column(
        children: [
          UserAccountsDrawerHeader(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF0D3B12), _kGreen, _kGreenL],
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
              ),
            ),
            accountName: Text(
              name.trd,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            accountEmail: Text(email),
            currentAccountPicture: MyAvatar(
              size: 58,
              fallbackName: name,
              background: Colors.white,
              foreground: _kGreen,
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _drawerItem(
                  icon: Icons.dashboard_rounded,
                  text: 'dashboard'.tr,
                  onTap: () => Get.back(),
                ),
                if (role == 'customer') ...[
                  _drawerItem(
                    icon: Icons.two_wheeler_rounded,
                    text: 'Personal Errands & Pick & Drop'.tr,
                    onTap: () {
                      Get.back();
                      Get.to(() => const PersonalErrandsScreen());
                    },
                  ),
                  _drawerItem(
                    icon: Icons.local_offer_rounded,
                    text: 'Coupons & Offers'.tr,
                    onTap: () {
                      Get.back();
                      Get.to(() => const CouponsScreen());
                    },
                  ),
                  _drawerItem(
                    icon: Icons.receipt_long_rounded,
                    text: 'my_orders'.tr,
                    onTap: () {
                      Get.back();
                      Get.to(() => const OrderHistoryScreen());
                    },
                  ),
                  _drawerItem(
                    icon: Icons.favorite_rounded,
                    text: 'saved_vendors'.tr,
                    onTap: () {
                      Get.back();
                      Get.to(() => const SavedStoresScreen());
                    },
                  ),
                ],
                _drawerItem(
                  icon: Icons.chat_bubble_outline_rounded,
                  text: 'Inbox'.tr,
                  onTap: () {
                    Get.back();
                    Get.to(() => const ChatRoomsScreen());
                  },
                ),
                const BiometricDrawerTile(accent: _kGreen),
                const Divider(),
                _drawerItem(
                  icon: Icons.palette_outlined,
                  text: 'theme'.tr,
                  onTap: () async {
                    Get.back();
                    final selected = await Get.dialog<ThemeMode>(
                      AlertDialog(
                        title: Text('appearance'.tr),
                        content: Obx(
                          () => RadioGroup<ThemeMode>(
                            groupValue: themeController.themeMode.value,
                            onChanged: (value) => Get.back(result: value),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _themeOption(ThemeMode.light, 'theme_light'.tr),
                                _themeOption(ThemeMode.dark, 'theme_dark'.tr),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                    if (selected != null) {
                      await themeController.setThemeMode(selected);
                    }
                  },
                ),
                _drawerItem(
                  icon: Icons.language_rounded,
                  text: 'language'.tr,
                  onTap: () async {
                    await languageController.toggle();
                    Get.back();
                  },
                ),
                _drawerItem(
                  icon: Icons.help_outline_rounded,
                  text: 'help_support'.tr,
                  onTap: () {
                    Get.back();
                    Get.to(() => const HelpCenterScreen());
                  },
                ),
                _drawerItem(
                  icon: Icons.info_outline_rounded,
                  text: 'about'.tr,
                  onTap: () {
                    Get.back();
                    Get.to(() => const AboutTezRiderScreen());
                  },
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () async {
                  Get.back();
                  await authController.logout(navigate: false);
                  Get.offAll(
                    () => const SplashScreen(showCyclist: false),
                    transition: Transition.fadeIn,
                  );
                },
                icon: const Icon(Icons.logout_rounded, color: Colors.redAccent),
                label: Text(
                  'sign_out'.tr,
                  style: const TextStyle(color: Colors.redAccent),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Colors.redAccent),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _themeOption(ThemeMode mode, String label) {
    return RadioListTile<ThemeMode>(
      value: mode,
      title: Text(label),
      contentPadding: EdgeInsets.zero,
    );
  }

  Widget _drawerItem({
    required IconData icon,
    required String text,
    required VoidCallback onTap,
  }) {
    return ListTile(
      leading: Icon(icon, color: _kGreen),
      title: Text(text, style: const TextStyle(fontWeight: FontWeight.w500)),
      onTap: onTap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    );
  }
}
