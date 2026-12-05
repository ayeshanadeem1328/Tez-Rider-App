import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../widgets/app_network_image.dart';
import 'local_cache.dart';

class ShopCategory {
  final String name;
  final String? imageUrl;
  final String icon;
  final int sortOrder;

  final bool isFood;
  const ShopCategory(this.name, {this.imageUrl, this.icon = '🛍️', this.sortOrder = 0, this.isFood = false});
}

class CategoryService {
  static const List<ShopCategory> fallback = [
    ShopCategory('Food', icon: '🍔', sortOrder: 1, isFood: true),
    ShopCategory('Grocery', icon: '🥦', sortOrder: 2),
    ShopCategory('Pharmacy', icon: '💊', sortOrder: 3),
    ShopCategory('Thrift', icon: '👗', sortOrder: 4),
    ShopCategory('Preloved', icon: '♻️', sortOrder: 5),
    ShopCategory('Personal Errands', icon: '🛵', sortOrder: 6),
    ShopCategory(
      'Ice Cream',
      imageUrl: 'https://images.unsplash.com/photo-1563805042-7684c019e1cb?w=200&h=200&fit=crop',
      icon: '🍦',
      sortOrder: 7,
    ),
  ];

  static List<ShopCategory> sanitizeCustomerCategories(List<ShopCategory> raw) {
    final result = <ShopCategory>[];
    final seen = <String>{};
    for (final c in raw) {
      final low = c.name.trim().toLowerCase();
      final mapped = (low == 'tailoring' || low == 'tailor')
          ? const ShopCategory('Personal Errands', icon: '🛵', sortOrder: 6)
          : c;
      if (seen.add(mapped.name.toLowerCase())) {
        result.add(mapped);
      }
    }
    return result;
  }

  /// Categories the app no longer offers. Hidden even if a row is still in the DB.
  static const Set<String> _removed = {'gift', 'gifts'};
  static bool isRemoved(String? name) => _removed.contains((name ?? '').trim().toLowerCase());

  static List<ShopCategory>? _cache;

  static Future<List<ShopCategory>> load({bool refresh = false}) async {
    if (!refresh && _cache != null) return _cache!;
    try {
      final rows = await Supabase.instance.client.from('categories').select();
      // Saved for offline use (see _fromRows / the catch below).
      LocalCache.write(_diskKey, rows);
      _cache = _fromRows(rows);
    } catch (_) {
      // No internet: last saved categories, else the built-in list.
      final saved = await LocalCache.readRows(_diskKey, maxAge: const Duration(days: 30));
      _cache = saved.isEmpty ? fallback : _fromRows(saved);
    }
    return _cache!;
  }

  static const _diskKey = 'categories';

  static List<ShopCategory> _fromRows(List rows) {
    try {
      final list = <ShopCategory>[];
      for (final r in rows) {
        final name = (r['name'] ?? '').toString().trim();
        if (name.isEmpty || isRemoved(name)) continue;
        final img = (r['image_url'] ?? '').toString().trim();
        final icon = (r['icon'] ?? '').toString().trim();
        final so = r['sort_order'];
        list.add(ShopCategory(
          name,
          imageUrl: img.isEmpty ? null : img,
          icon: icon.isEmpty ? '🛍️' : icon,
          sortOrder: so is num ? so.toInt() : int.tryParse('${so ?? ''}') ?? 9999,
          isFood: isFoodRow(r),
        ));
      }
      final seen = list.map((c) => c.name.toLowerCase()).toSet();
      for (final f in fallback) {
        if (seen.add(f.name.toLowerCase())) {
          list.add(f);
        }
      }
      list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      return list.isEmpty ? fallback : list;
    } catch (_) {
      return fallback;
    }
  }

  static bool isFoodRow(Map r) => r.containsKey('is_food')
      ? r['is_food'] == true
      : (r['name'] ?? '').toString().trim().toLowerCase() == 'food';

  static bool isFoodCategory(String? name, List<ShopCategory> cats) => find(name?.trim(), cats)?.isFood ?? false;

  static ShopCategory? find(String? name, List<ShopCategory> cats) {
    if (name == null) return null;
    for (final c in cats) {
      if (c.name.toLowerCase() == name.toLowerCase()) return c;
    }
    return null;
  }

  static String emojiOf(String? name, [List<ShopCategory>? cats]) =>
      find(name, cats ?? _cache ?? fallback)?.icon ?? '📦';

  /// Icons bundled in the app (no download). Used before any image_url.
  static String? localIconAsset(String? name) {
    final n = (name ?? '').trim().toLowerCase();
    if (n == 'food' || n.contains('restaurant')) return 'assets/images/category_food.webp';
    if (n == 'thrift' || n.contains('thrift')) return 'assets/images/category_thrift.jpg';
    if (n.contains('pharma') || n.contains('medic')) return 'assets/images/category_pharmacy.webp';
    if (n.replaceAll(RegExp(r'[\s-]'), '') == 'preloved') return 'assets/images/category_preloved.webp';
    if (n.replaceAll(RegExp(r'[\s-]'), '').contains('icecream')) return 'assets/images/category_icecream.webp';
    if (n == 'shopping') return 'assets/images/category_shopping.jpg';
    if (n.contains('grocer') || n == 'mart') return 'assets/images/category_grocery.jpg';
    if (n.contains('electronic') || n.contains('gadget') || n == 'mobiles') {
      return 'assets/images/category_electronics.jpg';
    }
    if (n.contains('errand')) return 'assets/images/category_errands.jpg';
    return null;
  }

  static Widget avatar(ShopCategory c, {double size = 22}) {
    final emoji = Center(child: Text(c.icon, style: TextStyle(fontSize: size * 0.8)));
    final asset = localIconAsset(c.name);
    if (asset != null) {
      return SizedBox(
        width: size,
        height: size,
        child: ClipOval(
          child: ColoredBox(
            color: Colors.white,
            // contain: tall pictures (ice cream) are shown whole, not cropped.
            child: Image.asset(asset, width: size, height: size, fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => emoji),
          ),
        ),
      );
    }
    final url = c.imageUrl;
    return SizedBox(
      width: size,
      height: size,
      child: ClipOval(
        child: url == null
            ? emoji
            : AppNetworkImage(
                imageUrl: url,
                width: size,
                height: size,
                fit: BoxFit.cover,
                memCacheWidth: 120,
                placeholder: (_, __) => emoji,
                errorWidget: (_, __, ___) => emoji,
              ),
      ),
    );
  }
}
