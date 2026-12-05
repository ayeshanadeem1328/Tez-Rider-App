import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../controllers/notification_controller.dart';
import '../../theme/theme_colors.dart';
import 'package:timeago/timeago.dart' as timeago;

class NotificationsScreen extends StatelessWidget {
  NotificationsScreen({super.key});

  final NotificationController notifCtrl = Get.put(NotificationController());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ThemeColors.bg,
      appBar: AppBar(
        title: Text('Notifications'.tr, style: TextStyle(fontWeight: FontWeight.bold, color: ThemeColors.text)),
        backgroundColor: ThemeColors.card,
        elevation: 0,
        iconTheme: IconThemeData(color: ThemeColors.text),
        actions: [
          IconButton(
            icon: const Icon(Icons.done_all),
            tooltip: 'Mark all as read'.tr,
            onPressed: () => notifCtrl.markAllAsRead(),
          )
        ],
      ),
      body: Obx(() {
        if (notifCtrl.isLoading.value) {
          return const Center(child: CircularProgressIndicator(color: Color(0xFF1B5E20)));
        }

        if (notifCtrl.notifications.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.notifications_off_outlined, size: 80, color: ThemeColors.dark ? Colors.grey.shade700 : Colors.grey.shade300),
                const SizedBox(height: 16),
                Text('No notifications yet'.tr, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: ThemeColors.text)),
                const SizedBox(height: 8),
                Text('We will notify you of any updates.'.tr, style: TextStyle(color: ThemeColors.textSub)),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: notifCtrl.notifications.length,
          itemBuilder: (context, i) {
            final n = notifCtrl.notifications[i];
            final bool isRead = n['is_read'] ?? true;
            final DateTime? date = n['created_at'] != null ? DateTime.tryParse(n['created_at']) : null;

            return GestureDetector(
              onTap: () {
                if (!isRead) notifCtrl.markAsRead(n['id'].toString());
              },
              child: Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isRead
                      ? ThemeColors.card
                      : const Color(0xFF1B5E20).withValues(alpha: ThemeColors.dark ? 0.25 : 0.05),
                  borderRadius: BorderRadius.circular(16),
                  border: isRead ? Border.all(color: ThemeColors.border) : Border.all(color: const Color(0xFF1B5E20).withValues(alpha: 0.3)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isRead ? ThemeColors.cardSub : const Color(0xFF1B5E20).withValues(alpha: 0.1),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isRead ? Icons.notifications_none : Icons.notifications_active,
                        color: isRead ? Colors.grey : (ThemeColors.dark ? const Color(0xFF66BB6A) : const Color(0xFF1B5E20)),
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(n['title'] ?? 'Alert', style: TextStyle(fontWeight: isRead ? FontWeight.w600 : FontWeight.bold, fontSize: 16, color: ThemeColors.text)),
                          const SizedBox(height: 6),
                          Text(n['message'] ?? '', style: TextStyle(color: isRead ? ThemeColors.textSub : ThemeColors.text, fontSize: 14)),
                          if (date != null) ...[
                            const SizedBox(height: 8),
                            Text(timeago.format(date), style: const TextStyle(color: Colors.grey, fontSize: 11)),
                          ]
                        ],
                      ),
                    ),
                    if (!isRead)
                      Container(
                        width: 10,
                        height: 10,
                        margin: const EdgeInsets.only(top: 8),
                        decoration: const BoxDecoration(
                          color: Color(0xFFE91E63),
                          shape: BoxShape.circle,
                        ),
                      )
                  ],
                ),
              ),
            );
          },
        );
      }),
    );
  }
}
