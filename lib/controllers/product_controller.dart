import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/product_model.dart';
import '../models/user_model.dart';
import '../services/image_cache_service.dart';
import '../services/local_cache.dart';

class ProductController extends GetxController {
  static ProductController get to => Get.find<ProductController>();

  final _supabase = Supabase.instance.client;

  var products = <ProductModel>[].obs;
  var vendors  = <UserModel>[].obs;
  var isLoading = true.obs;

  @override
  void onInit() {
    super.onInit();
    _fetchVendorsAndProducts();
  }

  Future<void> refreshProducts() => _fetchVendorsAndProducts();

  Future<void>? _inFlight;

  int _seq = 0;

  static const _productColumns =
      'id, vendor_id, category, name, description, price, image_url, is_available, requires_prescription';
  static const _vendorColumns = 'id, name, role, verification_status, profile_image';

  Future<void> _fetchVendorsAndProducts() {
    return _inFlight ??= _load().whenComplete(() => _inFlight = null);
  }

  Future<List> _select(String table, String columns, {String? role}) async {
    try {
      var q = _supabase.from(table).select(columns);
      if (role != null) q = q.eq('role', role);
      if (table == 'products') q = q.like('image_url', '%/storage/v1/object/%');
      return await q as List;
    } catch (e) {
      debugPrint('ProductController: $table column select failed, using fallback — $e');
      var q = _supabase.from(table).select(table == 'users' ? 'id, name, role' : '*');
      if (role != null) q = q.eq('role', role);
      if (table == 'products') q = q.like('image_url', '%/storage/v1/object/%');
      return await q as List;
    }
  }

  static const _cacheVendors = 'vendors';
  static const _cacheProducts = 'products';

  /// Shows the products saved on the phone from the last visit, so the home
  /// screen fills instantly while fresh data loads. Returns true if it did.
  Future<bool> _showSavedCopy() async {
    if (products.isNotEmpty) return false;
    try {
      final saved = await Future.wait([
        LocalCache.readRows(_cacheVendors),
        LocalCache.readRows(_cacheProducts),
      ]);
      if (saved[1].isEmpty || products.isNotEmpty) return false;
      vendors.value = saved[0].map(UserModel.fromJson).toList();
      products.value = saved[1].map(ProductModel.fromJson).toList();
      isLoading.value = false;
      return true;
    } catch (e) {
      debugPrint('ProductController: saved copy unreadable: $e');
      return false;
    }
  }

  Future<void> _load() async {
    final seq = ++_seq;
    final sw = Stopwatch()..start();
    final fromCache = await _showSavedCopy();
    if (fromCache) {
      debugPrint('ProductController: ${products.length} saved products shown in ${sw.elapsedMilliseconds} ms');
    }
    try {
      final results = await Future.wait([
        _select('users', _vendorColumns, role: 'vendor'),
        _select('products', _productColumns),
      ]);
      if (seq != _seq) return;
      final vendorRows = results[0].map((e) => Map<String, dynamic>.from(e as Map)).toList();
      final productRows = results[1].map((e) => Map<String, dynamic>.from(e as Map)).toList();
      final realVendors = vendorRows.map(UserModel.fromJson).toList();
      final realProducts = productRows.map(ProductModel.fromJson).toList();

      vendors.value  = realVendors;
      products.value = realProducts;
      debugPrint('ProductController: ${realProducts.length} products in ${sw.elapsedMilliseconds} ms');
      // Save for the next start (fast open, and something to show offline).
      LocalCache.write(_cacheVendors, vendorRows);
      LocalCache.write(_cacheProducts, productRows);
      // Warm the disk cache so photos show instantly while scrolling.
      // Available products first, then store pictures. Runs in the background.
      AppImageCache.prefetch([
        ...realProducts.where((p) => p.isAvailable).map((p) => p.imageUrl),
        ...realVendors.map((v) => v.profileImage),
      ]);
    } catch (e) {
      if (seq != _seq) return;
      debugPrint('ProductController: backend fetch failed — $e');
    } finally {
      if (seq == _seq) isLoading.value = false;
    }
  }

  List<ProductModel> getProductsForVendor(String vendorId) {
    return products.where((p) => p.vendorId == vendorId).toList();
  }

  List<ProductModel> getProductsByCategory(String category) {
    if (category == 'All') return products;
    final cat = category.toLowerCase().trim();
    final exact = products
        .where((p) => p.category.toLowerCase().trim() == cat)
        .toList();
    if (exact.isNotEmpty) return exact;
    return products.where((p) {
      final pc = p.category.toLowerCase().trim();
      return pc.contains(cat) || cat.contains(pc);
    }).toList();
  }

  bool isCustomerVisible(ProductModel p) {
    if (!p.isAvailable) return false;
    for (final v in vendors) {
      if (v.id.toString() == p.vendorId) {
        const blocked = {'rejected', 'suspended', 'blocked', 'banned', 'deactivated'};
        return !blocked.contains(v.verificationStatus.trim().toLowerCase());
      }
    }
    return true;
  }

  List<ProductModel> getPopularProducts() => products.take(6).toList();

  List<ProductModel> get allProducts => products.toList();
}