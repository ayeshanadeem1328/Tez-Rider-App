import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/prescription_model.dart';
import '../utils/image_compress.dart';

/// Prescription upload (customer) and review (vendor) for medicines whose
/// product has `requires_prescription = true`.
///
/// Images live in the PRIVATE `prescriptions` storage bucket under
/// `<auth uid>/<random>.jpg`. The table stores that storage path (not a
/// signed URL, which would expire); a short-lived signed URL is created only
/// when someone allowed by the storage policy opens the image.
class PrescriptionService {
  PrescriptionService._();

  static const bucket = 'prescriptions';
  static SupabaseClient get _db => Supabase.instance.client;

  /// Uploads the prescription photo and returns its storage path.
  static Future<String> uploadImage(Uint8List original, {String ext = 'jpg'}) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) throw Exception('Please sign in again to upload a prescription.');
    final mime = ext == 'png' ? 'image/png' : 'image/jpeg';
    final packed = await compressProductImage(original, ext, mime);
    final rnd = Random.secure();
    final token = List.generate(12, (_) => rnd.nextInt(256))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    final path = '$uid/${DateTime.now().millisecondsSinceEpoch}_$token.${packed.ext}';
    await _db.storage.from(bucket).uploadBinary(
          path,
          packed.bytes,
          fileOptions: FileOptions(contentType: packed.mime, upsert: false),
        );
    return path;
  }

  /// Creates the review record for one store's part of an order and links it
  /// to that vendor order. Done server-side by `attach_prescription`, which
  /// checks the order belongs to the caller (see
  /// migrations/prescription_workflow_restore_migration.sql).
  static Future<void> createForVendorOrder({
    required String imagePath,
    required dynamic vendorOrderId,
  }) async {
    await _db.rpc('attach_prescription', params: {
      'p_vendor_order_id': _id(vendorOrderId),
      'p_image_path': imagePath,
    });
  }

  /// No photo: the customer ticked the responsibility declaration instead.
  /// Creates the same review record (without an image) so the pharmacy can
  /// still approve or reject the store order. See
  /// migrations/prescription_declaration_migration.sql.
  static Future<void> createDeclarationForVendorOrder({required dynamic vendorOrderId}) async {
    await _db.rpc('attach_prescription_declaration', params: {
      'p_vendor_order_id': _id(vendorOrderId),
    });
  }

  /// A viewable URL for a stored prescription. Rows written by the older app
  /// version hold a full URL; those are returned unchanged.
  static Future<String?> viewUrl(String stored) async {
    final s = stored.trim();
    if (s.isEmpty) return null;
    if (s.startsWith('http')) return s;
    try {
      return await _db.storage.from(bucket).createSignedUrl(s, 60 * 10);
    } catch (e) {
      debugPrint('Prescription signed URL failed: $e');
      return null;
    }
  }

  static Future<PrescriptionModel?> forVendorOrder(dynamic vendorOrderId) async {
    try {
      final row = await _db
          .from('prescriptions')
          .select()
          .eq('vendor_order_id', _id(vendorOrderId))
          .order('uploaded_at', ascending: false)
          .limit(1)
          .maybeSingle();
      return row == null ? null : PrescriptionModel.fromJson(row);
    } catch (e) {
      debugPrint('Load prescription failed: $e');
      return null;
    }
  }

  /// Vendor approves: the store order becomes a normal pending order the
  /// vendor can accept, and the customer is notified.
  static Future<bool> approve(PrescriptionModel p, {String? notes}) =>
      _review(p, approved: true, notes: notes);

  /// Vendor rejects: the store order is closed as `prescription_rejected`.
  static Future<bool> reject(PrescriptionModel p, {required String reason}) =>
      _review(p, approved: false, notes: reason);

  /// Server-side `review_prescription` checks the caller is the vendor and
  /// updates the prescription, store order, order and notification together.
  static Future<bool> _review(PrescriptionModel p, {required bool approved, String? notes}) async {
    if (p.id == null) return false;
    try {
      await _db.rpc('review_prescription', params: {
        'p_prescription_id': _id(p.id),
        'p_approve': approved,
        'p_notes': notes,
      });
      return true;
    } catch (e) {
      debugPrint('Prescription review failed: $e');
      return false;
    }
  }

  static dynamic _id(dynamic v) => v == null ? null : (int.tryParse(v.toString()) ?? v);
}
