import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../controllers/auth_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/auth/auth_ui.dart';
import 'signup_screen.dart';
import 'customer_dashboard.dart';
import 'vendor_dashboard.dart';
import 'rider_dashboard.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final AuthController authController = Get.find<AuthController>();
  final _storage = const FlutterSecureStorage();

  bool _loading = false;
  bool _obscure = true;
  String _role = 'customer';

  late AnimationController _animCtrl;
  late Animation<Offset> _cardSlide;

  static const _roles = [
    _RoleOption(
      value: 'customer',
      label: 'Customer',
      icon: Icons.person_rounded,
      color: AppColors.roleCustomer,
      tile: AppColors.roleCustomerTile,
      ink: AppColors.roleCustomerInk,
      desc: 'Order food, groceries & more',
    ),
    _RoleOption(
      value: 'vendor',
      label: 'Vendor',
      icon: Icons.storefront_rounded,
      color: AppColors.roleVendor,
      tile: AppColors.roleVendorTile,
      ink: AppColors.roleVendorInk,
      desc: 'Manage your store & orders',
    ),
    _RoleOption(
      value: 'rider',
      label: 'Rider',
      icon: Icons.delivery_dining_rounded,
      color: AppColors.roleRider,
      tile: AppColors.roleRiderTile,
      ink: AppColors.roleRiderInk,
      desc: 'Deliver orders & earn',
    ),
  ];

  _RoleOption get _currentRole => _roles.firstWhere((r) => r.value == _role);

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _cardSlide = Tween<Offset>(
      begin: const Offset(0, 0.12),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _animCtrl, curve: Curves.easeOutCubic));
    _animCtrl.forward();
    _prepareBiometric();
  }

  bool _canBioUnlock = false;
  static bool _autoPrompted = false;

  Future<void> _prepareBiometric() async {
    await authController.refreshBiometricStatus();
    final can = await authController.canUnlockWithBiometrics();
    if (!mounted) return;
    setState(() => _canBioUnlock = can);
    if (can && !_autoPrompted) {
      _autoPrompted = true;
      _biometricLogin();
    }
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  void _goTo(String role) {
    switch (role) {
      case 'vendor':
        Get.offAll(
          () => const VendorDashboard(),
          transition: Transition.fadeIn,
        );
        break;
      case 'rider':
        Get.offAll(() => const RiderDashboard(), transition: Transition.fadeIn);
        break;
      case 'admin':
        Supabase.instance.client.auth.signOut();
        Get.offAllNamed('/login');
        _showError(
          'Admin accounts use the separate Tez Rider Web Admin Portal.',
        );
        break;
      default:
        Get.offAll(
          () => const CustomerDashboard(),
          transition: Transition.fadeIn,
        );
    }
  }

  bool _isValidEmail(String email) => RegExp(
    r'^[a-zA-Z0-9._%+\-]+@[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}$',
  ).hasMatch(email);

  bool _isStrongPassword(String pw) => pw.length >= 6;

  Future<void> _login() async {
    final email = _emailCtrl.text.trim().toLowerCase();
    final password = _passCtrl.text;

    if (email.isEmpty || password.isEmpty) {
      _showError('Please fill in all fields');
      return;
    }
    if (!_isValidEmail(email)) {
      _showError('Enter a valid email address');
      return;
    }
    if (!_isStrongPassword(password)) {
      _showError('Password must be at least 6 characters');
      return;
    }

    setState(() => _loading = true);
    try {
      final res = await Supabase.instance.client.auth.signInWithPassword(
        email: email,
        password: password,
      );
      if (res.session == null) {
        _showError(
          'Sign in failed. Please check your credentials and try again.',
        );
        return;
      }

      var userRecord = await Supabase.instance.client
          .from('users')
          .select('*')
          .eq('email', email)
          .maybeSingle();

      if (userRecord == null) {
        final meta = res.user?.userMetadata;
        final recoveryData = <String, dynamic>{
          'email': email,
          'role': _role,
          'name': meta?['name'] ?? '',
          'verification_status': (_role == 'rider' || _role == 'vendor')
              ? 'pending'
              : 'approved',
        };
        try {
          await Supabase.instance.client
              .from('users')
              .upsert(recoveryData, onConflict: 'email');
          userRecord = await Supabase.instance.client
              .from('users')
              .select('*')
              .eq('email', email)
              .maybeSingle();
        } catch (_) {}
      }

      String realRole = _role;
      String vStatus = 'approved';

      if (userRecord != null) {
        if (userRecord['role'] != null) {
          realRole = userRecord['role'];
        }
        if (userRecord['verification_status'] != null) {
          vStatus = userRecord['verification_status'];
        } else if (userRecord['status'] != null) {
          vStatus = userRecord['status'].toString().toLowerCase() == 'active'
              ? 'approved'
              : 'pending';
        }
      }

      if (userRecord?['is_blocked'] == true) {
        await _storage.delete(key: 'tr_refresh');
        await _storage.delete(key: 'tr_role');
        await _storage.write(key: 'user_logged_in', value: 'false');
        await Supabase.instance.client.auth.signOut();
        Get.offAllNamed(
          '/blocked',
          arguments: {'reason': userRecord?['blocked_reason']},
        );
        return;
      }

      final needsGate = realRole == 'vendor' || realRole == 'rider';
      if (needsGate && vStatus != 'approved') {
        await _storage.delete(key: 'tr_refresh');
        await _storage.delete(key: 'tr_role');
        await _storage.write(key: 'user_logged_in', value: 'false');
        Get.offAllNamed(
          '/pending_verification',
          arguments: {
            'status': vStatus,
            'reason': userRecord?['rejection_reason'],
            'role': realRole,
          },
        );
        return;
      }

      await _storage.write(
        key: 'tr_refresh',
        value: res.session!.refreshToken ?? '',
      );
      await _storage.write(key: 'tr_role', value: realRole);
      await _storage.write(key: 'user_logged_in', value: 'true');
      await authController.onPasswordLogin(email);
      _goTo(realRole);
    } on AuthApiException catch (e) {
      switch (e.code) {
        case 'invalid_credentials':
          _showError('Incorrect email or password. Please try again.');
          break;
        case 'email_not_confirmed':
          _showError(
            'Please verify your email first. Check your inbox for the confirmation link.',
          );
          break;
        case 'user_not_found':
          _showError('No account found with this email. Please sign up first.');
          break;
        case 'too_many_requests':
          _showError('Too many login attempts. Please wait a few minutes.');
          break;
        default:
          _showError('Sign in failed: ${e.message}');
      }
    } catch (_) {
      _showError(
        'Something went wrong. Please check your internet and try again.',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _biometricLogin() async {
    if (!_canBioUnlock) {
      _showError('Biometric login is off. Sign in with your password, then turn it on in Settings.');
      return;
    }
    setState(() => _loading = true);
    final unlock = await authController.unlockWithBiometrics();
    if (unlock.email == null) {
      if (unlock.error != null) {
        _showError(unlock.error!);
        final can = await authController.canUnlockWithBiometrics();
        if (mounted) setState(() => _canBioUnlock = can);
      }
      if (mounted) setState(() => _loading = false);
      return;
    }
    {
      final session = Supabase.instance.client.auth.currentSession;
      try {
        if (session != null) {
          final rec = await Supabase.instance.client
              .from('users')
              .select(
                'role, verification_status, rejection_reason, is_blocked, blocked_reason',
              )
              .eq('email', session.user.email ?? '')
              .maybeSingle();
          final role =
              (rec?['role'] ??
                      await _storage.read(key: 'tr_role') ??
                      'customer')
                  .toString();
          final st = (rec?['verification_status'] ?? 'pending').toString();
          if (rec?['is_blocked'] == true) {
            await _storage.delete(key: 'tr_refresh');
            await _storage.delete(key: 'tr_role');
            Supabase.instance.client.auth.signOut();
            Get.offAllNamed(
              '/blocked',
              arguments: {'reason': rec?['blocked_reason']},
            );
          } else if ((role == 'rider' || role == 'vendor') &&
              st != 'approved') {
            await _storage.delete(key: 'tr_refresh');
            await _storage.delete(key: 'tr_role');
            Get.offAllNamed(
              '/pending_verification',
              arguments: {
                'status': st,
                'reason': rec?['rejection_reason'],
                'role': role,
              },
            );
          } else {
            await _storage.write(key: 'tr_role', value: role);
            _goTo(role);
          }
        } else {
          _showError('Session expired. Please sign in with your password.');
        }
      } catch (_) {
        _showError('Session expired. Please sign in with your password.');
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  void _showError(String msg) {
    Get.snackbar(
      '',
      msg,
      titleText: const SizedBox.shrink(),
      messageText: Text(
        msg,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
      ),
      backgroundColor: AppColors.error,
      snackPosition: SnackPosition.BOTTOM,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      borderRadius: 14,
      duration: const Duration(seconds: 3),
      icon: const Icon(Icons.error_outline_rounded, color: Colors.white),
    );
  }

  void _showForgotPassword() {
    final ctrl = TextEditingController(text: _emailCtrl.text.trim());
    Get.dialog(
      AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Reset Password'.tr,
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Enter your email and we\'ll send you a reset link.'.tr,
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                hintText: 'your@email.com'.tr,
                prefixIcon: const Icon(Icons.email_outlined, size: 20),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 12,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(),
            child: Text(
              'Cancel'.tr,
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              final email = ctrl.text.trim();
              if (email.isEmpty) return;
              Get.back();
              try {
                await Supabase.instance.client.auth.resetPasswordForEmail(
                  email,
                );
                Get.snackbar(
                  'Email Sent'.tr,
                  'Check your inbox for the reset link.'.tr,
                  backgroundColor: AppColors.success,
                  colorText: Colors.white,
                  snackPosition: SnackPosition.BOTTOM,
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  borderRadius: 14,
                  icon: const Icon(
                    Icons.mark_email_read_rounded,
                    color: Colors.white,
                  ),
                );
              } catch (_) {
                Get.snackbar(
                  'Error'.tr,
                  'Could not send reset email. Check the address.'.tr,
                  backgroundColor: AppColors.error,
                  colorText: Colors.white,
                  snackPosition: SnackPosition.BOTTOM,
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  borderRadius: 14,
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              'Send Link'.tr,
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoleDropdown(_RoleOption role) {
    // White like the email / password fields, so every role tile (mint,
    // beige, blush pink) stands out against it.
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: role.value,
          isExpanded: true,
          icon: Icon(Icons.keyboard_arrow_down_rounded, color: role.color),
          dropdownColor: Colors.white,
          items: _roles.map((r) {
            return DropdownMenuItem<String>(
              value: r.value,
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: r.tile,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(r.icon, color: r.ink, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.label.tr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          r.desc.tr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
          onChanged: (value) {
            if (value == null) return;
            setState(() => _role = value);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final role = _currentRole;

    return Scaffold(
      backgroundColor: AppColors.bgLight,
      body: Stack(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            height: size.height * 0.42,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [AppColors.roleHeaderStart(role.color), role.color],
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 24,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
          ),
          PositionedDirectional(
            top: -40,
            end: -40,
            child: Container(
              width: 180,
              height: 180,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.headerShape,
              ),
            ),
          ),
          PositionedDirectional(
            top: size.height * 0.18,
            start: -60,
            child: Container(
              width: 160,
              height: 160,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: role.color.withValues(alpha: 0.14),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                SizedBox(
                  height: size.height * 0.34,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        width: 80,
                        height: 80,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.headerGlass,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.28),
                            width: 2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: role.color.withValues(alpha: 0.24),
                              blurRadius: 22,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                        child: Icon(role.icon, size: 40, color: Colors.white),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'TEZRIDER'.tr,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 4,
                        ),
                      ),
                      const SizedBox(height: 6),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 250),
                        child: Text(
                          role.desc.tr,
                          key: ValueKey(role.value),
                          style: TextStyle(
                            color: AppColors.headerText.withValues(alpha: 0.88),
                            fontSize: 13,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SlideTransition(
                    position: _cardSlide,
                    child: Container(
                      width: double.infinity,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(36),
                        ),
                      ),
                      child: SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(24, 30, 24, 24),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Signing in as'.tr,
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 10),
                              _buildRoleDropdown(role),
                              const SizedBox(height: 20),
                              AuthInput(
                                controller: _emailCtrl,
                                hint: 'Email address',
                                icon: Icons.email_outlined,
                                accent: role.color,
                                type: TextInputType.emailAddress,
                                action: TextInputAction.next,
                                autofill: const [AutofillHints.email],
                              ),
                              const SizedBox(height: 16),
                              AuthInput(
                                controller: _passCtrl,
                                hint: 'Password',
                                icon: Icons.lock_outline_rounded,
                                accent: role.color,
                                obscure: _obscure,
                                action: TextInputAction.done,
                                autofill: const [AutofillHints.password],
                                onSubmitted: (_) {
                                  if (!_loading) _login();
                                },
                                suffix: IconButton(
                                  tooltip: _obscure
                                      ? 'Show password'
                                      : 'Hide password',
                                  onPressed: () =>
                                      setState(() => _obscure = !_obscure),
                                  icon: Icon(
                                    _obscure
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    size: 20,
                                    color: AppColors.textHint,
                                  ),
                                ),
                              ),
                              Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: TextButton(
                                  onPressed: _showForgotPassword,
                                  style: TextButton.styleFrom(
                                    foregroundColor: role.color,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                  ),
                                  child: Text(
                                    'Forgot password?'.tr,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              AuthPillButton(
                                label: 'Sign in as @role'.trParams({'role': role.label.tr}),
                                color: role.color,
                                loading: _loading,
                                onPressed: _login,
                              ),
                              const SizedBox(height: 14),
                              Obx(
                                () => authController.isBioSupported.value && _canBioUnlock
                                    ? Center(
                                        child: AuthRoundIconButton(
                                          icon: Icons.fingerprint_rounded,
                                          tooltip: 'Unlock with ${authController.bioLabel.value}',
                                          color: role.color,
                                          onPressed: _loading
                                              ? null
                                              : _biometricLogin,
                                        ),
                                      )
                                    : const SizedBox.shrink(),
                              ),
                              const SizedBox(height: 14),
                              SizedBox(
                                width: double.infinity,
                                height: 54,
                                child: OutlinedButton(
                                  onPressed: () => Get.to(
                                    () => SignupScreen(initialRole: _role),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: role.color,
                                    side: BorderSide(
                                      color: role.color,
                                      width: 1.5,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                  ),
                                  child: Text(
                                    'Create Account'.tr,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RoleOption {
  final String value;
  final String label;
  final IconData icon;
  final Color color;
  final Color tile;
  final Color ink;
  final String desc;
  const _RoleOption({
    required this.value,
    required this.label,
    required this.icon,
    required this.color,
    required this.tile,
    required this.ink,
    required this.desc,
  });
}
