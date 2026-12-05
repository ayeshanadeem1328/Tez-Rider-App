import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import '../../screens/customer/tailoring_screen.dart';
import '../../services/personal_errand_service.dart';
import '../errand_location_picker_sheet.dart';

// Same scheme as the customer home page (emerald / mint / peach).
const kErrandGreen = Color(0xFF1E7A4C);
const kErrandBg = Color(0xFFF4F8F5);
const kErrandText = Color(0xFF10231A);
const kErrandSub = Color(0xFF5F6F66);

/// Colour, short name and one-line blurb for each errand service, shared by
/// the Personal Services tab and the request wizard so both look the same.
class ErrandServiceStyle {
  final Color color;
  final String shortTitle;
  final String gridLabel;
  final String blurb;
  const ErrandServiceStyle(this.color, this.shortTitle, this.gridLabel, this.blurb);

  static const _byId = <String, ErrandServiceStyle>{
    // Home-page family: greens alternating with peach / coral.
    'market_shopping': ErrandServiceStyle(Color(0xFF2E9E66), 'Market Shopping', 'Market Shopping', 'Bazaar items from your list'),
    'personal_shopping': ErrandServiceStyle(Color(0xFFE5876F), 'Personal Shopping', 'Shopping', 'Rider buys products for you'),
    'pharmacy': ErrandServiceStyle(Color(0xFF3E8E7E), 'Medicine', 'Medicine', 'Rider buys your medicines'),
    'store_pickup': ErrandServiceStyle(Color(0xFFF2994A), 'Store Pickup', 'Store Pickup', 'Collect a ready item from a shop'),
    'tailor': ErrandServiceStyle(Color(0xFF1E7A4C), 'Tailor Service', 'Tailor Service', 'Stitching, alteration, collect'),
    'documents': ErrandServiceStyle(Color(0xFF3E8E7E), 'Document Delivery', 'Document', 'Papers sent safely'),
    'parcel': ErrandServiceStyle(Color(0xFFD9825B), 'Parcel Delivery', 'Parcel', 'Send a parcel or gift'),
    'pick_drop': ErrandServiceStyle(Color(0xFF145C38), 'Pick & Drop', 'Pick & Drop', 'Keys, charger, a bag…'),
    'custom': ErrandServiceStyle(Color(0xFFEFA25C), 'Custom Request', 'Custom Request', 'Anything else you need'),
  };

  static ErrandServiceStyle of(String id) => _byId[id] ?? _byId['custom']!;
}

/// A soft background tint of [c] that also works in dark mode.
Color errandTint(Color c, {double light = 0.86}) => Get.isDarkMode
    ? Color.lerp(c, const Color(0xFF141F19), 0.80)!
    : Color.lerp(c, Colors.white, light)!;

class ErrandHeroBanner extends StatelessWidget {
  const ErrandHeroBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF145C38), kErrandGreen, Color(0xFF2E9E66)],
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Center(
              child: Text('🛵', style: TextStyle(fontSize: 28)),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Hire a Rider for Personal Tasks'.tr,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 17,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Tailor pickups, local bazaar shopping, parcels, documents & custom Pick & Drop — no registered vendor required.'.tr,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ErrandTailorHelperBanner extends StatelessWidget {
  const ErrandTailorHelperBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF3E8FF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF7C3AED).withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        children: [
          const Text('✂️', style: TextStyle(fontSize: 24)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tailor Pick & Drop Supported'.tr,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: Color(0xFF4C1D95),
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Book a rider for your local tailor, or open registered tailor shops for stitching packages.'.tr,
                  style: TextStyle(fontSize: 11.5, color: Color(0xFF5B21B6)),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => Get.to(() => const TailoringScreen()),
            child: Text(
              'Tailor Shops'.tr,
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

class ErrandLocationTile extends StatelessWidget {
  final String label;
  final String hint;
  final String? value;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const ErrandLocationTile({
    super.key,
    required this.label,
    required this.hint,
    required this.value,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final hasVal = (value ?? '').trim().isNotEmpty;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: const Color(0xFFF8F9FA),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: hasVal ? color.withValues(alpha: 0.45) : Colors.grey.shade300,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: kErrandSub,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    hasVal ? value! : hint,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: hasVal ? FontWeight.w700 : FontWeight.w500,
                      color: hasVal ? kErrandText : Colors.grey.shade500,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.map_outlined, color: color, size: 20),
          ],
        ),
      ),
    );
  }
}

