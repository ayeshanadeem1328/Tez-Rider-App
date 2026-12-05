import 'complementary_matcher.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/addon_model.dart';
import '../models/product_model.dart';

class AddonService {
  final SupabaseClient _supabase = Supabase.instance.client;

  Future<List<AddonGroup>> getAddonGroupsForProduct(String productId, {String? vendorId, String? category}) async {
    try {
      final pid = int.tryParse(productId);
      if (pid != null) {
        final mappings = await _supabase
            .from('product_addon_groups')
            .select('group_id, priority')
            .eq('product_id', pid)
            .order('priority', ascending: true);

        if (mappings.isNotEmpty) {
          final groupIds = mappings.map((m) => m['group_id']).toList();
          final groupsData = await _supabase
              .from('addon_groups')
              .select()
              .inFilter('id', groupIds)
              .eq('is_active', true);

          final optionsData = await _supabase
              .from('addon_options')
              .select()
              .inFilter('group_id', groupIds)
              .eq('is_available', true);

          final optionsList = List<Map<String, dynamic>>.from(optionsData)
              .map((o) => AddonOption.fromJson(o))
              .toList();

          // Keep the vendor's order (product_addon_groups.priority).
          final order = <String, int>{};
          for (var i = 0; i < mappings.length; i++) {
            order.putIfAbsent(mappings[i]['group_id'].toString(), () => i);
          }
          final groupsList = List<Map<String, dynamic>>.from(groupsData).map((g) {
            final gid = g['id'].toString();
            final gOptions = optionsList.where((o) => o.groupId == gid).toList()
              ..sort((a, b) => (int.tryParse(a.id) ?? 0).compareTo(int.tryParse(b.id) ?? 0));
            return AddonGroup.fromJson(g, options: gOptions);
          }).where((g) => g.options.isNotEmpty).toList()
            ..sort((a, b) => (order[a.id] ?? 999).compareTo(order[b.id] ?? 999));

          return groupsList;
        }
      }
    } catch (e) {
      debugPrint('AddonService.getAddonGroupsForProduct error: $e');
    }

    // Only real, vendor-owned add-ons. (The old hard-coded "Cold Drink /
    // Mineral Water" fallback was removed: the vendor never saw or priced
    // those, and orders carried extras the store didn't offer.)
    return [];
  }

  Future<List<ProductModel>> getSuggestedItems({
    required ProductModel mainProduct,
    required List<ProductModel> allProducts,
  }) async {
    try {
      final pid = int.tryParse(mainProduct.id);
      if (pid != null) {
        final links = await _supabase
            .from('product_suggested_items')
            .select('suggested_product_id')
            .eq('product_id', pid);

        if (links.isNotEmpty) {
          final suggestedIds = links.map((l) => l['suggested_product_id'].toString()).toSet();
          final dbSuggested = allProducts
              .where((p) =>
                  suggestedIds.contains(p.id) &&
                  p.vendorId == mainProduct.vendorId &&
                  p.isAvailable &&
                  p.id != mainProduct.id)
              .toList();

          if (dbSuggested.isNotEmpty) {
            return dbSuggested;
          }
        }
      }
    } catch (_) {}

    return ComplementaryMatcher.pick(mainProduct, allProducts, forceSameStore: true);
  }

  Future<Map<String, dynamic>> validateAndQuoteCart({
    required String vendorId,
    required List<Map<String, dynamic>> items,
  }) async {
    final vId = int.tryParse(vendorId);
    if (vId != null) {
      try {
        final res = await _supabase.rpc('validate_and_quote_cart', params: {
          'p_vendor_id': vId,
          'p_items': items,
        });
        if (res is Map<String, dynamic>) {
          return res;
        }
      } catch (e) {
        debugPrint('validateAndQuoteCart RPC fallback: $e');
      }
    }

    double subtotal = 0;
    for (final item in items) {
      final price = (item['price'] as num?)?.toDouble() ?? 0.0;
      final qty = (item['qty'] as num?)?.toInt() ?? 1;
      double addonsTotal = 0;
      final addons = (item['selected_addons'] as List?) ?? [];
      for (final a in addons) {
        final aPrice = (a['price'] as num?)?.toDouble() ?? 0.0;
        final aQty = (a['qty'] as num?)?.toInt() ?? 1;
        addonsTotal += aPrice * aQty;
      }
      subtotal += (price + addonsTotal) * qty;
    }

    return {
      'success': true,
      'subtotal': subtotal,
      'items': items,
    };
  }

