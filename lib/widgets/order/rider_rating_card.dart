import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/order_presentation.dart';
import '../../services/order_workflow_service.dart';
import '../../theme/app_theme.dart';
import '../app_network_image.dart';

class RiderRatingCard extends StatefulWidget {
  final dynamic orderId;
  final String riderName;
  final String? riderPhoto;

  final Map<String, dynamic>? initialReview;
  final VoidCallback? onRated;
  final VoidCallback? onCancel;
  final Color cardColor;
  final Color textColor;
  final Color subTextColor;
  final bool flat;

  /// Optional: load / submit the rating for something other than a store
  /// order (e.g. a personal errand). Defaults to the order rating RPCs.
  final Future<WorkflowResult> Function()? loadRating;
  final Future<WorkflowResult> Function(int rating, String comment)? submitRating;

  /// Line under the rider's name; defaults to "Delivered your order".
  final String? subtitle;

  const RiderRatingCard({
    super.key,
    required this.orderId,
    required this.riderName,
    this.riderPhoto,
    this.initialReview,
    this.onRated,
    this.onCancel,
    this.cardColor = Colors.white,
    this.textColor = const Color(0xFF1A1340),
    this.subTextColor = const Color(0xFF6B6B8A),
    this.flat = false,
    this.loadRating,
    this.submitRating,
    this.subtitle,
  });

  @override
  State<RiderRatingCard> createState() => _RiderRatingCardState();
}

class _RiderRatingCardState extends State<RiderRatingCard> {
  static const _star = Color(0xFFF59E0B);

  final _comment = TextEditingController();
  bool _loading = true;
  bool _submitting = false;
  bool _canRate = false;
  bool _justRated = false;
  String? _error;
  int _selected = 0;
  int? _savedRating;
  String? _savedComment;