class ErrandMiniRoutePreview extends StatelessWidget {
  final PickedErrandLocation pickup;
  final PickedErrandLocation? stop;
  final PickedErrandLocation dropoff;
  final List<LatLng> routePoints;

  const ErrandMiniRoutePreview({
    super.key,
    required this.pickup,
    this.stop,
    required this.dropoff,
    required this.routePoints,
  });

  @override
  Widget build(BuildContext context) {
    final pts = routePoints.isNotEmpty
        ? routePoints
        : [
            LatLng(pickup.lat, pickup.lng),
            if (stop != null) LatLng(stop!.lat, stop!.lng),
            LatLng(dropoff.lat, dropoff.lng),
          ];

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: 150,
        child: FlutterMap(
          options: MapOptions(
            initialCenter: LatLng(
              (pickup.lat + dropoff.lat) / 2,
              (pickup.lng + dropoff.lng) / 2,
            ),
            initialZoom: 12.2,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag,
            ),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.tezrider.app',
            ),
            PolylineLayer(
              polylines: [
                Polyline(points: pts, color: kErrandGreen, strokeWidth: 4),
              ],
            ),
            MarkerLayer(
              markers: [
                Marker(
                  point: LatLng(pickup.lat, pickup.lng),
                  width: 34,
                  height: 34,
                  child: const Icon(Icons.radio_button_checked,
                      color: kErrandGreen, size: 28),
                ),
                if (stop != null)
                  Marker(
                    point: LatLng(stop!.lat, stop!.lng),
                    width: 34,
                    height: 34,
                    child: const Icon(Icons.location_on,
                        color: Color(0xFFD97706), size: 30),
                  ),
                Marker(
                  point: LatLng(dropoff.lat, dropoff.lng),
                  width: 34,
                  height: 34,
                  child: const Icon(Icons.flag_rounded,
                      color: Color(0xFFDC2626), size: 28),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class ErrandFareSummaryCard extends StatelessWidget {
  final bool quoting;
  final ErrandFareQuote? quote;

  const ErrandFareSummaryCard({
    super.key,
    required this.quoting,
    required this.quote,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kErrandGreen.withValues(alpha: 0.20)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: quoting
          ? const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: CircularProgressIndicator(
                    color: kErrandGreen, strokeWidth: 2),
              ),
            )
          : quote == null
              ? Text(
                  'Select Pickup & Destination locations to calculate live route distance, delivery charges, and service fee.'.tr,
                  style: TextStyle(fontSize: 13, color: kErrandSub),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Estimated Charges'.tr,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            color: kErrandText,
                          ),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFECFDF5),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${quote!.distanceKm.toStringAsFixed(1)} km · ~${quote!.durationMin} min',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: kErrandGreen,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _row('Delivery Charge (distance + stops)',
                        'PKR ${quote!.deliveryCharge.toStringAsFixed(0)}'),
                    _row('Platform Service Fee',
                        'PKR ${quote!.serviceFee.toStringAsFixed(0)}'),
                    if (quote!.purchasingBudget > 0)
                      _row(
                        'Est. Purchasing Budget (reimbursed at receipt)',
                        'PKR ${quote!.purchasingBudget.toStringAsFixed(0)}',
                        highlight: const Color(0xFFD97706),
                      ),
                    const Divider(height: 18),
                    _row(
                      'Total Estimated Payable',
                      'PKR ${quote!.totalPayable.toStringAsFixed(0)}',
                      bold: true,
                      highlight: kErrandGreen,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Estimate only — the final delivery charge is confirmed by Tez Rider when a rider accepts. The purchasing budget is what you expect items to cost; you pay the actual receipt amount.'.tr,
                      style: TextStyle(fontSize: 11, color: kErrandSub, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Note: Company commission (${quote!.companyRate.toStringAsFixed(0)}%) and rider net share (${quote!.riderRate.toStringAsFixed(0)}%) apply only to Delivery Charge — never on your Purchasing Budget.',
                      style: const TextStyle(fontSize: 11, color: kErrandSub),
                    ),
                  ],
                ),
    );
  }

  Widget _row(String k, String v, {bool bold = false, Color? highlight}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              k,
              style: TextStyle(
                fontSize: bold ? 14 : 12.5,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
                color: bold ? kErrandText : kErrandSub,
              ),
            ),
          ),
          Text(
            v,
            style: TextStyle(
              fontSize: bold ? 16 : 13,
              fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
              color: highlight ?? kErrandText,
            ),
          ),
        ],
      ),
    );
  }
}
