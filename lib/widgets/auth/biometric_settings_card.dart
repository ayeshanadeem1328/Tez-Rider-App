import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/auth_controller.dart';
import '../../services/biometric_service.dart';

AuthController _authController() =>
    Get.isRegistered<AuthController>() ? Get.find<AuthController>() : Get.put(AuthController(), permanent: true);

/// Turns fingerprint / Face ID login on (after a scan to confirm) or off, and
/// tells the user the result. Shared by the profile card and the drawer switch.
Future<void> toggleBiometricLogin(AuthController auth, bool on, Color accent) async {
  void snack(String title, String msg, bool ok) => Get.snackbar(title.tr, msg.tr,
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: ok ? accent : Colors.orange.shade800,
      colorText: Colors.white,
      margin: const EdgeInsets.all(16));

  if (on) {
    final r = await auth.enableBiometric();
    snack(r.ok ? 'Biometric login enabled' : 'Biometric login not enabled', r.message, r.ok);
  } else {
    await auth.disableBiometric();
    snack('Biometric login disabled', 'You will sign in with your password.', true);
  }
}

/// Compact drawer row with a switch for fingerprint / Face ID login.
class BiometricDrawerTile extends StatefulWidget {
  final Color accent;
  const BiometricDrawerTile({super.key, this.accent = const Color(0xFF1B5E20)});

  @override
  State<BiometricDrawerTile> createState() => _BiometricDrawerTileState();
}

class _BiometricDrawerTileState extends State<BiometricDrawerTile> {
  final AuthController auth = _authController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    auth.refreshBiometricStatus();
  }

  Future<void> _toggle(bool on) async {
    setState(() => _busy = true);
    await toggleBiometricLogin(auth, on, widget.accent);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final a = auth.bioAvailability.value;
      final enabled = auth.isBioEnabled.value;
      final label = auth.bioLabel.value;
      final canUse = a == BiometricAvailability.available;
      final subtitle = switch (a) {
        BiometricAvailability.unsupported => 'Not available on this device',
        BiometricAvailability.notEnrolled => 'Add a fingerprint in phone settings first',
        BiometricAvailability.available => enabled ? 'On — unlock without a password' : 'Off',
      };
      return SwitchListTile(
        secondary: Icon(
          label == 'Face ID' ? Icons.face_retouching_natural_rounded : Icons.fingerprint_rounded,
          color: widget.accent,
        ),
        title: Text('${label.tr} ${'login'.tr}', style: const TextStyle(fontWeight: FontWeight.w500)),
        subtitle: Text(subtitle.tr, style: const TextStyle(fontSize: 12)),
        value: enabled && canUse,
        activeThumbColor: widget.accent,
        onChanged: _busy || !(canUse || enabled) ? null : _toggle,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      );
    });
  }
}

class BiometricSettingsCard extends StatefulWidget {
  final Color accent;
  const BiometricSettingsCard({super.key, this.accent = const Color(0xFF1B5E20)});

  @override
  State<BiometricSettingsCard> createState() => _BiometricSettingsCardState();
}

class _BiometricSettingsCardState extends State<BiometricSettingsCard> {
  final AuthController auth = _authController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    auth.refreshBiometricStatus();
  }

  Future<void> _toggle(bool on) async {
    setState(() => _busy = true);
    await toggleBiometricLogin(auth, on, widget.accent);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final a = auth.bioAvailability.value;
      final enabled = auth.isBioEnabled.value;
      final label = auth.bioLabel.value;
      final canUse = a == BiometricAvailability.available;
      return Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: widget.accent.withValues(alpha: 0.15)),
        ),
        child: Row(children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: widget.accent.withValues(alpha: 0.10), shape: BoxShape.circle),
            child: Icon(label == 'Face ID' ? Icons.face_retouching_natural_rounded : Icons.fingerprint_rounded,
                color: widget.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$label login', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              const SizedBox(height: 2),
              Text(BiometricService.describe(a, label, enabled),
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 12, height: 1.3)),
            ]),
          ),
          _busy
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                )
              : Switch(
                  value: enabled && canUse,
                  activeThumbColor: widget.accent,
                  onChanged: canUse || enabled ? _toggle : null,
                ),
        ]),
      );
    });
  }
}
