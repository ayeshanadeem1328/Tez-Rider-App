import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/personal_errand_model.dart';
import '../services/errand_workflow_service.dart';
import '../services/personal_errand_service.dart';
import '../services/user_lookup.dart';
import '../widgets/errand_location_picker_sheet.dart';

class PendingErrandPhoto {
  final Uint8List bytes;
  final String name;
  const PendingErrandPhoto(this.bytes, this.name);
}

class PersonalErrandController extends GetxController {
  final _db = Supabase.instance.client;

  final myErrands = <PersonalErrand>[].obs;
  final currentQuote = Rxn<ErrandFareQuote>();
  final isQuoting = false.obs;
  final isSubmitting = false.obs;

  StreamSubscription<List<PersonalErrand>>? _sub;

  @override
  void onInit() {
    super.onInit();
    bindCustomerErrands();
  }

  @override
  void onClose() {
    _sub?.cancel();
    super.onClose();
  }

  Future<void> bindCustomerErrands() async {
    final email = _db.auth.currentUser?.email;
    if (email == null) return;
    try {
      final rec = await UserLookup.byEmail(email, columns: 'id');
      if (rec == null || rec['id'] == null) return;
      _sub?.cancel();
      _sub = PersonalErrandService.streamMyErrands(rec['id']).listen(
        (list) => myErrands.value = list,
        onError: (_) {},
      );
    } catch (_) {}
  }

  Future<ErrandFareQuote?> updateRouteQuote({
    required PickedErrandLocation? pickup,
    PickedErrandLocation? stop,
    required PickedErrandLocation? dropoff,
    double purchasingBudget = 0,
  }) async {
    if (pickup == null || dropoff == null) {
      currentQuote.value = null;
      return null;
    }
    isQuoting.value = true;
    try {
      final q = await PersonalErrandService.quoteRoute(
        pickup: LatLng(pickup.lat, pickup.lng),
        stop: stop != null ? LatLng(stop.lat, stop.lng) : null,
        dropoff: LatLng(dropoff.lat, dropoff.lng),
        purchasingBudget: purchasingBudget,
      );
      currentQuote.value = q;
      return q;
    } finally {
      isQuoting.value = false;
    }
  }

  Future<({PersonalErrand errand, int failedUploads})?> submitErrand({
    required String title,
    required String description,
    required String category,
    String? itemDetails,
    List<PendingErrandPhoto> photos = const [],
    String? specialInstructions,
    required PickedErrandLocation pickup,
    PickedErrandLocation? stop,
    required PickedErrandLocation dropoff,
    DateTime? scheduledFor,
    required ErrandFareQuote quote,
    String? pickupContactName,
    String? pickupContactPhone,
    String? dropoffContactName,
    String? dropoffContactPhone,
    String? locationNotes,
    List<ErrandItem> shoppingItems = const [],
    Map<String, dynamic>? extraFields,
  }) async {
    isSubmitting.value = true;
    try {
      final errand = await PersonalErrandService.createErrand(
        title: title,
        description: description,
        category: category,
        itemDetails: itemDetails,
        specialInstructions: specialInstructions,
        pickupAddress: pickup.address,
        pickupLat: pickup.lat,
        pickupLng: pickup.lng,
        stopAddress: stop?.address,
        stopLat: stop?.lat,
        stopLng: stop?.lng,
        dropoffAddress: dropoff.address,
        dropoffLat: dropoff.lat,
        dropoffLng: dropoff.lng,
        scheduledFor: scheduledFor,
        quote: quote,
        pickupContactName: pickupContactName,
        pickupContactPhone: pickupContactPhone,
        dropoffContactName: dropoffContactName,
        dropoffContactPhone: dropoffContactPhone,
        locationNotes: locationNotes,
        shoppingItems: shoppingItems,
        extraFields: extraFields,
      );

      var failed = 0;
      for (final p in photos) {
        final res = await ErrandWorkflowService.uploadImage(
          errandId: errand.id,
          kind: 'reference',
          bytes: p.bytes,
          nameOrExt: p.name,
        );
        if (!res.success) failed++;
      }
      return (errand: errand, failedUploads: failed);
    } finally {
      isSubmitting.value = false;
    }
  }

  Future<void> cancelErrand(String errandId, String reason) =>
      PersonalErrandService.cancelErrandByCustomer(
        errandId: errandId,
        reason: reason,
      );
}
