import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import '../widgets/app_network_image.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../controllers/cart_controller.dart';
import '../controllers/vendor_info_controller.dart';
import '../controllers/current_user_controller.dart';
import '../models/addon_model.dart';
import '../models/product_model.dart';
import '../services/addon_service.dart';
import '../core/dynamic_translator.dart';
import '../utils/product_variants.dart';
import '../widgets/addon_choice_list.dart';
import '../widgets/category_icon.dart';
import '../widgets/item_addons_section.dart';
import '../widgets/reviews/product_reviews_section.dart';

// Same scheme as the customer home page (emerald / mint / peach).
const _kGreen   = Color(0xFF1E7A4C);
const _kGreenL  = Color(0xFF2E9E66);
const _kSaffron = Color(0xFFF2994A);
const _kPink    = Color(0xFFEC4899);
const _kText    = Color(0xFF10231A);
const _kTextSub = Color(0xFF5F6F66);
const _kBg      = Color(0xFFF4F8F5);
const _kMint    = Color(0xFFE3F3E8);
const _kSoft    = Color(0xFFEFF6F1);

class ProductDetailScreen extends StatefulWidget {
  final Map<String, dynamic> product;
  const ProductDetailScreen({super.key, required this.product});

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  final _supabase = Supabase.instance.client;
  final cartCtrl  = Get.find<CartController>();
  final vendorInfoCtrl = Get.put(VendorInfoController());

  bool _isFav      = false;
  bool _favLoading = false;
  int? _userId;
  // Real values only: 0 / empty until the vendor's reviews load.
  double _rating   = 0;
  int _reviewCount = 0;

  List<Map<String, dynamic>> _reviews = const [];

  // This product's own rating (product_reviews), shown under its name.
  double _productRating = 0;
  int _productReviewCount = 0;

  final AddonService _addonService = AddonService();
  List<AddonGroup> _addonGroups = [];
  bool _loadingAddons = true;
  final Map<String, SelectedAddon> _chosenAddons = {};

  // Size / colour the product comes in (vendor-defined) and the customer's pick.
  late final List<String> _sizes  = ProductModel.stringList(widget.product['sizes']);
  late final List<String> _colors = ProductModel.stringList(widget.product['colors']);
  String? _selectedSize;
  String? _selectedColor;

  /// How many to add with the Add to Cart button.
  int _qty = 1;
  static const _maxQty = 99;

  @override
  void initState() {
    super.initState();
    _loadFavStatus();
    _loadRating();
    _loadAddonGroups();
    final vendorId = widget.product['vendor_id']?.toString() ?? '';
    if (vendorId.isNotEmpty) {
      vendorInfoCtrl.loadVendorInfo([vendorId]);
    }
  }

  Future<void> _loadAddonGroups() async {
    final pid = widget.product['id']?.toString() ?? '';
    final vid = widget.product['vendor_id']?.toString();
    final cat = widget.product['category']?.toString();
    try {
      final groups = await _addonService.getAddonGroupsForProduct(pid, vendorId: vid, category: cat);
      if (mounted) setState(() { _addonGroups = groups; _loadingAddons = false; });
    } catch (_) {
      if (mounted) setState(() { _loadingAddons = false; });
    }
  }

  double get _currentEffectivePrice {
    final p = widget.product;
    final basePrice = p['price'] is num
        ? (p['price'] as num).toDouble()
        : double.tryParse(p['price']?.toString() ?? '0') ?? 0.0;
    double addonsTotal = 0;
    for (final a in _chosenAddons.values) {
      addonsTotal += a.price * a.qty;
    }
    return basePrice + addonsTotal;
  }

