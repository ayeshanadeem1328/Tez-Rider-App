import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/user_model.dart';
import '../models/order_model.dart';
import '../models/personal_errand_model.dart';
import 'notification_controller.dart';

class AdminController extends GetxController {
  final _supabase = Supabase.instance.client;

  var allUsers = <UserModel>[].obs;
  var riders = <UserModel>[].obs;
  var vendors = <UserModel>[].obs;
  var orders = <OrderModel>[].obs;
  var errands = <PersonalErrand>[].obs;
  var disputes = <Map<String, dynamic>>[].obs;

  var isLoading = true.obs;

  final lastError = RxnString();

  @override
  void onInit() {
    super.onInit();
    _listenToUsers();
    _listenToOrders();
    _listenToErrands();
    _listenToDisputes();
  }

  void _listenToUsers() {
    _supabase.from('users').stream(primaryKey: ['id']).listen((data) {
      final List<UserModel> list = data.map((e) => UserModel.fromJson(e)).toList();

      allUsers.value = list;
      riders.value = list.where((u) => u.role == 'rider').toList();
      vendors.value = list.where((u) => u.role == 'vendor').toList();

      isLoading.value = false;
    }, onError: (error) {
      debugPrint('Error listening to users: $error');
      isLoading.value = false;
    });
  }

  void _listenToOrders() {
    _supabase.from('orders').stream(primaryKey: ['id']).listen((data) {
      orders.value = data.map((e) => OrderModel.fromJson(e)).toList();
    }, onError: (error) {
      debugPrint('Error listening to orders: $error');
    });
  }

  void _listenToErrands() {
    try {
      _supabase.from('personal_errands').stream(primaryKey: ['id']).listen((data) {
        final list = data.map(PersonalErrand.fromJson).toList();
        list.sort((a, b) => (b.createdAt ?? DateTime(2000)).compareTo(a.createdAt ?? DateTime(2000)));
        errands.value = list;
      }, onError: (_) {});
    } catch (_) {}
  }

  void _listenToDisputes() {
    _supabase.from('disputes').stream(primaryKey: ['id']).listen((data) {
      final list = data
          .where((d) => d['room_id'] != null)
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      list.sort((a, b) => (b['created_at'] ?? '')
          .toString()
          .compareTo((a['created_at'] ?? '').toString()));
      disputes.value = list;
    }, onError: (error) {
      debugPrint('Error listening to disputes: $error');
      disputes.value = [];
    });
  }

  void _patchLocalUser(RxList<UserModel> list, String id, String newStatus) {
    final i = list.indexWhere((u) => u.id == id);
    if (i == -1) return;
    list[i] = list[i].copyWith(verificationStatus: newStatus);
    list.refresh();
  }

  void _patchBlocked(RxList<UserModel> list, String id, bool blocked, String reason) {
    final i = list.indexWhere((u) => u.id == id);
    if (i == -1) return;
    list[i] = list[i].copyWith(isBlocked: blocked, blockedReason: reason);
    list.refresh();
  }

  Future<bool> setBlocked(UserModel u,
      {required bool blocked, String? reason}) async {
    if (u.role == 'admin') {
      lastError.value = 'Admin accounts cannot be blocked.';
      return false;
    }
    final me = _supabase.auth.currentUser?.email?.toLowerCase();
    if (me != null && me == u.email.toLowerCase()) {
      lastError.value = 'You cannot block your own account.';
      return false;
    }
    if (blocked && (reason ?? '').trim().isEmpty) {
      lastError.value = 'Please enter a reason for blocking.';
      return false;
    }
    lastError.value = null;
    final why = blocked ? reason!.trim() : '';
    try {
      final rows = await _supabase.from('users').update({
        'is_blocked': blocked,
        'blocked_reason': blocked ? why : null,
        'blocked_at': blocked ? DateTime.now().toUtc().toIso8601String() : null,
      }).eq('id', u.id).select('id');

      if (rows.isEmpty) {
        lastError.value =
            'Database blocked the update (RLS). Run admin_01_user_blocking.sql in Supabase.';
        return false;
      }
      _patchBlocked(allUsers, u.id, blocked, why);
      _patchBlocked(riders, u.id, blocked, why);
      _patchBlocked(vendors, u.id, blocked, why);

      await NotificationController.sendNotification(
        userId: int.tryParse(u.id) ?? u.id,
        title: blocked ? 'Account suspended' : 'Account reactivated',
        message: blocked
            ? 'Your account was suspended by the admin. Reason: $why'
            : 'Your account has been reactivated. You can use TezRider again.',
      );
      return true;
    } on PostgrestException catch (e) {
      debugPrint('setBlocked error: ${e.message}');
      lastError.value = e.message.contains('is_blocked')
          ? 'Column missing. Run admin_01_user_blocking.sql in Supabase first.'
          : e.message;
      return false;
    } catch (e) {
      lastError.value = e.toString();
      return false;
    }
  }

