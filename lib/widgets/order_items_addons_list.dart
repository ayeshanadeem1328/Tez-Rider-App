import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/dynamic_translator.dart';

class OrderItemsAddonsList extends StatefulWidget {
  final dynamic orderId;
  final double maxHeight;
  const OrderItemsAddonsList({
    super.key,
    required this.orderId,
    this.maxHeight = 150,
  });

  @override
  State<OrderItemsAddonsList> createState() => _OrderItemsAddonsListState();
}

class _OrderItemsAddonsListState extends State<OrderItemsAddonsList> {
  static const _green = Color(0xFF1B5E20);

  final _supabase = Supabase.instance.client;
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant OrderItemsAddonsList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orderId != widget.orderId) {
      setState(() => _loading = true);
      _load();
    }
  }

  Future<void> _load() async {
    final id = int.tryParse(widget.orderId?.toString() ?? '');
    if (id == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final res = await _supabase
          .rpc('get_order_items_with_addons', params: {'p_order_id': id});
      final list = (res is List) ? res : const [];
      if (!mounted) return;
      setState(() {
        _items = list
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 6),
        child: SizedBox(
          height: 14,
          width: 14,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_items.isEmpty) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: widget.maxHeight),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _green.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Package check'.tr,
              style: TextStyle(
                color: _green,
                fontWeight: FontWeight.w800,
                fontSize: 11,
              ),
            ),
            const SizedBox(height: 4),
            for (final it in _items) ..._itemRows(it),
          ],
        ),
      ),
    );
  }

  List<Widget> _itemRows(Map<String, dynamic> it) {
    final qty = it['quantity'] ?? 1;
    final name = it['product_name'] ?? 'Item';
    final addons = (it['selected_addons'] is List)
        ? (it['selected_addons'] as List).whereType<Map>().toList()
        : <Map>[];

    return [
      Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Text(
          '${qty}x ${name.toString().trd}',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
        ),
      ),
      for (final a in addons)
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 14, top: 1),
          child: Text(
            '+ ${(a['name'] ?? 'Extra').toString().trd} x${a['qty'] ?? 1}',
            style: const TextStyle(
              fontSize: 11,
              color: _green,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
    ];
  }
}