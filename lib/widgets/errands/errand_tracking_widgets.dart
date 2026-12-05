import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/order_presentation.dart';
import '../order/rider_vehicle_details.dart';
import '../user_avatar.dart';
import '../../models/personal_errand_model.dart';
import '../app_network_image.dart';
import 'errand_form_widgets.dart';
import '../../screens/chat_rooms_screen.dart';

class ErrandTrackingMapCard extends StatelessWidget {
  final PersonalErrand errand;
  final MapController mapCtrl;
  final LatLng? riderPosition;
  final List<LatLng> routePoints;
  final String etaText;
  final Color statusColor;

  const ErrandTrackingMapCard({
    super.key,
    required this.errand,
    required this.mapCtrl,
    required this.riderPosition,
    required this.routePoints,
    required this.etaText,
    required this.statusColor,
  });

  @override
  Widget build(BuildContext context) {
    final center = riderPosition ?? LatLng(errand.pickupLat, errand.pickupLng);
    final polyPts = routePoints.isNotEmpty
        ? routePoints
        : [
            LatLng(errand.pickupLat, errand.pickupLng),
            if (errand.hasExtraStop) LatLng(errand.stopLat!, errand.stopLng!),
            LatLng(errand.dropoffLat, errand.dropoffLng),
          ];

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: 220,
        child: Stack(
          children: [
            FlutterMap(
              mapController: mapCtrl,
              options: MapOptions(initialCenter: center, initialZoom: 13.5),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.tezrider.app',
                ),
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: polyPts,
                      color: kErrandGreen,
                      strokeWidth: 4,
                    ),
                  ],
                ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: LatLng(errand.pickupLat, errand.pickupLng),
                      width: 38,
                      height: 38,
                      child: const Icon(
                        Icons.radio_button_checked,
                        color: kErrandGreen,
                        size: 30,
                      ),
                    ),
                    if (errand.hasExtraStop)
                      Marker(
                        point: LatLng(errand.stopLat!, errand.stopLng!),
                        width: 38,
                        height: 38,
                        child: const Icon(
                          Icons.add_location_alt_rounded,
                          color: Color(0xFFD97706),
                          size: 32,
                        ),
                      ),
                    Marker(
                      point: LatLng(errand.dropoffLat, errand.dropoffLng),
                      width: 38,
                      height: 38,
                      child: const Icon(
                        Icons.flag_rounded,
                        color: Colors.red,
                        size: 30,
                      ),
                    ),
                    if (riderPosition != null)
                      Marker(
                        point: riderPosition!,
                        width: 44,
                        height: 44,
                        child: Container(
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(color: Colors.black26, blurRadius: 8),
                            ],
                          ),
                          child: const Icon(
                            Icons.two_wheeler_rounded,
                            color: Colors.deepOrange,
                            size: 26,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            PositionedDirectional(
              top: 10,
              start: 10,
              end: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: statusColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        ErrandStatuses.label(errand.status),
                        style: TextStyle(
                          color: statusColor,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    Text(
                      'ETA: $etaText',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        color: kErrandText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (riderPosition != null)
              PositionedDirectional(
                end: 10,
                bottom: 10,
                child: FloatingActionButton.small(
                  heroTag: 'center_errand_rider',
                  backgroundColor: Colors.white,
                  onPressed: () => mapCtrl.move(riderPosition!, 15),
                  child: const Icon(
                    Icons.two_wheeler_rounded,
                    color: Colors.deepOrange,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class ErrandRiderProfileCard extends StatelessWidget {
  final PersonalErrand errand;
  final String? riderName;
  final String? riderPhone;
  final String? riderPhotoUrl;
  final double? riderRating;
  final String? riderVehicle;

  final Map<String, dynamic>? riderVehicleRow;

  const ErrandRiderProfileCard({
    super.key,
    required this.errand,
    this.riderName,
    this.riderPhone,
    this.riderPhotoUrl,
    this.riderRating,
    this.riderVehicle,
    this.riderVehicleRow,
  });

  @override
  Widget build(BuildContext context) {
    final details = [
      if (riderRating != null) '⭐ ${riderRating!.toStringAsFixed(1)}',
      if (riderVehicle != null && riderVehicleRow == null) riderVehicle!,
    ].join(' · ');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              UserAvatar(
                imageUrl: riderPhotoUrl,
                name: riderName ?? 'Rider',
                size: 48,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      riderName ?? 'Rider #${errand.riderId}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        color: kErrandText,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      details.isEmpty ? 'Assigned TezRider Partner' : details,
                      style: const TextStyle(fontSize: 11.5, color: kErrandSub),
                    ),
                  ],
                ),
              ),
              if ((riderPhone ?? '').isNotEmpty)
                IconButton(
                  tooltip: 'Call rider'.tr,
                  icon: const Icon(Icons.call_rounded, color: kErrandGreen),
                  onPressed: () => launchUrl(
                    Uri(scheme: 'tel', path: riderPhone!),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              IconButton(
                tooltip: 'Message rider'.tr,
                icon: const Icon(Icons.sms_rounded, color: kErrandGreen),
                onPressed: errand.riderId == null
                    ? null
                    : () => ChatRoomsScreen.openDirectChat(
                        otherUserId: errand.riderId,
                        title: riderName ?? 'Your Rider',
                      ),
              ),
            ],
          ),
          if (riderVehicleRow != null &&
              OrderPresentation.hasVehicle(riderVehicleRow)) ...[
            const SizedBox(height: 12),
            RiderVehicleDetails(
              rider: riderVehicleRow!,
              textColor: kErrandText,
              subTextColor: kErrandSub,
            ),
          ],
        ],
      ),
    );
  }
}

class ErrandStatusStepperCard extends StatelessWidget {
  final PersonalErrand errand;
  final Color statusColor;

  const ErrandStatusStepperCard({
    super.key,
    required this.errand,
    required this.statusColor,
  });

  @override
  Widget build(BuildContext context) {
    final currentIdx = ErrandStatuses.progressionOrder.indexOf(errand.status);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Live Task Progress'.tr,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 15,
              color: kErrandText,
            ),
          ),
          const SizedBox(height: 12),
          if (errand.isCancelled)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Cancelled (${errand.cancelledBy ?? 'system'}): ${errand.cancelReason ?? 'No reason provided'}',
                style: TextStyle(
                  color: Colors.red.shade700,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            )
          else
            ...ErrandStatuses.progressionOrder.asMap().entries.map((entry) {
              final idx = entry.key;
              final st = entry.value;
              final done = currentIdx >= idx;
              final isCurrent = currentIdx == idx;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: done ? kErrandGreen : Colors.grey.shade200,
                      ),
                      child: Icon(
                        done ? Icons.check_rounded : Icons.circle_outlined,
                        size: 13,
                        color: done ? Colors.white : Colors.grey.shade500,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        ErrandStatuses.label(st),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: isCurrent
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: done ? kErrandText : kErrandSub,
                        ),
                      ),
                    ),
                    if (isCurrent)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'CURRENT'.tr,
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: statusColor,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class ErrandTaskDetailsCard extends StatelessWidget {
  final PersonalErrand errand;
  const ErrandTaskDetailsCard({super.key, required this.errand});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                ErrandCategories.emoji(errand.category),
                style: const TextStyle(fontSize: 22),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  errand.title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: kErrandText,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: kErrandGreen.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  errand.category,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: kErrandGreen,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            errand.description,
            style: const TextStyle(fontSize: 13, color: kErrandSub),
          ),
          if ((errand.itemDetails ?? '').isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Items: ${errand.itemDetails}',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: kErrandText,
              ),
            ),
          ],
          if ((errand.specialInstructions ?? '').isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Note: ${errand.specialInstructions}',
              style: const TextStyle(fontSize: 12, color: kErrandSub),
            ),
          ],
          if (errand.scheduledFor != null) ...[
            const SizedBox(height: 6),
            Text(
              'Scheduled For: ${DateFormat('EEE, dd MMM · hh:mm a').format(errand.scheduledFor!)}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: kErrandGreen,
              ),
            ),
          ],
          const Divider(height: 22),
          _addrLine('Pickup', errand.pickupAddress, kErrandGreen),
          if (errand.hasExtraStop) ...[
            const SizedBox(height: 8),
            _addrLine(
              'Extra Stop',
              errand.stopAddress!,
              const Color(0xFFD97706),
            ),
          ],
          const SizedBox(height: 8),
          _addrLine('Destination', errand.dropoffAddress, Colors.red.shade600),
        ],
      ),
    );
  }

  Widget _addrLine(String tag, String addr, Color col) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(Icons.place_rounded, color: col, size: 18),
      const SizedBox(width: 8),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tag,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: col,
              ),
            ),
            Text(
              addr,
              style: const TextStyle(fontSize: 12.5, color: kErrandText),
            ),
          ],
        ),
      ),
    ],
  );
}

