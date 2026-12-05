import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/order_presentation.dart';
import '../../core/order_status.dart';
import '../../services/order_workflow_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_network_image.dart';
import '../../widgets/order/rider_vehicle_details.dart';
import '../../widgets/user_avatar.dart';
import '../../widgets/order/rider_rating_card.dart';
import 'order_tracking_screen.dart';
import '../../core/dynamic_translator.dart';

Color get _kBg =>
    Get.isDarkMode ? const Color(0xFF0B1410) : const Color(0xFFF8F7FF);
Color get _kCard => Get.isDarkMode ? const Color(0xFF141F19) : Colors.white;
Color get _kText =>
    Get.isDarkMode ? const Color(0xFFE5EEE8) : const Color(0xFF1A1340);
Color get _kTextSub =>
    Get.isDarkMode ? const Color(0xFFADBCB1) : const Color(0xFF6B6B8A);

class OrderSummaryScreen extends StatefulWidget {
  final dynamic orderId;

  final bool justPlaced;

  const OrderSummaryScreen({
    super.key,
    required this.orderId,
    this.justPlaced = false,
  });

  @override
  State<OrderSummaryScreen> createState() => _OrderSummaryScreenState();
}

class _OrderSummaryScreenState extends State<OrderSummaryScreen> {
  final _supabase = Supabase.instance.client;

  Map<String, dynamic>? _data;
  bool _loading = true;
  bool _offline = false;
  bool _emailBusy = false;
  bool _emailQueueTried = false;
  String? _emailStatus;
  int _emailPolls = 0;

  StreamSubscription? _orderSub;
  Timer? _debounce;
  Timer? _emailPoll;

  @override
  void initState() {
    super.initState();
    _load();
    final id = int.tryParse(widget.orderId?.toString() ?? '');
    if (id != null) {
      _orderSub = _supabase
          .from('orders')
          .stream(primaryKey: ['id'])
          .eq('id', id)
          .listen((_) => _scheduleReload(), onError: (_) {});
    }
  }

  @override
  void dispose() {
    _orderSub?.cancel();
    _debounce?.cancel();
    _emailPoll?.cancel();
    super.dispose();
  }

