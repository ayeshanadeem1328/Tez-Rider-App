import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../core/dynamic_translator.dart';
import '../models/addon_model.dart';
import 'addon_image.dart';

/// One size/version of an add-on, e.g. "Coca-Cola" in "1.5 Litre".
class AddonVariant {
  final AddonGroup group;
  final AddonOption option;
  /// "Regular", "500ml", "1.5 Litre", "Small (500ml)"... empty when none.
  final String sizeLabel;
  const AddonVariant(this.group, this.option, this.sizeLabel);
}

/// One tile in the picker: an add-on and all its sizes across groups.
class AddonItem {
  final String name;
  final List<AddonVariant> variants;
  AddonItem(this.name, this.variants);

  String? get imageUrl => variants
      .map((v) => v.option.imageUrl?.trim() ?? '')
      .firstWhere((u) => u.isNotEmpty, orElse: () => '');
  double get minPrice => variants.map((v) => v.option.price).reduce((a, b) => a < b ? a : b);
  bool get hasSizes => variants.length > 1 || variants.first.sizeLabel.isNotEmpty;
}

final _sizeRe = RegExp(
  r'^(.*?)\s+(regular|small\s*\(.*\)|large\s*\(.*\)|medium\s*\(.*\)|small|medium|large|'
  r'\(?\d+(?:\.\d+)?\s*(?:ml|l|ltr|litre|liter|litres|liters)\)?)$',
  caseSensitive: false,
);

/// "Coca-Cola 1.5 Litre" -> ("Coca-Cola", "1.5 Litre"); "Fresh Lime" -> ("Fresh Lime", "").
(String, String) splitAddonName(String name) {
  final m = _sizeRe.firstMatch(name.trim());
  if (m == null || (m.group(1) ?? '').trim().isEmpty) return (name.trim(), '');
  var size = m.group(2)!.trim();
  if (size.startsWith('(') && size.endsWith(')')) size = size.substring(1, size.length - 1);
  return (m.group(1)!.trim(), size[0].toUpperCase() + size.substring(1));
}

/// Groups options by product across groups (all Coca-Cola sizes -> one tile),
/// keeping the vendor's group and option order.
List<AddonItem> buildAddonItems(List<AddonGroup> groups) {
  final byName = <String, AddonItem>{};
  for (final g in groups) {
    for (final o in g.options) {
      final (base, size) = splitAddonName(o.name);
      final key = base.toLowerCase();
      byName.putIfAbsent(key, () => AddonItem(base, [])).variants.add(AddonVariant(g, o, size));
    }
  }
  return byName.values.toList();
}

/// Rough bottle height for a size, so 1.5L draws bigger than Regular.
double _fillFor(String size) {
  final s = size.toLowerCase();
  final m = RegExp(r'(\d+(?:\.\d+)?)\s*(ml|l)').firstMatch(s.replaceAll('litre', 'l').replaceAll('liter', 'l'));
  if (m != null) {
    var v = double.parse(m.group(1)!);
    if (m.group(2) == 'ml') v = v / 1000;
    return (0.58 + v * 0.27).clamp(0.58, 0.98);
  }
  if (s.contains('regular') || s.contains('small')) return 0.6;
  if (s.contains('large')) return 0.95;
  return 0.86;
}

/// Row of add-on pictures with a "+" badge (count when chosen). Tapping a
/// product with sizes opens a sheet to pick size and quantity.
class AddonPicker extends StatelessWidget {
  final List<AddonGroup> groups;
  final int Function(String optionId) qtyOf;
  /// Set a new quantity; return false if not allowed (e.g. group max reached).
  final bool Function(AddonGroup group, AddonOption option, int qty) onSetQty;
  final Color green;
  final Color textColor;
  final double tile;

  const AddonPicker({
    super.key,
    required this.groups,
    required this.qtyOf,
    required this.onSetQty,
    this.green = const Color(0xFF1B5E20),
    this.textColor = const Color(0xFF1A1340),
    this.tile = 74,
  });

  int _itemQty(AddonItem item) => item.variants.fold(0, (s, v) => s + qtyOf(v.option.id));

