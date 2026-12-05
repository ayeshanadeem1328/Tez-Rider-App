import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../core/dynamic_translator.dart';
import '../models/addon_model.dart';
import 'addon_image.dart';

/// Add-ons as a "Customize" list: one section per vendor group with a
/// Required / Optional badge, one row per option with its price and a radio
/// (pick one) or checkbox (pick several). Drinks, raita and white sauce show
/// a picture.
///
/// Uses the same callbacks as [AddonPicker], so cart and product page logic
/// (limits, prices, saved add-ons) is unchanged.
class AddonChoiceList extends StatelessWidget {
  final List<AddonGroup> groups;
  final int Function(String optionId) qtyOf;
  /// Set a new quantity; return false if not allowed (e.g. group max reached).
  final bool Function(AddonGroup group, AddonOption option, int qty) onSetQty;
  final Color green;
  final Color textColor;
  /// Options shown before "Show more" (long drink lists stay tidy).
  final int collapsedCount;

  const AddonChoiceList({
    super.key,
    required this.groups,
    required this.qtyOf,
    required this.onSetQty,
    this.green = const Color(0xFF1B5E20),
    this.textColor = const Color(0xFF1A1340),
    this.collapsedCount = 5,
  });

  @override
  Widget build(BuildContext context) {
    final visible = groups.where((g) => g.options.isNotEmpty).toList();
    if (visible.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < visible.length; i++) ...[
          if (i > 0) const SizedBox(height: 14),
          _AddonGroupSection(
            group: visible[i],
            qtyOf: qtyOf,
            onSetQty: onSetQty,
            green: green,
            textColor: textColor,
            collapsedCount: collapsedCount,
          ),
        ],
      ],
    );
  }
}

class _AddonGroupSection extends StatefulWidget {
  final AddonGroup group;
  final int Function(String optionId) qtyOf;
  final bool Function(AddonGroup group, AddonOption option, int qty) onSetQty;
  final Color green;
  final Color textColor;
  final int collapsedCount;

  const _AddonGroupSection({
    required this.group,
    required this.qtyOf,
    required this.onSetQty,
    required this.green,
    required this.textColor,
    required this.collapsedCount,
  });

  @override
  State<_AddonGroupSection> createState() => _AddonGroupSectionState();
}

class _AddonGroupSectionState extends State<_AddonGroupSection> {
  bool _expanded = false;

  AddonGroup get _g => widget.group;

  /// One choice only → radio buttons; otherwise checkboxes.
  bool get _single => _g.maxSelections == 1;

  Color get _sub => widget.textColor.withValues(alpha: 0.6);

  String get _hint {
    if (_single) return 'Select one'.tr;
    if (_g.isRequired && _g.minSelections > 0 && _g.minSelections == _g.maxSelections) {
      return '${'Select'.tr} ${_g.minSelections}';
    }
    if (_g.maxSelections > 1) return '${'Select up to'.tr} ${_g.maxSelections}';
    return '';
  }

  void _tap(AddonOption o) {
    if (!o.isAvailable) return;
    HapticFeedback.selectionClick();
    final picked = widget.qtyOf(o.id) > 0;
    if (_single) {
      if (picked) {
        // A required single choice stays chosen; an optional one can be cleared.
        if (!_g.isRequired) widget.onSetQty(_g, o, 0);
        return;
      }
      // Switch: clear the previous choice in this group first.
      for (final other in _g.options) {
        if (other.id != o.id && widget.qtyOf(other.id) > 0) {
          widget.onSetQty(_g, other, 0);
        }
      }
      widget.onSetQty(_g, o, 1);
    } else {
      widget.onSetQty(_g, o, picked ? 0 : 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = _g.options;
    // Keep chosen options visible even when the list is collapsed.
    final limit = widget.collapsedCount;
    final hiddenChosen = options.skip(limit).any((o) => widget.qtyOf(o.id) > 0);
    final showAll = _expanded || hiddenChosen || options.length <= limit + 1;
    final shown = showAll ? options : options.take(limit).toList();
    final hint = _hint;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      decoration: BoxDecoration(
        color: widget.textColor.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: widget.textColor.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_g.name.trd,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: widget.textColor)),
                  if (hint.isNotEmpty || _g.description.trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      hint.isNotEmpty ? hint : _g.description.trd,
                      style: TextStyle(fontSize: 11.5, color: _sub),
                    ),
                  ],
                ]),
              ),
              const SizedBox(width: 8),
              _badge(),
            ],
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) Divider(height: 1, color: widget.textColor.withValues(alpha: 0.07)),
            _row(shown[i]),
          ],
          if (!showAll)
            TextButton.icon(
              onPressed: () => setState(() => _expanded = true),
              icon: Icon(Icons.keyboard_arrow_down_rounded, color: widget.green),
              label: Text('${'Show more'.tr} (${options.length - limit})',
                  style: TextStyle(color: widget.green, fontWeight: FontWeight.w700)),
            )
          else if (_expanded && !hiddenChosen && options.length > limit + 1)
            TextButton.icon(
              onPressed: () => setState(() => _expanded = false),
              icon: Icon(Icons.keyboard_arrow_up_rounded, color: widget.green),
              label: Text('Show less'.tr, style: TextStyle(color: widget.green, fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }

  Widget _badge() {
    final required = _g.isRequired;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: required ? widget.green : widget.textColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        required ? 'Required'.tr : 'Optional'.tr,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: required ? Colors.white : _sub,
        ),
      ),
    );
  }

  Widget _row(AddonOption o) {
    final picked = widget.qtyOf(o.id) > 0;
    final available = o.isAvailable;
    // Pictures for drinks and for add-ons with a bundled photo (raita,
    // white sauce). Other sides stay text-only.
    final showImage = AddonArt.isDrink(o.name, _g.name) || AddonImage.assetFor(o.name) != null;
    final price = o.price <= 0 ? 'Free'.tr : '+ Rs. ${o.price.toStringAsFixed(0)}';

    return Semantics(
      button: true,
      selected: picked,
      enabled: available,
      label: '${o.name.trd}, $price',
      child: InkWell(
        onTap: available ? () => _tap(o) : null,
        borderRadius: BorderRadius.circular(10),
        child: Opacity(
          opacity: available ? 1 : 0.45,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(children: [
              if (showImage) ...[
                SizedBox(
                  width: 40,
                  height: 44,
                  child: AddonImage(
                    name: o.name,
                    groupName: _g.name,
                    imageUrl: o.imageUrl,
                    width: 40,
                    height: 44,
                    radius: 10,
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(
                  o.name.trd,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: picked ? FontWeight.w800 : FontWeight.w600,
                    color: widget.textColor,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                available ? price : 'Unavailable'.tr,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _sub),
              ),
              const SizedBox(width: 6),
              _single
                  ? Icon(
                      picked ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                      color: picked ? widget.green : _sub,
                      size: 22,
                    )
                  : Icon(
                      picked ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                      color: picked ? widget.green : _sub,
                      size: 22,
                    ),
            ]),
          ),
        ),
      ),
    );
  }
}