  void _scheduleReload() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _load);
  }

  Map<String, dynamic> get _order =>
      Map<String, dynamic>.from((_data?['order'] as Map?) ?? const {});
  Map<String, dynamic>? get _rider => _data?['rider'] is Map
      ? Map<String, dynamic>.from(_data!['rider'] as Map)
      : null;
  List<Map<String, dynamic>> get _vendors =>
      ((_data?['vendors'] as List?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
  String get _status => OrderStatus.normalize(_order['order_status']);
  bool get _isCustomer => _data?['viewer'] == 'customer';

  Future<void> _load() async {
    final d = await OrderWorkflowService.tracking(widget.orderId);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _offline = d == null && _data != null;
      if (d != null) {
        _data = d;
        _emailStatus = d['confirmation_email']?.toString() ?? _emailStatus;
      }
    });
    if (d == null) return;

    if (_isCustomer && _emailStatus == null && !_emailQueueTried) {
      _emailQueueTried = true;
      final res = await OrderWorkflowService.queueConfirmationEmail(
        widget.orderId,
      );
      if (!mounted) return;
      final s = res.data['status']?.toString();
      if (s != null) setState(() => _emailStatus = s);
    }
    _watchEmail();
  }

  void _watchEmail() {
    _emailPoll?.cancel();
    if ((_emailStatus == 'pending' || _emailStatus == 'sending') &&
        _emailPolls < 6) {
      _emailPolls++;
      _emailPoll = Timer(const Duration(seconds: 10), _load);
    }
  }

  Future<void> _retryEmail() async {
    setState(() => _emailBusy = true);
    final res = await OrderWorkflowService.queueConfirmationEmail(
      widget.orderId,
      retry: true,
    );
    if (!mounted) return;
    setState(() {
      _emailBusy = false;
      _emailStatus = res.data['status']?.toString() ?? _emailStatus;
      _emailPolls = 0;
    });
    Get.snackbar(
      res.success ? 'Email re-sent' : 'Could not resend',
      res.success ? 'We are sending your confirmation again.' : res.message,
      backgroundColor: res.success ? AppColors.primary : Colors.red,
      colorText: Colors.white,
    );
    _watchEmail();
  }

  void _openTracking() =>
      Get.to(() => OrderTrackingScreen(orderId: widget.orderId));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          'Order Summary'.tr,
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      bottomNavigationBar: _data == null ? null : _trackBar(),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(
                color: AppColors.primary,
                strokeWidth: 2,
              ),
            )
          : _data == null
          ? _errorState()
          : RefreshIndicator(
              color: AppColors.primary,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  if (_offline) _offlineBanner(),
                  if (widget.justPlaced) ...[
                    _successHero(),
                    const SizedBox(height: 14),
                  ],
                  _orderInfoCard(),
                  const SizedBox(height: 14),
                  for (final v in _vendors) ...[
                    _storeCard(v),
                    const SizedBox(height: 14),
                  ],
                  _billCard(),
                  const SizedBox(height: 14),
                  _deliveryCard(),
                  if (_rider != null && !OrderStatus.isFailed(_status)) ...[
                    const SizedBox(height: 14),
                    _riderMini(),
                  ],
                  if (_status == OrderStatus.delivered &&
                      _rider != null &&
                      _isCustomer) ...[
                    const SizedBox(height: 14),
                    RiderRatingCard(
                      key: ValueKey('rate-${widget.orderId}'),
                      orderId: widget.orderId,
                      riderName: (_rider!['name'] ?? 'Your rider').toString(),
                      riderPhoto: _rider!['profile_image']?.toString(),
                      initialReview: _data?['my_rider_review'] is Map
                          ? Map<String, dynamic>.from(
                              _data!['my_rider_review'] as Map,
                            )
                          : null,
                      cardColor: _kCard,
                      textColor: _kText,
                      subTextColor: _kTextSub,
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _errorState() => ListView(
    children: [
      const SizedBox(height: 120),
      Icon(Icons.receipt_long_rounded, size: 64, color: _kTextSub),
      const SizedBox(height: 12),
      Center(
        child: Text(
          'We could not load this order.'.tr,
          style: TextStyle(color: _kTextSub),
        ),
      ),
      Center(
        child: TextButton(
          onPressed: () {
            setState(() => _loading = true);
            _load();
          },
          child: Text('Retry'.tr),
        ),
      ),
    ],
  );

  Widget _offlineBanner() => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    decoration: BoxDecoration(
      color: Colors.orange.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        Icon(Icons.wifi_off_rounded, size: 18, color: Colors.orange),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            'Connection problem — showing the last saved details. Pull down to retry.'.tr,
            style: TextStyle(fontSize: 12.5, color: Colors.orange),
          ),
        ),
      ],
    ),
  );

  Widget _card({String? title, required Widget child, IconData? icon}) =>
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _kCard,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null) ...[
              Row(
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18, color: AppColors.primary),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    title,
                    style: TextStyle(
                      color: _kText,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            child,
          ],
        ),
      );

  Widget _successHero() {
    final stores = _vendors
        .map((v) => (v['name'] ?? 'the store').toString())
        .toSet()
        .join(', ');
    final name = (_data?['customer']?['name'] ?? '')
        .toString()
        .trim()
        .split(' ')
        .first;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primaryLight, AppColors.primaryDark],
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.3),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.4, end: 1),
            duration: const Duration(milliseconds: 650),
            curve: Curves.elasticOut,
            builder: (_, s, child) => Transform.scale(scale: s, child: child),
            child: Container(
              width: 58,
              height: 58,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.check_rounded,
                color: AppColors.primary,
                size: 38,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Order Confirmed!'.tr,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 20,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Thank you${name.isEmpty ? '' : ', $name'}! Your order has been sent to ${stores.isEmpty ? 'the store' : stores}.'.trd,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _orderInfoCard() {
    final o = _order;
    final created = DateTime.tryParse(
      o['created_at']?.toString() ?? '',
    )?.toLocal();
    final col = OrderStatus.color(_status);
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Order ID'.tr,
                      style: TextStyle(color: _kTextSub, fontSize: 12),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Text(
                          '#${widget.orderId}',
                          style: TextStyle(
                            color: _kText,
                            fontWeight: FontWeight.w900,
                            fontSize: 18,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Copy order ID'.tr,
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.copy_rounded,
                            size: 16,
                            color: _kTextSub,
                          ),
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: '${widget.orderId}'),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Order ID copied'.tr)),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: col.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: col.withValues(alpha: 0.3)),
                ),
                child: Text(
                  OrderStatus.label(_status),
                  style: TextStyle(
                    color: col,
                    fontWeight: FontWeight.w800,
                    fontSize: 11.5,
                  ),
                ),
              ),
            ],
          ),
          if (created != null) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(Icons.schedule_rounded, size: 15, color: _kTextSub),
                const SizedBox(width: 6),
                Text(
                  'Placed on ${DateFormat('d MMM yyyy · h:mm a').format(created)}',
                  style: TextStyle(color: _kTextSub, fontSize: 12.5),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Text(
            OrderStatus.customerMessage(
              _status,
              riderName: _rider?['name']?.toString(),
              reason:
                  (_order['rejection_reason'] ?? _order['cancellation_reason'])
                      ?.toString(),
            ),
            style: TextStyle(color: _kText, fontSize: 13, height: 1.4),
          ),
          if (_isCustomer) _emailRow(),
        ],
      ),
    );
  }

  Widget _emailRow() {
    final s = _emailStatus;
    if (s == null || s == 'not_ready') return const SizedBox.shrink();
    late final IconData icon;
    late final Color color;
    late final String text;
    switch (s) {
      case 'sent':
        icon = Icons.mark_email_read_rounded;
        color = AppColors.success;
        text = 'Confirmation email sent to your registered email.';
        break;
      case 'failed':
        icon = Icons.error_outline_rounded;
        color = Colors.red;
        text = 'We could not send the confirmation email. Your order is safe.';
        break;
      case 'no_email':
        icon = Icons.alternate_email_rounded;
        color = _kTextSub;
        text = 'Add an email address to your profile to receive confirmations.';
        break;
      default:
        icon = Icons.outgoing_mail;
        color = AppColors.info;
        text = 'Sending your confirmation email…';
    }
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: color,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (s == 'failed')
            TextButton(
              onPressed: _emailBusy ? null : _retryEmail,
              child: _emailBusy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text('Retry'.tr),
            ),
        ],
      ),
    );
  }

  Widget _thumb(String? url, IconData fallback, {double size = 54}) =>
      ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          width: size,
          height: size,
          child: (url ?? '').isNotEmpty
              ? AppNetworkImage(
                  imageUrl: url!,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  memCacheWidth: 160,
                )
              : Container(
                  color: AppColors.primarySurface,
                  child: Icon(
                    fallback,
                    color: AppColors.primary,
                    size: size * 0.45,
                  ),
                ),
        ),
      );

  Widget _storeCard(Map<String, dynamic> v) {
    final items = ((v['items'] as List?) ?? const []).whereType<Map>().toList();
    final cancelled =
        OrderStatus.normalize(v['status']) == OrderStatus.cancelled;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _thumb(v['logo']?.toString(), Icons.storefront_rounded, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (v['name'] ?? 'Store').toString().trd,
                      style: TextStyle(
                        color: _kText,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    if ((v['address'] ?? '').toString().isNotEmpty)
                      Text(
                        v['address'].toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: _kTextSub, fontSize: 12),
                      ),
                  ],
                ),
              ),
              if (cancelled)
                Text(
                  'Not available'.tr,
                  style: TextStyle(
                    color: Colors.red,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: _kTextSub.withValues(alpha: 0.15)),
          for (final it in items)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                children: [
                  _thumb(it['image']?.toString(), Icons.shopping_bag_rounded),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (it['name'] ?? 'Item').toString().trd,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _kText,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Qty: ${it['quantity'] ?? 1}  ·  ${OrderPresentation.pkr(((it['price'] as num?) ?? 0))} each',
                          style: TextStyle(color: _kTextSub, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    OrderPresentation.pkr(OrderBill.lineTotal(it)),
                    style: TextStyle(
                      color: _kText,
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _billRow(
    String label,
    String value, {
    bool bold = false,
    Color? color,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label.trd,
            style: TextStyle(
              color: color ?? (bold ? _kText : _kTextSub),
              fontSize: bold ? 15.5 : 13.5,
              fontWeight: bold ? FontWeight.w900 : FontWeight.w500,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: color ?? _kText,
            fontSize: bold ? 16 : 13.5,
            fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
          ),
        ),
      ],
    ),
  );

  Widget _billCard() {
    final b = OrderBill.fromTracking(_order, _vendors);
    return _card(
      title: 'Bill Details'.tr,
      icon: Icons.receipt_long_rounded,
      child: Column(
        children: [
          _billRow('Subtotal', OrderPresentation.pkr(b.subtotal)),
          _billRow('Delivery charges', OrderPresentation.pkr(b.delivery)),
          if (b.serviceFee > 0)
            _billRow('Service fee', OrderPresentation.pkr(b.serviceFee)),
          if (b.discount > 0)
            _billRow(
              'Discount',
              '- ${OrderPresentation.pkr(b.discount)}',
              color: AppColors.success,
            ),
          const SizedBox(height: 6),
          Divider(height: 1, color: _kTextSub.withValues(alpha: 0.2)),
          const SizedBox(height: 6),
          _billRow('Total payable', OrderPresentation.pkr(b.total), bold: true),
        ],
      ),
    );
  }

  Widget _infoRow(IconData icon, String title, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: AppColors.primarySurface,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 18, color: AppColors.primary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(color: _kTextSub, fontSize: 12)),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(
                  color: _kText,
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _deliveryCard() {
    final o = _order;
    return _card(
      title: 'Delivery & Payment'.tr,
      icon: Icons.local_shipping_rounded,
      child: Column(
        children: [
          _infoRow(
            Icons.location_on_rounded,
            'Delivery address',
            (o['delivery_address'] ?? '—').toString(),
          ),
          _infoRow(
            Icons.payments_rounded,
            'Payment method',
            OrderPresentation.paymentLabel(o['payment_method']),
          ),
        ],
      ),
    );
  }

  Widget _riderMini() {
    final r = _rider!;
    final vehicle = OrderPresentation.vehicleText(r);
    return _card(
      title: _status == OrderStatus.delivered ? 'Delivered by' : 'Your Rider',
      icon: Icons.two_wheeler_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              UserAvatar(
                imageUrl: r['profile_image']?.toString(),
                name: (r['name'] ?? 'Rider').toString(),
                size: 48,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (r['name'] ?? 'Your rider').toString().trd,
                      style: TextStyle(
                        color: _kText,
                        fontWeight: FontWeight.w800,
                        fontSize: 14.5,
                      ),
                    ),
                    Text(
                      OrderPresentation.riderStage(_status),
                      style: TextStyle(color: _kTextSub, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (vehicle.isNotEmpty) ...[
            const SizedBox(height: 12),
            RiderVehicleDetails(
              rider: r,
              textColor: _kText,
              subTextColor: _kTextSub,
            ),
          ],
        ],
      ),
    );
  }

  Widget _trackBar() {
    final failed = OrderStatus.isFailed(_status);
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: BoxDecoration(
          color: _kCard,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 12,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: SizedBox(
          height: 52,
          child: ElevatedButton.icon(
            onPressed: _openTracking,
            icon: Icon(
              failed ? Icons.timeline_rounded : Icons.my_location_rounded,
            ),
            label: Text(
              failed ? 'View Order Progress' : 'Track Your Order',
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 15.5,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