class ErrandPhotosCard extends StatelessWidget {
  final PersonalErrand errand;
  const ErrandPhotosCard({super.key, required this.errand});

  @override
  Widget build(BuildContext context) {
    final tiles = <({String label, String url})>[
      if ((errand.itemPhotoUrl ?? '').isNotEmpty)
        (label: 'Customer Item Photo'.tr, url: errand.itemPhotoUrl!),
      if ((errand.pickupProofUrl ?? '').isNotEmpty)
        (label: 'Pickup Proof Photo'.tr, url: errand.pickupProofUrl!),
      if ((errand.deliveryProofUrl ?? '').isNotEmpty)
        (label: 'Delivery Proof Photo'.tr, url: errand.deliveryProofUrl!),
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Photos & Proof Records'.tr,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 14.5,
              color: kErrandText,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: tiles
                .map(
                  (t) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.label,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: kErrandSub,
                        ),
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: AppNetworkImage(
                          imageUrl: t.url,
                          width: 110,
                          height: 90,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ],
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }
}

class ErrandChargesCard extends StatelessWidget {
  final PersonalErrand errand;
  const ErrandChargesCard({super.key, required this.errand});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Task Summary & Charges'.tr,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: kErrandText,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color:
                      (errand.pricingStatus == 'confirmed'
                              ? kErrandGreen
                              : const Color(0xFFD97706))
                          .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  errand.pricingStatus == 'confirmed'
                      ? 'Confirmed'
                      : 'Estimated',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: errand.pricingStatus == 'confirmed'
                        ? kErrandGreen
                        : const Color(0xFF92400E),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _feeRow(
            'Estimated Distance',
            '${errand.estimatedDistanceKm.toStringAsFixed(1)} km',
          ),
          _feeRow(
            'Delivery Charge',
            'PKR ${errand.deliveryCharge.toStringAsFixed(0)}',
          ),
          _feeRow('Service Fee', 'PKR ${errand.serviceFee.toStringAsFixed(0)}'),
          if (errand.purchasingBudget > 0)
            _feeRow(
              'Purchasing Budget (separate)',
              'PKR ${errand.purchasingBudget.toStringAsFixed(0)}',
            ),
          const Divider(height: 16),
          _feeRow(
            'Total Payable',
            'PKR ${errand.totalPayable.toStringAsFixed(0)}',
            bold: true,
          ),
        ],
      ),
    );
  }

  Widget _feeRow(String k, String v, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          k,
          style: TextStyle(
            fontSize: bold ? 14 : 12.5,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
            color: bold ? kErrandText : kErrandSub,
          ),
        ),
        Text(
          v,
          style: TextStyle(
            fontSize: bold ? 15 : 13,
            fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
            color: bold ? kErrandGreen : kErrandText,
          ),
        ),
      ],
    ),
  );
}
