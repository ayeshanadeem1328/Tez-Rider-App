import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lottie/lottie.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'rating_screen.dart';
import '../../widgets/delivery_otp_card.dart';
import '../../widgets/app_network_image.dart';
import '../../core/order_status.dart';
import 'order_tracking_screen.dart';
import '../../core/dynamic_translator.dart';
import '../../widgets/customer/order_again_actions.dart';

const _kPurple = Color(0xFF1B5E20);
Color get _kBg =>
    Get.isDarkMode ? const Color(0xFF0B1410) : const Color(0xFFF8F7FF);
Color get _kCard => Get.isDarkMode ? const Color(0xFF141F19) : Colors.white;
Color get _kText =>
    Get.isDarkMode ? const Color(0xFFE5EEE8) : const Color(0xFF1A1340);
Color get _kTextSub =>
    Get.isDarkMode ? const Color(0xFFADBCB1) : const Color(0xFF6B6B8A);
const _kGreen = Color(0xFF10B981);
const _kPink = Color(0xFFEC4899);
const _kTeal = Color(0xFF06B6D4);
const _kSaffron = Color(0xFFF59E0B);

class OrderHistoryScreen extends StatefulWidget {
  const OrderHistoryScreen({super.key});

  @override
  State<OrderHistoryScreen> createState() => _OrderHistoryScreenState();
}

