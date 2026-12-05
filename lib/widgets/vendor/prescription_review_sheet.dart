import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../models/prescription_model.dart';
import '../../services/order_workflow_service.dart';
import '../../services/prescription_service.dart';
import '../../theme/app_theme.dart';

/// Pharmacy review of the prescription attached to one store order.
/// Approving turns the order into a normal pending order the vendor can
/// accept; rejecting closes it as `prescription_rejected`. The vendor order
/// stream refreshes the dashboard after either action.
class PrescriptionReviewSheet extends StatefulWidget {
  final dynamic vendorOrderId;
  final dynamic vendorUserId;
  /// Master order id; lets the vendor reject when no prescription is attached.
  final dynamic orderId;

  const PrescriptionReviewSheet(
      {super.key, required this.vendorOrderId, required this.vendorUserId, this.orderId});

  static Future<void> show(dynamic vendorOrderId, dynamic vendorUserId, {dynamic orderId}) => Get.bottomSheet(
        PrescriptionReviewSheet(vendorOrderId: vendorOrderId, vendorUserId: vendorUserId, orderId: orderId),
        isScrollControlled: true,
        backgroundColor: Get.theme.colorScheme.surface,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      );

  @override
  State<PrescriptionReviewSheet> createState() => _PrescriptionReviewSheetState();
}

class _PrescriptionReviewSheetState extends State<PrescriptionReviewSheet> {
  final _notes = TextEditingController();
  PrescriptionModel? _rx;
  String? _url;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rx = await PrescriptionService.forVendorOrder(widget.vendorOrderId);
    final url = rx == null ? null : await PrescriptionService.viewUrl(rx.prescriptionImageUrl);
    if (!mounted) return;
    setState(() {
      _rx = rx;
      _url = url;
      _loading = false;
    });
  }

  Future<void> _decide(bool approve) async {
    final rx = _rx;
    if (rx == null) return;
    final note = _notes.text.trim();
    if (!approve && note.isEmpty) {
      Get.snackbar('Reason required'.tr, 'Tell the customer why the prescription was rejected.'.tr,
          snackPosition: SnackPosition.BOTTOM);
      return;
    }
    setState(() => _busy = true);
    final ok = approve
        ? await PrescriptionService.approve(rx, notes: note.isEmpty ? null : note)
        : await PrescriptionService.reject(rx, reason: note);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      Get.back();
      Get.snackbar(
        approve ? 'Prescription approved'.tr : 'Prescription rejected'.tr,
        approve ? 'You can now accept the order.'.tr : 'The customer has been notified.'.tr,
        snackPosition: SnackPosition.BOTTOM,
      );
    } else {
      Get.snackbar('Action not completed'.tr, 'Please check your connection and try again.'.tr,
          snackPosition: SnackPosition.BOTTOM);
    }
  }

  Future<void> _rejectWithoutRx() async {
    setState(() => _busy = true);
    final res = await OrderWorkflowService.vendorUpdate(widget.orderId, 'reject',
        reason: 'A prescription is required for this medicine. Please order again and attach a clear photo of it.');
    if (!mounted) return;
    setState(() => _busy = false);
    if (res.success) Get.back();
    Get.snackbar(res.success ? 'Order rejected'.tr : 'Action not completed'.tr, res.message,
        snackPosition: SnackPosition.BOTTOM);
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: h * 0.9),
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Prescription review'.tr, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_rx == null) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text('No prescription was attached to this order, so it cannot be accepted. '
                          'Reject it so the customer can order again with a prescription.'
                      .tr),
                ),
                if (widget.orderId != null)
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: _busy ? null : _rejectWithoutRx,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.error,
                        side: const BorderSide(color: AppColors.error),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: Text(_busy ? 'Please wait…'.tr : 'Reject order'.tr),
                    ),
                  ),
              ]
              else ...[
                if (_rx!.prescriptionImageUrl.trim().isEmpty)
                  // No photo: the customer ticked the responsibility declaration.
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        const Icon(Icons.assignment_turned_in_outlined, color: AppColors.warning),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text('No prescription photo'.tr,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                        ),
                      ]),
                      const SizedBox(height: 8),
                      Text(
                        'The customer did not attach a photo. They declared that they are ordering this medicine '
                                'on their own responsibility and that the medicine and quantity are suitable for them.'
                            .tr,
                        style: const TextStyle(height: 1.4),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Approve only if it is safe and legal to sell without a prescription; otherwise reject and tell the customer why.'
                            .tr,
                        style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.4),
                      ),
                    ]),
                  )
                else ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: _url == null
                      ? Container(
                          height: 200,
                          color: Colors.black12,
                          alignment: Alignment.center,
                          child: Text('Prescription image could not be loaded'.tr),
                        )
                      : InteractiveViewer(
                          maxScale: 5,
                          child: Image.network(
                            _url!,
                            height: h * 0.45,
                            width: double.infinity,
                            fit: BoxFit.contain,
                            loadingBuilder: (c, child, p) => p == null
                                ? child
                                : SizedBox(
                                    height: h * 0.45, child: const Center(child: CircularProgressIndicator())),
                            errorBuilder: (_, __, ___) => SizedBox(
                                height: 200, child: Center(child: Text('Prescription image could not be loaded'.tr))),
                          ),
                        ),
                ),
                const SizedBox(height: 6),
                Text('Pinch to zoom.'.tr, style: TextStyle(fontSize: 12, color: AppColors.textHint)),
                ],
                const SizedBox(height: 14),
                TextField(
                  controller: _notes,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: 'Note to customer (required when rejecting)'.tr,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _busy ? null : () => _decide(false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.error,
                        side: const BorderSide(color: AppColors.error),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: Text('Reject'.tr),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: _busy ? null : () => _decide(true),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: Text(_busy
                          ? 'Please wait…'.tr
                          : (_rx!.prescriptionImageUrl.trim().isEmpty ? 'Approve order'.tr : 'Approve prescription'.tr)),
                    ),
                  ),
                ]),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
