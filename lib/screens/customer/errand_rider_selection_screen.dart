import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/personal_errand_model.dart';
import '../../services/errand_workflow_service.dart';
import '../../services/routing_service.dart';
import '../../widgets/app_network_image.dart';
import '../../widgets/errands/errand_form_widgets.dart';
import 'personal_errand_tracking_screen.dart';
import '../../core/dynamic_translator.dart';

class ErrandRiderSelectionScreen extends StatefulWidget {
  final String errandId;
  const ErrandRiderSelectionScreen({super.key, required this.errandId});

  @override
  State<ErrandRiderSelectionScreen> createState() => _ErrandRiderSelectionScreenState();
}

class _ErrandRiderSelectionScreenState extends State<ErrandRiderSelectionScreen> {
  final _supabase = Supabase.instance.client;

  bool _loading = true;
  bool _busy = false;
  bool _showListWhileWaiting = false;
  String? _error;
  String _status = ErrandStatuses.requested;
  List<Map<String, dynamic>> _options = [];
  Map<String, dynamic>? _offeredRider;
  DateTime? _deadline;
  LatLng? _pickup;
  final Map<String, int> _roadEta = {};
  String? _lastOfferedId;

  StreamSubscription? _errandSub;
  Timer? _poll;
  Timer? _tick;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    _load();
    final id = int.tryParse(widget.errandId);
    if (id != null) {
      _errandSub = _supabase
          .from('personal_errands')
          .stream(primaryKey: ['id'])
          .eq('id', id)
          .listen((_) => _load(), onError: (_) {});
    }
    _poll = Timer.periodic(const Duration(seconds: 8), (_) async {
      await ErrandWorkflowService.refresh(widget.errandId);
      await _load();
    });
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _deadline != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _errandSub?.cancel();
    _poll?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final res = await ErrandWorkflowService.riderOptions(widget.errandId);
    if (!mounted) return;
    if (!res.success) {
      setState(() {
        _loading = false;
        _error = res.message;
      });
      return;
    }
    final d = res.data;
    final status = ErrandStatuses.normalize(d['status']?.toString());

    if (!ErrandStatuses.isSeekingRider(status)) {
      _goToTracking(cancelled: status == ErrandStatuses.cancelled);
      return;
    }

    final server = DateTime.tryParse(d['server_time']?.toString() ?? '');
    final expires = DateTime.tryParse(d['offer_expires_at']?.toString() ?? '');
    final offered = d['offered_rider'] is Map ? Map<String, dynamic>.from(d['offered_rider'] as Map) : null;
    final offeredId = offered?['id']?.toString();

    if (_lastOfferedId != null && offeredId != null && offeredId != _lastOfferedId) {
      Get.snackbar('Trying the next rider'.tr,
          'The previous rider was unavailable. We asked ${offered?['name'] ?? 'another rider'} instead.',
          snackPosition: SnackPosition.TOP);
    }
    _lastOfferedId = offeredId;

