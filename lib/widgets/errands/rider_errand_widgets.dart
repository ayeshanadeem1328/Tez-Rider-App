import 'dart:async';
import 'package:get/get.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import '../../models/personal_errand_model.dart';
import '../../services/errand_workflow_service.dart';
import '../../services/personal_errand_service.dart';
import '../../theme/app_theme.dart';
import 'errand_tailor_section.dart';
import '../app_network_image.dart';

class RiderErrandRequestCard extends StatelessWidget {
  final PersonalErrand errand;
  final LatLng? currentLocation;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  final Map<String, dynamic>? offer;
  final bool busy;

  const RiderErrandRequestCard({
    super.key,
    required this.errand,
    this.currentLocation,
    required this.onAccept,
    required this.onReject,
    this.offer,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final toPickupKm = (offer?['distance_km'] as num?)?.toDouble();
    final deadline = DateTime.tryParse((offer?['local_deadline'] ?? offer?['expires_at'])?.toString() ?? '');
    final imagePaths = ((offer?['image_paths'] as List?) ?? const []).map((e) => e.toString()).toList();
    final here = currentLocation;
    final double? distKm = errand.estimatedDistanceKm > 0
        ? errand.estimatedDistanceKm
        : (here == null
            ? null
            : PersonalErrandService.haversineKm(
                here.latitude,
                here.longitude,
                errand.pickupLat,
                errand.pickupLng,
              ));

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFF0F766E).withValues(alpha: 0.22),
        ),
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
                    color: const Color(0xFF0F766E).withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: Text(
                      ErrandCategories.emoji(errand.category),
                      style: const TextStyle(fontSize: 22),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        errand.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        'Personal Errand • ${errand.category}${distKm == null ? '' : ' • trip ${distKm.toStringAsFixed(1)} km'}'
                        '${toPickupKm != null ? ' • ${toPickupKm.toStringAsFixed(1)} km to pickup' : ''}',
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Earn PKR ${errand.riderEarning.toStringAsFixed(0)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        color: AppColors.success,
                        fontSize: 14,
                      ),
                    ),
                    Text(
                      'Fare PKR ${errand.deliveryCharge.toStringAsFixed(0)}',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppColors.textHint,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (deadline != null) ...[
              const SizedBox(height: 8),
              _ErrandOfferCountdown(deadline: deadline),
            ],
            const SizedBox(height: 10),
            Text(
              errand.description,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            _locRow(
              Icons.radio_button_checked,
              AppColors.primary,
              'Pickup: ${errand.pickupAddress}',
              AppColors.textPrimary,
            ),
            if (errand.hasExtraStop) ...[
              const SizedBox(height: 4),
              _locRow(
                Icons.add_location_alt_rounded,
                const Color(0xFFD97706),
                'Stop: ${errand.stopAddress}',
                AppColors.textSecondary,
              ),
            ],
            const SizedBox(height: 4),
            _locRow(
              Icons.flag_rounded,
              AppColors.error,
              'Dropoff: ${errand.dropoffAddress}',
              AppColors.textPrimary,
            ),
            if (errand.purchasingBudget > 0) ...[
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Purchasing Budget: PKR ${errand.purchasingBudget.toStringAsFixed(0)} (reimbursed separately on receipt)',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF92400E),
                  ),
                ),
              ),
            ],
            if (errand.shoppingItems.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Items: ${errand.shoppingItems.map((i) => i.toString()).join(', ')}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
              ),
            ],
            if (errand.tailorSource != null) ...[
              const SizedBox(height: 8),
              ErrandTailorInfoCard(errand: errand),
            ],
            if ((errand.specialInstructions ?? '').isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Note: ${errand.specialInstructions}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, fontStyle: FontStyle.italic),
              ),
            ],
            if (imagePaths.isNotEmpty) ...[
              const SizedBox(height: 10),
              _ErrandReferenceThumbs(
                paths: imagePaths,
                isPrescription: ErrandStatuses.isPharmacy(errand.category),
              ),
            ],
            if ((errand.itemPhotoUrl ?? '').isNotEmpty) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AppNetworkImage(
                  imageUrl: errand.itemPhotoUrl!,
                  height: 76,
                  width: 110,
                  fit: BoxFit.cover,
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: busy ? null : onReject,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.error,
                      side: const BorderSide(color: AppColors.error),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      'Reject'.tr,
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: busy ? null : onAccept,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F766E),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      'Accept Errand'.tr,
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _locRow(IconData icon, Color color, String text, Color textColor) {
    return Row(
      children: [
        Icon(icon, color: color, size: 14),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: textColor),
          ),
        ),
      ],
    );
  }
}

class RiderActiveErrandSheet extends StatelessWidget {
  final PersonalErrand errand;
  final VoidCallback onAdvanceStep;
  final VoidCallback? onNavigate;
  final VoidCallback? onCall;

