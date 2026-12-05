import '../../widgets/auth/biometric_settings_card.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lottie/lottie.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../controllers/current_user_controller.dart';
import '../../controllers/language_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../services/profile_media_service.dart';
import '../../services/verification_service.dart';
import '../../widgets/profile/profile_widgets.dart';
import 'saved_addresses_screen.dart';

const _kPurple = Color(0xFF1B5E20);
Color get _kBg =>
    Get.isDarkMode ? const Color(0xFF0B1410) : const Color(0xFFF8F7FF);
Color get _kCard => Get.isDarkMode ? const Color(0xFF141F19) : Colors.white;
Color get _kTextSub =>
    Get.isDarkMode ? const Color(0xFFADBCB1) : const Color(0xFF6B6B8A);

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with SingleTickerProviderStateMixin {
  final _supabase = Supabase.instance.client;
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String _email = '';
  String _role = 'customer';
  dynamic _userId;
  String? _photoUrl;
  bool _hasAddress = false;
  late final AnimationController _rewardPulseCtrl;
  late final Animation<double> _rewardPulseAnim;
  int _totalOrders = 0;
  int _completedOrders = 0;
  int _pendingOrders = 0;
  int _cancelledOrders = 0;
  double _totalSpent = 0;
  int get _rewardPoints => _completedOrders * 10;

  @override
  void initState() {
    super.initState();
    _rewardPulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _rewardPulseAnim = Tween<double>(
      begin: 0.95,
      end: 1.05,
    ).chain(CurveTween(curve: Curves.easeInOut)).animate(_rewardPulseCtrl);
    _rewardPulseCtrl.repeat(reverse: true);
    _loadProfile();
  }

  @override
  void dispose() {
    _rewardPulseCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    setState(() => _loading = true);
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;
      final rec = await _supabase
          .from('users')
          .select('id, name, phone, email, role, profile_image')
          .eq('email', user.email!)
          .maybeSingle();
      if (rec != null && mounted) {
        _nameCtrl.text = rec['name'] ?? '';
        _phoneCtrl.text = rec['phone'] ?? '';
        _email = rec['email'] ?? user.email ?? '';
        _role = rec['role'] ?? 'customer';
        _photoUrl = rec['profile_image']?.toString();
        final uid = rec['id'];
        _userId = uid;
        try {
          final addr = await _supabase.from('addresses').select('id').eq('user_id', uid).limit(1) as List;
          _hasAddress = addr.isNotEmpty;
        } catch (_) {}
        if (uid != null) {
          try {
            final ordRows = await _supabase
                .from('orders')
                .select('amount, order_status, payment_status')
                .eq('user_id', uid) as List;
            int tot = 0, comp = 0, pend = 0, canc = 0;
            double spent = 0;
            for (final o in ordRows) {
              tot++;
              final os = (o['order_status'] ?? 'placed').toString().toLowerCase();
              final ps = (o['payment_status'] ?? 'pending').toString().toLowerCase();
              if (os == 'cancelled' || os == 'refunded' || os == 'failed' || os == 'payment_failed' || ps == 'failed' || ps == 'refunded') {
                canc++;
              } else if (os == 'delivered') {
                comp++;
                spent += (o['amount'] as num?)?.toDouble() ?? 0.0;
              } else {
                pend++;
              }
            }
            if (mounted) {
              _totalOrders = tot;
              _completedOrders = comp;
              _pendingOrders = pend;
              _cancelledOrders = canc;
              _totalSpent = spent;
            }
          } catch (_) {}
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_nameCtrl.text.trim().isEmpty) {
      Get.snackbar(
        'error'.tr,
        'required_field'.tr,
        backgroundColor: Colors.redAccent,
        colorText: Colors.white,
        snackPosition: SnackPosition.BOTTOM,
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        borderRadius: 14,
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;
      await _supabase
          .from('users')
          .update({
            'name': _nameCtrl.text.trim(),
            'phone': _phoneCtrl.text.trim(),
          })
          .eq('email', user.email!);

      await _supabase.auth.updateUser(
        UserAttributes(data: {'name': _nameCtrl.text.trim()}),
      );

      if (mounted) setState(() {});
      Get.snackbar(
        'preferences_saved'.tr,
        'profile_saved'.tr,
        backgroundColor: _kPurple,
        colorText: Colors.white,
        snackPosition: SnackPosition.BOTTOM,
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        borderRadius: 14,
        duration: const Duration(seconds: 2),
      );
    } catch (e) {
      Get.snackbar(
        'error'.tr,
        'Failed to save: $e',
        backgroundColor: Colors.redAccent,
        colorText: Colors.white,
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<String?> _uploadPhoto(PickedImage img) async {
    if (_userId == null) return 'Please sign in again.';
    final res = await ProfileMediaService.uploadPublicImage(
        userId: _userId, bytes: img.bytes, fileName: img.name, kind: 'avatar');
    if (!res.ok) return res.error;
    try {
      await _supabase.from('users').update({'profile_image': res.value}).eq('id', _userId);
      await ProfileMediaService.removePublicImage(_photoUrl);
      if (mounted) {
        setState(() {
          _photoUrl = '${res.value}?v=${DateTime.now().millisecondsSinceEpoch}';
        });
      }
      CurrentUserController.to.setProfileImage(res.value);
      return null;
    } catch (_) {
      return 'The picture was uploaded but could not be saved. Please try again.';
    }
  }

  Future<String?> _removePhoto() async {
    try {
      await _supabase.from('users').update({'profile_image': null}).eq('id', _userId);
      await ProfileMediaService.removePublicImage(_photoUrl);
      if (mounted) setState(() => _photoUrl = null);
      CurrentUserController.to.setProfileImage(null);
      return null;
    } catch (_) {
      return 'Could not remove the picture. Please try again.';
    }
  }

  Future<void> _changePassword() async {
    final pass = TextEditingController();
    final confirm = TextEditingController();
    String? error;
    final ok = await Get.dialog<bool>(StatefulBuilder(
      builder: (ctx, setSt) => AlertDialog(
        title: Text('Change password'.tr),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: pass,
            obscureText: true,
            decoration: InputDecoration(labelText: 'New password'.tr, helperText: 'At least 8 characters'.tr),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: confirm,
            obscureText: true,
            decoration: InputDecoration(labelText: 'Confirm new password'.tr, errorText: error),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Get.back(result: false), child: Text('Cancel'.tr)),
          FilledButton(
            onPressed: () {
              if (pass.text.length < 8) {
                setSt(() => error = 'Use at least 8 characters.');
              } else if (pass.text != confirm.text) {
                setSt(() => error = 'The passwords do not match.');
              } else {
                Get.back(result: true);
              }
            },
            child: Text('Update'.tr),
          ),
        ],
      ),
    ));
    if (ok != true) return;
    try {
      await _supabase.auth.updateUser(UserAttributes(password: pass.text));
      Get.snackbar('Password updated'.tr, 'Use your new password next time you sign in.'.tr,
          backgroundColor: _kPurple, colorText: Colors.white, snackPosition: SnackPosition.BOTTOM);
    } on AuthException catch (e) {
      Get.snackbar('Password not changed'.tr, e.message,
          backgroundColor: Colors.redAccent, colorText: Colors.white, snackPosition: SnackPosition.BOTTOM);
    } catch (_) {
      Get.snackbar('Password not changed'.tr, 'Check your connection and try again.'.tr,
          backgroundColor: Colors.redAccent, colorText: Colors.white, snackPosition: SnackPosition.BOTTOM);
    }
  }

  @override
  Widget build(BuildContext context) {
    final initial = _nameCtrl.text.isNotEmpty
        ? _nameCtrl.text[0].toUpperCase()
        : '?';

    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: _kPurple,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: Colors.white,
            size: 20,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'My Profile'.tr,
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : Text(
                    'Save'.tr,
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: _kPurple, strokeWidth: 2),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  const SizedBox(height: 12),

                  ProfileAvatarPicker(
                    imageUrl: _photoUrl,
                    displayName: _nameCtrl.text.isEmpty ? initial : _nameCtrl.text,
                    size: 96,
                    onUpload: _uploadPhoto,
                    onRemove: _removePhoto,
                  ),
                  const SizedBox(height: 4),
                  Text('Profile picture is optional'.tr,
                      style: TextStyle(color: _kTextSub, fontSize: 12)),
                  const SizedBox(height: 10),
                  Text(
                    _email,
                    style: TextStyle(color: _kTextSub, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: _kPurple.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _role.capitalizeFirst ?? _role,
                      style: const TextStyle(
                        color: _kPurple,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),

                  const SizedBox(height: 20),

                  ProfileCompletionCard(
                    cardColor: _kCard,
                    textColor: Get.isDarkMode ? const Color(0xFFE5EEE8) : const Color(0xFF1A1340),
                    subTextColor: _kTextSub,
                    items: VerificationService.customerChecklist(
                      name: _nameCtrl.text,
                      phone: _phoneCtrl.text,
                      hasPhoto: (_photoUrl ?? '').isNotEmpty,
                      hasAddress: _hasAddress,
                    ),
                  ),
                  if (!_hasAddress)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: () async {
                          await Get.to(() => const SavedAddressesScreen());
                          _loadProfile();
                        },
                        icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                        label: Text('Add a delivery address'.tr),
                      ),
                    ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _changePassword,
                      icon: const Icon(Icons.lock_reset_rounded),
                      label: Text('Change password'.tr),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _kPurple,
                        minimumSize: const Size.fromHeight(48),
                      ),
                    ),
                  ),

                  const SizedBox(height: 24),

                  _buildPreferences(),

                  const SizedBox(height: 24),

                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF1B5E20), Color(0xFF388E3C)],
                        begin: AlignmentDirectional.centerStart,
                        end: AlignmentDirectional.centerEnd,
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        ScaleTransition(
                          scale: _rewardPulseAnim,
                          child: Lottie.asset(
                            'assets/lottie/rewards.json',
                            width: 64,
                            height: 64,
                            errorBuilder: (_, __, ___) => const SizedBox(
                              width: 64,
                              height: 64,
                              child: Icon(
                                Icons.card_giftcard_rounded,
                                color: Colors.white,
                                size: 38,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'TezRider Rewards'.tr,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _totalOrders == 0
                                    ? '0 points (No Data Available)'
                                    : '$_rewardPoints points available',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _totalOrders == 0
                                    ? 'Orders: 0 · Spent: PKR 0'
                                    : 'Orders: $_totalOrders ($_completedOrders done, $_pendingOrders active, $_cancelledOrders cancelled) · Spent: PKR ${_totalSpent.toStringAsFixed(0)}',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  Container(
                    decoration: BoxDecoration(
                      color: _kCard,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: _kPurple.withValues(alpha: 0.07),
                          blurRadius: 14,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        _field(
                          _nameCtrl,
                          'Full Name',
                          Icons.person_outline,
                          TextInputType.name,
                        ),
                        const SizedBox(height: 16),
                        _field(
                          _phoneCtrl,
                          'Phone Number',
                          Icons.phone_outlined,
                          TextInputType.phone,
                        ),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: _kBg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _kPurple.withValues(alpha: 0.12),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.email_outlined,
                                color: _kTextSub,
                                size: 20,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  _email,
                                  style: TextStyle(
                                    color: _kTextSub,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              Text(
                                'read-only'.tr,
                                style: TextStyle(
                                  color: Color(0xFFB0B0C0),
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 28),

                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: ElevatedButton(
                      onPressed: _saving ? null : _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _kPurple,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        elevation: 0,
                      ),
                      child: _saving
                          ? const CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            )
                          : Text(
                              'Save Changes'.tr,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildPreferences() {
    final themeController = Get.find<ThemeController>();
    final languageController = Get.find<LanguageController>();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('settings'.tr, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 14),
          const BiometricSettingsCard(),
          const SizedBox(height: 14),
          Text('theme'.tr, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 6),
          Obx(
            () => DropdownButtonFormField<ThemeMode>(
              initialValue: themeController.themeMode.value,
              decoration: const InputDecoration(),
              items: [
                DropdownMenuItem(
                  value: ThemeMode.light,
                  child: Text('theme_light'.tr),
                ),
                DropdownMenuItem(
                  value: ThemeMode.dark,
                  child: Text('theme_dark'.tr),
                ),
              ],
              onChanged: (mode) async {
                if (mode == null) return;
                try {
                  await themeController.setThemeMode(mode);
                } catch (e) {
                  Get.snackbar('error'.tr, e.toString());
                }
              },
            ),
          ),
          const SizedBox(height: 14),
          Text('language'.tr, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 6),
          Obx(
            () => DropdownButtonFormField<String>(
              initialValue: languageController.currentLanguage.code,
              decoration: const InputDecoration(),
              items: [
                DropdownMenuItem(
                  value: 'en',
                  child: Text('language_english'.tr),
                ),
                DropdownMenuItem(value: 'ur', child: Text('language_urdu'.tr)),
                DropdownMenuItem(value: 'de', child: Text('language_german'.tr)),
              ],
              onChanged: (languageCode) async {
                if (languageCode == null) return;
                try {
                  await languageController.setLanguage(
                    Locale(languageCode, languageCode == 'ur' ? 'PK' : languageCode == 'de' ? 'DE' : 'US'),
                  );
                } catch (e) {
                  Get.snackbar('error'.tr, e.toString());
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(
    TextEditingController ctrl,
    String label,
    IconData icon,
    TextInputType type,
  ) {
    return TextField(
      controller: ctrl,
      keyboardType: type,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: _kPurple, size: 20),
        filled: true,
        fillColor: _kBg,
        labelStyle: TextStyle(color: _kTextSub),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: _kPurple.withValues(alpha: 0.15)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _kPurple, width: 1.5),
        ),
      ),
    );
  }
}
