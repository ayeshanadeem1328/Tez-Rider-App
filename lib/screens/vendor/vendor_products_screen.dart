import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../services/category_service.dart';
import '../../services/user_lookup.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_network_image.dart';
import 'product_form_screen.dart';
import 'vendor_addons_screen.dart';
import '../../widgets/category_icon.dart';

class VendorProductsScreen extends StatefulWidget {
  const VendorProductsScreen({super.key});
  @override
  State<VendorProductsScreen> createState() => _VendorProductsScreenState();
}

class _VendorProductsScreenState extends State<VendorProductsScreen> {
  final _supabase = Supabase.instance.client;
  List<Map<String, dynamic>> _products = [];
  bool _loading = true;
  int? _vendorId;
  String? _error;
  List<ShopCategory> _cats = CategoryService.fallback;

  bool _selecting = false;
  final Set<dynamic> _selected = {};

  @override
  void initState() {
    super.initState();
    CategoryService.load().then((c) {
      if (mounted) setState(() => _cats = c);
    });
    _loadProducts();
  }

  Future<void> _loadProducts() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) throw 'You are not signed in.';
      final rec = await UserLookup.byEmail(user.email!, columns: 'id');
      if (rec == null) throw 'Your account record was not found.';
      _vendorId = rec['id'] as int?;

      List data;
      try {
        data = await _supabase
            .from('products')
            .select()
            .eq('vendor_id', _vendorId!)
            .or('is_deleted.is.null,is_deleted.eq.false')
            .order('created_at', ascending: false);
      } catch (_) {
        data = await _supabase
            .from('products')
            .select()
            .eq('vendor_id', _vendorId!)
            .order('created_at', ascending: false);
      }
      if (mounted) setState(() => _products = List<Map<String, dynamic>>.from(data));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String title, String msg, {bool error = false}) => Get.snackbar(title, msg,
      backgroundColor: error ? Colors.redAccent : AppColors.primary,
      colorText: Colors.white,
      snackPosition: SnackPosition.BOTTOM);

  Future<void> _toggleAvailability(Map<String, dynamic> p) async {
    final newVal = !(p['is_available'] ?? true);
    try {
      await _supabase.from('products').update({'is_available': newVal}).eq('id', p['id']);
    } catch (e) {
      _toast('Error', 'Could not update stock: $e', error: true);
    }
    _loadProducts();
  }

  Future<void> _softDelete(List<dynamic> ids) async {
    try {
      await _supabase
          .from('products')
          .update({'is_deleted': true, 'is_available': false}).inFilter('id', ids.cast<Object>());
      _toast('Removed', '${ids.length} item(s) removed from your menu.');
    } on PostgrestException catch (e) {
      _toast('Error', 'Could not remove: ${e.message}', error: true);
    } catch (e) {
      _toast('Error', 'Could not remove: $e', error: true);
    }
    _exitSelection();
    await _loadProducts();
  }

  Future<void> _bulkAvailability(bool available) async {
    try {
      await _supabase
          .from('products')
          .update({'is_available': available}).inFilter('id', _selected.toList().cast<Object>());
      _toast('Updated', '${_selected.length} item(s) marked ${available ? 'in stock' : 'out of stock'}.');
    } catch (e) {
      _toast('Error', 'Could not update: $e', error: true);
    }
    _exitSelection();
    await _loadProducts();
  }

  Future<void> _confirmDelete(List<dynamic> ids, String label) async {
    final ok = await Get.dialog<bool>(AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text('Remove from menu?'.tr, style: TextStyle(fontWeight: FontWeight.w800)),
      content: Text('$label will be hidden from customers. Past orders keep working.'),
      actions: [
        TextButton(onPressed: () => Get.back(result: false), child: Text('Cancel'.tr)),
        TextButton(
            onPressed: () => Get.back(result: true),
            child: Text('Remove'.tr, style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w700))),
      ],
    ));
    if (ok == true) await _softDelete(ids);
  }

  void _exitSelection() {
    if (mounted) {
      setState(() {
        _selecting = false;
        _selected.clear();
      });
    }
  }

  void _openForm({Map<String, dynamic>? existing}) async {
    await Get.to(() => ProductFormScreen(vendorId: _vendorId, existing: existing));
    _loadProducts();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgLight,
      appBar: AppBar(
        backgroundColor: AppColors.primaryDark,
        elevation: 0,
        leading: IconButton(
          icon: Icon(_selecting ? Icons.close_rounded : Icons.arrow_back_ios_new, color: Colors.white, size: 20),
          onPressed: _selecting ? _exitSelection : () => Navigator.pop(context),
        ),
        title: Text(_selecting ? '${_selected.length} selected' : 'My Products',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18)),
        actions: _selecting
            ? [
                IconButton(
                    tooltip: 'Mark in stock'.tr,
                    icon: const Icon(Icons.check_circle_outline, color: Colors.white),
                    onPressed: _selected.isEmpty ? null : () => _bulkAvailability(true)),
                IconButton(
                    tooltip: 'Mark out of stock'.tr,
                    icon: const Icon(Icons.remove_circle_outline, color: Colors.white),
                    onPressed: _selected.isEmpty ? null : () => _bulkAvailability(false)),
                IconButton(
                    tooltip: 'Remove'.tr,
                    icon: const Icon(Icons.delete_outline_rounded, color: Colors.white),
                    onPressed: _selected.isEmpty
                        ? null
                        : () => _confirmDelete(_selected.toList(), '${_selected.length} item(s)')),
              ]
            : [
                IconButton(
                    tooltip: 'Add-ons & suggestions'.tr,
                    icon: const Icon(Icons.add_circle_outline_rounded, color: Colors.white),
                    onPressed: () => Get.to(() => const VendorAddonsScreen())),
                IconButton(
                    tooltip: 'Select several'.tr,
                    icon: const Icon(Icons.checklist_rounded, color: Colors.white),
                    onPressed: () => setState(() => _selecting = true)),
                IconButton(icon: const Icon(Icons.refresh_rounded, color: Colors.white), onPressed: _loadProducts),
              ],
      ),
      floatingActionButton: _selecting
          ? null
          : FloatingActionButton.extended(
              backgroundColor: AppColors.primary,
              onPressed: () => _openForm(),
              icon: const Icon(Icons.add_rounded, color: Colors.white),
              label: Text('Add Product'.tr, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary, strokeWidth: 2))
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Could not load products: $_error', textAlign: TextAlign.center)))
              : _products.isEmpty
                  ? Center(
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text('📦', style: TextStyle(fontSize: 64)),
                      SizedBox(height: 16),
                      Text('No products yet'.tr, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.textPrimary)),
                      SizedBox(height: 8),
                      Text('Tap + to add your first product.'.tr, style: TextStyle(color: AppColors.textSecondary, fontSize: 14)),
                    ]))
                  : RefreshIndicator(
                      color: AppColors.primary,
                      onRefresh: _loadProducts,
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
                        itemCount: _products.length,
                        itemBuilder: (_, i) => _buildCard(_products[i]),
                      ),
                    ),
    );
  }

  Widget _buildCard(Map<String, dynamic> p) {
    final available = p['is_available'] ?? true;
    final imageUrl = p['image_url'] as String? ?? '';
    final isSel = _selected.contains(p['id']);

    return GestureDetector(
      onLongPress: () => setState(() {
        _selecting = true;
        _selected.add(p['id']);
      }),
      onTap: _selecting
          ? () => setState(() => isSel ? _selected.remove(p['id']) : _selected.add(p['id']))
          : null,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: isSel ? AppColors.primary : AppColors.cardBorder, width: isSel ? 2 : 1),
          boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.06), blurRadius: 12, offset: const Offset(0, 4))],
        ),
        child: Row(children: [
          if (_selecting)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 6),
              child: Icon(isSel ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, color: AppColors.primary),
            ),
          ClipRRect(
            borderRadius: _selecting ? BorderRadius.zero : const BorderRadius.horizontal(left: Radius.circular(16)),
            child: imageUrl.isNotEmpty
                ? AppNetworkImage(
                    imageUrl: imageUrl,
                    width: 80,
                    height: 80,
                    fit: BoxFit.cover,
                    placeholder: (_, _) => _imgPlaceholder(p['category']),
                    errorWidget: (_, _, _) => _imgPlaceholder(p['category']),
                  )
                : _imgPlaceholder(p['category']),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p['name'] ?? '',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: AppColors.textPrimary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 3),
                Text('PKR ${p['price']}', style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 3),
                Row(children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: AppColors.primarySurface, borderRadius: BorderRadius.circular(10)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      CategoryIcon(
                        category: p['category']?.toString(),
                        size: 14,
                        radius: 3,
                        fallback: Text(CategoryService.emojiOf(p['category']?.toString(), _cats),
                            style: const TextStyle(fontSize: 10)),
                      ),
                      const SizedBox(width: 4),
                      Text('${p['category'] ?? ''}',
                          style: const TextStyle(color: AppColors.primaryDark, fontSize: 10, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                  if (!available) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: Colors.redAccent.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                      child: Text('Out of stock'.tr, style: TextStyle(color: Colors.redAccent, fontSize: 10, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ]),
              ]),
            ),
          ),
          if (!_selecting)
            Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Switch(
                value: available,
                activeThumbColor: Colors.white,
                activeTrackColor: AppColors.primary,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: (_) => _toggleAvailability(p),
              ),
              Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  icon: const Icon(Icons.edit_outlined, size: 18, color: AppColors.primary),
                  onPressed: () => _openForm(existing: p),
                ),
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
                  onPressed: () => _confirmDelete([p['id']], '"${p['name']}"'),
                ),
              ]),
            ]),
          const SizedBox(width: 4),
        ]),
      ),
    );
  }

  Widget _imgPlaceholder(String? cat) {
    return Container(
      width: 80,
      height: 80,
      color: AppColors.primarySurface,
      child: Center(
        child: CategoryIcon(
          category: cat,
          size: 80,
          radius: 0,
          fallback: Text(CategoryService.emojiOf(cat, _cats), style: const TextStyle(fontSize: 28)),
        ),
      ),
    );
  }
}