  Future<void> _loadRating() async {
    try {
      final vendorId = widget.product['vendor_id'];
      if (vendorId == null) return;

      // Server-side list (row security hides other customers' reviews from a
      // direct query). Falls back to the direct query if not deployed.
      try {
        final res = await _supabase.rpc('get_store_reviews',
            params: {'p_vendor_id': int.tryParse(vendorId.toString()) ?? vendorId, 'p_limit': 50});
        if (res is List && res.isNotEmpty) {
          final list = res.whereType<Map>().toList();
          final avg = list.fold<double>(0, (s, r) => s + ((r['rating'] as num?)?.toDouble() ?? 0)) / list.length;
          final enriched = [
            for (final r in list)
              () {
                final n = (r['reviewer_name'] ?? '').toString().trim();
                final reviewer = n.isNotEmpty ? n : 'Customer';
                final dt = DateTime.tryParse('${r['created_at'] ?? ''}');
                return <String, dynamic>{
                  'reviewer': reviewer,
                  'avatar': reviewer[0].toUpperCase(),
                  'rating': ((r['rating'] as num?) ?? 0).toInt(),
                  'comment': r['comment'] ?? '',
                  'date': dt != null ? '${dt.day} ${_monthName(dt.month)} ${dt.year}' : '',
                };
              }(),
          ];
          if (mounted) {
            setState(() {
              _rating = avg;
              _reviewCount = list.length;
              _reviews = enriched;
            });
          }
          return;
        }
      } catch (_) {}

      final rows = await _supabase
          .from('reviews')
          .select('rating, comment, reviewer_id, created_at')
          .eq('reviewee_id', vendorId.toString())
          .order('created_at', ascending: false)
          .limit(50) as List;

      if (rows.isEmpty) return;

      final count = rows.length;
      final avg   = rows.fold<double>(
              0, (s, r) => s + (r['rating'] as num).toDouble()) /
          count;

      // One query for all reviewer names instead of one query per review.
      final names = <String, String>{};
      final ids = rows
          .map((r) => r['reviewer_id'])
          .where((id) => id != null)
          .map((id) => id.toString())
          .toSet()
          .toList();
      // Reviews store the reviewer's login id: resolve it to the profile name.
      if (ids.isNotEmpty) {
        try {
          final res = await _supabase.rpc('tez_reviewer_names', params: {'p_ids': ids});
          if (res is List) {
            for (final r in res.whereType<Map>()) {
              final n = (r['name'] ?? '').toString().trim();
              if (n.isNotEmpty) names[r['reviewer_id'].toString()] = n;
            }
          }
        } catch (_) {}
      }
      if (ids.isNotEmpty && names.length < ids.length) {
        try {
          final users = await _supabase
              .from('users')
              .select('id, name')
              .inFilter('id', ids) as List;
          for (final u in users) {
            names[u['id'].toString()] = (u['name'] ?? '').toString();
          }
        } catch (_) {}
      }

      final List<Map<String, dynamic>> enriched = [];
      for (final r in rows) {
        final n = names[r['reviewer_id']?.toString()] ?? '';
        final String reviewer = n.isNotEmpty ? n : 'Customer';
        final dt = r['created_at'] != null
            ? DateTime.tryParse(r['created_at'].toString())
            : null;
        enriched.add({
          'reviewer': reviewer,
          'avatar': reviewer.isNotEmpty ? reviewer[0].toUpperCase() : 'C',
          'rating': (r['rating'] as num).toInt(),
          'comment': r['comment'] ?? '',
          'date': dt != null
              ? '${dt.day} ${_monthName(dt.month)} ${dt.year}'
              : '',
        });
      }

      if (mounted) {
        setState(() {
          _rating      = avg;
          _reviewCount = count;
          _reviews     = enriched;
        });
      }
    } catch (_) {}
  }