class _OrderHistoryScreenState extends State<OrderHistoryScreen>
    with SingleTickerProviderStateMixin {
  final _supabase = Supabase.instance.client;
  List<Map<String, dynamic>> _orders = [];
  bool _loading = true;

  late final AnimationController _fadeCtrl;
  late final Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _fadeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    );
    _fadeAnim = CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut);
    _fadeCtrl.forward();
    _loadOrders();
  }

  StreamSubscription? _ordersSub;
  String? _loadError;

  Future<void> _loadOrders() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) {
        _orders = [];
        return;
      }
      final userRecord = await _supabase
          .from('users')
          .select('id')
          .eq('email', user.email!)
          .maybeSingle();
      if (userRecord == null) {
        _orders = [];
        return;
      }
      final data =
          await _supabase
                  .from('orders')
                  .select()
                  .eq('user_id', userRecord['id'])
                  .order('created_at', ascending: false)
              as List;

      _orders = data.cast<Map<String, dynamic>>();

      _ordersSub ??= _supabase
          .from('orders')
          .stream(primaryKey: ['id'])
          .eq('user_id', userRecord['id'])
          .listen((rows) {
        if (!mounted) return;
        final list = rows.map((e) => Map<String, dynamic>.from(e)).toList()
          ..sort((a, b) => (b['created_at'] ?? '').toString().compareTo((a['created_at'] ?? '').toString()));
        setState(() => _orders = list);
      }, onError: (_) {});
    } catch (_) {
      _loadError = 'Could not load your orders. Pull down to retry.';
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        _fadeCtrl.forward(from: 0);
      }
    }
  }

  Animation<double> _itemAnimation(int index) {
    final start = (index * 0.06).clamp(0.0, 0.7);
    final end = (start + 0.4).clamp(0.0, 1.0);
    return CurvedAnimation(
      parent: _fadeCtrl,
      curve: Interval(start, end, curve: Curves.easeOut),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: _kPurple,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: Colors.white,
            size: 20,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Order History'.tr,
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            onPressed: _loadOrders,
          ),
        ],
      ),
      body: FadeTransition(
        opacity: _fadeAnim,
        child: _loading
            ? const Center(
                child: CircularProgressIndicator(
                  color: _kPurple,
                  strokeWidth: 2,
                ),
              )
            : _orders.isEmpty
            ? _buildEmpty()
            : RefreshIndicator(
                color: _kPurple,
                onRefresh: _loadOrders,
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                  itemCount: _orders.length,
                  itemBuilder: (_, i) {
                    final animation = _itemAnimation(i);
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.04),
                          end: Offset.zero,
                        ).animate(animation),
                        child: _buildOrderCard(_orders[i]),
                      ),
                    );
                  },
                ),
              ),
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Lottie.asset(
            'assets/lottie/delivery_cyclist.json',
            width: 220,
            height: 220,
          ),
          const SizedBox(height: 12),
          Text(
            'No orders yet'.tr,
            style: TextStyle(
              color: _kText,
              fontSize: 22,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _loadError ?? 'Your order history will appear here.',
            style: TextStyle(color: _kTextSub, fontSize: 14),
          ),
          if (_loadError != null) ...[
            const SizedBox(height: 12),
            TextButton(onPressed: _loadOrders, child: Text('Retry'.tr)),
          ],
        ],
      ),
    );
  }

  Widget _buildOrderCard(Map<String, dynamic> order) {
    return GestureDetector(
      onTap: order['id'] == null
          ? null
          : () => Get.to(() => OrderTrackingScreen(orderId: order['id'])),
      child: _buildOrderCardBody(order),
    );
  }

  Widget _buildOrderCardBody(Map<String, dynamic> order) {
    final status = OrderStatus.normalize(order['order_status']);
    final amount = order['amount'] ?? 0;
    final rawId = order['id']?.toString() ?? '';
    final id = rawId.isEmpty
        ? '--------'
        : rawId.substring(0, rawId.length < 8 ? rawId.length : 8);
    final createdAt = order['created_at'] != null
        ? DateTime.tryParse(order['created_at'].toString())
        : null;
    final dateStr = createdAt != null
        ? '${createdAt.day}/${createdAt.month}/${createdAt.year}'
        : '';

    final Color col = switch (status) {
      OrderStatus.delivered => _kGreen,
      OrderStatus.cancelled || OrderStatus.rejected => _kPink,
      OrderStatus.accepted || OrderStatus.preparing => _kSaffron,
      OrderStatus.pending => _kPurple,
      _ => OrderStatus.hasLiveRider(status) ? _kTeal : OrderStatus.color(status),
    };
    final sd = <String, Object>{
      'color': col,
      'icon': OrderStatus.emoji(status),
      'label': OrderStatus.label(status),
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: _kCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: col.withValues(alpha: 0.20)),
        boxShadow: [
          BoxShadow(
            color: _kPurple.withValues(alpha: 0.07),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
                        'Order #$id',
                        style: TextStyle(
                          color: _kText,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'PKR $amount  •  $dateStr',
                        style: TextStyle(color: _kTextSub, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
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
                    if (status == 'delivered') ...[
                      const SizedBox(height: 8),
                      GestureDetector(
                        onTap: () => Get.dialog(
                          RatingScreen(
                            orderId: order['id'].toString(),
                            revieweeId: order['rider_id']?.toString() ?? '',
                            title: 'Rate your delivery'.tr,
                          ),
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: _kSaffron.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.star_rounded,
                                color: _kSaffron,
                                size: 12,
                              ),
                              SizedBox(width: 3),
                              Text(
                                'Rate'.tr,
                                style: TextStyle(
                                  color: _kSaffron,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
            if (OrderStatus.hasLiveRider(status)) ...[
              const SizedBox(height: 12),
              DeliveryOtpCard(orderId: order['id']),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFEDF7EE),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _kGreen.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.verified_user_rounded, color: _kGreen, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Delivery In Progress'.tr,
                            style: TextStyle(
                              color: _kGreen,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'A secure 6-digit delivery OTP has been sent to your notifications. Tell this code to the rider at your door.'.tr,
                            style: TextStyle(
                              color: Colors.grey.shade800,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (status == 'delivered' && order['delivery_proof_url'] != null) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => _showDeliveryProofDialog(order),
                  icon: const Icon(Icons.photo_camera_rounded, size: 16),
                  label: Text('View Proof of Delivery (Photo & GPS)'.tr, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _kGreen,
                    side: const BorderSide(color: _kGreen),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
            ],

            OrderAgainActions(order: order),
          ],
        ),
      ),
    );
  }

  void _showDeliveryProofDialog(Map<String, dynamic> order) {
    final proofUrl = order['delivery_proof_url']?.toString() ?? '';
    final timestamp = order['delivery_proof_timestamp']?.toString() ?? '';
    final lat = order['delivery_proof_lat'];
    final lng = order['delivery_proof_lng'];

    Get.dialog(
      Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.verified_rounded, color: _kGreen, size: 20),
                      SizedBox(width: 6),
                      Text(
                        'Delivery Proof'.tr,
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Get.back(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (proofUrl.isNotEmpty)
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: AppNetworkImage(
                    imageUrl: proofUrl,
                    width: double.infinity,
                    height: 220,
                    fit: BoxFit.cover,
                  ),
                ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: Column(
                  children: [
                    if (timestamp.isNotEmpty)
                      Row(
                        children: [
                          const Icon(Icons.access_time_rounded, size: 16, color: Colors.grey),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Delivered: $timestamp',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    if (lat != null && lng != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(Icons.location_on_rounded, size: 16, color: _kGreen),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'GPS Verified: Lat $lat, Lng $lng',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(Icons.shield_rounded, size: 16, color: _kGreen),
                        SizedBox(width: 8),
                        Text(
                          'OTP Verified with Customer Doorstep'.tr,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _kGreen),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _ordersSub?.cancel();
    _fadeCtrl.dispose();
    super.dispose();
  }
}