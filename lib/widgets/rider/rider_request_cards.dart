import 'dart:async';
import 'package:get/get.dart';
import 'package:flutter/material.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../../theme/app_theme.dart';
import '../customer/customer_home_palette.dart';

class RiderDeliveryOfferCard extends StatefulWidget {
  final Map<String, dynamic> offer;
  final bool busy;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  const RiderDeliveryOfferCard({
    super.key,
    required this.offer,
    required this.busy,
    required this.onAccept,
    required this.onReject,
  });

  @override
  State<RiderDeliveryOfferCard> createState() => _RiderDeliveryOfferCardState();
}

class _RiderDeliveryOfferCardState extends State<RiderDeliveryOfferCard> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  int get _secondsLeft {
    final d = DateTime.tryParse(
      (widget.offer['local_deadline'] ?? widget.offer['expires_at'])?.toString() ?? '',
    );
    if (d == null) return 0;
    return d.toLocal().difference(DateTime.now()).inSeconds.clamp(0, 3600);
  }

  String _num(dynamic v, {int digits = 1}) {
    final n = v is num ? v : num.tryParse(v?.toString() ?? '');
    return n == null ? '—' : n.toStringAsFixed(digits);
  }

  Widget _place(IconData icon, Color color, String title, String? subtitle) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: AppColors.textPrimary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                if (subtitle != null && subtitle.isNotEmpty)
                  Text(subtitle,
                      style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ],
      );

  Widget _stat(String value, String label) => Expanded(
        child: Column(children: [
          Text(value,
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: AppColors.textPrimary)),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 10.5, color: AppColors.textHint, fontWeight: FontWeight.w600)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final o = widget.offer;
    final left = _secondsLeft;
    final expired = left <= 0;
    final urgent = left <= 15;
    final cash = (o['cash_to_collect'] as num?) ?? 0;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: CustomerHomePalette.greenLight.withValues(alpha: 0.35), width: 1.5),
        boxShadow: [
          BoxShadow(color: CustomerHomePalette.greenLight.withValues(alpha: 0.10), blurRadius: 16, offset: const Offset(0, 6)),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: CustomerHomePalette.greenLight.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.delivery_dining_rounded, color: CustomerHomePalette.greenLight, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${o['auto_assigned'] == true ? 'Assigned To You' : 'Delivery Request'} · #${o['order_id']}',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.textPrimary)),
                      if (o['auto_assigned'] == true)
                        Text('Nearest rider — confirm before the timer ends'.tr,
                            style: TextStyle(color: CustomerHomePalette.greenLight, fontSize: 11, fontWeight: FontWeight.w700)),
                      if (o['delivery_speed'] == 'express')
                        Text('EXPRESS'.tr,
                            style: TextStyle(color: AppColors.warning, fontSize: 11, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: (urgent ? AppColors.error : CustomerHomePalette.greenLight).withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.timer_rounded, size: 14, color: urgent ? AppColors.error : CustomerHomePalette.greenLight),
                    const SizedBox(width: 4),
                    Text(expired ? 'Expired' : '${left}s',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                          color: urgent ? AppColors.error : CustomerHomePalette.greenLight,
                        )),
                  ]),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(children: [
              _stat('${_num(o['distance_km'])} km', 'To pickup'),
              _stat('${_num(o['trip_km'])} km', 'Trip'),
              _stat('PKR ${_num(o['estimated_earning'], digits: 0)}', 'You earn'),
            ]),
            const SizedBox(height: 14),
            _place(Icons.storefront_rounded, AppColors.accent, (o['pickup_name'] ?? 'Pickup').toString(),
                o['pickup_address']?.toString()),
            const SizedBox(height: 10),
            _place(Icons.location_on_rounded, AppColors.error, 'Deliver to',
                o['dropoff_address']?.toString()),
            const SizedBox(height: 10),
            Text(
              '${o['items_count'] ?? 0} item(s)'
              '${(o['stores_count'] ?? 1) > 1 ? ' · ${o['stores_count']} stores' : ''}'
              '${cash > 0 ? ' · Collect PKR ${cash.toStringAsFixed(0)} cash' : ''}',
              style: const TextStyle(color: AppColors.textSecondary, fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: widget.busy || expired ? null : widget.onReject,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.error,
                      side: const BorderSide(color: AppColors.error),
                      minimumSize: const Size.fromHeight(44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: Text('Decline'.tr, style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: widget.busy || expired ? null : widget.onAccept,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: CustomerHomePalette.greenLight,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      minimumSize: const Size.fromHeight(44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: widget.busy
                        ? const SizedBox(
                            width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : Text(o['auto_assigned'] == true ? 'Confirm Assignment' : 'Accept Delivery',
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class RiderOrderRequestCard extends StatelessWidget {
  final Map<String, dynamic> order;
  final String shortId;
  final VoidCallback onAccept;

  const RiderOrderRequestCard({
    super.key,
    required this.order,
    required this.shortId,
    required this.onAccept,
  });

  @override
  Widget build(BuildContext context) {
    final date = order['created_at'] != null
        ? DateTime.tryParse(order['created_at'])
        : null;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.catFood.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.fastfood_rounded,
                    color: AppColors.catFood,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Order #$shortId',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (date != null)
                        Text(
                          timeago.format(date),
                          style: const TextStyle(
                            color: AppColors.textHint,
                            fontSize: 11,
                          ),
                        ),
                    ],
                  ),
                ),
                Text(
                  'PKR ${order['amount'] ?? 0}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    color: CustomerHomePalette.greenLight,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (order['delivery_address'] != null)
              Row(
                children: [
                  const Icon(
                    Icons.location_on_rounded,
                    color: AppColors.error,
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      order['delivery_address'],
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: ElevatedButton(
                onPressed: onAccept,
                style: ElevatedButton.styleFrom(
                  backgroundColor: CustomerHomePalette.greenLight,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  minimumSize: Size.zero,
                  padding: EdgeInsets.zero,
                ),
                child: Text(
                  'Accept Order'.tr,
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class RiderTailoringRequestCard extends StatelessWidget {
  final Map<String, dynamic> request;
  final String shortId;
  final VoidCallback onAccept;

  const RiderTailoringRequestCard({
    super.key,
    required this.request,
    required this.shortId,
    required this.onAccept,
  });

  @override
  Widget build(BuildContext context) {
    final date = request['created_at'] != null
        ? DateTime.tryParse(request['created_at'])
        : null;
    final isToCustomer = request['status'] == 'ready_for_customer';

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: CustomerHomePalette.greenLight.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.dry_cleaning_rounded,
                    color: CustomerHomePalette.greenLight,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tailoring #$shortId',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (date != null)
                        Text(
                          timeago.format(date),
                          style: const TextStyle(
                            color: AppColors.textHint,
                            fontSize: 11,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: CustomerHomePalette.greenLight.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    color: CustomerHomePalette.greenLight,
                    size: 14,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isToCustomer
                          ? 'Deliver stitched clothes to customer'.tr
                          : 'Pickup unstitched clothes from customer'.tr,
                      style: const TextStyle(
                        color: CustomerHomePalette.greenLight,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: ElevatedButton(
                onPressed: onAccept,
                style: ElevatedButton.styleFrom(
                  backgroundColor: CustomerHomePalette.greenLight,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  minimumSize: Size.zero,
                  padding: EdgeInsets.zero,
                ),
                child: Text(
                  'Accept Job'.tr,
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
