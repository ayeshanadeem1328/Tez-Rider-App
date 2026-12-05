import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../screens/customer/order_tracking_screen.dart';
import '../services/financial_service.dart';
import '../services/order_workflow_service.dart';
import '../services/user_lookup.dart';

class TezOrderController extends GetxController {
  final supabase = Supabase.instance.client;
  RxBool isSearching = false.obs;
  RxString status = ''.obs;

  Future<Position?> _currentPosition() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        return null;
      }
      return await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
    } catch (_) {
      return null;
    }
  }

  Future<void> placeOrder({
    double? lat,
    double? lng,
    required double fare,
  }) async {
    isSearching.value = true;
    status.value = 'Getting your location...';
    try {
      final user = supabase.auth.currentUser;
      if (user == null || user.email == null) {
        Get.snackbar('Error'.tr, 'Please sign in first.'.tr);
        return;
      }

      if (lat == null || lng == null) {
        final pos = await _currentPosition();
        if (pos == null) {
          Get.snackbar('Location required'.tr,
              'Enable location access so we can find the nearest rider to you.'.tr);
          return;
        }
        lat = pos.latitude;
        lng = pos.longitude;
      }

      final userRec = await UserLookup.byEmail(user.email!, columns: 'id');
      if (userRec == null || userRec['id'] == null) {
        Get.snackbar('Error'.tr, 'Customer account record not found.'.tr);
        return;
      }

      final cfg = await FinancialService.loadFeeConfig();
      final subFee = FinancialService.computeSubmissionFee(fare, cfg);
      final totalAmount = fare + subFee;

      final corePayload = <String, dynamic>{
        'user_id': userRec['id'],
        'amount': totalAmount,
        'fare': fare,
        'delivery_address': 'Instant TezRider Pickup',
        'delivery_lat': lat,
        'delivery_lng': lng,
        'order_status': 'pending',
        'payment_method': 'cod',
      };

      Map<String, dynamic> inserted;
      try {
        inserted = await supabase
            .from('orders')
            .insert({
              ...corePayload,
              'subtotal_amount': 0,
              'delivery_fee': fare,
              'submission_fee': subFee,
              'submission_fee_type': cfg.submissionFeeMode,
              'submission_fee_rate': cfg.submissionFeeValue,
              'commission_rate_company': cfg.companyCommissionPercent,
              'commission_rate_rider': cfg.riderSharePercent,
              'commission_status': 'pending',
              'payment_status': 'pending',
            })
            .select('id')
            .single();
      } catch (_) {
        inserted = await supabase
            .from('orders')
            .insert(corePayload)
            .select('id')
            .single();
      }

      status.value = 'Finding nearest rider...';
      final res = await OrderWorkflowService.requestInstantRider(inserted['id']);
      status.value = res.message;

      Get.snackbar(
        res.success ? 'TezRider Requested 🏍️' : 'Request placed',
        res.message,
        backgroundColor: const Color(0xFF1B5E20),
        colorText: const Color(0xFFFFFFFF),
      );
      Get.to(() => OrderTrackingScreen(orderId: inserted['id']));
    } catch (e) {
      Get.snackbar('Error'.tr, e.toString());
    } finally {
      isSearching.value = false;
    }
  }
}
