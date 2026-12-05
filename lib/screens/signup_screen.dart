import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../theme/app_theme.dart';
import '../widgets/auth/auth_ui.dart';
import '../services/cnic_service.dart';
import '../utils/privacy.dart';
import '../services/auth_gate.dart';
import 'email_verification_screen.dart';

const _kText = Color(0xFF1A1340);
const _kTextSub = Color(0xFF6B6B8A);
const _kGreen = Color(0xFF10B981);

class SignupScreen extends StatefulWidget {
  final String? initialRole;
  const SignupScreen({super.key, this.initialRole});
  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _pass = TextEditingController();
  final _cnic = TextEditingController();
  final _storeName = TextEditingController();

  bool _loading = false;
  bool _obscure = true;
  late String _role;

  final _picker = ImagePicker();
  final _cnicService = CnicService();
  Uint8List? _cnicFront;
  Uint8List? _cnicBack;
  String _frontName = 'front.jpg';
  String _backName = 'back.jpg';
  bool _verifyingFront = false;
  bool _verifyingBack = false;
  String? _frontNumber;

  bool get _needsCnicImages => _role == 'rider';

  Future<void> _pickCnic(bool front) async {
    ImageSource? source = ImageSource.gallery;
    if (!kIsWeb) {
      source = await showModalBottomSheet<ImageSource>(
        context: context,
        builder: (_) => SafeArea(
          child: Wrap(
            children: [
              ListTile(
                leading: const Icon(Icons.photo_camera_rounded),
                title: Text('Take a photo'.tr),
                onTap: () => Navigator.pop(context, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_rounded),
                title: Text('Choose from gallery'.tr),
                onTap: () => Navigator.pop(context, ImageSource.gallery),
              ),
            ],
          ),
        ),
      );
    }
    if (source == null) return;
    try {
      final x = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (x == null) return;
      final bytes = await x.readAsBytes();
      if (bytes.length > CnicService.maxBytes) {
        _err('Image is too large (max 5 MB). Please choose a smaller one.');
        return;
      }

      setState(() => front ? _verifyingFront = true : _verifyingBack = true);
      final check = await _cnicService.verifyImage(
        bytes: bytes,
        fileName: x.name,
        side: front ? 'front' : 'back',
      );
      if (!mounted) return;
      setState(() => front ? _verifyingFront = false : _verifyingBack = false);

      if (check.status == CnicCheckStatus.rejected) {
        _err(check.message ?? 'Please upload a clear photo of your CNIC.');
        return;
      }
      if (front &&
          check.number != null &&
          Privacy.isValidCnic(_cnic.text) &&
          check.number != _cnic.text.replaceAll(RegExp(r'\D'), '')) {
        _err(
          'The CNIC number on the photo does not match the number you typed.',
        );
        return;
      }

      setState(() {
        if (front) {
          _cnicFront = bytes;
          _frontName = x.name;
          _frontNumber = check.number;
        } else {
          _cnicBack = bytes;
          _backName = x.name;
        }
      });
    } catch (e) {
      debugPrint('CNIC pick error: $e');
      _err('Could not open the image. Please try again.');
    }
  }

  final List<Map<String, dynamic>> _roles = [
    {
      'value': 'customer',
      'label': 'Customer',
      'icon': Icons.person_rounded,
      'color': AppColors.roleCustomer,
      'tile': AppColors.roleCustomerTile,
      'ink': AppColors.roleCustomerInk,
      'desc': 'Order food, groceries & more',
    },
    {
      'value': 'vendor',
      'label': 'Vendor',
      'icon': Icons.storefront_rounded,
      'color': AppColors.roleVendor,
      'tile': AppColors.roleVendorTile,
      'ink': AppColors.roleVendorInk,
      'desc': 'Manage your store & orders',
    },
    {
      'value': 'rider',
      'label': 'Rider',
      'icon': Icons.delivery_dining_rounded,
      'color': AppColors.roleRider,
      'tile': AppColors.roleRiderTile,
      'ink': AppColors.roleRiderInk,
      'desc': 'Deliver orders & earn',
    },
  ];

  @override
  void initState() {
    super.initState();
    _role = widget.initialRole ?? 'customer';
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _pass.dispose();
    _cnic.dispose();
    _storeName.dispose();
    super.dispose();
  }

  bool _isValidEmail(String e) =>
      RegExp(r'^[a-zA-Z0-9._%+\-]+@[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}$').hasMatch(e);