  const RiderActiveErrandSheet({
    super.key,
    required this.errand,
    required this.onAdvanceStep,
    this.onNavigate,
    this.onCall,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: const Color(0xFF0F766E).withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Center(
                child: Text(
                  ErrandCategories.emoji(errand.category),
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
                    'Errand #${errand.id} • ${ErrandStatuses.label(errand.status)}',
                    style: const TextStyle(
                      color: Color(0xFF0F766E),
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    errand.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15.5,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    'Earn PKR ${errand.riderEarning.toStringAsFixed(0)} · ${errand.estimatedDistanceKm.toStringAsFixed(1)} km',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            'Pickup: ${errand.pickupAddress}\n'
            '${errand.hasExtraStop ? 'Stop: ${errand.stopAddress}\n' : ''}'
            'Dropoff: ${errand.dropoffAddress}',
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
              height: 1.35,
            ),
          ),
        ),
        if (errand.tailorSource != null) ...[
          const SizedBox(height: 8),
          ErrandTailorInfoCard(errand: errand),
        ],
        if (ErrandStatuses.isPharmacy(errand.category)) ...[
          const SizedBox(height: 8),
          _PrescriptionPhotos(errandId: errand.id),
        ],
        if (errand.purchasingBudget > 0) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'Buy Budget: PKR ${errand.purchasingBudget.toStringAsFixed(0)} · ${errand.itemDetails ?? ''}',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF92400E),
              ),
            ),
          ),
        ],
        if (onNavigate != null || onCall != null) ...[
          const SizedBox(height: 12),
          Row(children: [
            if (onNavigate != null)
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onNavigate,
                  icon: const Icon(Icons.navigation_rounded, size: 18),
                  label: Text('Navigate'.tr),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.info,
                    side: const BorderSide(color: AppColors.info),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
            if (onNavigate != null && onCall != null) const SizedBox(width: 10),
            if (onCall != null)
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onCall,
                  icon: const Icon(Icons.call_rounded, size: 18),
                  label: Text('Call Contact'.tr),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.success,
                    side: const BorderSide(color: AppColors.success),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
          ]),
        ],
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: ElevatedButton.icon(
            onPressed: onAdvanceStep,
            icon: const Icon(Icons.arrow_forward_rounded),
            label: Text(
              ErrandStatuses.riderActionLabel(errand.status),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0F766E),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 0,
            ),
          ),
        ),
      ],
    );
  }
}

/// Medicine errand, accepted: the customer's prescription photos, so the
/// rider can show them at the pharmacy. Tap a photo to open it full size.
class _PrescriptionPhotos extends StatefulWidget {
  final dynamic errandId;
  const _PrescriptionPhotos({required this.errandId});

  @override
  State<_PrescriptionPhotos> createState() => _PrescriptionPhotosState();
}

class _PrescriptionPhotosState extends State<_PrescriptionPhotos> {
  late final Future<List<ErrandImage>> _images = ErrandWorkflowService.images(widget.errandId);

  void _open(String url) {
    Get.dialog(Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: Stack(children: [
        InteractiveViewer(
          maxScale: 5,
          child: AppNetworkImage(imageUrl: url, fit: BoxFit.contain),
        ),
        PositionedDirectional(
          top: 4,
          end: 4,
          child: IconButton.filled(
            onPressed: () => Get.back(),
            style: IconButton.styleFrom(backgroundColor: Colors.black54),
            icon: const Icon(Icons.close_rounded, color: Colors.white),
          ),
        ),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.primarySurface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: FutureBuilder<List<ErrandImage>>(
        future: _images,
        builder: (context, snap) {
          final photos = (snap.data ?? const <ErrandImage>[])
              .where((i) => i.kind == 'reference' && (i.url ?? '').isNotEmpty)
              .toList();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.medication_rounded, size: 16, color: AppColors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  photos.isEmpty
                      ? (snap.connectionState == ConnectionState.done
                          ? 'Medicine errand: no prescription photo. The customer accepted responsibility.'.tr
                          : 'Loading prescription…'.tr)
                      : 'Prescription: show it at the pharmacy'.tr,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.primary),
                ),
              ),
            ]),
            if (photos.isNotEmpty) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 72,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: photos.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => GestureDetector(
                    onTap: () => _open(photos[i].url!),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: AppNetworkImage(imageUrl: photos[i].url!, width: 72, height: 72, fit: BoxFit.cover),
                    ),
                  ),
                ),
              ),
            ],
          ]);
        },
      ),
    );
  }
}

class _ErrandOfferCountdown extends StatefulWidget {
  final DateTime deadline;
  const _ErrandOfferCountdown({required this.deadline});

  @override
  State<_ErrandOfferCountdown> createState() => _ErrandOfferCountdownState();
}

class _ErrandOfferCountdownState extends State<_ErrandOfferCountdown> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.deadline.toLocal().difference(DateTime.now()).inSeconds.clamp(0, 3600);
    final urgent = left <= 15;
    return Row(children: [
      Icon(Icons.timer_rounded, size: 15, color: urgent ? AppColors.error : const Color(0xFF0F766E)),
      const SizedBox(width: 4),
      Text(
        left == 0 ? 'Request expired' : 'Respond within ${left}s',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: urgent ? AppColors.error : const Color(0xFF0F766E),
        ),
      ),
    ]);
  }
}

class _ErrandReferenceThumbs extends StatelessWidget {
  final List<String> paths;

  /// Medicine errand: the pictures are the customer's prescription.
  final bool isPrescription;
  const _ErrandReferenceThumbs({required this.paths, this.isPrescription = false});

  @override
  Widget build(BuildContext context) {
    final thumbs = _thumbs();
    if (!isPrescription) return thumbs;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Icon(Icons.medication_rounded, size: 16, color: AppColors.primary),
        const SizedBox(width: 6),
        Expanded(
          child: Text('Prescription: show it at the pharmacy'.tr,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.primary)),
        ),
      ]),
      const SizedBox(height: 6),
      thumbs,
    ]);
  }

  Widget _thumbs() {
    return FutureBuilder<List<String?>>(
      future: Future.wait(paths.take(6).map(ErrandWorkflowService.signedUrl)),
      builder: (context, snap) {
        final urls = (snap.data ?? const []).whereType<String>().toList();
        if (urls.isEmpty) {
          return Text('${paths.length} reference picture(s)',
              style: const TextStyle(fontSize: 11.5, color: AppColors.textHint));
        }
        return SizedBox(
          height: 64,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: urls.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) => ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: AppNetworkImage(imageUrl: urls[i], width: 64, height: 64, fit: BoxFit.cover),
            ),
          ),
        );
      },
    );
  }
}
