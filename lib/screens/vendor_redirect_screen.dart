import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/feature_flags.dart';
import '../theme/app_theme.dart';
import '../controllers/auth_controller.dart';
import 'vendor_dashboard.dart';

class VendorRedirectScreen extends StatelessWidget {
  const VendorRedirectScreen({super.key});

  Future<void> _openWebPortal(BuildContext context) async {
    final uri = Uri.parse(FeatureFlags.vendorWebPortalUrl);
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Could not open browser. Please navigate to: ${FeatureFlags.vendorWebPortalUrl}'),
              backgroundColor: AppColors.error,
            ),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error launching URL: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  void _copyPortalUrl(BuildContext context) {
    Clipboard.setData(ClipboardData(text: FeatureFlags.vendorWebPortalUrl));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Vendor Portal URL copied to clipboard!'.tr),
        backgroundColor: AppColors.success,
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authCtrl = Get.find<AuthController>();

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text('Vendor Operations'.tr, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Sign Out'.tr,
            icon: const Icon(Icons.logout_rounded, color: AppColors.textSecondary),
            onPressed: () => authCtrl.logout(),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Spacer(),
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Center(
                  child: Icon(
                    Icons.store_mall_directory_rounded,
                    size: 48,
                    color: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(height: 24),

              Text(
                'Merchant & Vendor Operations\nHave Moved to Web'.tr,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 12),

              Text(
                'For kitchen order management with audio chimes, full menu editing, and add-on group customization, vendor operations are now hosted on the dedicated Web Portal.'.tr,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.textSecondary.withValues(alpha: 0.9),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 24),

              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: AppColors.bgLight,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.link_rounded, size: 20, color: AppColors.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        FeatureFlags.vendorWebPortalUrl,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.copy_rounded, size: 18, color: AppColors.textSecondary),
                      onPressed: () => _copyPortalUrl(context),
                      tooltip: 'Copy URL'.tr,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),

              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: () => _openWebPortal(context),
                  icon: const Icon(Icons.open_in_browser_rounded),
                  label: Text('Open Vendor Web Portal'.tr, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 2,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
              const Spacer(),

              TextButton.icon(
                onPressed: () {
                  Get.to(() => const VendorDashboard());
                },
                icon: const Icon(Icons.developer_mode_rounded, size: 16, color: AppColors.textSecondary),
                label: Text(
                  'Continue to Legacy Mobile Screen'.tr,
                  style: TextStyle(fontSize: 13, color: AppColors.textSecondary, decoration: TextDecoration.underline),
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}