  /// The CNIC sheet shows the owner photo and CNIC images, so approving the
  /// account also approves those document records (otherwise they stay
  /// "pending" and the rider/vendor is never order-ready).
  /// Approving an account also verifies everything the user has already
  /// submitted (documents + payout account), so the rider / vendor is ready
  /// at once instead of staying "waiting for Admin verification".
  /// Items not submitted yet are skipped by the server.
  Future<void> _approveIdentityDocuments(dynamic userId) async {
    for (final doc in const ['profile_photo', 'cnic', 'driving_licence', 'vehicle_registration']) {
      try {
        await _supabase.rpc('admin_review_document', params: {
          'p_user_id': userId,
          'p_doc_type': doc,
          'p_approve': true,
        });
      } catch (e) {
        // Not submitted yet / documents migration not deployed: account approval still stands.
        debugPrint('admin_review_document($doc) failed: $e');
      }
    }
    try {
      await _supabase.rpc('admin_review_payout_account', params: {
        'p_user_id': userId,
        'p_approve': true,
      });
    } catch (e) {
      debugPrint('admin_review_payout_account failed: $e');
    }
  }

  Future<bool> reviewUser(UserModel u, {required bool approve, String? reason}) async {
    if (approve && (u.role == 'rider' || u.role == 'vendor') && !u.hasCnicImages) {
      Get.snackbar('Cannot approve'.tr,
          u.role == 'vendor'
              ? 'Vendor has not uploaded both CNIC images.'.tr
              : 'Rider has not uploaded both CNIC images.'.tr);
      return false;
    }
    if (!approve && (reason ?? '').trim().isEmpty) {
      Get.snackbar('Reason required'.tr, 'Please enter a rejection reason.'.tr);
      return false;
    }
    lastError.value = null;
    try {
      final s = approve ? 'approved' : 'rejected';
      List rows;
      try {
        rows = await _supabase.from('users').update({
          'verification_status': s,
          'rejection_reason': approve ? null : reason!.trim(),
          'reviewed_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', u.id).select('id');
      } on PostgrestException catch (e) {
        debugPrint('reviewUser full update failed: ${e.message}');
        rows = await _supabase
            .from('users')
            .update({'verification_status': s})
            .eq('id', u.id)
            .select('id');
      }
      if (rows.isEmpty) {
        lastError.value =
            'Database blocked the update (RLS). Run fix_admin_review.sql in Supabase.';
        Get.snackbar('Error'.tr, lastError.value!);
        return false;
      }
      if (approve) await _approveIdentityDocuments(u.id);
      _patchLocalUser(riders, u.id, s);
      _patchLocalUser(vendors, u.id, s);
      _patchLocalUser(allUsers, u.id, s);
      Get.snackbar('Success'.tr, approve ? 'Account approved' : 'Application rejected');
      return true;
    } catch (e) {
      debugPrint('reviewUser error: $e');
      lastError.value = e is PostgrestException ? e.message : e.toString();
      Get.snackbar('Error'.tr, 'Failed to update status'.tr);
      return false;
    }
  }

  Future<bool> resolveDispute(Map<String, dynamic> d, {String? note}) async {
    final cleanNote = (note ?? '').trim();
    final now = DateTime.now().toUtc().toIso8601String();
    try {
      final rows = await _supabase.from('disputes').update({
        'status': 'Resolved',
        'resolved_at': now,
        'resolution_note': cleanNote.isEmpty ? null : cleanNote,
      }).eq('id', d['id']).select('id');

      if (rows.isEmpty) {
        Get.snackbar('Error'.tr,
            'Database blocked the update (RLS). Run admin_02_disputes.sql in Supabase.'.tr);
        return false;
      }
      final i = disputes.indexWhere((x) => x['id'] == d['id']);
      if (i != -1) {
        disputes[i] = {
          ...disputes[i],
          'status': 'Resolved',
          'resolved_at': now,
          'resolution_note': cleanNote.isEmpty ? null : cleanNote,
        };
        disputes.refresh();
      }
      final uid = d['raised_by_id'];
      if (uid != null) {
        await NotificationController.sendNotification(
          userId: uid,
          title: 'Dispute resolved'.tr,
          message: cleanNote.isEmpty
              ? 'Your ${d['type'] ?? 'dispute'} dispute was marked resolved by the admin.'
              : 'Your ${d['type'] ?? 'dispute'} dispute was resolved: $cleanNote',
        );
      }
      return true;
    } on PostgrestException catch (e) {
      Get.snackbar(
          'Error'.tr,
          e.message.contains('resolved_at')
              ? 'Column missing. Run admin_02_disputes.sql in Supabase first.'
              : e.message);
      return false;
    } catch (e) {
      Get.snackbar('Error'.tr, 'Could not resolve the dispute: $e');
      return false;
    }
  }

  Future<void> updateStatus(String table, String id, String newStatus) async {
    try {
      if (table == 'users') {
        await _supabase.from(table).update({'verification_status': newStatus}).eq('id', id);
        _patchLocalUser(riders, id, newStatus);
        _patchLocalUser(vendors, id, newStatus);
        _patchLocalUser(allUsers, id, newStatus);
      } else {
        await _supabase.from(table).update({'status': newStatus}).eq('id', id);
      }
      Get.snackbar('Success'.tr, 'Status updated to $newStatus');
    } catch (e) {
      Get.snackbar('Error'.tr, 'Failed to update status'.tr);
    }
  }
}