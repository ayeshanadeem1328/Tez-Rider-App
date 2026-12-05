import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../widgets/app_network_image.dart';
import '../../controllers/cart_controller.dart';
import '../../controllers/product_controller.dart';
import '../../controllers/current_user_controller.dart';
import '../product_detail_screen.dart';
import '../product_screen.dart';
import '../../core/dynamic_translator.dart';
import '../../widgets/category_icon.dart';

const _kPurple = Color(0xFF1B5E20);
const _kBg = Color(0xFFF8F7FF);
const _kCard = Color(0xFFFFFFFF);
const _kText = Color(0xFF1A1340);
const _kTextSub = Color(0xFF6B6B8A);
const _kPink = Color(0xFFEC4899);
const _kSaffron = Color(0xFFF59E0B);
const _kGreen = Color(0xFF10B981);

class SavedStoresScreen extends StatefulWidget {
  const SavedStoresScreen({super.key});
  @override
  State<SavedStoresScreen> createState() => _SavedStoresScreenState();
}

class _SavedStoresScreenState extends State<SavedStoresScreen> {
  final _supabase = Supabase.instance.client;
  List<Map<String, dynamic>> _vendors = [];
  List<Map<String, dynamic>> _favourites = [];
  Set<String> _savedVendorIds = {};
  bool _loading = true;
  dynamic _userId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) {
        if (mounted) setState(() { _error = 'Please sign in to view favourites.'; });
        return;
      }

      // Shared lookup: copes with one email having several role rows, where
      // .maybeSingle() throws and the whole screen used to fail.
      final cu = CurrentUserController.to;
      await cu.ensureLoaded();
      _userId = cu.appUserId.value;
      if (_userId == null) {
        if (mounted) setState(() { _error = 'Your customer profile could not be found.'; });
        return;
      }

      Set<String> savedSet = {};
      try {
        final rawSaved = await _supabase
            .from('favourite')
            .select('vendor_id')
            .eq('user_id', _userId)
            .not('vendor_id', 'is', null) as List;
        savedSet = rawSaved
            .map((e) => e['vendor_id']?.toString())
            .whereType<String>()
            .toSet();
      } catch (_) {
      }

      // Vendor user rows. Each column set is tried in turn: one missing
      // column (or an RLS rule) must not blank out the whole store list.
      List vendorUsers = const [];
      for (final cols in const [
        'id, name, phone, profile_image, verification_status, is_blocked, business_name',
        'id, name, phone, profile_image',
      ]) {
        try {
          vendorUsers = await _supabase.from('users').select(cols).eq('role', 'vendor') as List;
          break;
        } catch (e) {
          debugPrint('SavedStores: users($cols) failed — $e');
        }
      }

      final usersById = <String, Map<String, dynamic>>{};
      final hiddenIds = <String>{};
      for (final u in vendorUsers) {
        final id = u['id'].toString();
        final status = (u['verification_status'] ?? 'approved').toString().toLowerCase();
        if (u['is_blocked'] == true || !['approved', 'verified', 'active'].contains(status)) {
          hiddenIds.add(id);
        } else {
          usersById[id] = Map<String, dynamic>.from(u);
        }
      }

      Map<String, Map<String, dynamic>> vendorDetails = {};
      try {
        final vendorRows = await _supabase
            .from('vendors')
            .select('*')
            .eq('is_active', true) as List;
        for (final v in vendorRows) {
          final vid = v['user_id']?.toString();
          if (vid != null) vendorDetails[vid] = v;
        }
      } catch (_) {
      }

      Map<String, Map<String, dynamic>> storeDetails = {};
      try {
        final storeRows = await _supabase
            .from('stores')
            .select('*') as List;
        for (final s in storeRows) {
          final vid = s['vendor_id']?.toString();
          if (vid != null) storeDetails.putIfAbsent(vid, () => s);
        }
      } catch (_) {}

      // Every store we know of: vendor users, vendor/store rows, stores that
      // sell products in the app, and anything the customer already saved.
      final productVendorIds = Get.isRegistered<ProductController>()
          ? Get.find<ProductController>().products.map((p) => p.vendorId).where((id) => id.isNotEmpty)
          : const Iterable<String>.empty();
      final allIds = <String>{
        ...usersById.keys,
        ...vendorDetails.keys,
        ...storeDetails.keys,
        ...productVendorIds,
        ...savedSet,
      }..removeAll(hiddenIds);

      final enrichedVendors = allIds.map((idStr) {
        final u = usersById[idStr] ?? const <String, dynamic>{};
        final v = vendorDetails[idStr] ?? {};
        final s = storeDetails[idStr] ?? {};
        final ownerName = (u['name'] ?? '').toString().trim();
        final shopName = (v['store_name'] ?? s['name'] ?? u['business_name'] ?? ownerName)
            .toString()
            .trim();
        return <String, dynamic>{
          'id': idStr,
          'owner_name': ownerName,
          'shop_name': shopName.isNotEmpty ? shopName : (ownerName.isNotEmpty ? ownerName : 'Store'),
          'category': (v['category'] ?? '').toString(),
          'address': (v['address'] ?? s['address'] ?? '').toString(),
          'phone': (u['phone'] ?? '').toString(),
          'logo_url': v['logo_url'] ?? u['profile_image'] ?? '',
          'rating': (v['rating'] is num) ? (v['rating'] as num).toDouble() : null,
          'is_active': v['is_active'] != false,
        };
      }).toList()
        ..sort((a, b) => (a['shop_name'] as String)
            .toLowerCase()
            .compareTo((b['shop_name'] as String).toLowerCase()));

      List favProducts = const [];
      try {
        favProducts = await _supabase
            .from('favourite')
            .select('id, product_id, products(*)')
            .eq('user_id', _userId)
            .not('product_id', 'is', null)
            .order('created_at', ascending: false) as List;
      } catch (e) {
        debugPrint('SavedStores: saved products failed — $e');
      }

      if (mounted) {
        setState(() {
          _vendors = enrichedVendors;
          _savedVendorIds = savedSet;
          _favourites = favProducts.cast<Map<String, dynamic>>();
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not load stores. Pull down to try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleVendorSaved(Map<String, dynamic> vendor, bool save) async {
    if (_userId == null) return;
    final vid = vendor['id'].toString();
    final shopName = vendor['shop_name']?.toString() ?? 'Shop';

    setState(() {
      if (save) {
        _savedVendorIds.add(vid);
      } else {
        _savedVendorIds.remove(vid);
      }
    });

    try {
      if (save) {
        // Plain insert: the (user_id, vendor_id) unique index is partial, so
        // an upsert with on_conflict can't target it.
        final exists = await _supabase
            .from('favourite')
            .select('id')
            .eq('user_id', _userId)
            .eq('vendor_id', int.tryParse(vid) ?? vid)
            .limit(1) as List;
        if (exists.isEmpty) {
          await _supabase.from('favourite').insert({
            'user_id': _userId,
            'vendor_id': int.tryParse(vid),
          });
        }
      } else {
        await _supabase
            .from('favourite')
            .delete()
            .eq('user_id', _userId)
            .eq('vendor_id', int.tryParse(vid) ?? vid);
      }

      Get.snackbar(
        save ? 'Store Saved ❤️' : 'Store Removed',
        save
            ? '"$shopName" added to your saved stores.'
            : '"$shopName" removed from saved stores.',
        backgroundColor: _kPurple,
        colorText: Colors.white,
        snackPosition: SnackPosition.BOTTOM,
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        borderRadius: 14,
        duration: const Duration(seconds: 2),
      );
    } catch (e) {
      debugPrint('SavedStores: toggle failed — $e');
      if (mounted) {
        setState(() {
          if (save) {
            _savedVendorIds.remove(vid);
          } else {
            _savedVendorIds.add(vid);
          }
        });
      }
      Get.snackbar('Could not update'.tr, 'Please check your connection and try again.'.tr,
          backgroundColor: Colors.redAccent, colorText: Colors.white);
    }
  }

  Future<void> _remove(dynamic favId, String name) async {
    await _supabase.from('favourite').delete().eq('id', favId);
    _load();
    Get.snackbar(
      'Removed'.tr,
      '"$name" removed from favourites.',
      backgroundColor: _kPurple,
      colorText: Colors.white,
      snackPosition: SnackPosition.BOTTOM,
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      borderRadius: 14,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cart = Get.find<CartController>();
    final savedVendors = _vendors.where((v) => _savedVendorIds.contains(v['id'])).toList();

    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: _kPurple,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'My Favourites'.tr,
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            onPressed: _load,
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: _kPurple, strokeWidth: 2),
            )
          : RefreshIndicator(
              color: _kPurple,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
                children: [
                  // Only the customer's own favourites: stores, then products.
                  // Stores are saved with ❤️ on the store page itself.
                  ...[
                    Row(children: [
                      const Icon(Icons.favorite_rounded, color: _kPink, size: 20),
                      const SizedBox(width: 8),
                      Text('My Favourite Stores'.tr,
                          style: TextStyle(color: _kText, fontSize: 17, fontWeight: FontWeight.w900)),
                    ]),
                    const SizedBox(height: 10),
                    if (savedVendors.isEmpty)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: _kPink.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: _kPink.withValues(alpha: 0.18)),
                        ),
                        child: Row(children: [
                          const Icon(Icons.favorite_border_rounded, color: _kPink, size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'No favourite stores yet. Open any store and tap ♡ at the top to save it here.'.tr,
                              style: TextStyle(color: _kTextSub, fontSize: 12.5),
                            ),
                          ),
                        ]),
                      )
                    else
                      ...savedVendors.map(_buildVendorTile),
                    const SizedBox(height: 20),
                    if (_favourites.isNotEmpty) ...[
                      Row(children: [
                        const Icon(Icons.shopping_bag_rounded, color: _kPink, size: 20),
                        const SizedBox(width: 8),
                        Text('Saved Products (${_favourites.length})'.tr,
                            style: TextStyle(color: _kText, fontSize: 17, fontWeight: FontWeight.w900)),
                      ]),
                      const SizedBox(height: 12),
                      ..._favourites.map((f) => _buildCard(f, cart)),
                      const SizedBox(height: 20),
                    ],
                  ],
                  if (_error != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.07),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _buildVendorTile(Map<String, dynamic> v) {
    final vid = v['id'].toString();
    final isSaved = _savedVendorIds.contains(vid);
    final shopName = v['shop_name']?.toString() ?? 'Store';
    final ownerName = v['owner_name']?.toString() ?? '';
    final category = v['category']?.toString() ?? '';
    final address = v['address']?.toString() ?? '';
    final logoUrl = v['logo_url']?.toString() ?? '';
    final rating = v['rating'] as double?;
    final isActive = v['is_active'] != false;

    return GestureDetector(
      onTap: () => Get.to(
        () => ProductScreen(vendor: {'id': vid, 'name': shopName}),
      ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: _kCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSaved
                ? _kPurple.withValues(alpha: 0.35)
                : Colors.grey.shade200,
          ),
          boxShadow: [
            BoxShadow(
              color: _kPurple.withValues(alpha: 0.06),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: _kPurple.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(16),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: logoUrl.isNotEmpty
                    ? AppNetworkImage(
                        imageUrl: logoUrl,
                        width: 54,
                        height: 54,
                        memCacheWidth: 108,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => const Icon(
                          Icons.storefront_rounded,
                          color: _kPurple,
                          size: 26,
                        ),
                      )
                    : const Icon(Icons.storefront_rounded, color: _kPurple, size: 26),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    shopName.trd,
                    style: const TextStyle(
                      color: _kText,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (ownerName.isNotEmpty && ownerName != shopName)
                    Text(
                      'Vendor: $ownerName',
                      style: const TextStyle(color: _kTextSub, fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  if (address.isNotEmpty || category.isNotEmpty)
                    Text(
                      [category.trd, address]
                          .where((s) => s.isNotEmpty)
                          .join(' · '),
                      style: const TextStyle(color: _kTextSub, fontSize: 11),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (rating != null && rating > 0)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.star_rounded, size: 14, color: _kSaffron),
                      const SizedBox(width: 3),
                      Text(rating.toStringAsFixed(1),
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 8),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isActive ? _kGreen : Colors.grey,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(isActive ? 'Available' : 'Unavailable',
                          style: const TextStyle(fontSize: 11, color: _kTextSub)),
                    ],
                  ),
                const SizedBox(height: 4),
                IconButton(
                  icon: Icon(
                    isSaved ? Icons.favorite : Icons.favorite_border,
                    color: isSaved ? _kPink : Colors.grey,
                    size: 24,
                  ),
                  onPressed: () => _toggleVendorSaved(v, !isSaved),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCard(Map<String, dynamic> fav, CartController cart) {
    final p = fav['products'] as Map<String, dynamic>? ?? {};
    final name = p['name'] ?? 'Product';
    final price = p['price'] ?? 0;
    final imageUrl = p['image_url'] as String? ?? '';
    final category = p['category'] as String? ?? '';

    return GestureDetector(
      onTap: () => Get.to(() => ProductDetailScreen(product: p)),
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: _kCard,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: _kPurple.withValues(alpha: 0.08),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(18),
              ),
              child: imageUrl.isNotEmpty
                  ? AppNetworkImage(
                      imageUrl: imageUrl,
                      width: 88,
                      height: 88,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => _placeholder(category),
                      errorWidget: (_, __, ___) => _placeholder(category),
                    )
                  : _placeholder(category),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.toString().trd,
                      style: const TextStyle(
                        color: _kText,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    if (category.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: _kPurple.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          category.trd,
                          style: const TextStyle(
                            color: _kPurple,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    const SizedBox(height: 6),
                    Text(
                      'PKR $price',
                      style: const TextStyle(
                        color: _kSaffron,
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.favorite_rounded,
                      color: _kPink,
                      size: 22,
                    ),
                    onPressed: () => _remove(fav['id'], name),
                    tooltip: 'Remove'.tr,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _placeholder(String cat) {
    const map = {
      'Food': '🍔',
      'Grocery': '🥦',
      'Pharmacy': '💊',
      'Thrift': '👗',
      'Preloved': '♻️',
      'Tailoring': '✂️',
      'Ice Cream': '🍦',
    };
    if (CategoryIcon.hasPicture(cat)) {
      return CategoryIcon(category: cat, size: 88, radius: 0, fallback: const SizedBox(width: 88, height: 88));
    }
    return Container(
      width: 88,
      height: 88,
      color: _kPurple.withValues(alpha: 0.08),
      child: Center(
        child: Text(map[cat] ?? '🛍️', style: const TextStyle(fontSize: 32)),
      ),
    );
  }
}