    setState(() {
      _loading = false;
      _error = null;
      _status = status;
      _offeredRider = offered;
      _deadline = (server != null && expires != null) ? DateTime.now().add(expires.difference(server)) : null;
      final lat = (d['pickup_lat'] as num?)?.toDouble();
      final lng = (d['pickup_lng'] as num?)?.toDouble();
      _pickup = (lat != null && lng != null) ? LatLng(lat, lng) : null;
      _options = ((d['options'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      if (status != ErrandStatuses.awaitingAcceptance) _showListWhileWaiting = false;
    });
    _refineEtas();
  }

  Future<void> _refineEtas() async {
    final pickup = _pickup;
    if (pickup == null) return;
    for (final o in _options.take(3)) {
      final id = o['rider_id'].toString();
      if (_roadEta.containsKey(id)) continue;
      final lat = (o['lat'] as num?)?.toDouble();
      final lng = (o['lng'] as num?)?.toDouble();
      if (lat == null || lng == null) continue;
      final r = await RoutingService.fetchRoute(LatLng(lat, lng), pickup);
      if (r != null && mounted) setState(() => _roadEta[id] = r.durationMin.ceil() + 1);
    }
  }

  void _goToTracking({bool cancelled = false}) {
    if (_navigated) return;
    _navigated = true;
    if (!cancelled) {
      Get.snackbar('Rider confirmed ✅'.tr, 'Your rider accepted the errand. Track it live.'.tr,
          backgroundColor: kErrandGreen, colorText: Colors.white, snackPosition: SnackPosition.TOP);
    }
    Get.off(() => PersonalErrandTrackingScreen(errandId: widget.errandId));
  }

  Future<void> _choose(dynamic riderId) async {
    setState(() => _busy = true);
    final res = await ErrandWorkflowService.selectRider(widget.errandId, riderId: riderId);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!res.success || res.data['offered'] == false) {
      Get.snackbar(res.success ? 'No rider available' : 'Not sent', res.message, snackPosition: SnackPosition.TOP);
    }
    _showListWhileWaiting = false;
    await _load();
  }

  Future<void> _keepWaiting() async {
    final res = await ErrandWorkflowService.keepWaiting(widget.errandId);
    Get.snackbar(res.success ? 'We\'ll keep looking' : 'Not updated', res.message, snackPosition: SnackPosition.TOP);
    if (res.success) {
      _navigated = true;
      Get.off(() => PersonalErrandTrackingScreen(errandId: widget.errandId));
    }
  }

  Future<void> _cancel() async {
    final ok = await Get.dialog<bool>(AlertDialog(
      title: Text('Cancel this request?'.tr),
      actions: [
        TextButton(onPressed: () => Get.back(result: false), child: Text('Keep'.tr)),
        TextButton(
            onPressed: () => Get.back(result: true),
            child: Text('Cancel request'.tr, style: TextStyle(color: Colors.red))),
      ],
    ));
    if (ok != true) return;
    final res = await ErrandWorkflowService.cancel(widget.errandId, 'Cancelled while choosing a rider');
    Get.snackbar(res.success ? 'Cancelled'.trd : 'Not cancelled'.trd, res.message.trd, snackPosition: SnackPosition.TOP);
    if (res.success) Get.back();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kErrandBg,
      appBar: AppBar(
        backgroundColor: kErrandGreen,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text('Choose Your Rider'.tr, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
        actions: [
          TextButton(
            onPressed: _cancel,
            child: Text('Cancel'.tr, style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: kErrandGreen))
          : _error != null
              ? _message(Icons.error_outline_rounded, 'Could not load riders', _error!,
                  action: ('Retry', () {
                    setState(() => _loading = true);
                    _load();
                  }))
              : RefreshIndicator(
                  color: kErrandGreen,
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
                    children: [
                      if (_status == ErrandStatuses.awaitingAcceptance && !_showListWhileWaiting)
                        _waitingCard()
                      else ...[
                        if (_pickup != null) _map(),
                        const SizedBox(height: 14),
                        if (_options.isEmpty)
                          _message(Icons.two_wheeler_rounded, 'No riders available nearby right now',
                              'All nearby riders are busy or offline. Try again in a moment, or keep waiting and we will assign the first rider who becomes available.',
                              action: ('Retry', _load), secondary: ('Keep waiting', _keepWaiting), embedded: true)
                        else ...[
                          _autoPickCard(),
                          const SizedBox(height: 14),
                          Text('${_options.length} rider(s) available near the pickup',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: kErrandText)),
                          const SizedBox(height: 10),
                          for (final o in _options) _riderCard(o),
                        ],
                      ],
                    ],
                  ),
                ),
    );
  }

  Widget _map() {
    final markers = <Marker>[
      Marker(
        point: _pickup!,
        width: 46,
        height: 46,
        child: const Icon(Icons.location_pin, color: kErrandGreen, size: 42),
      ),
      for (final o in _options)
        if (o['lat'] != null && o['lng'] != null)
          Marker(
            point: LatLng((o['lat'] as num).toDouble(), (o['lng'] as num).toDouble()),
            width: 36,
            height: 36,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF0F766E), width: 2),
              ),
              child: const Icon(Icons.two_wheeler_rounded, size: 18, color: Color(0xFF0F766E)),
            ),
          ),
    ];
    final pts = markers.map((m) => m.point).toList();
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        height: 210,
        child: FlutterMap(
          options: MapOptions(
            initialCenter: _pickup!,
            initialZoom: 13.5,
            initialCameraFit: pts.length > 1
                ? CameraFit.bounds(bounds: LatLngBounds.fromPoints(pts), padding: const EdgeInsets.all(36))
                : null,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.tezrider.app',
            ),
            MarkerLayer(markers: markers),
          ],
        ),
      ),
    );
  }

  Widget _autoPickCard() => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [kErrandGreen, Color(0xFF2E7D32)]),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(children: [
          const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Let us choose'.tr, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
              SizedBox(height: 2),
              Text('Best rider by distance, rating and availability'.tr,
                  style: TextStyle(color: Colors.white70, fontSize: 12)),
            ]),
          ),
          ElevatedButton(
            onPressed: _busy ? null : () => _choose(null),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: kErrandGreen,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Text('Auto-select'.tr, style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ]),
      );

  Widget _avatar(String? url, {double size = 52}) => ClipOval(
        child: SizedBox(
          width: size,
          height: size,
          child: (url != null && url.isNotEmpty)
              ? AppNetworkImage(imageUrl: url, width: size, height: size, fit: BoxFit.cover)
              : Container(
                  color: kErrandGreen.withValues(alpha: 0.1),
                  child: Icon(Icons.person_rounded, color: kErrandGreen, size: size * 0.6),
                ),
        ),
      );

  Widget _riderCard(Map<String, dynamic> o) {
    final id = o['rider_id'].toString();
    final eta = _roadEta[id] ?? (o['eta_min'] as num?)?.toInt();
    final rating = o['rating'];
    final dist = (o['distance_km'] as num?)?.toDouble() ?? 0;
    final isBest = identical(o, _options.first);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: isBest ? kErrandGreen : Colors.grey.shade200, width: isBest ? 1.5 : 1),
      ),
      child: Row(children: [
        _avatar(o['profile_image']?.toString()),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(
                child: Text((o['name'] ?? 'Rider').toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: kErrandText)),
              ),
              if (isBest) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                      color: kErrandGreen.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(6)),
                  child: Text('Recommended'.tr,
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: kErrandGreen)),
                ),
              ],
            ]),
            const SizedBox(height: 3),
            Row(children: [
              const Icon(Icons.star_rounded, size: 14, color: Color(0xFFF59E0B)),
              Text(rating != null ? ' $rating' : ' New',
                  style: const TextStyle(fontSize: 12, color: kErrandSub, fontWeight: FontWeight.w600)),
              Text('  ·  ${o['deliveries'] ?? 0} trips', style: const TextStyle(fontSize: 12, color: kErrandSub)),
            ]),
            const SizedBox(height: 3),
            Text(
              '${dist.toStringAsFixed(1)} km from pickup · ${eta != null ? '~$eta min away' : 'ETA unavailable'}',
              style: const TextStyle(fontSize: 12, color: kErrandText, fontWeight: FontWeight.w600),
            ),
            Text('● Available now'.tr, style: TextStyle(fontSize: 11, color: Color(0xFF16A34A))),
          ]),
        ),
        const SizedBox(width: 8),
        ElevatedButton(
          onPressed: _busy ? null : () => _choose(o['rider_id']),
          style: ElevatedButton.styleFrom(
            backgroundColor: kErrandGreen,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: Text('Choose'.tr),
        ),
      ]),
    );
  }

  Widget _waitingCard() {
    final left = _deadline?.difference(DateTime.now()).inSeconds.clamp(0, 600);
    final r = _offeredRider;
    return Column(children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Column(children: [
          _avatar(r?['profile_image']?.toString(), size: 72),
          const SizedBox(height: 12),
          Text('Waiting for ${r?['name'] ?? 'the rider'} to accept',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: kErrandText)),
          const SizedBox(height: 6),
          Text(
            'If they decline or don\'t respond in time, we automatically ask the next best rider.'.tr,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: kErrandSub),
          ),
          const SizedBox(height: 16),
          const LinearProgressIndicator(color: kErrandGreen, minHeight: 3),
          if (left != null) ...[
            const SizedBox(height: 10),
            Text('$left s left to respond',
                style: const TextStyle(fontWeight: FontWeight.w700, color: kErrandGreen)),
          ],
        ]),
      ),
      const SizedBox(height: 14),
      OutlinedButton.icon(
        onPressed: () => setState(() => _showListWhileWaiting = true),
        icon: const Icon(Icons.swap_horiz_rounded),
        label: Text('Choose a different rider'.tr),
        style: OutlinedButton.styleFrom(
          foregroundColor: kErrandGreen,
          side: const BorderSide(color: kErrandGreen),
          minimumSize: const Size.fromHeight(46),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    ]);
  }

  Widget _message(IconData icon, String title, String body,
      {(String, VoidCallback)? action, (String, VoidCallback)? secondary, bool embedded = false}) {
    final content = Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 56, color: kErrandSub),
      const SizedBox(height: 12),
      Text(title.trd,
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: kErrandText)),
      const SizedBox(height: 6),
      Text(body.trd, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: kErrandSub)),
      const SizedBox(height: 16),
      if (action != null)
        ElevatedButton(
          onPressed: action.$2,
          style: ElevatedButton.styleFrom(backgroundColor: kErrandGreen, foregroundColor: Colors.white),
          child: Text(action.$1.trd),
        ),
      if (secondary != null) TextButton(onPressed: secondary.$2, child: Text(secondary.$1.trd)),
    ]);
    return embedded
        ? Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
            child: content,
          )
        : Center(child: Padding(padding: const EdgeInsets.all(28), child: content));
  }
}
