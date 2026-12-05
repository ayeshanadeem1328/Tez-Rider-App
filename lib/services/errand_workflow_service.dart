import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'order_workflow_service.dart';

class ErrandImage {
  final String kind;
  final String path;
  final String? url;
  const ErrandImage({required this.kind, required this.path, this.url});

  String get label {
    switch (kind) {
      case 'pickup_proof':
        return 'Pickup proof';
      case 'delivery_proof':
        return 'Delivery proof';
      case 'receipt':
        return 'Purchase receipt';
      default:
        return 'Reference picture';
    }
  }
}

class ErrandWorkflowService {
  ErrandWorkflowService._();

  static SupabaseClient get _db => Supabase.instance.client;
  static const bucket = 'errand-images';
  static const maxImageBytes = 5 * 1024 * 1024;
  static const maxReferenceImages = 6;
  static const allowedExtensions = {'jpg', 'jpeg', 'png', 'webp'};

  static const _notDeployed =
      'Personal Errands v2 is not deployed yet. Run migrations/personal_errands_v2_migration.sql in Supabase.';

  static int? _id(dynamic v) => v is int ? v : int.tryParse(v?.toString() ?? '');

  static Future<WorkflowResult> _call(String fn, Map<String, dynamic> params) async {
    try {
      final res = await _db.rpc(fn, params: params);
      return WorkflowResult.fromResponse(res);
    } on PostgrestException catch (e) {
      debugPrint('$fn failed: ${e.code} ${e.message}');
      if (e.code == 'PGRST202' || e.code == '42883') {
        return const WorkflowResult(false, _notDeployed);
      }
      return WorkflowResult(false, e.message);
    } catch (e) {
      debugPrint('$fn failed: $e');
      return const WorkflowResult(false, 'Network error. Please try again.');
    }
  }

  static const _ratingNotDeployed =
      'Errand rating is not set up yet. Run migrations/errand_rider_rating_migration.sql in Supabase.';

  static Future<WorkflowResult> _ratingCall(String fn, Map<String, dynamic> params) async {
    try {
      final res = await _db.rpc(fn, params: params);
      return WorkflowResult.fromResponse(res, fallback: 'Thank you for rating your rider!');
    } on PostgrestException catch (e) {
      debugPrint('$fn failed: ${e.code} ${e.message}');
      if (e.code == 'PGRST202' || e.code == '42883') {
        return const WorkflowResult(false, _ratingNotDeployed);
      }
      return WorkflowResult(false, e.message);
    } catch (e) {
      debugPrint('$fn failed: $e');
      return const WorkflowResult(false, 'Network error. Please try again.');
    }
  }

  /// Customer's rating of the rider for a completed errand (can_rate / rated).
  static Future<WorkflowResult> riderRating(dynamic errandId) =>
      _ratingCall('get_errand_rider_rating', {'p_errand_id': _id(errandId)});

  static Future<WorkflowResult> submitRiderRating(dynamic errandId, int rating, {String? comment}) =>
      _ratingCall('submit_errand_rider_rating', {
        'p_errand_id': _id(errandId),
        'p_rating': rating,
        'p_comment': (comment ?? '').trim().isEmpty ? null : comment!.trim(),
      });

  static Future<WorkflowResult> riderOptions(dynamic errandId) =>
      _call('get_errand_rider_options', {'p_errand_id': _id(errandId)});

  static Future<WorkflowResult> selectRider(dynamic errandId, {dynamic riderId}) =>
      _call('customer_select_errand_rider', {
        'p_errand_id': _id(errandId),
        'p_rider_id': riderId == null ? null : _id(riderId),
      });

  static Future<WorkflowResult> refresh(dynamic errandId) =>
      _call('refresh_errand_assignment', {'p_errand_id': _id(errandId)});

  static Future<WorkflowResult> keepWaiting(dynamic errandId) =>
      _call('customer_keep_waiting_errand', {'p_errand_id': _id(errandId)});

  static Future<WorkflowResult> cancel(dynamic errandId, String reason) =>
      _call('customer_cancel_errand', {'p_errand_id': _id(errandId), 'p_reason': reason});

  static Future<WorkflowResult> advance(dynamic errandId, String nextStatus, {double? lat, double? lng}) =>
      _call('rider_advance_errand', {
        'p_errand_id': _id(errandId),
        'p_next_status': nextStatus,
        'p_lat': lat,
        'p_lng': lng,
      });

  static Future<WorkflowResult> verifyOtp(
    dynamic errandId,
    String otp, {
    required double lat,
    required double lng,
    bool isMocked = false,
  }) =>
      _call('verify_errand_otp', {
        'p_errand_id': _id(errandId),
        'p_otp': otp.trim(),
        'p_lat': lat,
        'p_lng': lng,
        'p_is_mocked': isMocked,
      });

  static Future<WorkflowResult> resendOtp(dynamic errandId) =>
      _call('resend_errand_otp', {'p_errand_id': _id(errandId)});

  static String normalizeExt(String nameOrExt) {
    final ext = nameOrExt.contains('.') ? nameOrExt.split('.').last : nameOrExt;
    final e = ext.toLowerCase().trim();
    return e == 'jpeg' ? 'jpg' : e;
  }

  static String? validateImage(Uint8List bytes, String nameOrExt) {
    if (bytes.isEmpty) return 'The picture is empty.';
    if (!allowedExtensions.contains(normalizeExt(nameOrExt))) {
      return 'Only JPG, PNG or WEBP pictures are allowed.';
    }
    if (bytes.length > maxImageBytes) {
      return 'Each picture must be 5 MB or smaller.';
    }
    return null;
  }

  static String _contentType(String ext) {
    switch (ext) {
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      default:
        return 'image/jpeg';
    }
  }

  static Future<WorkflowResult> uploadImage({
    required dynamic errandId,
    required String kind,
    required Uint8List bytes,
    required String nameOrExt,
  }) async {
    final invalid = validateImage(bytes, nameOrExt);
    if (invalid != null) return WorkflowResult(false, invalid);
    final ext = normalizeExt(nameOrExt);
    final path = '${_id(errandId)}/$kind/${DateTime.now().microsecondsSinceEpoch}.$ext';
    try {
      await _db.storage.from(bucket).uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(contentType: _contentType(ext), upsert: false),
          );
    } catch (e) {
      debugPrint('Errand image upload failed: $e');
      return const WorkflowResult(false, 'Picture upload failed. Check your connection and try again.');
    }
    final res = await _call('add_errand_image', {
      'p_errand_id': _id(errandId),
      'p_kind': kind,
      'p_path': path,
    });
    return res.success ? WorkflowResult(true, 'Uploaded.', {'path': path}) : res;
  }

  static Future<String?> signedUrl(String path) async {
    try {
      return await _db.storage.from(bucket).createSignedUrl(path, 3600);
    } catch (_) {
      return null;
    }
  }

  static Future<List<ErrandImage>> images(dynamic errandId) async {
    try {
      final rows = await _db
          .from('personal_errand_images')
          .select('kind, storage_path')
          .eq('errand_id', _id(errandId) ?? -1)
          .order('id') as List;
      final out = <ErrandImage>[];
      for (final r in rows) {
        final path = r['storage_path'].toString();
        out.add(ErrandImage(kind: r['kind'].toString(), path: path, url: await signedUrl(path)));
      }
      return out;
    } catch (e) {
      debugPrint('Errand images load failed: $e');
      return const [];
    }
  }
}
