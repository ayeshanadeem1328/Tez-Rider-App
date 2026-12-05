import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import '../core/order_status.dart';

class OrderProgressTimeline extends StatefulWidget {
  final Map<String, dynamic> order;
  final Color activeColor;
  final Color textColor;
  final Color subTextColor;

  const OrderProgressTimeline({
    super.key,
    required this.order,
    this.activeColor = const Color(0xFF1B5E20),
    this.textColor = const Color(0xFF1A1340),
    this.subTextColor = const Color(0xFF6B6B8A),
  });

  @override
  State<OrderProgressTimeline> createState() => _OrderProgressTimelineState();
}

class _OrderProgressTimelineState extends State<OrderProgressTimeline>
    with SingleTickerProviderStateMixin {
  // Created in initState, not lazily: a delivered / failed order never shows
  // the pulse, and creating the controller for the first time inside
  // dispose() crashed ("Looking up a deactivated widget's ancestor").
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  static String? _formatTs(dynamic raw) {
    if (raw == null) return null;
    final dt = DateTime.tryParse(raw.toString())?.toLocal();
    if (dt == null) return null;
    final now = DateTime.now();
    final sameDay = dt.year == now.year && dt.month == now.month && dt.day == now.day;
    return sameDay ? DateFormat('h:mm a').format(dt) : DateFormat('d MMM, h:mm a').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final status = OrderStatus.normalize(widget.order['order_status']);
    final failed = OrderStatus.isFailed(status) || status == OrderStatus.deliveryException;
    final rank = OrderStatus.rank(status);

    int effectiveRank = rank;
    if (failed) {
      effectiveRank = -1;
      for (final s in OrderTimelineStage.stages) {
        if (widget.order[s.timestampField] != null) effectiveRank = s.reachedAtRank;
      }
    }
    final delivered = status == OrderStatus.delivered;

    final stages = OrderTimelineStage.stages;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < stages.length; i++)
          _row(
            stage: stages[i],
            done: delivered || stages[i].reachedAtRank < effectiveRank ||
                (failed && stages[i].reachedAtRank <= effectiveRank),
            current: !delivered && !failed && stages[i].reachedAtRank == effectiveRank,
            isLast: i == stages.length - 1 && !failed,
          ),
        if (failed) _failureRow(status),
      ],
    );
  }

  Widget _row({
    required OrderTimelineStage stage,
    required bool done,
    required bool current,
    required bool isLast,
  }) {
    final color = widget.activeColor;
    final ts = _formatTs(widget.order[stage.timestampField]);

    Widget dot;
    if (current) {
      dot = ScaleTransition(
        scale: Tween<double>(begin: 1.0, end: 1.15)
            .animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            boxShadow: [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 12)],
          ),
          child: Icon(stage.icon, size: 18, color: Colors.white),
        ),
      );
    } else {
      dot = Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: done ? color : Colors.transparent,
          border: done ? null : Border.all(color: widget.subTextColor.withValues(alpha: 0.35), width: 2),
        ),
        child: Icon(
          done ? Icons.check_rounded : stage.icon,
          size: 16,
          color: done ? Colors.white : widget.subTextColor.withValues(alpha: 0.55),
        ),
      );
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 40,
            child: Column(
              children: [
                SizedBox(height: 34, child: Center(child: dot)),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2.5,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      decoration: BoxDecoration(
                        color: done ? color.withValues(alpha: 0.55) : widget.subTextColor.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: 6, bottom: isLast ? 0 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          stage.title,
                          style: TextStyle(
                            fontSize: current ? 15 : 14,
                            fontWeight: current ? FontWeight.w800 : (done ? FontWeight.w700 : FontWeight.w500),
                            color: done || current ? widget.textColor : widget.subTextColor.withValues(alpha: 0.7),
                          ),
                        ),
                      ),
                      if (ts != null && (done || current))
                        Text(ts, style: TextStyle(fontSize: 11, color: widget.subTextColor, fontWeight: FontWeight.w600)),
                    ],
                  ),
                  if (done || current) ...[
                    const SizedBox(height: 2),
                    Text(stage.description, style: TextStyle(fontSize: 12, color: widget.subTextColor, height: 1.35)),
                  ],
                  if (current)
                    Container(
                      margin: const EdgeInsets.only(top: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text('In progress'.tr,
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: color)),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _failureRow(String status) {
    final col = OrderStatus.color(status);
    final ts = _formatTs(widget.order['cancelled_at'] ?? widget.order['status_updated_at']);
    final reason = (widget.order['rejection_reason'] ??
            widget.order['cancellation_reason'] ??
            widget.order['delivery_exception_reason'])
        ?.toString();
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: col.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: col.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, color: col),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(OrderStatus.label(status),
                    style: TextStyle(fontWeight: FontWeight.w800, color: col, fontSize: 14)),
                const SizedBox(height: 2),
                Text(
                  OrderStatus.customerMessage(status, reason: reason),
                  style: TextStyle(fontSize: 12, color: widget.subTextColor),
                ),
              ],
            ),
          ),
          if (ts != null) Text(ts, style: TextStyle(fontSize: 11, color: widget.subTextColor)),
        ],
      ),
    );
  }
}
