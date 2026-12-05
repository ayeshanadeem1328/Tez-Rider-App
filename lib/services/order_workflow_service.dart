import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class WorkflowResult {
  final bool success;
  final String message;
  final Map<String, dynamic> data;

  const WorkflowResult(this.success, this.message, [this.data = const {}]);

  factory WorkflowResult.fromResponse(dynamic res, {String fallback = 'Done.'}) {
    if (res is Map) {
      final map = Map<String, dynamic>.from(res);
      return WorkflowResult(
        map['success'] == true,
        (map['message'] ?? (map['success'] == true ? fallback : 'Request failed.')).toString(),
        map,
      );
    }
    return WorkflowResult(false, 'Unexpected response from server.');
  }
}

class OrderWorkflowService {
  OrderWorkflowService._();

  static SupabaseClient get _db => Supabase.instance.client;

  static const _notDeployed =
      'The order workflow backend is not deployed yet. Run migrations/order_workflow_v3_migration.sql in Supabase.';

  static Future<WorkflowResult> _call(
    String fn,
    Map<String, dynamic> params, {
    String fallback = 'Done.',
    String notDeployed = _notDeployed,
  }) async {
    try {
      final res = await _db.rpc(fn, params: params);
      return WorkflowResult.fromResponse(res, fallback: fallback);
    } on PostgrestException catch (e) {
      debugPrint('$fn failed: ${e.code} ${e.message}');
      if (e.code == 'PGRST202' || e.code == '42883') {
        return WorkflowResult(false, notDeployed);
      }
      return WorkflowResult(false, e.message);
    } catch (e) {
      debugPrint('$fn failed: $e');
      return WorkflowResult(false, 'Network error. Please try again.');
    }
  }

  static int? _id(dynamic v) => v is int ? v : int.tryParse(v?.toString() ?? '');

  static Future<WorkflowResult> vendorUpdate(
    dynamic orderId,
    String action, {
    String? reason,
    double? lat,
    double? lng,
  }) =>
      _call('vendor_update_order_status', {
        'p_order_id': _id(orderId),
        'p_action': action,
        'p_reason': reason,
        'p_lat': lat,
        'p_lng': lng,
      });

  static Future<WorkflowResult> customerCancel(dynamic orderId, {String? reason}) =>
      _call('customer_cancel_order', {'p_order_id': _id(orderId), 'p_reason': reason});

  static Future<WorkflowResult> requestInstantRider(dynamic orderId) =>
      _call('customer_request_instant_rider', {'p_order_id': _id(orderId)});

  static Future<WorkflowResult> riderSetOnline(bool online) =>
      _call('rider_set_online', {'p_online': online});

  static Future<WorkflowResult> riderUpdateLocation({
    required double lat,
    required double lng,
    double? accuracy,
    double? heading,
    double? speed,
    bool isMocked = false,
  }) =>
      _call('rider_update_location', {
        'p_lat': lat,
        'p_lng': lng,
        'p_accuracy': accuracy,
        'p_heading': heading,
        'p_speed': speed,
        'p_is_mocked': isMocked,
      });

  static Future<List<Map<String, dynamic>>> riderOffers() async {
    try {
      final res = await _db.rpc('get_rider_offers');
      if (res is List) {
        return res.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (e) {
      debugPrint('get_rider_offers failed: $e');
    }
    return const [];
  }

  static Future<WorkflowResult> riderRespond(dynamic assignmentId, bool accept, {String? reason}) =>
      _call('rider_respond_to_offer', {
        'p_assignment_id': _id(assignmentId),
        'p_accept': accept,
        'p_reason': reason,
      });

  static Future<WorkflowResult> riderStage(dynamic orderId, String stage) =>
      _call('rider_update_delivery_stage', {'p_order_id': _id(orderId), 'p_stage': stage});

  static Future<WorkflowResult> riderCancelAssignment(dynamic orderId, {String? reason}) =>
      _call('rider_cancel_assignment', {'p_order_id': _id(orderId), 'p_reason': reason});

  static Future<WorkflowResult> refreshAssignment(dynamic orderId) =>
      _call('refresh_order_assignment', {'p_order_id': _id(orderId)});

  static Future<Map<String, dynamic>?> tracking(dynamic orderId) async {
    try {
      final res = await _db.rpc('get_order_tracking', params: {'p_order_id': _id(orderId)});
      if (res is Map && res['success'] == true) {
        return Map<String, dynamic>.from(res);
      }
    } catch (e) {
      debugPrint('get_order_tracking failed: $e');
    }
    return null;
  }

  static const _experienceNotDeployed =
      'This feature is not set up yet. Run migrations/order_experience_migration.sql in Supabase.';

  static Future<WorkflowResult> queueConfirmationEmail(dynamic orderId, {bool retry = false}) =>
      _call('queue_order_confirmation_email', {'p_order_id': _id(orderId), 'p_retry': retry},
          fallback: 'Confirmation email queued.', notDeployed: _experienceNotDeployed);

  static Future<WorkflowResult> riderRating(dynamic orderId) =>
      _call('get_order_rider_rating', {'p_order_id': _id(orderId)}, notDeployed: _experienceNotDeployed);

  static Future<WorkflowResult> submitRiderRating(dynamic orderId, int rating, {String? comment}) =>
      _call('submit_rider_rating', {
        'p_order_id': _id(orderId),
        'p_rating': rating,
        'p_comment': (comment ?? '').trim().isEmpty ? null : comment!.trim(),
      }, fallback: 'Thank you for rating your rider!', notDeployed: _experienceNotDeployed);
}
