import '../../widgets/errands/errand_tailor_section.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/order_presentation.dart';
import '../../controllers/personal_errand_controller.dart';
import '../../models/personal_errand_model.dart';
import '../../services/errand_workflow_service.dart';
import '../../services/personal_errand_service.dart';
import '../../services/routing_service.dart';
import '../../widgets/errands/errand_form_widgets.dart';
import '../../widgets/app_network_image.dart';
import '../../widgets/delivery_otp_card.dart';
import '../../widgets/errands/errand_tracking_widgets.dart';
import '../../widgets/order/rider_rating_card.dart';
import '../chat_rooms_screen.dart';
import 'errand_rider_selection_screen.dart';

class PersonalErrandTrackingScreen extends StatefulWidget {
  final String errandId;
  const PersonalErrandTrackingScreen({super.key, required this.errandId});

  @override
  State<PersonalErrandTrackingScreen> createState() =>
      _PersonalErrandTrackingScreenState();
}

class _PersonalErrandTrackingScreenState
    extends State<PersonalErrandTrackingScreen> {
  final _supabase = Supabase.instance.client;
  final MapController _mapCtrl = MapController();

  String? _loadedRiderId;
  String? _riderName;
  String? _riderPhone;
  String? _riderPhoto;
  Map<String, dynamic>? _riderVehicleRow;
  double? _riderRating;
  String? _riderVehicle;
  LatLng? _riderPosition;
  StreamSubscription? _gpsSub;

  String? _routedErrandKey;
  List<LatLng> _routePoints = [];
  bool _cancelling = false;

  List<ErrandImage> _images = [];
  String? _imagesKey;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) {
      ErrandWorkflowService.refresh(widget.errandId);
    });
  }

  @override
  void dispose() {
    _gpsSub?.cancel();
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _ensureImagesLoaded(PersonalErrand e) async {
    final key = e.status;
    if (_imagesKey == key) return;
    _imagesKey = key;
    final imgs = await ErrandWorkflowService.images(e.id);
    if (mounted) setState(() => _images = imgs);
  }

  Future<void> _ensureRiderLoaded(String? riderId) async {
    if (riderId == null || riderId.isEmpty || _loadedRiderId == riderId) return;
    _loadedRiderId = riderId;

    try {
      final ridKey = int.tryParse(riderId) ?? riderId;
      final u = await _supabase
          .from('users')
          .select('name, phone, profile_image')
          .eq('id', ridKey)
          .maybeSingle();

      double? avgRating;
      try {
        final revs = await _supabase
            .from('reviews')
            .select('rating')
            .eq('reviewee_id', ridKey) as List;
        if (revs.isNotEmpty) {
          avgRating = revs.fold<double>(
                  0, (s, r) => s + ((r['rating'] as num?)?.toDouble() ?? 0)) /
              revs.length;
        }
      } catch (_) {}

      String? vehicle;
      Map<String, dynamic>? vehicleRow;
      try {
        final r = await _supabase
            .from('riders')
            .select('*')
            .eq('userid', ridKey)
            .limit(1)
            .maybeSingle();
        if (r != null) {
          vehicleRow = {
            for (final k in ['vehicle_type', 'vehicle_model', 'vehicle_color', 'vehicle_registration', 'plate_number'])
              k: r[k],
          };
          vehicle = OrderPresentation.vehicleText(vehicleRow);
        }
      } catch (_) {}

      if (mounted) {
        setState(() {
          _riderName = (u?['name'] ?? 'Assigned Rider').toString();
          _riderPhone = u?['phone']?.toString();
          _riderPhoto = u?['profile_image']?.toString();
          _riderVehicleRow = vehicleRow;
          _riderRating = avgRating;
          _riderVehicle = vehicle?.isNotEmpty == true ? vehicle : null;
        });
      }
    } catch (_) {}

    _gpsSub?.cancel();
    _gpsSub = _supabase
        .from('gps_locations')
        .stream(primaryKey: ['id'])
        .eq('rider_id', riderId)
        .listen((rows) {
      if (rows.isEmpty) return;
      final latest = rows.last;
      final lat = (latest['latitude'] as num?)?.toDouble();
      final lng = (latest['longitude'] as num?)?.toDouble();
      if (lat == null || lng == null) return;
      if (mounted) setState(() => _riderPosition = LatLng(lat, lng));
    });
  }

  Future<void> _ensureRouteLoaded(PersonalErrand e) async {
    final key = '${e.pickupLat}_${e.stopLat ?? ''}_${e.dropoffLat}';
    if (_routedErrandKey == key) return;
    _routedErrandKey = key;

    final legs = <LatLng>[
      LatLng(e.pickupLat, e.pickupLng),
      if (e.hasExtraStop) LatLng(e.stopLat!, e.stopLng!),
      LatLng(e.dropoffLat, e.dropoffLng),
    ];
    final pts = <LatLng>[];
    for (var i = 0; i < legs.length - 1; i++) {
      final res = await RoutingService.fetchRoute(legs[i], legs[i + 1]);
      if (res != null) {
        pts.addAll(res.points);
      } else {
        pts.addAll([legs[i], legs[i + 1]]);
      }
    }
    if (mounted) setState(() => _routePoints = pts);
  }

  String _liveEtaText(PersonalErrand e) {
    if (e.isCompleted) return 'Completed';
    if (e.isCancelled) return 'Cancelled';
    final target = (e.status == ErrandStatuses.accepted ||
            e.status == ErrandStatuses.onTheWayToPickup)
        ? LatLng(e.pickupLat, e.pickupLng)
        : LatLng(e.dropoffLat, e.dropoffLng);
    if (_riderPosition != null) {
      final km = PersonalErrandService.haversineKm(
        _riderPosition!.latitude,
        _riderPosition!.longitude,
        target.latitude,
        target.longitude,
      );
      return '~${(km / 25 * 60).clamp(2, 90).round()} min';
    }
    return '~${e.estimatedDurationMin} min';
  }

  Future<void> _confirmCancel(PersonalErrand e) async {
    final reasonCtrl = TextEditingController();
    final confirm = await Get.dialog<bool>(
      AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Cancel Errand?'.tr,
            style: TextStyle(fontWeight: FontWeight.w800)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'You can cancel this request before the item is collected with zero commission.'.tr,
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              decoration: InputDecoration(
                labelText: 'Reason (optional)'.tr,
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: Text('Keep Errand'.tr),
          ),
          ElevatedButton(
            onPressed: () => Get.back(result: true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: Text('Cancel Errand'.tr),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    setState(() => _cancelling = true);
    try {
      final ctrl = Get.isRegistered<PersonalErrandController>()
          ? Get.find<PersonalErrandController>()
          : Get.put(PersonalErrandController());
      await ctrl.cancelErrand(e.id, reasonCtrl.text);
      Get.snackbar('Cancelled'.tr, 'Personal errand cancelled.'.tr,
          backgroundColor: Colors.red.shade600, colorText: Colors.white);
    } catch (err) {
      Get.snackbar('Error'.tr, err.toString());
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final idFilter = int.tryParse(widget.errandId) ?? widget.errandId;
    return Scaffold(
      backgroundColor: kErrandBg,
      appBar: AppBar(
        backgroundColor: kErrandGreen,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              color: Colors.white, size: 20),
          onPressed: () => Get.back(),
        ),
        title: Text(
          'Errand #${widget.errandId}',
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17),
        ),
      ),
      body: StreamBuilder<List<Map<String, dynamic>>>(
        stream: _supabase
            .from('personal_errands')
            .stream(primaryKey: ['id']).eq('id', idFilter),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(
                child: CircularProgressIndicator(color: kErrandGreen));
          }
          final rows = snapshot.data ?? [];
          if (rows.isEmpty) {
            return Center(
              child: Text('Errand record not found.'.tr,
                  style: TextStyle(fontWeight: FontWeight.w700, color: kErrandSub)),
            );
          }

          final errand = PersonalErrand.fromJson(rows.first);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _ensureRiderLoaded(errand.riderId);
            _ensureRouteLoaded(errand);
            _ensureImagesLoaded(errand);
          });

          final statusCol = ErrandStatuses.statusColor(errand.status);
          final canCancel = errand.status == ErrandStatuses.requested ||
              errand.status == ErrandStatuses.awaitingAcceptance ||
              errand.status == ErrandStatuses.accepted ||
              errand.status == ErrandStatuses.onTheWayToPickup;

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ErrandTrackingMapCard(
                  errand: errand,
                  mapCtrl: _mapCtrl,
                  riderPosition: _riderPosition,
                  routePoints: _routePoints,
                  etaText: _liveEtaText(errand),
                  statusColor: statusCol,
                ),
                const SizedBox(height: 16),
                if (errand.riderId != null) ...[
                  ErrandRiderProfileCard(
                    errand: errand,
                    riderName: _riderName,
                    riderPhone: _riderPhone,
                    riderPhotoUrl: _riderPhoto,
                    riderVehicleRow: _riderVehicleRow,
                    riderRating: _riderRating,
                    riderVehicle: _riderVehicle,
                  ),
                  const SizedBox(height: 16),
                  // Completed errand: the customer rates the rider (hidden
                  // until the errand is completed / if already unavailable).
                  if (errand.isCompleted) ...[
                    RiderRatingCard(
                      key: ValueKey('errand-rating-${errand.id}'),
                      orderId: errand.id,
                      riderName: _riderName ?? 'Your rider'.tr,
                      riderPhoto: _riderPhoto,
                      subtitle: 'Completed your errand'.tr,
                      loadRating: () => ErrandWorkflowService.riderRating(errand.id),
                      submitRating: (rating, comment) =>
                          ErrandWorkflowService.submitRiderRating(errand.id, rating, comment: comment),
                      onRated: () {
                        final id = errand.riderId;
                        _loadedRiderId = null; // refresh the rider's average rating
                        _ensureRiderLoaded(id);
                      },
                    ),
                    const SizedBox(height: 16),
                  ],
                ] else if (errand.isLive) ...[
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                          color: const Color(0xFFD97706).withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              strokeWidth: 2.2, color: Color(0xFFD97706)),
                        ),
                        SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            'Finding a rider for your errand. We notify you as soon as one accepts.'.tr,
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: Color(0xFF92400E)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => Get.to(() => ErrandRiderSelectionScreen(errandId: errand.id)),
                      icon: const Icon(Icons.people_alt_rounded, size: 18),
                      label: Text('View nearby riders / choose a rider'.tr),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: kErrandGreen,
                        side: const BorderSide(color: kErrandGreen),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                if (errand.riderId != null && errand.isLive) ...[
                  DeliveryOtpCard(errandId: errand.id),
                  const SizedBox(height: 16),
                ],
                ErrandStatusStepperCard(errand: errand, statusColor: statusCol),
                const SizedBox(height: 16),
                ErrandTaskDetailsCard(errand: errand),
                if (errand.tailorSource != null) ...[
                  const SizedBox(height: 16),
                  ErrandTailorInfoCard(errand: errand),
                ],
                if (errand.shoppingItems.isNotEmpty ||
                    errand.pickupContactPhone != null ||
                    errand.dropoffContactPhone != null ||
                    errand.locationNotes != null) ...[
                  const SizedBox(height: 16),
                  _extraDetails(errand),
                ],
                if (_images.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _privateImages(),
                ],
                if (errand.itemPhotoUrl != null ||
                    errand.pickupProofUrl != null ||
                    errand.deliveryProofUrl != null) ...[
                  const SizedBox(height: 16),
                  ErrandPhotosCard(errand: errand),
                ],
                const SizedBox(height: 16),
                ErrandChargesCard(errand: errand),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () =>
                            Get.to(() => const ChatRoomsScreen()),
                        icon: const Icon(Icons.support_agent_rounded, size: 18),
                        label: Text('Help / Dispute'.tr),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: kErrandGreen,
                          side: const BorderSide(color: kErrandGreen),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                    if (canCancel) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed:
                              _cancelling ? null : () => _confirmCancel(errand),
                          icon: const Icon(Icons.cancel_outlined, size: 18),
                          label: Text('Cancel Request'.tr),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.red.shade600,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _extraDetails(PersonalErrand e) {
    Widget row(IconData icon, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 16, color: kErrandGreen),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5, color: kErrandText))),
          ]),
        );
    String contact(String? n, String? p) => [n, p].whereType<String>().join(' · ');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Items & Contacts'.tr,
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: kErrandText)),
        const SizedBox(height: 8),
        for (final i in e.shoppingItems) row(Icons.check_box_outline_blank_rounded, i.toString()),
        if (e.pickupContactName != null || e.pickupContactPhone != null)
          row(Icons.store_mall_directory_outlined,
              'Pickup contact: ${contact(e.pickupContactName, e.pickupContactPhone)}'),
        if (e.dropoffContactName != null || e.dropoffContactPhone != null)
          row(Icons.person_pin_circle_outlined,
              'Receiver: ${contact(e.dropoffContactName, e.dropoffContactPhone)}'),
        if (e.locationNotes != null) row(Icons.signpost_outlined, e.locationNotes!),
      ]),
    );
  }

  Widget _privateImages() => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Pictures'.tr,
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: kErrandText)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: _images
                .where((i) => i.url != null)
                .map((i) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(i.label,
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: kErrandSub)),
                      const SizedBox(height: 4),
                      GestureDetector(
                        onTap: () => Get.dialog(Dialog(
                          child: AppNetworkImage(imageUrl: i.url!, fit: BoxFit.contain),
                        )),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: AppNetworkImage(imageUrl: i.url!, width: 100, height: 84, fit: BoxFit.cover),
                        ),
                      ),
                    ]))
                .toList(),
          ),
        ]),
      );
}