  Future<void> _signup() async {
    final name = _name.text.trim();
    final email = _email.text.trim();
    final pass = _pass.text;

    if (name.isEmpty || email.isEmpty || pass.isEmpty) {
      _err('Please fill all required fields');
      return;
    }
    if (!_isValidEmail(email)) {
      _err('Enter a valid email address');
      return;
    }
    if (pass.length < 6) {
      _err('Password must be at least 6 characters');
      return;
    }
    if (_role == 'rider' && _cnic.text.trim().isEmpty) {
      _err('CNIC is required for riders');
      return;
    }
    if (_role == 'rider' && !Privacy.isValidCnic(_cnic.text)) {
      _err('CNIC must be 13 digits, e.g. 37405-1234567-9');
      return;
    }
    if (_needsCnicImages && (_cnicFront == null || _cnicBack == null)) {
      _err('Please upload both the front and back photo of your CNIC');
      return;
    }
    if (_needsCnicImages &&
        _frontNumber != null &&
        _frontNumber != _cnic.text.replaceAll(RegExp(r'\D'), '')) {
      _err(
        'The CNIC number on your front photo does not match the number you typed.',
      );
      return;
    }
    if (_role == 'vendor' && _storeName.text.trim().isEmpty) {
      _err('Shop/store name is required for vendors');
      return;
    }

    setState(() => _loading = true);
    try {
      if (_needsCnicImages &&
          await _cnicService.cnicAlreadyUsed(Privacy.formatCnic(_cnic.text))) {
        _err('An account with this CNIC already exists.');
        return;
      }

      String? frontPath, backPath;
      if (_needsCnicImages) {
        final folder = 'signup_${DateTime.now().microsecondsSinceEpoch}';
        frontPath = await _cnicService.uploadSide(
          bytes: _cnicFront!,
          fileName: _frontName,
          ownerId: folder,
          side: 'front',
        );
        backPath = await _cnicService.uploadSide(
          bytes: _cnicBack!,
          fileName: _backName,
          ownerId: folder,
          side: 'back',
        );
        if (frontPath == null || backPath == null) {
          _err('CNIC upload failed. Check your connection and try again.');
          return;
        }
      }

      final res = await Supabase.instance.client.auth.signUp(
        email: email,
        password: pass,
        emailRedirectTo: AuthGate.redirectUrl,
        data: {
          'name': name,
          'role': _role,
          'phone': _phone.text.trim(),
          if (_role == 'rider') 'cnic': Privacy.formatCnic(_cnic.text),
          if (_needsCnicImages) 'cnic_front_path': frontPath,
          if (_needsCnicImages) 'cnic_back_path': backPath,
          if (_role == 'vendor') 'store_name': _storeName.text.trim(),
        },
      );

      if (res.user == null) {
        _err('Sign up failed. Please try again.');
        return;
      }
      if (res.user!.identities != null && res.user!.identities!.isEmpty) {
        _err('This email is already registered. Try signing in instead.');
        return;
      }

      final needsAdminApproval = _role == 'rider' || _role == 'vendor';

      final Map<String, dynamic> profileData = {
        'name': name,
        'email': email,
        'phone': _phone.text.trim(),
        'role': _role,
        'verification_status': needsAdminApproval ? 'pending' : 'approved',
      };
      if (_role == 'rider') {
        profileData['cnic'] = Privacy.formatCnic(_cnic.text);
      }

      if (_needsCnicImages) {
        profileData['cnic_front_path'] = frontPath;
        profileData['cnic_back_path'] = backPath;
        profileData['cnic_submitted_at'] = DateTime.now()
            .toUtc()
            .toIso8601String();
      }

      try {
        await Supabase.instance.client
            .from('users')
            .upsert(profileData, onConflict: 'email');
      } catch (insertErr) {
        debugPrint('users table upsert error: $insertErr');
      }

      if (_role == 'vendor') {
        try {
          final userRecord = await Supabase.instance.client
              .from('users')
              .select('id')
              .eq('email', email)
              .maybeSingle();
          if (userRecord != null) {
            await Supabase.instance.client.from('vendors').upsert({
              'user_id': userRecord['id'],
              'store_name': _storeName.text.trim(),
              'is_active': true,
            }, onConflict: 'user_id');
          }
        } catch (vendorErr) {
          debugPrint('vendors table upsert error: $vendorErr');
        }
      }

      final needsConfirmation = res.session == null;

      if (needsConfirmation) {
        Get.off(
          () => EmailVerificationScreen(
            email: email,
            password: pass,
            role: _role,
          ),
        );
      } else {
        await AuthGate.enter(res.user!);
      }
    } on AuthApiException catch (e) {
      _handleAuthError(e.statusCode?.toString() ?? '', e.message);
    } on AuthException catch (e) {
      _handleAuthError('', e.message);
    } catch (e) {
      final msg = e.toString();
      debugPrint('Signup unknown error: $msg');
      if (msg.contains('already registered') ||
          msg.contains('already exists') ||
          msg.contains('duplicate')) {
        _err('This email is already registered. Try signing in instead.');
      } else if (msg.contains('network') ||
          msg.contains('socket') ||
          msg.contains('connection') ||
          msg.contains('SocketException')) {
        _err('No internet connection. Please check your network.');
      } else {
        _err('Sign up failed: $msg');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _handleAuthError(String code, String message) {
    final msg = message.toLowerCase();
    if (code == '422' ||
        msg.contains('already registered') ||
        msg.contains('already been registered') ||
        msg.contains('already exists') ||
        msg.contains('user_already_exists')) {
      _err('This email is already registered. Try signing in instead.');
    } else if (msg.contains('rate limit') ||
        msg.contains('too many') ||
        code == '429') {
      _err('Too many attempts. Please wait a moment and try again.');
    } else if (msg.contains('weak password') ||
        msg.contains('password should be')) {
      _err(
        'Password is too weak. Use at least 6 characters with letters and numbers.',
      );
    } else if (msg.contains('invalid email') ||
        msg.contains('unable to validate email')) {
      _err('Invalid email address. Please check and try again.');
    } else if (msg.contains('signup') && msg.contains('disabled')) {
      _err('New registrations are currently disabled. Please contact support.');
    } else {
      _err('Sign up failed: $message');
    }
  }

  void _err(String msg) {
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
      icon: const Icon(Icons.error_outline_rounded, color: Colors.white),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final roleColor =
        _roles.firstWhere((r) => r['value'] == _role)['color'] as Color;
    final roleData = _roles.firstWhere((r) => r['value'] == _role);
    final roleIcon = roleData['icon'] as IconData;
    final roleDesc = roleData['desc'] as String;

    return Scaffold(
      backgroundColor: AppColors.bgLight,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            height: size.height * 0.42,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [AppColors.roleHeaderStart(roleColor), roleColor],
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
                color: roleColor.withValues(alpha: 0.14),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: IconButton(
                    tooltip: 'Back'.tr,
                    icon: const Icon(
                      Icons.arrow_back_ios_new_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                    onPressed: () => Get.back(),
                  ),
                ),
                SizedBox(
                  height: size.height * 0.34 - 40,
                  child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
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
                              color: roleColor.withValues(alpha: 0.24),
                              blurRadius: 22,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                        child: Icon(roleIcon, size: 40, color: Colors.white),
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
                          roleDesc,
                          key: ValueKey(_role),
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
                ),
                Expanded(
                  child: TweenAnimationBuilder<Offset>(
                    tween: Tween(
                      begin: const Offset(0, 0.12),
                      end: Offset.zero,
                    ),
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOutCubic,
                    builder: (context, offset, child) => FractionalTranslation(
                      translation: offset,
                      child: child,
                    ),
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
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Creating account as'.tr,
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 10),
                              _buildRoleDropdown(),
                              const SizedBox(height: 20),
                              _buildField(
                                'Full name',
                                _name,
                                Icons.person_outline_rounded,
                                'Full name',
                              ),
                              const SizedBox(height: 14),
                              _buildField(
                                'Email',
                                _email,
                                Icons.email_outlined,
                                'Email address',
                                type: TextInputType.emailAddress,
                              ),
                              const SizedBox(height: 14),
                              _buildField(
                                'Phone Number',
                                _phone,
                                Icons.phone_outlined,
                                'Phone (+92 3XX-XXXXXXX)',
                                type: TextInputType.phone,
                              ),
                              const SizedBox(height: 14),
                              if (_role == 'rider') ...[
                                _buildField(
                                  'CNIC Number',
                                  _cnic,
                                  Icons.credit_card_outlined,
                                  'CNIC (37400-1234567-9)',
                                  type: TextInputType.number,
                                ),
                                const SizedBox(height: 14),
                              ],
                              if (_needsCnicImages) ...[
                                _label('CNIC Photos'),
                                const SizedBox(height: 4),
                                Text(
                                  'Clear photos of both sides. Only our admin team can see these; customers never do.'.tr,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: _kTextSub,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: _cnicTile(
                                        'Front side',
                                        _cnicFront,
                                        _verifyingFront,
                                        () => _pickCnic(true),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: _cnicTile(
                                        'Back side',
                                        _cnicBack,
                                        _verifyingBack,
                                        () => _pickCnic(false),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                              ],
                              if (_role == 'vendor') ...[
                                _buildField(
                                  'Shop / Store Name',
                                  _storeName,
                                  Icons.storefront_outlined,
                                  'Shop / store name',
                                ),
                                const SizedBox(height: 14),
                              ],
                              _buildPasswordField(),
                              const SizedBox(height: 26),
                              _buildPrimaryButton(),
                              const SizedBox(height: 14),
                              SizedBox(
                                width: double.infinity,
                                height: 54,
                                child: OutlinedButton(
                                  onPressed: () => Get.back(),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: roleColor,
                                    side: BorderSide(
                                      color: roleColor,
                                      width: 1.5,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                  ),
                                  child: Text(
                                    'Already have an account? Sign In'.tr,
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

  Widget _buildRoleDropdown() {
    final roleColor =
        _roles.firstWhere((r) => r['value'] == _role)['color'] as Color;
    return AuthFieldShell(
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _role,
          isExpanded: true,
          icon: Icon(Icons.keyboard_arrow_down_rounded, color: roleColor),
          dropdownColor: Colors.white,
          borderRadius: BorderRadius.circular(14),
          selectedItemBuilder: (_) => _roles
              .map(
                (r) => Row(
                  children: [
                    Icon(
                      r['icon'] as IconData,
                      color: r['ink'] as Color,
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Register as @role'.trParams({'role': (r['label'] as String).tr}),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              )
              .toList(),
          items: _roles.map((r) {
            return DropdownMenuItem<String>(
              value: r['value'] as String,
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: r['tile'] as Color,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      r['icon'] as IconData,
                      color: r['ink'] as Color,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (r['label'] as String).tr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          (r['desc'] as String).tr,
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

  Widget _buildField(
    String label,
    TextEditingController ctrl,
    IconData icon,
    String hint, {
    TextInputType type = TextInputType.text,
  }) {
    final roleColor =
        _roles.firstWhere((r) => r['value'] == _role)['color'] as Color;
    return Semantics(
      label: label,
      child: AuthInput(
        controller: ctrl,
        hint: hint,
        icon: icon,
        accent: roleColor,
        type: type,
        action: TextInputAction.next,
      ),
    );
  }

  Widget _cnicTile(
    String label,
    Uint8List? file,
    bool busy,
    VoidCallback onTap,
  ) {
    final roleColor =
        _roles.firstWhere((r) => r['value'] == _role)['color'] as Color;
    final done = file != null;

    if (busy) {
      return Container(
        height: 120,
        decoration: BoxDecoration(
          color: AppColors.bgSection,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.divider),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            SizedBox(height: 10),
            Text(
              'Checking photo…'.tr,
              style: TextStyle(fontSize: 11, color: _kTextSub),
            ),
          ],
        ),
      );
    }

    return GestureDetector(
      onTap: _loading ? null : onTap,
      child: Container(
        height: 120,
        decoration: BoxDecoration(
          color: AppColors.bgSection,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: done ? _kGreen : AppColors.divider,
            width: done ? 1.8 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: done
            ? Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(file, fit: BoxFit.cover),
                  PositionedDirectional(
                    top: 6,
                    end: 6,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: const BoxDecoration(
                        color: _kGreen,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check,
                        color: Colors.white,
                        size: 14,
                      ),
                    ),
                  ),
                  PositionedDirectional(
                    bottom: 0,
                    start: 0,
                    end: 0,
                    child: Container(
                      color: Colors.black54,
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Text(
                        '$label · tap to change',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ),
                ],
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_a_photo_outlined, color: roleColor, size: 28),
                  const SizedBox(height: 8),
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _kText,
                    ),
                  ),
                  Text(
                    'Tap to upload'.tr,
                    style: TextStyle(fontSize: 10, color: _kTextSub),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildPasswordField() {
    final roleColor =
        _roles.firstWhere((r) => r['value'] == _role)['color'] as Color;
    return AuthInput(
      controller: _pass,
      hint: 'Password (min 6 characters)',
      icon: Icons.lock_outline_rounded,
      accent: roleColor,
      obscure: _obscure,
      action: TextInputAction.done,
      suffix: IconButton(
        tooltip: _obscure ? 'Show password' : 'Hide password',
        onPressed: () => setState(() => _obscure = !_obscure),
        icon: Icon(
          _obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          size: 20,
          color: _kTextSub,
        ),
      ),
    );
  }

  Widget _buildPrimaryButton() {
    final roleColor =
        _roles.firstWhere((r) => r['value'] == _role)['color'] as Color;
    return AuthPillButton(
      label: 'Create Account'.tr,
      color: roleColor,
      loading: _loading,
      onPressed: _signup,
    );
  }

  Widget _label(String text) => Text(
    text,
    style: const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: _kTextSub,
      letterSpacing: 0.3,
    ),
  );
}