  Future<List<AddonGroup>> getVendorAddonGroups(String vendorId) async {
    final vid = int.tryParse(vendorId);
    if (vid == null) return [];

    final groups = await _supabase
        .from('addon_groups')
        .select('*, addon_options(*)')
        .eq('vendor_id', vid)
        .order('id', ascending: false);

    return List<Map<String, dynamic>>.from(groups).map((g) {
      final opts = ((g['addon_options'] as List?) ?? [])
          .map((o) => AddonOption.fromJson(Map<String, dynamic>.from(o)))
          .toList();
      return AddonGroup.fromJson(g, options: opts);
    }).toList();
  }

  Future<AddonGroup?> createAddonGroup({
    required String vendorId,
    required String name,
    String description = '',
    bool isRequired = false,
    int minSelections = 0,
    int maxSelections = 1,
  }) async {
    final vid = int.tryParse(vendorId);
    if (vid == null) return null;

    final res = await _supabase
        .from('addon_groups')
        .insert({
          'vendor_id': vid,
          'name': name,
          'description': description,
          'is_required': isRequired,
          'min_selections': minSelections,
          'max_selections': maxSelections,
          'is_active': true,
        })
        .select()
        .single();

    return AddonGroup.fromJson(res);
  }

  Future<bool> updateAddonGroup(String groupId, Map<String, dynamic> data) async {
    final gid = int.tryParse(groupId);
    if (gid == null) return false;
    await _supabase.from('addon_groups').update(data).eq('id', gid);
    return true;
  }

  Future<bool> deleteAddonGroup(String groupId) async {
    final gid = int.tryParse(groupId);
    if (gid == null) return false;
    await _supabase.from('addon_groups').delete().eq('id', gid);
    return true;
  }

  Future<AddonOption?> createAddonOption({
    required String groupId,
    required String name,
    required double price,
    bool isAvailable = true,
    String? imageUrl,
  }) async {
    final gid = int.tryParse(groupId);
    if (gid == null) return null;

    final res = await _supabase
        .from('addon_options')
        .insert({
          'group_id': gid,
          'name': name,
          'price': price,
          'is_available': isAvailable,
          'image_url': imageUrl,
        })
        .select()
        .single();

    return AddonOption.fromJson(res);
  }

  Future<bool> updateAddonOption(String optionId, Map<String, dynamic> data) async {
    final oid = int.tryParse(optionId);
    if (oid == null) return false;
    await _supabase.from('addon_options').update(data).eq('id', oid);
    return true;
  }

  Future<bool> deleteAddonOption(String optionId) async {
    final oid = int.tryParse(optionId);
    if (oid == null) return false;
    await _supabase.from('addon_options').delete().eq('id', oid);
    return true;
  }

  Future<bool> linkAddonGroupToProduct(String productId, String groupId, {int priority = 1}) async {
    final pid = int.tryParse(productId);
    final gid = int.tryParse(groupId);
    if (pid == null || gid == null) return false;

    await _supabase.from('product_addon_groups').upsert({
      'product_id': pid,
      'group_id': gid,
      'priority': priority,
    });
    return true;
  }

  Future<bool> unlinkAddonGroupFromProduct(String productId, String groupId) async {
    final pid = int.tryParse(productId);
    final gid = int.tryParse(groupId);
    if (pid == null || gid == null) return false;

    await _supabase
        .from('product_addon_groups')
        .delete()
        .eq('product_id', pid)
        .eq('group_id', gid);
    return true;
  }
}
