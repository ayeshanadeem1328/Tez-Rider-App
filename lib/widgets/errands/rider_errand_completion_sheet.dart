import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:get/get.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

import '../../controllers/rider_controller.dart';
import '../../models/personal_errand_model.dart';
import '../../services/errand_workflow_service.dart';
import '../../theme/app_theme.dart';

class RiderErrandCompletionSheet extends StatefulWidget {
  final RiderController riderCtrl;
  final PersonalErrand errand;
  final VoidCallback onSuccess;

  const RiderErrandCompletionSheet({
    super.key,
    required this.riderCtrl,
    required this.errand,
    required this.onSuccess,
  });

  @override
  State<RiderErrandCompletionSheet> createState() => _RiderErrandCompletionSheetState();
}

class _RiderErrandCompletionSheetState extends State<RiderErrandCompletionSheet> {
  final _otpCtrl = TextEditingController();
  final _picker = ImagePicker();

  Uint8List? _deliveryPhoto;
  String _deliveryName = 'delivery.jpg';
  Uint8List? _receiptPhoto;
  String _receiptName = 'receipt.jpg';
  bool _deliveryUploaded = false;
  bool _receiptUploaded = false;
  bool _busy = false;
  String? _message;

  bool get _needsReceipt =>
      ErrandStatuses.needsReceipt(widget.errand.category, widget.errand.purchasingBudget);

  @override
  void dispose() {
    _otpCtrl.dispose();
    super.dispose();
  }

  Future<void> _capture(bool receipt) async {
    try {
      final f = await _picker.pickImage(
        source: receipt || kIsWeb ? ImageSource.gallery : ImageSource.camera,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (f == null) return;
      final bytes = await f.readAsBytes();
      final invalid = ErrandWorkflowService.validateImage(bytes, f.name);
      if (invalid != null) {
        setState(() => _message = invalid);
        return;
      }
      setState(() {
        _message = null;
        if (receipt) {
          _receiptPhoto = bytes;
          _receiptName = f.name;
          _receiptUploaded = false;
        } else {
          _deliveryPhoto = bytes;
          _deliveryName = f.name;
          _deliveryUploaded = false;
        }
      });
    } catch (e) {
      setState(() => _message = 'Could not open the camera: $e');
    }
  }

  Future<void> _resend() async {
    final res = await ErrandWorkflowService.resendOtp(widget.errand.id);
    setState(() => _message = res.message);
  }

  Future<void> _complete() async {
    if (_deliveryPhoto == null) {
      setState(() => _message = 'Take a delivery photo first.');
      return;
    }
    if (_needsReceipt && _receiptPhoto == null) {
      setState(() => _message = 'Add the purchase receipt photo for this shopping errand.');
      return;
    }
    if (!RegExp(r'^[0-9]{6}$').hasMatch(_otpCtrl.text.trim())) {
      setState(() => _message = 'Enter the 6-digit OTP from the customer.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high)
          .timeout(const Duration(seconds: 15));

      if (!_deliveryUploaded) {
        final up = await ErrandWorkflowService.uploadImage(
            errandId: widget.errand.id, kind: 'delivery_proof', bytes: _deliveryPhoto!, nameOrExt: _deliveryName);
        if (!up.success) throw Exception(up.message);
        _deliveryUploaded = true;
      }
      if (_needsReceipt && !_receiptUploaded) {
        final up = await ErrandWorkflowService.uploadImage(
            errandId: widget.errand.id, kind: 'receipt', bytes: _receiptPhoto!, nameOrExt: _receiptName);
        if (!up.success) throw Exception(up.message);
        _receiptUploaded = true;
      }

      final res = await widget.riderCtrl.completeErrandWithOtp(
        otp: _otpCtrl.text.trim(),
        lat: pos.latitude,
        lng: pos.longitude,
        isMocked: pos.isMocked,
      );
      if (!mounted) return;
      if (res['success'] == true) {
        widget.onSuccess();
      } else {
        HapticFeedback.heavyImpact();
        setState(() => _message = res['message']?.toString());
      }
    } catch (e) {
      if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _photoBox(String label, Uint8List? bytes, VoidCallback onTap, {bool required = true}) => Expanded(
        child: GestureDetector(
          onTap: _busy ? null : onTap,
          child: Container(
            height: 110,
            decoration: BoxDecoration(
              color: AppColors.bgSection,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: bytes != null ? AppColors.success : AppColors.cardBorder),
            ),
            child: bytes != null
                ? ClipRRect(borderRadius: BorderRadius.circular(13), child: Image.memory(bytes, fit: BoxFit.cover))
                : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(Icons.add_a_photo_rounded, color: AppColors.primary),
                    const SizedBox(height: 6),
                    Text(label,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                    if (required)
                      Text('Required'.tr, style: TextStyle(fontSize: 10.5, color: AppColors.error)),
                  ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final e = widget.errand;
    return Container(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(color: AppColors.divider, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 14),
            Text('Complete Errand #${e.id}',
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: AppColors.textPrimary)),
            const SizedBox(height: 4),
            Text(e.title, style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
            const SizedBox(height: 16),
            Row(children: [
              _photoBox('Delivery photo', _deliveryPhoto, () => _capture(false)),
              if (_needsReceipt) ...[
                const SizedBox(width: 10),
                _photoBox('Purchase receipt', _receiptPhoto, () => _capture(true)),
              ],
            ]),
            const SizedBox(height: 16),
            TextField(
              controller: _otpCtrl,
              keyboardType: TextInputType.number,
              maxLength: 6,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 24, letterSpacing: 8, fontWeight: FontWeight.w800),
              decoration: InputDecoration(
                counterText: '',
                hintText: '••••••',
                labelText: 'Customer OTP'.tr,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(onPressed: _busy ? null : _resend, child: Text('Resend OTP to customer'.tr)),
            ),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(_message!,
                    style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.w600, fontSize: 12.5)),
              ),
            SizedBox(
              height: 52,
              child: ElevatedButton(
                onPressed: _busy ? null : _complete,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: _busy
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : Text('Verify OTP & Complete'.tr, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _needsReceipt
                  ? 'Collect PKR ${(e.deliveryCharge + e.serviceFee).toStringAsFixed(0)} (delivery + service fee) plus the receipt amount for the items.'
                  : 'Ask the customer for the 6-digit OTP shown in their app.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