  @override
  void initState() {
    super.initState();
    final r = widget.initialReview;
    if (r != null && r['rating'] != null) {
      _savedRating = (r['rating'] as num).toInt();
      _savedComment = r['comment']?.toString();
      _loading = false;
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final res = widget.loadRating != null
        ? await widget.loadRating!()
        : await OrderWorkflowService.riderRating(widget.orderId);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (!res.success) {
        _error = res.message;
        return;
      }
      _canRate = res.data['can_rate'] == true;
      if (res.data['rated'] == true) {
        _savedRating = (res.data['rating'] as num?)?.toInt();
        _savedComment = res.data['comment']?.toString();
      }
    });
  }

  Future<void> _submit() async {
    if (_selected < 1 || _submitting) return;
    setState(() => _submitting = true);
    final res = widget.submitRating != null
        ? await widget.submitRating!(_selected, _comment.text)
        : await OrderWorkflowService.submitRiderRating(widget.orderId, _selected, comment: _comment.text);
    if (!mounted) return;
    if (res.success || res.data['already_rated'] == true) {
      setState(() {
        _submitting = false;
        _justRated = res.success;
        _savedRating = res.success ? _selected : _savedRating;
        _savedComment = res.success ? (res.data['comment']?.toString()) : _savedComment;
        _canRate = false;
      });
      if (!res.success) {
        _load();
      }
      widget.onRated?.call();
    } else {
      setState(() => _submitting = false);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(res.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return _shell(const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))),
      ));
    }
    if (_savedRating != null) return _shell(_savedView());
    if (_canRate) return _shell(_form());
    if (_error != null && widget.onCancel != null) {
      return _shell(Padding(
        padding: const EdgeInsets.all(8),
        child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: widget.subTextColor)),
      ));
    }
    return const SizedBox.shrink();
  }

  Widget _shell(Widget child) => widget.flat
      ? child
      : Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: widget.cardColor,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 14, offset: const Offset(0, 5))],
          ),
          child: child,
        );

  Widget _avatar(double size) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.primary.withValues(alpha: 0.25), width: 3),
        ),
        clipBehavior: Clip.antiAlias,
        child: (widget.riderPhoto ?? '').isNotEmpty
            ? AppNetworkImage(imageUrl: widget.riderPhoto!, width: size, height: size, fit: BoxFit.cover)
            : Container(
                color: AppColors.primarySurface,
                child: Icon(Icons.person_rounded, color: AppColors.primary, size: size * 0.55),
              ),
      );

  Widget _stars({required int value, ValueChanged<int>? onTap, double size = 38}) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 1; i <= 5; i++)
            Semantics(
              button: onTap != null,
              selected: i <= value,
              label: OrderPresentation.ratingLabel(i),
              child: InkResponse(
                onTap: onTap == null ? null : () => onTap(i),
                radius: size * 0.7,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                  child: AnimatedScale(
                    scale: i <= value ? 1.0 : 0.88,
                    duration: const Duration(milliseconds: 160),
                    child: Icon(
                      i <= value ? Icons.star_rounded : Icons.star_outline_rounded,
                      size: size,
                      color: i <= value ? _star : widget.subTextColor.withValues(alpha: 0.5),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );

  Widget _form() {
    final first = widget.riderName.trim().split(RegExp(r'\s+')).first;
    return Column(
      children: [
        Text('Rate Your Rider'.tr,
            style: TextStyle(color: widget.textColor, fontWeight: FontWeight.w800, fontSize: 15)),
        const SizedBox(height: 14),
        _avatar(78),
        const SizedBox(height: 10),
        Text(widget.riderName, style: TextStyle(color: widget.textColor, fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 2),
        Text(widget.subtitle ?? 'Delivered your order'.tr, style: TextStyle(color: widget.subTextColor, fontSize: 12.5)),
        const SizedBox(height: 14),
        Text('How was your delivery experience with $first?',
            textAlign: TextAlign.center,
            style: TextStyle(color: widget.textColor, fontWeight: FontWeight.w700, fontSize: 16, height: 1.3)),
        const SizedBox(height: 12),
        Text('Your overall rating'.tr, style: TextStyle(color: widget.subTextColor, fontSize: 12)),
        const SizedBox(height: 4),
        _stars(value: _selected, onTap: (v) => setState(() => _selected = v)),
        SizedBox(
          height: 20,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: Text(
              OrderPresentation.ratingLabel(_selected),
              key: ValueKey(_selected),
              style: const TextStyle(color: _star, fontWeight: FontWeight.w800, fontSize: 13),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text('Add a detailed review (optional)'.tr,
              style: TextStyle(color: widget.textColor, fontWeight: FontWeight.w700, fontSize: 13)),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _comment,
          maxLines: 3,
          maxLength: 500,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(color: widget.textColor),
          decoration: InputDecoration(
            hintText: 'Tell us about the delivery…'.tr,
            hintStyle: TextStyle(color: widget.subTextColor),
            filled: true,
            fillColor: widget.subTextColor.withValues(alpha: 0.08),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          ),
        ),
        const SizedBox(height: 6),
        Row(children: [
          if (widget.onCancel != null) ...[
            Expanded(
              child: SizedBox(
                height: 48,
                child: TextButton(
                  onPressed: _submitting ? null : widget.onCancel,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    backgroundColor: AppColors.primarySurface,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: Text('Later'.tr, style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: SizedBox(
              height: 48,
              child: ElevatedButton(
                onPressed: _selected < 1 || _submitting ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: _submitting
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : Text('Submit Rating'.tr, style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ),
        ]),
      ],
    );
  }

  Widget _savedView() {
    final r = _savedRating!;
    return Column(
      children: [
        if (_justRated) ...[
          const Icon(Icons.favorite_rounded, color: AppColors.primary, size: 30),
          const SizedBox(height: 6),
          Text('Thank you for your feedback!'.tr,
              style: TextStyle(color: widget.textColor, fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 12),
        ],
        Row(children: [
          _avatar(52),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Your rating for ${widget.riderName}',
                  style: TextStyle(color: widget.textColor, fontWeight: FontWeight.w800, fontSize: 14)),
              const SizedBox(height: 2),
              Text(OrderPresentation.ratingLabel(r),
                  style: const TextStyle(color: _star, fontWeight: FontWeight.w700, fontSize: 12.5)),
            ]),
          ),
        ]),
        const SizedBox(height: 8),
        _stars(value: r, size: 30),
        if ((_savedComment ?? '').trim().isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: widget.subTextColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text('“${_savedComment!.trim()}”',
                style: TextStyle(color: widget.textColor, fontStyle: FontStyle.italic, fontSize: 13)),
          ),
        ],
      ],
    );
  }
}
