import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class NotificationController extends GetxController {
  final _supabase = Supabase.instance.client;
  var notifications = <Map<String, dynamic>>[].obs;
  var unreadCount = 0.obs;
  var isLoading = true.obs;

  dynamic _appUserId;

  @override
  void onInit() {
    super.onInit();
    _listenToNotifications();
  }

  Future<void> _listenToNotifications() async {
    final user = _supabase.auth.currentUser;
    if (user == null) {
      isLoading.value = false;
      return;
    }

    try {
      final userRecord = await _supabase
          .from('users')
          .select('id')
          .ilike('email', user.email!)
          .maybeSingle();
      if (userRecord == null) {
        isLoading.value = false;
        return;
      }
      _appUserId = userRecord['id'];

      _supabase
          .from('notifications')
          .stream(primaryKey: ['id'])
          .eq('user_id', _appUserId)
          .order('created_at')
          .listen((data) {
        final list = List<Map<String, dynamic>>.from(data).reversed.toList();
        _announceNew(list);
        notifications.value = list;
        unreadCount.value = notifications.where((n) => n['is_read'] == false).length;
        isLoading.value = false;
      }, onError: (error) {
        debugPrint('Error listening to notifications: $error');
        isLoading.value = false;
      });
    } catch (e) {
      debugPrint('Failed to resolve user for notifications: $e');
      isLoading.value = false;
    }
  }

  final Set<String> _seenIds = {};
  bool _primed = false;

  void _announceNew(List<Map<String, dynamic>> list) {
    final ids = list.map((n) => n['id'].toString()).toSet();
    if (!_primed) {
      _seenIds.addAll(ids);
      _primed = true;
      return;
    }
    final fresh = list
        .where((n) => !_seenIds.contains(n['id'].toString()) && n['is_read'] != true)
        .where((n) => n['type'] != 'delivery_request')
        .toList();
    _seenIds.addAll(ids);
    if (fresh.isEmpty) return;
    final n = fresh.first;
    Get.snackbar(
      (n['title'] ?? 'Tez Rider').toString(),
      (n['message'] ?? '').toString(),
      snackPosition: SnackPosition.TOP,
      duration: const Duration(seconds: 4),
      margin: const EdgeInsets.all(12),
      borderRadius: 14,
      backgroundColor: const Color(0xFF1B5E20),
      colorText: Colors.white,
      icon: const Icon(Icons.notifications_active_rounded, color: Colors.white),
    );
  }

  Future<void> markAsRead(String id) async {
    try {
      await _supabase.from('notifications').update({'is_read': true}).eq('id', id);
    } catch (e) {
      debugPrint('Failed to mark notification as read: $e');
    }
  }

  Future<void> markAllAsRead() async {
    if (_appUserId == null) return;
    try {
      await _supabase.from('notifications').update({'is_read': true}).eq('user_id', _appUserId).eq('is_read', false);
    } catch (e) {
      debugPrint('Failed to mark all as read: $e');
    }
  }

  static Future<void> sendNotification({
    required dynamic userId,
    required String title,
    required String message,
    String type = 'system',
  }) async {
    try {
      await Supabase.instance.client.from('notifications').insert({
        'user_id': userId,
        'title': title,
        'message': message,
        'type': type,
      });
    } catch (e) {
      debugPrint('Failed to send notification: $e');
    }
  }
}