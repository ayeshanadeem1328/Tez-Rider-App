import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../screens/customer_dashboard.dart';
import '../screens/rider_dashboard.dart';
import '../screens/vendor_dashboard.dart';

class AuthGate {
  AuthGate._();

  static const redirectUrl = 'tezrider://login-callback';

  static const _storage = FlutterSecureStorage();
  static DateTime? _lastEnter;
  static bool _busy = false;

  static bool isFreshVerification(User u) {
    final c = DateTime.tryParse(u.emailConfirmedAt ?? '');
    final l = DateTime.tryParse(u.lastSignInAt ?? '');
    if (c == null || l == null) return false;
    return l.difference(c).abs().inSeconds < 20 &&
        DateTime.now().toUtc().difference(c.toUtc()).inMinutes < 10;
  }

  static Future<void> enter(User user, {bool force = false}) async {
    if (_busy) return;
    if (!force &&
        _lastEnter != null &&
        DateTime.now().difference(_lastEnter!).inSeconds < 15) {
      return;
    }
    _busy = true;
    try {
      final client = Supabase.instance.client;
      final email = user.email ?? '';
      final meta = user.userMetadata ?? <String, dynamic>{};
      final metaRole = (meta['role'] ?? 'customer').toString();
      final needsApproval = metaRole == 'rider' || metaRole == 'vendor';

      var rec = await client
          .from('users')
          .select('*')
          .eq('email', email)
          .maybeSingle();

      if (rec == null) {
        final data = <String, dynamic>{
          'name': meta['name'] ?? '',
          'email': email,
          'phone': meta['phone'] ?? '',
          'role': metaRole,
          'verification_status': needsApproval ? 'pending' : 'approved',
        };
        if (needsApproval && (meta['cnic'] ?? '').toString().isNotEmpty) {
          data['cnic'] = meta['cnic'];
        }
        if (metaRole == 'rider') {
          data['cnic_front_path'] = meta['cnic_front_path'];
          data['cnic_back_path'] = meta['cnic_back_path'];
          data['cnic_submitted_at'] = DateTime.now().toUtc().toIso8601String();
        }
        try {
          await client.from('users').upsert(data, onConflict: 'email');
          rec = await client
              .from('users')
              .select('*')
              .eq('email', email)
              .maybeSingle();
          if (metaRole == 'vendor' &&
              rec != null &&
              (meta['store_name'] ?? '').toString().isNotEmpty) {
            await client.from('vendors').upsert({
              'user_id': rec['id'],
              'store_name': meta['store_name'],
              'is_active': true,
            }, onConflict: 'user_id');
          }
        } catch (e) {
          debugPrint('AuthGate profile rebuild failed: $e');
        }
      }

      if (rec != null && needsApproval) {
        final patch = <String, dynamic>{};
        final hasCnic = (rec['cnic'] ?? '').toString().isNotEmpty;
        if (!hasCnic && (meta['cnic'] ?? '').toString().isNotEmpty) {
          patch['cnic'] = meta['cnic'];
        }
        if (metaRole == 'rider') {
          final f = (rec['cnic_front_path'] ?? '').toString();
          final b = (rec['cnic_back_path'] ?? '').toString();
          if (f.isEmpty &&
              (meta['cnic_front_path'] ?? '').toString().isNotEmpty) {
            patch['cnic_front_path'] = meta['cnic_front_path'];
          }
          if (b.isEmpty &&
              (meta['cnic_back_path'] ?? '').toString().isNotEmpty) {
            patch['cnic_back_path'] = meta['cnic_back_path'];
          }
          if (patch.isNotEmpty && rec['cnic_submitted_at'] == null) {
            patch['cnic_submitted_at'] = DateTime.now()
                .toUtc()
                .toIso8601String();
          }
        }
        if (patch.isNotEmpty) {
          try {
            await client.from('users').update(patch).eq('email', email);
            rec = {...rec, ...patch};
          } catch (e) {
            debugPrint('AuthGate CNIC patch failed: $e');
          }
        }
      }

      if (rec?['is_blocked'] == true) {
        await _storage.delete(key: 'tr_refresh');
        await _storage.delete(key: 'tr_role');
        await _storage.write(key: 'user_logged_in', value: 'false');
        await client.auth.signOut();
        _lastEnter = DateTime.now();
        Get.offAllNamed(
          '/blocked',
          arguments: {'reason': rec?['blocked_reason']},
        );
        return;
      }

      final role = (rec?['role'] ?? metaRole).toString();
      final status =
          (rec?['verification_status'] ??
                  ((role == 'rider' || role == 'vendor')
                      ? 'pending'
                      : 'approved'))
              .toString();

      if ((role == 'rider' || role == 'vendor') && status != 'approved') {
        await _storage.delete(key: 'tr_refresh');
        await _storage.delete(key: 'tr_role');
        await _storage.write(key: 'user_logged_in', value: 'false');
        _lastEnter = DateTime.now();
        Get.offAllNamed(
          '/pending_verification',
          arguments: {
            'status': status,
            'reason': rec?['rejection_reason'],
            'role': role,
          },
        );
        return;
      }

      final session = client.auth.currentSession;
      await _storage.write(
        key: 'tr_refresh',
        value: session?.refreshToken ?? '',
      );
      await _storage.write(key: 'tr_role', value: role);
      await _storage.write(key: 'user_logged_in', value: 'true');
      _lastEnter = DateTime.now();
      await _goTo(role);
    } catch (e) {
      debugPrint('AuthGate.enter error: $e');
      Get.offAllNamed('/login');
    } finally {
      _busy = false;
    }
  }

  static Future<void> _goTo(String role) async {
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
        await Supabase.instance.client.auth.signOut();
        Get.offAllNamed('/login');
        Get.snackbar(
          'Admin Portal'.tr,
          'Admin accounts use the separate Tez Rider Web Admin Portal.'.tr,
          snackPosition: SnackPosition.BOTTOM,
        );
        break;
      default:
        Get.offAll(
          () => const CustomerDashboard(),
          transition: Transition.fadeIn,
        );
    }
  }
}
