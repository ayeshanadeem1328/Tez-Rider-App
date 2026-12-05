import 'package:flutter/material.dart';
import 'dynamic_translator.dart';

class OrderStatus {
  OrderStatus._();

  static const pending = 'pending';
  static const accepted = 'accepted';
  static const preparing = 'preparing';
  static const readyForPickup = 'ready_for_pickup';
  static const waitingForRider = 'waiting_for_rider';
  static const riderAssigned = 'rider_assigned';
  static const riderAtVendor = 'rider_at_vendor';
  static const pickedUp = 'picked_up';
  static const onTheWay = 'on_the_way';
  static const delivered = 'delivered';
  static const rejected = 'rejected';
  static const cancelled = 'cancelled';
  static const deliveryException = 'delivery_exception';

  static String normalize(dynamic raw) {
    final s = (raw ?? '').toString().trim().toLowerCase();
    switch (s) {
      case '':
      case 'placed':
      case 'searching':
        return pending;
      case 'confirmed':
        return accepted;
      case 'ready':
        return readyForPickup;
      case 'in_transit':
        return onTheWay;
      case 'canceled':
        return cancelled;
      default:
        return s;
    }
  }

  static const _progression = [
    pending,
    accepted,
    preparing,
    readyForPickup,
    waitingForRider,
    riderAssigned,
    riderAtVendor,
    pickedUp,
    onTheWay,
    delivered,
  ];

  static int rank(dynamic raw) => _progression.indexOf(normalize(raw));

  static bool isFinal(dynamic raw) {
    final s = normalize(raw);
    return s == delivered || s == rejected || s == cancelled;
  }

  static bool isFailed(dynamic raw) {
    final s = normalize(raw);
    return s == rejected || s == cancelled;
  }

  static bool isActive(dynamic raw) => !isFinal(raw);

  static bool hasLiveRider(dynamic raw) {
    final s = normalize(raw);
    return s == riderAssigned || s == riderAtVendor || s == pickedUp || s == onTheWay;
  }

  static bool isInTransit(dynamic raw) {
    final s = normalize(raw);
    return s == pickedUp || s == onTheWay;
  }

  static bool isSearchingRider(dynamic raw) {
    final s = normalize(raw);
    return s == readyForPickup || s == waitingForRider;
  }

  /// Shown to users, so it follows the app language.
  static String label(dynamic raw) => _labelEn(raw).trd;

  static String _labelEn(dynamic raw) {
    switch (normalize(raw)) {
      case pending:
        return 'Awaiting Confirmation';
      case accepted:
        return 'Accepted';
      case preparing:
        return 'Preparing';
      case readyForPickup:
        return 'Ready for Pickup';
      case waitingForRider:
        return 'Finding a Rider';
      case riderAssigned:
        return 'Rider Assigned';
      case riderAtVendor:
        return 'Rider at Store';
      case pickedUp:
        return 'Picked Up';
      case onTheWay:
        return 'On the Way';
      case delivered:
        return 'Delivered';
      case rejected:
        return 'Rejected';
      case cancelled:
        return 'Cancelled';
      case deliveryException:
        return 'Delivery Issue';
      default:
        final s = normalize(raw).replaceAll('_', ' ');
        return s.isEmpty ? 'Unknown' : s[0].toUpperCase() + s.substring(1);
    }
  }

  static String customerMessage(dynamic raw, {String? riderName, String? reason}) =>
      _customerMessageEn(raw, riderName: riderName, reason: reason).trd;

  static String _customerMessageEn(dynamic raw, {String? riderName, String? reason}) {
    final rider = (riderName == null || riderName.trim().isEmpty) ? 'Your rider' : riderName.trim();
    switch (normalize(raw)) {
      case pending:
        return 'Your order has been placed. Waiting for vendor confirmation.';
      case accepted:
        return 'Your order has been accepted by the vendor. Your order is now being prepared.';
      case preparing:
        return 'Your order is being prepared.';
      case readyForPickup:
      case waitingForRider:
        return 'Your order is ready! We are now finding the nearest available rider to deliver your order.';
      case riderAssigned:
        return 'Your rider has been assigned! $rider will pick up your order shortly.';
      case riderAtVendor:
        return '$rider has reached the store to collect your order.';
      case pickedUp:
      case onTheWay:
        return 'Your order has been picked up by your rider and is on its way!';
      case delivered:
        return 'Your order has been successfully delivered. Thank you for choosing Tez Rider!';
      case rejected:
        return 'Sorry, the vendor could not accept your order.'
            '${reason != null && reason.trim().isNotEmpty ? ' Reason: ${reason.trim()}' : ''}';
      case cancelled:
        return 'This order was cancelled.'
            '${reason != null && reason.trim().isNotEmpty ? ' Reason: ${reason.trim()}' : ''}';
      case deliveryException:
        return 'There was an issue delivering your order. Our support team is reviewing it.';
      default:
        return _labelEn(raw);
    }
  }

