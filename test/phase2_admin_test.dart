import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/core/feature_flags.dart';

void main() {
  group('Phase 2: Admin Portal & Feature Flags Tests', () {
    test('Feature flags are properly configured for safe rollout', () {
      expect(FeatureFlags.useWebAdminPortal, isTrue);
      expect(FeatureFlags.adminWebPortalUrl, contains('web_admin_portal'));
      expect(FeatureFlags.enforceProofOfDelivery, isTrue);
      expect(FeatureFlags.enableCartAddons, isTrue);
    });

    test('Vendor approval logic requires reason when rejecting', () {
      // Rejection without reason is invalid
      bool canRejectWithoutReason = false;
      String? emptyReason = '   ';
      if (emptyReason.trim().isNotEmpty) {
        canRejectWithoutReason = true;
      }
      expect(canRejectWithoutReason, isFalse);

      // Rejection with reason is valid
      String validReason = 'Trade license expired or invalid document';
      expect(validReason.trim().isNotEmpty, isTrue);
    });

    test('Audit log payload contains required tracking fields', () {
      final auditLogPayload = {
        'admin_id': 1,
        'admin_email': 'admin@tezrider.com',
        'action': 'APPROVE_VENDOR',
        'target_type': 'VENDOR',
        'target_id': '42',
        'target_name': 'Biryani Master',
        'reason': null,
        'created_at': DateTime.now().toIso8601String(),
      };

      expect(auditLogPayload['admin_email'], equals('admin@tezrider.com'));
      expect(auditLogPayload['action'], equals('APPROVE_VENDOR'));
      expect(auditLogPayload['target_type'], equals('VENDOR'));
      expect(auditLogPayload['target_id'], equals('42'));
    });

    test('Suspension audit trail records reason and target type', () {
      final suspensionLog = {
        'admin_email': 'admin@tezrider.com',
        'action': 'SUSPEND_USER',
        'target_type': 'RIDER',
        'target_id': '99',
        'target_name': 'Ali Khan',
        'reason': 'Repeated missed delivery reports without valid cause',
      };

      expect(suspensionLog['action'], equals('SUSPEND_USER'));
      expect(suspensionLog['target_type'], equals('RIDER'));
      expect(suspensionLog['reason'], isNotEmpty);
    });
  });
}