  String _monthName(int m) {
    const months = [
      '', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return m >= 1 && m <= 12 ? months[m] : '';
  }

  Future<void> _loadFavStatus() async {
    final pid = int.tryParse(widget.product['id']?.toString() ?? '');
    if (pid == null) return;
    try {
      if (_supabase.auth.currentUser == null) return;
      // Shared lookup (handles one email with several role rows).
      final cu = CurrentUserController.to;
      await cu.ensureLoaded();
      final id = cu.appUserId.value;
      if (id == null) return;
      _userId = int.tryParse(id.toString());
      if (_userId == null) return;
      final fav = await _supabase
          .from('favourite')
          .select('id')
          .eq('user_id', _userId!)
          .eq('product_id', pid)
          .maybeSingle();
      if (mounted) setState(() => _isFav = fav != null);
    } catch (_) {}
  }

  Future<void> _toggleFav() async {
    final pid = int.tryParse(widget.product['id']?.toString() ?? '');
    if (pid == null || _userId == null) {
      Get.snackbar('', 'Only real products can be saved.'.tr,
          backgroundColor: _kGreen,
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          borderRadius: 14);
      return;
    }
    setState(() {
      _favLoading = true;
      _isFav = !_isFav;
    });
    HapticFeedback.selectionClick();
    try {
      if (_isFav) {
        await _supabase
            .from('favourite')
            .insert({'user_id': _userId!, 'product_id': pid});
        Get.snackbar('', 'Saved to favourites ❤️'.tr,
            backgroundColor: _kPink,
            colorText: Colors.white,
            snackPosition: SnackPosition.BOTTOM,
            margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            borderRadius: 14,
            duration: const Duration(seconds: 2));
      } else {
        await _supabase
            .from('favourite')
            .delete()
            .eq('user_id', _userId!)
            .eq('product_id', pid);
      }
    } catch (e) {
      debugPrint('Favourite toggle failed — $e');
      if (mounted) setState(() => _isFav = !_isFav);
      Get.snackbar('Could not update'.tr, 'Please check your connection and try again.'.tr,
          backgroundColor: Colors.redAccent, colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM);
    } finally {
      if (mounted) setState(() => _favLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p        = widget.product;
    final imageUrl = p['image_url'] ?? p['image'] ?? '';
    final name     = p['name'] ?? 'Product';
    final price    = p['price'];
    final category = p['category'] ?? p['cat'] ?? '';

    return Scaffold(
      backgroundColor: _kBg,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 300,
            pinned: true,
            backgroundColor: _kMint,
            surfaceTintColor: Colors.transparent,
            leading: GestureDetector(
              onTap: () => Get.back(),
              child: Container(
                margin: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 8, offset: const Offset(0, 2)),
                  ],
                ),
                child: const Icon(Icons.arrow_back_ios_new,
                    color: _kText, size: 18),
              ),
            ),
            actions: [
              GestureDetector(
                onTap: _toggleFav,
                child: Container(
                  margin: const EdgeInsetsDirectional.only(end: 12),
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 8, offset: const Offset(0, 2)),
                    ],
                  ),
                  child: _favLoading
                      ? const Padding(
                          padding: EdgeInsets.all(10),
                          child: CircularProgressIndicator(
                              color: _kGreen, strokeWidth: 2),
                        )
                      : Icon(
                          _isFav
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          color: _isFav ? _kPink : _kText,
                          size: 20,
                        ),
                ),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: imageUrl.isNotEmpty
                  ? Stack(
                      fit: StackFit.expand,
                      children: [
                        // Blurred copy of the photo fills the sides, so a
                        // portrait or square photo never shows bare bars.
                        ColoredBox(
                          color: const Color(0xFFF1F1F1),
                          child: ImageFiltered(
                            imageFilter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                            child: AppNetworkImage(
                              imageUrl: imageUrl,
                              fit: BoxFit.cover,
                              memCacheWidth: 200,
                              placeholder: (_, __) => const SizedBox.shrink(),
                              errorWidget: (_, __, ___) => const SizedBox.shrink(),
                            ),
                          ),
                        ),
                        ColoredBox(color: Colors.black.withValues(alpha: 0.10)),
                        // The whole photo, uncropped.
                        AppNetworkImage(
                          imageUrl: imageUrl,
                          fit: BoxFit.contain,
                          placeholder: (_, __) => const Center(
                              child: CircularProgressIndicator(color: _kGreen)),
                          errorWidget: (_, __, ___) =>
                              _imagePlaceholder(category),
                        ),
                      ],
                    )
                  : _imagePlaceholder(category),
            ),
          ),

          SliverToBoxAdapter(
            child: Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [

                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (category.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 5),
                        decoration: BoxDecoration(
                          color: _kGreen.withValues(alpha: 0.09),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(category.toString().trd,
                            style: const TextStyle(
                                color: _kGreen,
                                fontSize: 11,
                                fontWeight: FontWeight.w700)),
                      ),
                    if (p['requires_prescription'] == true)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.red.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.receipt_long_rounded, size: 13, color: Colors.red),
                          SizedBox(width: 4),
                          Text('Rx · prescription required'.tr,
                              style: TextStyle(color: Colors.red, fontSize: 11, fontWeight: FontWeight.w700)),
                        ]),
                      )
                    else if (category.toLowerCase().contains('medicine') ||
                        category.toLowerCase().contains('pharmacy'))
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.teal.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.teal.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.health_and_safety_outlined, size: 13, color: Colors.teal),
                            SizedBox(width: 4),
                            Text('Medicine · declaration at checkout'.tr,
                                style: TextStyle(
                                    color: Colors.teal,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                  ],
                ),

                const SizedBox(height: 12),

                Text(name.toString().trd,
                    style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        color: _kText)),
                const SizedBox(height: 6),

                Row(children: [
                  StarRow(rating: _productRating, size: 17),
                  const SizedBox(width: 6),
                  if (_productReviewCount > 0) ...[
                    Text(_productRating.toStringAsFixed(1),
                        style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: _kText)),
                    const SizedBox(width: 4),
                    Text('(@count reviews)'.trParams({'count': '$_productReviewCount'}),
                        style: const TextStyle(
                            fontSize: 12, color: _kTextSub)),
                  ] else
                    Text('No reviews yet'.tr,
                        style: const TextStyle(
                            fontSize: 12, color: _kTextSub)),
                ]),

                const SizedBox(height: 16),

                Text('PKR $price',
                    style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                        color: _kGreen)),

                const SizedBox(height: 20),

                _buildVariantPickers(),

                Obx(() {
                  final vendorId = p['vendor_id']?.toString() ?? '';
                  final info = vendorId.isNotEmpty ? vendorInfoCtrl.infoFor(vendorId) : null;
                  if (info == null || info.storeName.isEmpty) return const SizedBox.shrink();

                  final pos = vendorInfoCtrl.customerPosition.value;
                  final nearest = info.nearestBranch(pos?.latitude, pos?.longitude);
                  final mapBranch = nearest?.branch ??
                      (info.branches.isNotEmpty ? info.branches.first : null);
                  final hasCoords = mapBranch?.latitude != null && mapBranch?.longitude != null;

                  return Container(
                    margin: const EdgeInsets.only(bottom: 20),
                    decoration: BoxDecoration(
                      color: _kSoft,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: _kGreen.withValues(alpha: 0.08)),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                        child: Row(children: [
                          Container(
                            width: 34, height: 34,
                            decoration: BoxDecoration(
                              color: _kGreen.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.storefront_rounded, color: _kGreen, size: 18),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(info.storeName.trd,
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _kText)),
                              if (mapBranch != null && mapBranch.address.isNotEmpty)
                                Text(
                                  nearest != null
                                      ? '${mapBranch.address} • ${nearest.distanceKm.toStringAsFixed(1)} km away'
                                      : mapBranch.address,
                                  style: const TextStyle(fontSize: 11, color: _kTextSub),
                                  maxLines: 1, overflow: TextOverflow.ellipsis,
                                ),
                            ]),
                          ),
                        ]),
                      ),
                      if (hasCoords)
                        ClipRRect(
                          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
                          child: SizedBox(
                            height: 150,
                            child: IgnorePointer(
                              child: FlutterMap(
                                options: MapOptions(
                                  initialCenter: LatLng(mapBranch!.latitude!, mapBranch.longitude!),
                                  initialZoom: 15,
                                ),
                                children: [
                                  TileLayer(
                                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                    userAgentPackageName: 'com.example.tezrider',
                                  ),
                                  MarkerLayer(markers: [
                                    Marker(
                                      point: LatLng(mapBranch.latitude!, mapBranch.longitude!),
                                      width: 36, height: 36,
                                      child: const Icon(Icons.location_on_rounded, color: _kGreen, size: 36),
                                    ),
                                  ]),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ]),
                  );
                }),

                Text('Description'.tr,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: _kText)),
                const SizedBox(height: 8),
                Text(
                  (p['description'] ?? p['desc'] ?? 'No description available.').toString().trd,
                  style: const TextStyle(
                      fontSize: 14, color: _kTextSub, height: 1.6),
                ),

                const SizedBox(height: 20),

                // Add-on groups & customizations (Phase 1). The selection
                // feeds _chosenAddons, the price and the cart line.
                _buildAddonCustomizationSection(),
                // "Goes well with" suggestions live in the cart only
                // (CartComplementarySection), not on the product page.

                const SizedBox(height: 24),
                const Divider(),
                const SizedBox(height: 16),

                ProductReviewsSection(
                  productId: p['id'],
                  productName: name.toString(),
                  onSummary: (s) {
                    if (!mounted) return;
                    setState(() {
                      _productRating = s.average;
                      _productReviewCount = s.count;
                    });
                  },
                ),

                const SizedBox(height: 24),

                _buildReviewsSection(),

                const SizedBox(height: 24),

                _buildQuantityStepper(),

                const SizedBox(height: 16),

                Obx(() {
                  final inCart = cartCtrl.cartItems.any((e) =>
                      e['name'] == name &&
                      e['selected_size'] == _selectedSize &&
                      e['selected_color'] == _selectedColor);
                  return SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: ElevatedButton(
                      onPressed: () {
                        if (_sizes.isNotEmpty && _selectedSize == null) {
                          Get.snackbar('Select a size'.tr,
                              'Please choose a size before adding to cart.'.tr,
                              backgroundColor: _kSaffron, colorText: Colors.white);
                          return;
                        }
                        if (_colors.isNotEmpty && _selectedColor == null) {
                          Get.snackbar('Select a colour'.tr,
                              'Please choose a colour before adding to cart.'.tr,
                              backgroundColor: _kSaffron, colorText: Colors.white);
                          return;
                        }
                        for (final g in _addonGroups) {
                          if (g.isRequired) {
                            final chosenInGroup = _chosenAddons.values
                                .where((a) => a.groupId == g.id)
                                .fold<int>(0, (sum, a) => sum + a.qty);
                            if (chosenInGroup < g.minSelections) {
                              Get.snackbar(
                                'Selection Required'.tr,
                                'Please choose at least ${g.minSelections} option for "${g.name}".'.trd,
                                backgroundColor: _kSaffron,
                                colorText: Colors.white,
                              );
                              return;
                            }
                          }
                        }

                        final selectedList =
                            _chosenAddons.values.map((a) => a.toJson()).toList();

                        cartCtrl.addItem({
                          'name': name,
                          'price': price,
                          'image_url': imageUrl,
                          'vendor_id': p['vendor_id']?.toString() ?? '1',
                          'product_id': p['id'],
                          'category': category,
                          'requires_prescription': p['requires_prescription'] == true,
                          'selected_addons': selectedList,
                          'selected_size': _selectedSize,
                          'selected_color': _selectedColor,
                          'qty': _qty,
                        });
                        final added = _qty;
                        setState(() => _qty = 1);
                        HapticFeedback.mediumImpact();
                        final msg = added > 1 ? '$added × $name added to cart! 🛒' : '$name added to cart! 🛒';
                        Get.snackbar(
                          '',
                          msg,
                          titleText: const SizedBox.shrink(),
                          messageText: Text(
                            msg,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600),
                          ),
                          backgroundColor: _kGreen,
                          snackPosition: SnackPosition.BOTTOM,
                          margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                          borderRadius: 16,
                          duration: const Duration(seconds: 2),
                          icon: const Icon(Icons.check_circle_rounded,
                              color: Colors.white, size: 20),
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: inCart ? _kGreenL : _kGreen,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18)),
                        elevation: 0,
                      ),
                      child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              inCart
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.add_shopping_cart_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              inCart
                                  ? 'Add Another (PKR ${(_currentEffectivePrice * _qty).toStringAsFixed(0)})'
                                  : 'Add to Cart (PKR ${(_currentEffectivePrice * _qty).toStringAsFixed(0)})',
                              style: const TextStyle(
                                  fontSize: 17, fontWeight: FontWeight.w800),
                            ),
                          ]),
                    ),
                  );
                }),

                // Once this product is in the cart, show its add-ons here
                // too (same widget and cart line as the cart page), so the
                // customer can add extras without leaving the product.
                Obx(() {
                  final idx = cartCtrl.cartItems.indexWhere((e) =>
                      e['name'] == name &&
                      e['selected_size'] == _selectedSize &&
                      e['selected_color'] == _selectedColor);
                  if (idx < 0) return const SizedBox.shrink();
                  final item = cartCtrl.cartItems[idx];
                  return ItemAddonsSection(
                    key: ValueKey('detail_addons_${item['product_id']}_${item['selected_size']}_${item['selected_color']}'),
                    itemIndex: idx,
                    item: item,
                    showSuggestions: false,
                    onAddonChanged: () { if (mounted) setState(() {}); },
                  );
                }),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuantityStepper() {
    Widget btn(IconData icon, String label, VoidCallback? onTap) => Semantics(
          button: true,
          label: label,
          child: Material(
            color: onTap == null ? Colors.grey.shade200 : _kGreen.withValues(alpha: 0.10),
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap == null
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      onTap();
                    },
              child: SizedBox(
                width: 40,
                height: 40,
                child: Icon(icon, size: 20, color: onTap == null ? Colors.grey : _kGreen),
              ),
            ),
          ),
        );

    return Row(
      children: [
        Text('Quantity'.tr,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kText)),
        const Spacer(),
        btn(Icons.remove_rounded, 'Decrease quantity'.tr,
            _qty > 1 ? () => setState(() => _qty--) : null),
        SizedBox(
          width: 48,
          child: Text(
            '$_qty',
            key: const ValueKey('detail_qty'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _kText),
          ),
        ),
        btn(Icons.add_rounded, 'Increase quantity'.tr,
            _qty < _maxQty ? () => setState(() => _qty++) : null),
      ],
    );
  }

  Widget _buildVariantPickers() {
    if (_sizes.isEmpty && _colors.isEmpty) return const SizedBox.shrink();

    Widget header(String title, String? picked) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Text(title.tr,
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w800, color: _kText)),
            if (picked != null) ...[
              const SizedBox(width: 6),
              Text(': ${picked.trd}',
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600, color: _kTextSub)),
            ],
          ]),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (_sizes.isNotEmpty) ...[
        header('Size', _selectedSize),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final s in _sizes)
            GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _selectedSize = _selectedSize == s ? null : s);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                constraints: const BoxConstraints(minWidth: 48),
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _selectedSize == s ? _kGreen : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _selectedSize == s ? _kGreen : Colors.grey.shade300,
                    width: 1.4,
                  ),
                ),
                child: Text(s,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: _selectedSize == s ? Colors.white : _kText,
                    )),
              ),
            ),
        ]),
        const SizedBox(height: 20),
      ],
      if (_colors.isNotEmpty) ...[
        header('Colour', _selectedColor),
        Wrap(spacing: 12, runSpacing: 12, children: [
          for (final c in _colors) _colorOption(c),
        ]),
        const SizedBox(height: 20),
      ],
    ]);
  }

  Widget _colorOption(String name) {
    final swatch = ProductVariants.swatchOf(name);
    final selected = _selectedColor == name;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _selectedColor = selected ? null : name);
      },
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? _kGreen : Colors.transparent,
              width: 2,
            ),
          ),
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: swatch ?? Colors.grey.shade100,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.black12),
            ),
            alignment: Alignment.center,
            child: selected
                ? Icon(Icons.check_rounded,
                    size: 18,
                    color: (swatch ?? Colors.white).computeLuminance() > 0.6
                        ? _kText
                        : Colors.white)
                : swatch == null
                    ? Text(name.isNotEmpty ? name[0].toUpperCase() : '?',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, color: _kTextSub))
                    : null,
          ),
        ),
        const SizedBox(height: 4),
        Text(name.trd,
            style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected ? _kGreen : _kTextSub,
            )),
      ]),
    );
  }

  Widget _buildReviewsSection() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Text('Store Reviews'.tr,
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.w800, color: _kText)),
        const Spacer(),
        Container(
          padding:
              const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: _kSaffron.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.star_rounded, color: _kSaffron, size: 14),
            const SizedBox(width: 4),
            Text(
              '${_rating.toStringAsFixed(1)} / 5 · $_reviewCount',
              style: const TextStyle(
                  color: _kSaffron,
                  fontSize: 12,
                  fontWeight: FontWeight.w800),
            ),
          ]),
        ),
      ]),
      const SizedBox(height: 14),
      if (_reviews.isEmpty)
        Text('No reviews yet'.tr,
            style: TextStyle(fontSize: 13, color: _kText.withValues(alpha: 0.6)))
      else
        ..._reviews.take(3).map(_buildReviewCard),
    ]);
  }

  Widget _buildReviewCard(Map<String, dynamic> review) {
    final reviewer = review['reviewer'] as String? ?? 'Customer';
    final avatar   = review['avatar'] as String? ??
        (reviewer.isNotEmpty ? reviewer[0].toUpperCase() : 'C');
    final rating   = (review['rating'] as num?)?.toInt() ?? 5;
    final comment  = review['comment'] as String? ?? '';
    final date     = review['date'] as String? ?? '';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _kSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _kGreen.withValues(alpha: 0.08)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: _kGreen.withValues(alpha: 0.12),
            child: Text(avatar,
                style: const TextStyle(
                    color: _kGreen,
                    fontWeight: FontWeight.bold,
                    fontSize: 14)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Text(reviewer,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: _kText)),
              Text(date,
                  style:
                      const TextStyle(fontSize: 11, color: _kTextSub)),
            ]),
          ),
          Row(children: List.generate(
            5,
            (i) => Icon(
              i < rating ? Icons.star_rounded : Icons.star_border_rounded,
              color: _kSaffron,
              size: 13,
            ),
          )),
        ]),
        if (comment.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(comment,
              style: const TextStyle(
                  fontSize: 13, color: _kTextSub, height: 1.5)),
        ],
      ]),
    );
  }

  Widget _buildAddonCustomizationSection() {
    if (_loadingAddons) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: _kGreen),
            ),
            SizedBox(width: 8),
            Text('Loading customizations...'.tr, style: TextStyle(fontSize: 12, color: _kTextSub)),
          ],
        ),
      );
    }

    // Optional extras ("Complete your meal" drinks etc.) are not shown here.
    // Only choices the vendor made required stay, so Add to Cart still works.
    final requiredGroups = _addonGroups.where((g) => g.isRequired).toList();
    if (requiredGroups.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.tune_rounded, color: _kGreen, size: 20),
            const SizedBox(width: 8),
            Text(
              'Choose your options'.tr,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kText),
            ),
            const Spacer(),
            if (_chosenAddons.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _kGreen.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '+ PKR ${(_currentEffectivePrice - (widget.product['price'] is num ? (widget.product['price'] as num).toDouble() : double.tryParse(widget.product['price']?.toString() ?? '0') ?? 0.0)).toStringAsFixed(0)}',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _kGreen),
                ),
              ),
          ],
        ),
        // Required groups the customer still has to pick from.
        for (final g in _addonGroups.where((g) => g.isRequired && _pickedIn(g) < g.minSelections))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              const Icon(Icons.info_outline_rounded, size: 14, color: _kSaffron),
              const SizedBox(width: 6),
              Expanded(
                child: Text('${'Choose'.tr} ${g.minSelections}: ${g.name.trd}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _kSaffron)),
              ),
            ]),
          ),
        const SizedBox(height: 12),
        AddonChoiceList(
          groups: requiredGroups,
          qtyOf: (id) => _chosenAddons[id]?.qty ?? 0,
          onSetQty: _setAddonQty,
          green: _kGreen,
          textColor: _kText,
        ),
        if (_chosenAddons.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final a in _chosenAddons.values)
              Container(
                padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFEDF7EE),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: _kGreen.withValues(alpha: 0.25)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('${a.name.trd} ×${a.qty}',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _kGreen)),
                  InkWell(
                    onTap: () => setState(() => _chosenAddons.remove(a.optionId)),
                    child: const Padding(
                      padding: EdgeInsets.all(2),
                      child: Icon(Icons.close_rounded, size: 14, color: _kGreen),
                    ),
                  ),
                ]),
              ),
          ]),
        ],
        const SizedBox(height: 16),
      ],
    );
  }

  int _pickedIn(AddonGroup g) =>
      _chosenAddons.values.where((a) => a.groupId == g.id).fold<int>(0, (s, a) => s + a.qty);

  /// Called by the picker (tile tap / size sheet).
  bool _setAddonQty(AddonGroup group, AddonOption option, int qty) {
    final current = _chosenAddons[option.id]?.qty ?? 0;
    if (qty > current && !_groupHasRoom(group)) return false;
    setState(() {
      if (qty <= 0) {
        _chosenAddons.remove(option.id);
      } else if (_chosenAddons[option.id] != null) {
        _chosenAddons[option.id]!.qty = qty;
      } else {
        _chosenAddons[option.id] = SelectedAddon(
          optionId: option.id,
          groupId: group.id,
          groupName: group.name,
          name: option.name,
          price: option.price,
          qty: qty,
        );
      }
    });
    return true;
  }

  /// Can one more of this group be picked? (vendor's "max choices")
  bool _groupHasRoom(AddonGroup group) {
    final picked = _chosenAddons.values
        .where((a) => a.groupId == group.id)
        .fold<int>(0, (s, a) => s + a.qty);
    if (group.maxSelections > 0 && picked >= group.maxSelections) {
      Get.snackbar(group.name.trd,
          '${'You can choose up to'.tr} ${group.maxSelections} ${'from this group.'.tr}',
          backgroundColor: _kSaffron, colorText: Colors.white, snackPosition: SnackPosition.BOTTOM);
      return false;
    }
    return true;
  }

  Widget _imagePlaceholder(String category) {
    const emojis = {
      'Food': '🍔',
      'Grocery': '🥦',
      'Pharmacy': '💊',
      'Thrift': '👗',
      'Preloved': '♻️',
      'Tailoring': '✂️',
    };
    return Container(
      color: _kGreen.withValues(alpha: 0.10),
      child: Center(
          child: CategoryIcon(
            category: category,
            size: 150,
            radius: 24,
            fallback: Text(emojis[category] ?? '🛍️', style: const TextStyle(fontSize: 72)),
          )),
    );
  }
}