  @override
  Widget build(BuildContext context) {
    final items = buildAddonItems(groups);
    if (items.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: tile + 54,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(right: 8),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (ctx, i) => _tile(ctx, items[i]),
      ),
    );
  }

  Widget _tile(BuildContext context, AddonItem item) {
    final qty = _itemQty(item);
    final available = item.variants.any((v) => v.option.isAvailable);
    final first = item.variants.first;
    return GestureDetector(
      onTap: () {
        if (!available) return;
        HapticFeedback.selectionClick();
        if (!item.hasSizes && qty == 0) {
          onSetQty(first.group, first.option, 1);
        } else {
          _openSheet(context, item);
        }
      },
      child: SizedBox(
        width: tile + 10,
        child: Column(children: [
          Stack(clipBehavior: Clip.none, children: [
            Container(
              width: tile,
              height: tile,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: qty > 0 ? green : Colors.grey.shade200, width: qty > 0 ? 2 : 1),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 8, offset: const Offset(0, 3))],
              ),
              child: Opacity(
                opacity: available ? 1 : 0.4,
                child: AddonImage(
                  name: item.name,
                  groupName: first.group.name,
                  imageUrl: item.imageUrl,
                  width: tile,
                  height: tile,
                  radius: 16,
                ),
              ),
            ),
            Positioned(
              right: -4,
              bottom: -4,
              child: Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: available ? green : Colors.grey,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: qty > 0
                    ? Text('$qty', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800))
                    : const Icon(Icons.add_rounded, color: Colors.white, size: 15),
              ),
            ),
          ]),
          const SizedBox(height: 7),
          Text(item.name.trd,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: textColor)),
          Text(
            available
                ? '${item.hasSizes && item.variants.length > 1 ? '${'from'.tr} ' : ''}PKR ${item.minPrice.toStringAsFixed(0)}'
                : 'Unavailable'.tr,
            maxLines: 1,
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: available ? green : Colors.grey),
          ),
        ]),
      ),
    );
  }

  void _openSheet(BuildContext context, AddonItem item) {
    Get.bottomSheet(
      StatefulBuilder(builder: (ctx, setSheet) {
        final total = item.variants.fold<double>(0, (s, v) => s + v.option.price * qtyOf(v.option.id));
        final count = _itemQty(item);
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(4)),
                ),
              ),
              Row(children: [
                AddonImage(
                  name: item.name,
                  groupName: item.variants.first.group.name,
                  imageUrl: item.imageUrl,
                  width: 76,
                  height: 76,
                  radius: 18,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(item.name.trd,
                        style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: textColor)),
                    const SizedBox(height: 3),
                    Text(
                      item.variants.length > 1 ? 'Choose size & quantity'.tr : 'Choose quantity'.tr,
                      style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
                    ),
                  ]),
                ),
              ]),
              const SizedBox(height: 14),
              const Divider(height: 1),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.45),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final v in item.variants) _variantRow(v, () => setSheet(() {})),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: () => Get.back(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: green,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 50),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: Text(
                    count > 0 ? '${'Done'.tr} · $count ${'added'.tr} · PKR ${total.toStringAsFixed(0)}' : 'Done'.tr,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ]),
          ),
        );
      }),
      isScrollControlled: true,
    );
  }

  Widget _variantRow(AddonVariant v, VoidCallback refresh) {
    final qty = qtyOf(v.option.id);
    final label = v.sizeLabel.isNotEmpty ? v.sizeLabel : v.option.name;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        SizedBox(
          width: 46,
          height: 52,
          child: AddonImage(
            name: v.option.name,
            groupName: v.group.name,
            imageUrl: v.option.imageUrl,
            width: 46,
            height: 52,
            radius: 12,
            fill: _fillFor(v.sizeLabel),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label.trd, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: textColor)),
            const SizedBox(height: 2),
            Text('PKR ${v.option.price.toStringAsFixed(0)}',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: green)),
          ]),
        ),
        if (!v.option.isAvailable)
          Text('Unavailable'.tr, style: const TextStyle(fontSize: 12, color: Colors.grey))
        else if (qty == 0)
          OutlinedButton(
            onPressed: () {
              HapticFeedback.selectionClick();
              if (onSetQty(v.group, v.option, 1)) refresh();
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: green,
              side: BorderSide(color: green, width: 1.4),
              minimumSize: const Size(76, 34),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Text('Add'.tr, style: const TextStyle(fontWeight: FontWeight.w800)),
          )
        else
          Container(
            height: 34,
            decoration: BoxDecoration(color: green, borderRadius: BorderRadius.circular(10)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  if (onSetQty(v.group, v.option, qty - 1)) refresh();
                },
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: Icon(Icons.remove_rounded, size: 17, color: Colors.white),
                ),
              ),
              Text('$qty', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
              InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  if (onSetQty(v.group, v.option, qty + 1)) refresh();
                },
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: Icon(Icons.add_rounded, size: 17, color: Colors.white),
                ),
              ),
            ]),
          ),
      ]),
    );
  }
}
