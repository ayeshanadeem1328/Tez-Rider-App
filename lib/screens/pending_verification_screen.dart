import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lottie/lottie.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../controllers/auth_controller.dart';
import '../services/auth_gate.dart';
import '../services/verification_service.dart';
import '../theme/app_theme.dart';
import '../widgets/profile/profile_widgets.dart';
import 'account_verification_screen.dart';
import 'splash_screen.dart';

class PendingVerificationScreen extends StatefulWidget {
  const PendingVerificationScreen({super.key});

  @override
  State<PendingVerificationScreen> createState() => _PendingVerificationScreenState();
}

class _PendingVerificationScreenState extends State<PendingVerificationScreen> {
  VerificationInfo? _info;
  bool _loading = true;
  bool _checking = false;

  Map<String, dynamic>? get _args => Get.arguments as Map<String, dynamic>?;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final info = await VerificationService.load();
    if (!mounted) return;
    setState(() {
      _info = info;
      _loading = false;
    });
  }

  Future<void> _checkStatus() async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) {
      Get.offAll(() => const SplashScreen(showCyclist: false));
      return;
    }
    setState(() => _checking = true);
    await _load();
    if (_info?.status == AccountVerificationStatus.approved) {
      await AuthGate.enter(user, force: true);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Status: ${(_info?.status ?? AccountVerificationStatus.pending).label}')),
      );
    }
    if (mounted) setState(() => _checking = false);
  }

  @override
  Widget build(BuildContext context) {
    final fallback = AccountVerificationStatusX.parse(_args?['status']);
    final status = _info?.status ?? fallback;
    final role = _info?.role ?? (_args?['role'] ?? 'rider').toString();
    final reason = _info?.rejectionReason ?? (_args?['reason'] as String?);
    final roleName = role == 'vendor' ? 'store' : 'rider';

    final (title, body) = switch (status) {
      AccountVerificationStatus.incomplete => (
          'Complete your verification',
          'Add your profile picture, CNIC and the other required details, then submit them. '
              'Your $roleName account is activated after an admin approves it.'
        ),
      AccountVerificationStatus.pending => (
          'Verification pending',
          'Our team is reviewing your documents. We will notify you as soon as it is done. '
              'You can still update your details while you wait.'
        ),
      AccountVerificationStatus.rejected => (
          'Changes needed',
          'Your application was not approved${(reason ?? '').isNotEmpty ? ':\n\n$reason' : '.'}\n\n'
              'Please correct the details and resubmit.'
        ),
      AccountVerificationStatus.expired => (
          'Document expired',
          'One of your documents has expired. Upload the renewed document in your profile — '
              'you can receive orders again after it is verified.'
        ),
      AccountVerificationStatus.suspended => (
          'Account suspended',
          'Your account is suspended${(_info?.blockedReason ?? '').isNotEmpty ? ': ${_info!.blockedReason}' : '.'} '
              'Please contact Tez Rider support.'
        ),
      AccountVerificationStatus.approved => (
          'You are verified',
          'Your account has been approved. Tap "Check status" to open your dashboard.'
        ),
    };

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text('Account Status'.tr),
        backgroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Log out'.tr,
            icon: const Icon(Icons.logout, color: Colors.black87),
            onPressed: () async {
              await Get.find<AuthController>().logout(navigate: false);
              Get.offAll(() => const SplashScreen(showCyclist: false), transition: Transition.fadeIn);
            },
          )
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          children: [
            Center(
              child: status == AccountVerificationStatus.pending
                  ? Lottie.asset('assets/lottie/otp_verification.json', width: 160, height: 160)
                  : Icon(status.icon, size: 80, color: status.color),
            ),
            const SizedBox(height: 12),
            Center(child: VerificationStatusBadge(status: status)),
            const SizedBox(height: 14),
            Text(title,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.black87)),
            const SizedBox(height: 10),
            Text(body,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, color: Colors.black54, height: 1.45)),
            if (_loading) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
            ],
            if ((_info?.missing ?? const []).isNotEmpty && status != AccountVerificationStatus.suspended) ...[
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.orange.withValues(alpha: 0.4)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Still needed'.tr, style: TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  for (final m in _info!.missing)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(children: [
                        const Icon(Icons.error_outline_rounded, size: 16, color: Colors.orange),
                        const SizedBox(width: 6),
                        Expanded(child: Text(VerificationService.labelFor(m), style: const TextStyle(fontSize: 13))),
                      ]),
                    ),
                ]),
              ),
            ],
            const SizedBox(height: 24),
            if (status != AccountVerificationStatus.suspended && status != AccountVerificationStatus.approved)
              FilledButton.icon(
                onPressed: () async {
                  await Get.to(() => const AccountVerificationScreen());
                  _load();
                },
                icon: const Icon(Icons.assignment_ind_rounded),
                label: Text(switch (status) {
                  AccountVerificationStatus.rejected => 'Fix details & resubmit',
                  AccountVerificationStatus.pending => 'View / update my details',
                  _ => 'Complete verification',
                }),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  minimumSize: const Size.fromHeight(52),
                ),
              ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _checking ? null : _checkStatus,
              icon: _checking
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.refresh_rounded),
              label: Text('Check status'.tr),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            ),
          ],
        ),
      ),
    );
  }
}
