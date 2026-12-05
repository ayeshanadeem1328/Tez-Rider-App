import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lottie/lottie.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/auth_gate.dart';
import '../theme/app_theme.dart';

class EmailVerificationScreen extends StatefulWidget {
  final String email;
  final String password;
  final String role;
  const EmailVerificationScreen({
    super.key,
    required this.email,
    required this.password,
    required this.role,
  });

  @override
  State<EmailVerificationScreen> createState() => _EmailVerificationScreenState();
}

class _EmailVerificationScreenState extends State<EmailVerificationScreen>
    with WidgetsBindingObserver {
  Timer? _poll;
  Timer? _cooldownTimer;
  int _cooldown = 60;
  bool _resending = false;
  final DateTime _started = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startCooldown();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => _check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _cooldownTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    if (DateTime.now().difference(_started).inMinutes >= 20) {
      _poll?.cancel();
      return;
    }
    try {
      final res = await Supabase.instance.client.auth
          .signInWithPassword(email: widget.email, password: widget.password);
      if (res.user != null) {
        _poll?.cancel();
        await AuthGate.enter(res.user!);
      }
    } on AuthException catch (e) {
      debugPrint('verification check: ${e.message}');
    } catch (_) {}
  }

  void _startCooldown() {
    _cooldown = 60;
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (_cooldown <= 1) {
        t.cancel();
        setState(() => _cooldown = 0);
      } else {
        setState(() => _cooldown--);
      }
    });
  }

  Future<void> _resend() async {
    setState(() => _resending = true);
    try {
      await Supabase.instance.client.auth.resend(
        type: OtpType.signup,
        email: widget.email,
        emailRedirectTo: AuthGate.redirectUrl,
      );
      Get.snackbar('Email sent'.tr, 'A new verification link was sent to ${widget.email}',
          snackPosition: SnackPosition.BOTTOM,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 20));
      _startCooldown();
    } on AuthException catch (e) {
      Get.snackbar('Could not send'.tr, e.message,
          snackPosition: SnackPosition.BOTTOM,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 20));
    } catch (_) {
      Get.snackbar('Could not send'.tr, 'Check your internet and try again.'.tr,
          snackPosition: SnackPosition.BOTTOM,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 20));
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final needsAdmin = widget.role == 'rider' || widget.role == 'vendor';
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Text('Verify your email'.tr),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(children: [
            Lottie.asset('assets/lottie/otp_verification.json', width: 170, height: 170),
            const SizedBox(height: 12),
            Text('Check your inbox'.tr,
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'We sent a verification link from TezRider to\n'),
                TextSpan(
                    text: widget.email,
                    style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.black87)),
              ]),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, color: Colors.black54, height: 1.5),
            ),
            const SizedBox(height: 16),
            Text(
              needsAdmin
                  ? 'Tap the link in that email. After that, our admin will verify your CNIC and activate your account.'
                  : 'Tap the link in that email and you will be signed in automatically.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Colors.black54, height: 1.5),
            ),
            const SizedBox(height: 10),
            const Text("Can't see it? Check your Spam / Promotions folder.",
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Colors.black45)),
            const SizedBox(height: 28),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              SizedBox(
                  width: 14, height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary)),
              SizedBox(width: 10),
              Text('Waiting for verification…'.tr,
                  style: TextStyle(fontSize: 12, color: Colors.black54)),
            ]),
            const SizedBox(height: 28),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: (_cooldown > 0 || _resending) ? null : _resend,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: _resending
                    ? const SizedBox(
                        width: 20, height: 20,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : Text(
                        _cooldown > 0 ? 'Resend email in ${_cooldown}s' : 'Resend verification email',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: () => Get.offAllNamed('/login'),
              child: Text('Back to Sign In'.tr),
            ),
          ]),
        ),
      ),
    );
  }
}