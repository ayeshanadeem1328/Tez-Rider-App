import '../../core/dynamic_translator.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../core/order_status.dart';
import '../../screens/customer/order_tracking_screen.dart';
import '../delivery_otp_card.dart';
import 'order_again_actions.dart';

class CustomerOrderCard extends StatelessWidget {
  final Map<String, dynamic> order;
  final Color purple;
  final Color green;
  final Color saffron;
  final Color pink;
  final Color teal;
  final Color cardColor;
  final Color textColor;
  final Color textSubColor;

  const CustomerOrderCard({
    super.key,
    required this.order,
    required this.purple,
    required this.green,
    required this.saffron,
    required this.pink,
    required this.teal,
    required this.cardColor,
    required this.textColor,
    required this.textSubColor,
  });

  @override
  Widget build(BuildContext context) {
    final status = OrderStatus.normalize(order['order_status']);
    final amount = order['amount'] ?? 0;
    final rawId = order['id']?.toString() ?? '';
    final id = rawId.isEmpty
        ? '--------'
        : rawId.substring(0, rawId.length < 8 ? rawId.length : 8);

    final Color col;
    switch (status) {
      case OrderStatus.delivered:
        col = green;
        break;
      case OrderStatus.cancelled:
      case OrderStatus.rejected:
        col = pink;
        break;
      case OrderStatus.pending:
        col = purple;
        break;
      case OrderStatus.accepted:
      case OrderStatus.preparing:
        col = saffron;
        break;
      default:
        col = OrderStatus.hasLiveRider(status) ? teal : OrderStatus.color(status);
    }
    final sd = {'icon': OrderStatus.emoji(status), 'label': OrderStatus.label(status)};

    return GestureDetector(
      onTap: rawId.isEmpty ? null : () => Get.to(() => OrderTrackingScreen(orderId: order['id'])),
      child: Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: col.withValues(alpha: 0.20)),
        boxShadow: [
          BoxShadow(
            color: purple.withValues(alpha: 0.07),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: col.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Center(
                    child: Text(
                      sd['icon'] as String,
                      style: const TextStyle(fontSize: 22),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${'Order'.trd} #$id',
                        style: TextStyle(
                          color: textColor,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        ((order['submission_fee'] as num?)?.toDouble() ?? 0) > 0
                            ? 'PKR $amount (${'incl.'.trd} PKR ${((order['submission_fee'] as num).toDouble()).toStringAsFixed(0)} ${'service fee'.trd})'
                            : 'PKR $amount',
                        style: TextStyle(color: textSubColor, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: col.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: col.withValues(alpha: 0.25)),
                  ),
                  child: Text(
                    (sd['label'] as String).trd,
                    style: TextStyle(
                      color: col,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            if (OrderStatus.isActive(status) || OrderStatus.isFailed(status)) ...[
              const SizedBox(height: 10),
              Text(
                OrderStatus.customerMessage(status,
                    reason: (order['rejection_reason'] ?? order['cancellation_reason'])?.toString()),
                style: TextStyle(color: textSubColor, fontSize: 12.5, height: 1.35),
              ),
            ],
            if (OrderStatus.hasLiveRider(status)) ...[
              const SizedBox(height: 12),
              DeliveryOtpCard(orderId: order['id']),
            ],
            if (OrderStatus.isActive(status)) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.radar_rounded, size: 16, color: col),
                  const SizedBox(width: 6),
                  Text(
                    OrderStatus.hasLiveRider(status) ? 'Track rider live'.trd : 'View order progress'.trd,
                    style: TextStyle(color: col, fontSize: 12.5, fontWeight: FontWeight.w800),
                  ),
                  const Spacer(),
                  Icon(Icons.arrow_forward_ios_rounded, size: 13, color: col),
                ],
              ),
            ],
            OrderAgainActions(order: order),
          ],
        ),
      ),
    ),
    );
  }
}

class CustomerMiniOrderStat extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final Color cardColor;
  final Color textSubColor;

  const CustomerMiniOrderStat({
    super.key,
    required this.label,
    required this.value,
    required this.color,
    required this.cardColor,
    required this.textSubColor,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.22)),
        ),
        child: Column(
          children: [
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 13,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label.trd,
              style: TextStyle(
                color: textSubColor,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CustomerOrdersEmptyState extends StatelessWidget {
  final Color purple;
  final Color purpleLight;
  final Color textColor;
  final Color textSubColor;
  final VoidCallback onExploreMenu;

  const CustomerOrdersEmptyState({
    super.key,
    required this.purple,
    required this.purpleLight,
    required this.textColor,
    required this.textSubColor,
    required this.onExploreMenu,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text('🛍️', style: TextStyle(fontSize: 64)),
          const SizedBox(height: 16),
          Text(
            'No orders yet'.tr,
            style: TextStyle(
              color: textColor,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Your order history will appear here'.tr,
            style: TextStyle(color: textSubColor, fontSize: 14),
          ),
          const SizedBox(height: 24),
          GestureDetector(
            onTap: onExploreMenu,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [purple, purpleLight]),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: purple.withValues(alpha: 0.35),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Text(
                'Explore Menu →'.tr,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