  static Color color(dynamic raw) {
    switch (normalize(raw)) {
      case pending:
        return const Color(0xFF6366F1);
      case accepted:
      case preparing:
        return const Color(0xFFF59E0B);
      case readyForPickup:
      case waitingForRider:
        return const Color(0xFF8B5CF6);
      case riderAssigned:
      case riderAtVendor:
      case pickedUp:
      case onTheWay:
        return const Color(0xFF06B6D4);
      case delivered:
        return const Color(0xFF10B981);
      case rejected:
      case cancelled:
        return const Color(0xFFEC4899);
      case deliveryException:
        return const Color(0xFFEF4444);
      default:
        return const Color(0xFF6B7280);
    }
  }

  static String emoji(dynamic raw) {
    switch (normalize(raw)) {
      case pending:
        return '⏳';
      case accepted:
        return '✅';
      case preparing:
        return '🍳';
      case readyForPickup:
        return '📦';
      case waitingForRider:
        return '🔎';
      case riderAssigned:
      case riderAtVendor:
        return '🏍️';
      case pickedUp:
      case onTheWay:
        return '🛵';
      case delivered:
        return '✅';
      case rejected:
      case cancelled:
        return '❌';
      case deliveryException:
        return '⚠️';
      default:
        return '📋';
    }
  }
}

class OrderTimelineStage {
  final String title;
  final String description;
  final IconData icon;

  final String timestampField;

  final int reachedAtRank;

  const OrderTimelineStage({
    required this.title,
    required this.description,
    required this.icon,
    required this.timestampField,
    required this.reachedAtRank,
  });

  static const stages = <OrderTimelineStage>[
    OrderTimelineStage(
      title: 'Order Placed',
      description: 'Waiting for the vendor to confirm your order.',
      icon: Icons.receipt_long_rounded,
      timestampField: 'created_at',
      reachedAtRank: 0,
    ),
    OrderTimelineStage(
      title: 'Vendor Accepted',
      description: 'The vendor confirmed your order.',
      icon: Icons.storefront_rounded,
      timestampField: 'accepted_at',
      reachedAtRank: 1,
    ),
    OrderTimelineStage(
      title: 'Preparing Your Order',
      description: 'Your order is being prepared.',
      icon: Icons.restaurant_rounded,
      timestampField: 'preparing_at',
      reachedAtRank: 2,
    ),
    OrderTimelineStage(
      title: 'Ready for Pickup',
      description: 'Your order is packed and ready.',
      icon: Icons.inventory_2_rounded,
      timestampField: 'ready_at',
      reachedAtRank: 3,
    ),
    OrderTimelineStage(
      title: 'Finding a Rider',
      description: 'Matching the nearest available rider.',
      icon: Icons.travel_explore_rounded,
      timestampField: 'rider_search_started_at',
      reachedAtRank: 4,
    ),
    OrderTimelineStage(
      title: 'Rider Assigned',
      description: 'A rider accepted your delivery.',
      icon: Icons.two_wheeler_rounded,
      timestampField: 'rider_assigned_at',
      reachedAtRank: 5,
    ),
    OrderTimelineStage(
      title: 'Rider Arrived at Vendor',
      description: 'Your rider reached the store.',
      icon: Icons.store_mall_directory_rounded,
      timestampField: 'rider_arrived_at',
      reachedAtRank: 6,
    ),
    OrderTimelineStage(
      title: 'Order Picked Up',
      description: 'Your rider collected the order.',
      icon: Icons.shopping_bag_rounded,
      timestampField: 'picked_up_at',
      reachedAtRank: 7,
    ),
    OrderTimelineStage(
      title: 'On the Way',
      description: 'Your rider is heading to you.',
      icon: Icons.delivery_dining_rounded,
      timestampField: 'in_transit_at',
      reachedAtRank: 8,
    ),
    OrderTimelineStage(
      title: 'Delivered',
      description: 'Verified with your delivery OTP.',
      icon: Icons.home_rounded,
      timestampField: 'delivered_at',
      reachedAtRank: 9,
    ),
  ];
}
