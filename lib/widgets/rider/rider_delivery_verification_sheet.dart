import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../../controllers/rider_controller.dart';
import '../../services/storage_service.dart';
import '../../theme/app_theme.dart';

class RiderDeliveryVerificationSheet extends StatefulWidget {
  final RiderController riderCtrl;
  final VoidCallback onSuccess;
  const RiderDeliveryVerificationSheet({super.key, required this.riderCtrl, required this.onSuccess});
  @override
  State<RiderDeliveryVerificationSheet> createState() => RiderDeliveryVerificationSheetState();
}

class RiderDeliveryVerificationSheetState extends State<RiderDeliveryVerificationSheet>
    with SingleTickerProviderStateMixin {
  final List<TextEditingController> _ctrls =
      List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _nodes = List.generate(6, (_) => FocusNode());

  final ImagePicker _picker = ImagePicker();
  final StorageService _storageService = StorageService();

  int _step = 0;

  XFile? _capturedImage;
  Uint8List? _capturedBytes;
  String? _uploadError;
  DateTime? _capturedAtLocal;
  String? _capturedAtUtc;
  Position? _currentGpsPosition;
  bool _locating = false;
  String? _locationError;

  bool _uploadingProof = false;
  String? _uploadedPhotoUrl;
  bool _checkItems = false;
  bool _checkPackaging = false;
  bool _checkCodReady = false;

  bool get _checklistComplete =>
      _checkItems && _checkPackaging && _checkCodReady;

  bool _loading = false;
  bool _error = false;
  String _errorMessage = '';
  late AnimationController _shakeCtrl;
  late Animation<double> _shakeAnim;

  int _resendCooldown = 0;
  Timer? _resendTimer;

  String get _otp => _ctrls.map((c) => c.text).join();

  @override
  void initState() {
    super.initState();
    _shakeCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 400));
    _shakeAnim = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _shakeCtrl, curve: Curves.elasticIn),
    );
    _restoreUploadedProof();
    if (_uploadedPhotoUrl == null) _retrieveLostData();
    _requestGpsLocation();
  }

  String get _orderKey =>
      widget.riderCtrl.currentOrder.value?['id']?.toString() ?? '';

  /// A photo that was already uploaded for this order cannot be retaken:
  /// reopen straight on the OTP step with the same photo. The server accepts a
  /// proof for 30 minutes, so only a stale photo (25+ min) allows a new one.
  void _restoreUploadedProof() {
    final saved = widget.riderCtrl.uploadedDeliveryProofs[_orderKey];
    if (saved == null) return;
    final capturedLocal = saved['captured_local'] as DateTime?;
    if (capturedLocal == null ||
        DateTime.now().difference(capturedLocal) > const Duration(minutes: 25)) {
      widget.riderCtrl.uploadedDeliveryProofs.remove(_orderKey);
      return;
    }
    _uploadedPhotoUrl = saved['url'] as String?;
    _capturedBytes = saved['bytes'] as Uint8List?;
    _capturedAtLocal = capturedLocal;
    _capturedAtUtc = saved['captured_utc'] as String?;
    _checkItems = _checkPackaging = _checkCodReady = true;
    _step = 1;
  }

  Future<void> _retrieveLostData() async {
    try {
      if (kIsWeb) return;
      final LostDataResponse response = await _picker.retrieveLostData();
      if (response.isEmpty) return;
      if (response.file != null) {
        final now = DateTime.now();
        final bytes = await response.file!.readAsBytes();
        if (!mounted) return;
        setState(() {
          _capturedImage = response.file!;
          _capturedBytes = bytes;
          _capturedAtLocal = now;
          _capturedAtUtc = now.toUtc().toIso8601String();
        });
        if (_currentGpsPosition == null) {
          _requestGpsLocation();
        }
      }
    } catch (_) {}
  }

  void _startResendTimer() {
    setState(() => _resendCooldown = 60);
    _resendTimer?.cancel();
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        if (_resendCooldown > 1) {
          _resendCooldown--;
        } else {
          _resendCooldown = 0;
          timer.cancel();
        }
      });
    });
  }

  @override
  void dispose() {
    _shakeCtrl.dispose();
    _resendTimer?.cancel();
    for (final c in _ctrls) { c.dispose(); }
    for (final n in _nodes) { n.dispose(); }
    super.dispose();
  }

  Future<void> _requestGpsLocation() async {
    setState(() {
      _locating = true;
      _locationError = null;
    });

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        setState(() {
          _locating = false;
          _locationError = 'Device GPS service is disabled. Please enable GPS.';
        });
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied) {
        setState(() {
          _locating = false;
          _locationError = 'Location permission is denied. GPS is required for delivery proof.';
        });
        return;
      }

      if (permission == LocationPermission.deniedForever) {
        setState(() {
          _locating = false;
          _locationError = 'Location permission is permanently denied. Please allow in app settings.';
        });
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 15),
      );

      if (pos.isMocked) {
        setState(() {
          _locating = false;
          _locationError = 'Fake GPS / Mock location detected. Please turn off mock locations.';
        });
        return;
      }

      if (mounted) {
        setState(() {
          _currentGpsPosition = pos;
          _locating = false;
          _locationError = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _locating = false;
          _locationError = 'Could not acquire GPS: $e';
        });
      }
    }
  }

  Future<void> _takeDeliveryPhoto() async {
    try {
      final XFile? photo = await _picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.rear,
        imageQuality: 80,
        maxWidth: 1280,
        maxHeight: 1280,
      );

      if (photo != null) {
        final now = DateTime.now();
        final bytes = await photo.readAsBytes();
        if (!mounted) return;
        setState(() {
          _capturedImage = photo;
          _capturedBytes = bytes;
          _uploadError = null;
          _capturedAtLocal = now;
          _capturedAtUtc = now.toUtc().toIso8601String();
        });

        if (_currentGpsPosition == null) {
          _requestGpsLocation();
        }
      }
    } catch (e) {
      Get.snackbar(
        'Camera Error'.tr,
        'Could not open live camera: $e',
        backgroundColor: AppColors.error,
        colorText: Colors.white,
      );
    }
  }

  Future<void> _uploadProofAndProceed() async {
    if (_capturedImage == null) {
      Get.snackbar('Proof Required'.tr, 'Please take a delivery photo first.'.tr);
      return;
    }

    if (_capturedAtLocal != null &&
        DateTime.now().difference(_capturedAtLocal!).inMinutes > 20) {
      setState(() => _uploadError =
          'Photo is older than 20 minutes. Tap the photo area / Retake and take a fresh photo.');
      Get.snackbar('Stale Photo'.tr, 'Please take a fresh live photo of the delivery doorstep.'.tr);
      return;
    }

    if (_currentGpsPosition == null) {
      await _requestGpsLocation();
      if (_currentGpsPosition == null) {
        setState(() => _uploadError = _locationError ?? 'Location coordinates are required to complete delivery.');
        Get.snackbar('GPS Required'.tr, _locationError ?? 'Location coordinates are required to complete delivery.');
        return;
      }
    }

    if (_currentGpsPosition!.isMocked) {
      setState(() => _uploadError = 'Mock / Fake GPS detected. Delivery cannot be verified.');
      Get.snackbar('Security Alert'.tr, 'Mock / Fake GPS detected. Delivery cannot be verified.'.tr);
      return;
    }

    final current = widget.riderCtrl.currentOrder.value;
    final orderId = current?['id']?.toString() ?? 'unknown';
    final riderId = current?['rider_id']?.toString() ?? 'rider';

    setState(() {
      _uploadingProof = true;
      _uploadError = null;
    });

    try {
      final publicUrl = await _storageService.uploadDeliveryProofBytes(
        bytes: _capturedBytes ?? await _capturedImage!.readAsBytes(),
        orderId: orderId,
        riderId: riderId,
      );

      if (publicUrl.isEmpty) {
        throw Exception('Storage upload returned empty URL.');
      }

      widget.riderCtrl.uploadedDeliveryProofs[orderId] = {
        'url': publicUrl,
        'bytes': _capturedBytes,
        'captured_local': _capturedAtLocal ?? DateTime.now(),
        'captured_utc': _capturedAtUtc,
      };

      setState(() {
        _uploadedPhotoUrl = publicUrl;
        _uploadingProof = false;
        _step = 1;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _nodes[0].canRequestFocus) {
          _nodes[0].requestFocus();
        }
      });
    } catch (e) {
      setState(() {
        _uploadingProof = false;
        _uploadError = 'Upload failed: $e';
      });
      Get.snackbar(
        'Upload Failed'.tr,
        'Failed to upload delivery proof image: $e. You can retry without losing your photo.',
        backgroundColor: AppColors.error,
        colorText: Colors.white,
        duration: const Duration(seconds: 4),
      );
    }
  }

  Future<void> _verifyOtp() async {
    if (_otp.length < 6 || _loading) return;
    setState(() {
      _loading = true;
      _error = false;
      _errorMessage = '';
    });

    final current = widget.riderCtrl.currentOrder.value;
    final locAddress = current?['delivery_address']?.toString() ?? 'Verified Customer Location';

    final result = await widget.riderCtrl.completeDeliveryWithProofAndOtp(
      enteredOtp: _otp,
      deliveryProofUrl: _uploadedPhotoUrl ?? '',
      latitude: _currentGpsPosition?.latitude ?? 0.0,
      longitude: _currentGpsPosition?.longitude ?? 0.0,
      capturedAtUtc: _capturedAtUtc ?? DateTime.now().toUtc().toIso8601String(),
      locationInfo: locAddress,
      accuracy: _currentGpsPosition?.accuracy ?? 0.0,
      isMocked: _currentGpsPosition?.isMocked ?? false,
    );

    if (!mounted) return;

    if (result['success'] == true) {
      widget.riderCtrl.uploadedDeliveryProofs.remove(current?['id']?.toString() ?? '');
      setState(() {
        _step = 2;
        _loading = false;
      });
      await Future.delayed(const Duration(milliseconds: 1000));
      widget.onSuccess();
    } else {
      setState(() {
        _error = true;
        _errorMessage = result['message']?.toString() ?? 'Incorrect OTP. Please try again.';
        _loading = false;
      });
      _shakeCtrl.forward(from: 0);
      for (final c in _ctrls) {
        c.clear();
      }
      if (mounted) _nodes[0].requestFocus();
    }
  }

  void _showExceptionDialog() {
    String selectedReason = 'Customer phone unreachable / switched off';
    final TextEditingController notesCtrl = TextEditingController();

    Get.dialog(
      AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.report_problem_rounded, color: AppColors.warning),
            SizedBox(width: 8),
            Text('Report Delivery Exception'.tr, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: StatefulBuilder(
          builder: (context, setDlgState) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'If the customer cannot be reached to provide the OTP, report an exception with your photo proof for Admin review.'.tr,
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: selectedReason,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Exception Reason'.tr,
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 'Customer phone unreachable / switched off',
                      child: Text('Phone unreachable / off'.tr, style: TextStyle(fontSize: 13)),
                    ),
                    DropdownMenuItem(
                      value: 'Customer not present at delivery address',
                      child: Text('Not at address'.tr, style: TextStyle(fontSize: 13)),
                    ),
                    DropdownMenuItem(
                      value: 'Customer refuses to provide OTP',
                      child: Text('Refused OTP'.tr, style: TextStyle(fontSize: 13)),
                    ),
                    DropdownMenuItem(
                      value: 'Doorstep emergency / recipient unavailable',
                      child: Text('Doorstep emergency'.tr, style: TextStyle(fontSize: 13)),
                    ),
                  ],
                  onChanged: (val) {
                    if (val != null) setDlgState(() => selectedReason = val);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: 'Additional notes (optional)'.tr,
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(),
            child: Text('Cancel'.tr),
          ),
          ElevatedButton(
            onPressed: () async {
              Get.back();
              if (_uploadedPhotoUrl == null || _uploadedPhotoUrl!.isEmpty) {
                Get.snackbar('Photo Proof Required'.tr, 'Please take and upload doorstep photo proof first.'.tr);
                return;
              }
              final res = await widget.riderCtrl.reportDeliveryException(
                reason: selectedReason,
                proofImageUrl: _uploadedPhotoUrl!,
                lat: _currentGpsPosition?.latitude ?? 0.0,
                lng: _currentGpsPosition?.longitude ?? 0.0,
                notes: notesCtrl.text.trim(),
              );
              if (res['success'] == true) {
                Get.snackbar(
                  'Exception Submitted'.tr,
                  'Admin notified for review. Order moved to review queue.'.tr,
                  backgroundColor: AppColors.primary,
                  colorText: Colors.white,
                  duration: const Duration(seconds: 4),
                );
                if (!mounted) return;
                Navigator.pop(context);
              } else {
                Get.snackbar('Submission Failed'.tr, res['message'] ?? 'Could not report exception.');
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.warning,
              foregroundColor: Colors.white,
            ),
            child: Text('Submit for Review'.tr),
          ),
        ],
      ),
    );
  }

  void _onDigitChanged(String val, int index) {
    if (val.length == 1 && index < 5) {
      _nodes[index + 1].requestFocus();
    } else if (val.isEmpty && index > 0) {
      _nodes[index - 1].requestFocus();
    }
    if (_otp.length == 6) _verifyOtp();
    setState(() { _error = false; });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(color: Colors.black12, borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(height: 18),

              if (_step == 2) ...[
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.check_circle_rounded, color: AppColors.success, size: 48),
                ),
                const SizedBox(height: 16),
                Text(
                  'Delivered Successfully! 🎉'.tr,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AppColors.textPrimary),
                ),
                const SizedBox(height: 6),
                Text(
                  'Delivery proof & customer OTP verified.'.tr,
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
                ),
                const SizedBox(height: 24),
              ] else if (_step == 0) ...[
                _buildProofCaptureStep(),
              ] else ...[
                _buildOtpStep(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProofCaptureStep() {
    final timeStr = _capturedAtLocal != null
        ? DateFormat('hh:mm:ss a, dd MMM yyyy').format(_capturedAtLocal!)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                'Delivery Verification'.tr,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.textPrimary),
              ),
              SizedBox(height: 4),
              Text(
                'Step 1 of 2: Live Photo & GPS Proof'.tr,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
            ]),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.primarySurface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text('Live Camera'.tr,
                  style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700, fontSize: 11)),
            ),
          ],
        ),
        const SizedBox(height: 20),

        if (_capturedImage == null) ...[
          GestureDetector(
            onTap: _takeDeliveryPhoto,
            child: Container(
              width: double.infinity,
              height: 200,
              decoration: BoxDecoration(
                color: AppColors.bgSection,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.primary.withValues(alpha: 0.3), width: 1.8),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: AppColors.primarySurface,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.photo_camera_rounded, color: AppColors.primary, size: 32),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Take Delivery Photo'.tr,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Live camera required • No gallery selection'.tr,
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          ),
        ] else ...[
          Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Image.memory(
                  _capturedBytes!,
                  width: double.infinity,
                  height: 220,
                  fit: BoxFit.cover,
                ),
              ),
              PositionedDirectional(
                top: 12,
                end: 12,
                child: ElevatedButton.icon(
                  onPressed: _takeDeliveryPhoto,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: Text('Retake Photo'.tr),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black.withValues(alpha: 0.7),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    elevation: 0,
                  ),
                ),
              ),
              PositionedDirectional(
                bottom: 12,
                start: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.check_circle_rounded, color: AppColors.success, size: 14),
                      const SizedBox(width: 6),
                      Text(timeStr ?? 'Captured',
                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],

        const SizedBox(height: 16),

        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _currentGpsPosition != null
                ? AppColors.success.withValues(alpha: 0.08)
                : (_locationError != null ? AppColors.error.withValues(alpha: 0.08) : AppColors.bgSection),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _currentGpsPosition != null
                  ? AppColors.success.withValues(alpha: 0.3)
                  : (_locationError != null ? AppColors.error.withValues(alpha: 0.3) : Colors.transparent),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: _currentGpsPosition != null
                      ? AppColors.success.withValues(alpha: 0.15)
                      : (_locationError != null ? AppColors.error.withValues(alpha: 0.15) : Colors.black12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _currentGpsPosition != null
                      ? Icons.gps_fixed_rounded
                      : (_locating ? Icons.hourglass_top_rounded : Icons.location_off_rounded),
                  color: _currentGpsPosition != null
                      ? AppColors.success
                      : (_locationError != null ? AppColors.error : AppColors.textSecondary),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _currentGpsPosition != null
                          ? 'Device GPS Verified'
                          : (_locating ? 'Acquiring GPS Location...' : 'GPS Status'),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: _currentGpsPosition != null
                            ? AppColors.success
                            : (_locationError != null ? AppColors.error : AppColors.textPrimary),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _currentGpsPosition != null
                          ? 'Lat: ${_currentGpsPosition!.latitude.toStringAsFixed(5)}, Lng: ${_currentGpsPosition!.longitude.toStringAsFixed(5)}'
                          : (_locationError ?? 'Location required for delivery validation.'),
                      style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (_currentGpsPosition == null && !_locating)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_locationError != null && _locationError!.toLowerCase().contains('settings'))
                      TextButton(
                        onPressed: () => Geolocator.openAppSettings(),
                        child: Text('Settings'.tr, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: AppColors.primary)),
                      ),
                    TextButton(
                      onPressed: _requestGpsLocation,
                      child: Text('Retry'.tr, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                    ),
                  ],
                ),
            ],
          ),
        ),

        if (_uploadError != null) ...[
          const SizedBox(height: 12),
          Text(_uploadError!,
              style: const TextStyle(color: AppColors.error, fontSize: 12, fontWeight: FontWeight.w600)),
        ],
        const SizedBox(height: 14),

        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.bgSection,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _checklistComplete
                  ? AppColors.success.withValues(alpha: 0.4)
                  : Colors.grey.shade300,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pre-Delivery Checklist'.tr,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: AppColors.primary,
                value: _checkItems,
                onChanged: (v) => setState(() => _checkItems = v ?? false),
                title: Text('All ordered items verified'.tr, style: TextStyle(fontSize: 12)),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: AppColors.primary,
                value: _checkPackaging,
                onChanged: (v) => setState(() => _checkPackaging = v ?? false),
                title: Text('Package sealed & undamaged'.tr, style: TextStyle(fontSize: 12)),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: AppColors.primary,
                value: _checkCodReady,
                onChanged: (v) => setState(() => _checkCodReady = v ?? false),
                title: Text('COD cash & customer OTP ready'.tr, style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: (_capturedImage != null && _checklistComplete && !_uploadingProof)
                ? _uploadProofAndProceed
                : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              disabledBackgroundColor: AppColors.primarySurface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              elevation: 0,
            ),
            child: _uploadingProof
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2)),
                      SizedBox(width: 12),
                      Text('Uploading Photo Proof...'.tr, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    ],
                  )
                : Text('Confirm Photo & Enter OTP'.tr,
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          ),
        ),
      ],
    );
  }

  Widget _buildOtpStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.success.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.success.withValues(alpha: 0.25)),
          ),
          child: Row(
            children: [
              if (_capturedBytes != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(_capturedBytes!, width: 36, height: 36, fit: BoxFit.cover),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Delivery Proof Uploaded ✓'.tr,
                        style: TextStyle(color: AppColors.success, fontWeight: FontWeight.w800, fontSize: 12)),
                    if (_currentGpsPosition != null)
                      Text(
                        'GPS: ${_currentGpsPosition!.latitude.toStringAsFixed(4)}, ${_currentGpsPosition!.longitude.toStringAsFixed(4)}',
                        style: const TextStyle(color: AppColors.textSecondary, fontSize: 11),
                      ),
                  ],
                ),
              ),
              // The uploaded proof is final (no "Change"): it is the record of
              // the delivery the customer and admin see.
              const Icon(Icons.lock_rounded, color: AppColors.success, size: 18),
            ],
          ),
        ),

        const SizedBox(height: 18),
        Container(
          width: 60,
          height: 60,
          decoration: BoxDecoration(color: AppColors.primarySurface, shape: BoxShape.circle),
          child: const Icon(Icons.lock_outline_rounded, color: AppColors.primary, size: 28),
        ),
        const SizedBox(height: 14),
        Text(
          'Customer Delivery OTP'.tr,
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.textPrimary),
        ),
        const SizedBox(height: 6),
        Text(
          'Ask the customer for the 6-digit OTP displayed on their order screen.'.tr,
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 24),

        AnimatedBuilder(
          animation: _shakeAnim,
          builder: (_, child) => Transform.translate(
            offset: Offset(_shakeAnim.value * 8 * (_shakeCtrl.value < 0.5 ? 1 : -1), 0),
            child: child,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(6, (i) => _otpBox(i)),
          ),
        ),

        if (_error) ...[
          const SizedBox(height: 12),
          Text(
            _errorMessage.isNotEmpty ? _errorMessage : 'Incorrect OTP. Please try again.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.error, fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ],

        const SizedBox(height: 26),

        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: _otp.length == 6 && !_loading ? _verifyOtp : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              disabledBackgroundColor: AppColors.primarySurface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              elevation: 0,
            ),
            child: _loading
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                  )
                : Text('Verify & Complete Delivery'.tr,
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          ),
        ),

        const SizedBox(height: 14),

        TextButton.icon(
          onPressed: (_resendCooldown > 0 || _loading)
              ? null
              : () async {
                  final res = await widget.riderCtrl.resendDeliveryOtp();
                  if (res['success'] == true) {
                    _startResendTimer();
                    Get.snackbar(
                      'OTP Resent'.tr,
                      res['message'] ?? 'New OTP sent to customer notification.',
                      backgroundColor: AppColors.primary,
                      colorText: Colors.white,
                    );
                  } else {
                    Get.snackbar(
                      'Resend Failed'.tr,
                      res['message'] ?? 'Could not resend OTP.',
                      backgroundColor: AppColors.error,
                      colorText: Colors.white,
                    );
                  }
                },
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: Text(
            _resendCooldown > 0 ? 'Resend OTP in ${_resendCooldown}s' : 'Resend OTP to Customer',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
        ),

        const SizedBox(height: 6),

        TextButton.icon(
          onPressed: _showExceptionDialog,
          icon: const Icon(Icons.report_problem_outlined, size: 16, color: AppColors.warning),
          label: Text(
            'Customer unreachable or no OTP? Report Exception'.tr,
            style: TextStyle(color: AppColors.warning, fontWeight: FontWeight.w700, fontSize: 12),
          ),
        ),
      ],
    );
  }

  Widget _otpBox(int index) {
    final filled = _ctrls[index].text.isNotEmpty;
    return SizedBox(
      width: 46,
      height: 56,
      child: TextField(
        controller: _ctrls[index],
        focusNode: _nodes[index],
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        maxLength: 1,
        style: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w900,
          color: _error ? AppColors.error : AppColors.textPrimary,
        ),
        decoration: InputDecoration(
          counterText: '',
          filled: true,
          fillColor: _error
              ? AppColors.error.withValues(alpha: 0.06)
              : filled
                  ? AppColors.primarySurface
                  : AppColors.bgSection,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: _error ? AppColors.error : AppColors.primary, width: 2),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(
              color: _error
                  ? AppColors.error.withValues(alpha: 0.4)
                  : filled
                      ? AppColors.primary.withValues(alpha: 0.4)
                      : Colors.transparent,
              width: 1.5,
            ),
          ),
        ),
        onChanged: (val) => _onDigitChanged(val, index),
      ),
    );
  }
}

