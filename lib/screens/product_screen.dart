import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../controllers/cart_controller.dart';
import '../controllers/product_controller.dart';
import '../core/store_collection_copy.dart';
import '../models/product_model.dart';
import '../services/category_service.dart';
import '../widgets/customer/customer_home_sections.dart';
import '../widgets/menu/menu_widgets.dart';
import '../widgets/customer/store_favourite_button.dart';
import 'customer/cart_screen.dart';
import 'product_detail_screen.dart';
import '../core/dynamic_translator.dart';
import '../widgets/quick_add_addons_sheet.dart';

class ProductScreen extends StatefulWidget {
  final Map vendor;
  final String? initialCategory;

  const ProductScreen({
    super.key,
    required this.vendor,
    this.initialCategory,
  });

  @override
  State<ProductScreen> createState() => _ProductScreenState();
}

class _ProductScreenState extends State<ProductScreen> {
  final CartController cart = Get.find<CartController>();
  final ProductController productCtrl = Get.find<ProductController>();
  final TextEditingController _searchCtrl = TextEditingController();

  String _selectedCollectionKey = 'All';
  String _searchQuery = '';

  List<ShopCategory>? _categories;

  // Same light scheme as the customer home page.
  static const _bg = Color(0xFFF4F8F5);
  static const _dark = Color(0xFF10231A);
  static const _green = Color(0xFF1E7A4C);

  // Banner cards show a pale tint of these (peach / mint / coral).
  static const List<Color> _bannerColors = [
    Color(0xFFF2994A),
    Color(0xFF2E9E66),
    Color(0xFFE5876F),
    Color(0xFFEFA25C),
    Color(0xFF1E7A4C),
  ];

  @override
  void initState() {
    super.initState();
    final init = widget.initialCategory?.trim() ?? '';
    if (init.isNotEmpty && init.toLowerCase() != 'all') {
      _selectedCollectionKey = init;
    }
    CategoryService.load().then((cats) {
      if (mounted) setState(() => _categories = cats);
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  StoreCollectionCopy _copyFor(List<ProductModel> products) =>
      StoreCollectionCopy.forCategories(products.map((p) => p.category), _categories);

  List<MenuSectionBanner> _buildBanners(List<ProductModel> allProducts, StoreCollectionCopy copy) {
    final Map<String, List<ProductModel>> byCat = {};
    for (final p in allProducts) {
      final cat = p.category.trim().isEmpty ? (copy.isFood ? 'Menu' : 'Other') : p.category.trim();
      byCat.putIfAbsent(cat, () => []).add(p);
    }

    if (byCat.length > 1) {
      final entries = byCat.entries.toList();
      return List.generate(entries.length, (i) {
        final e = entries[i];
        final minPrice = e.value
            .map((p) => p.price)
            .reduce((a, b) => a < b ? a : b)
            .toInt();
        return MenuSectionBanner(
          key: e.key,
          title: e.key,
          subtitle: '${e.value.length} items · Starting Rs. $minPrice',
          color: _bannerColors[i % _bannerColors.length],
          items: e.value,
        );
      });
    }

    final sortedByPrice = [...allProducts]
      ..sort((a, b) => a.price.compareTo(b.price));
    final half = (allProducts.length / 2).ceil().clamp(1, allProducts.length);
    final expressItems = sortedByPrice.take(half).toList();
    final specialItems = sortedByPrice.reversed.take(half).toList();

    return [
      MenuSectionBanner(
        key: 'All',
        title: copy.allTitle,
        subtitle: copy.allSubtitle(allProducts.length, sortedByPrice.first.price.toInt()),
        color: _bannerColors[0],
        items: allProducts,
      ),
      if (expressItems.isNotEmpty && allProducts.length >= 2)
        MenuSectionBanner(
          key: '__express__',
          title: copy.lowTitle,
          subtitle: copy.lowSubtitle(expressItems.first.price.toInt()),
          color: _bannerColors[1],
          items: expressItems,
        ),
      if (specialItems.isNotEmpty && allProducts.length >= 3)
        MenuSectionBanner(
          key: '__specials__',
          title: copy.highTitle,
          subtitle: copy.highSubtitle(specialItems.last.price.toInt()),
          color: _bannerColors[2],
          items: specialItems,
        ),
    ];
  }

  List<ProductModel> _resolveVisibleProducts(
    List<ProductModel> allProducts,
    List<MenuSectionBanner> banners,
  ) {
    List<ProductModel> base = allProducts;
    if (_selectedCollectionKey != 'All') {
      final matched = banners.firstWhereOrNull(
        (b) => b.key.toLowerCase() == _selectedCollectionKey.toLowerCase(),
      );
      if (matched != null) {
        base = matched.items;
      } else {
        final byCat = allProducts
            .where((p) =>
                p.category.toLowerCase() ==
                _selectedCollectionKey.toLowerCase())
            .toList();
        base = byCat.isNotEmpty ? byCat : allProducts;
      }
    }

    if (_searchQuery.isEmpty) return base;
    final q = _searchQuery.toLowerCase();
    return base
        .where((p) =>
            p.name.toLowerCase().contains(q) ||
            p.description.toLowerCase().contains(q) ||
            p.category.toLowerCase().contains(q))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final storeName = (widget.vendor['name'] ?? 'Menu').toString();

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              color: _dark, size: 20),
          onPressed: () => Get.back(),
        ),
        title: Text(
          storeName.trd,
          style: const TextStyle(
              color: _dark, fontWeight: FontWeight.w900, fontSize: 19),
        ),
        actions: [
          StoreFavouriteButton(
            vendorId: (widget.vendor['id'] ?? '').toString(),
            storeName: storeName,
            color: _dark,
          ),
          Obx(
            () => IconButton(
              onPressed: () => Get.to(() => CartScreen()),
              icon: Stack(
                clipBehavior: Clip.none,
                children: [
                  const Icon(Icons.shopping_bag_outlined, color: _dark),
                  if (cart.totalItems > 0)
                    PositionedDirectional(
                      end: -4,
                      top: -4,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                            color: _green, shape: BoxShape.circle),
                        child: Text(
                          '${cart.totalItems}',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Obx(() {
        if (productCtrl.isLoading.value) {
          return const Center(
              child: CircularProgressIndicator(color: _green));
        }

        final allVendorProducts = productCtrl
            .getProductsForVendor(widget.vendor['id']?.toString() ?? '');
        final copy = _copyFor(allVendorProducts);
        if (allVendorProducts.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(copy.isFood ? Icons.restaurant_menu_rounded : Icons.storefront_rounded,
                    size: 76, color: Colors.grey.shade300),
                const SizedBox(height: 16),
                Text(copy.emptyTitle,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text('This shop hasn\'t added any items yet.'.tr,
                    style: TextStyle(color: Colors.grey)),
              ],
            ),
          );
        }

        final banners = _buildBanners(allVendorProducts, copy);
        final visibleProducts =
            _resolveVisibleProducts(allVendorProducts, banners);

        return CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border:
                        Border.all(color: Colors.black.withValues(alpha: 0.08)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _searchQuery = v.trim()),
                    decoration: InputDecoration(
                      hintText: copy.searchHint(storeName),
                      hintStyle: TextStyle(
                          color: Colors.grey.shade500, fontSize: 13.5),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded,
                                  color: Colors.grey),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : const Icon(Icons.search_rounded, color: _dark),
                    ),
                  ),
                ),
              ),
            ),
            if (_searchQuery.isEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, i) {
                      final banner = banners[i];
                      final selected = _selectedCollectionKey.toLowerCase() ==
                          banner.key.toLowerCase();
                      return VisualMenuBannerCard(
                        banner: banner,
                        imageOnLeft: i.isEven,
                        selected: selected,
                        onTap: () => setState(() => _selectedCollectionKey =
                            selected ? 'All' : banner.key),
                      );
                    },
                    childCount: banners.length,
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _searchQuery.isNotEmpty
                            ? 'Search Results (${visibleProducts.length})'
                            : _selectedCollectionKey == 'All'
                                ? '${copy.allItemsHeader} (${visibleProducts.length})'
                                : '${banners.firstWhereOrNull((b) => b.key.toLowerCase() == _selectedCollectionKey.toLowerCase())?.title ?? _selectedCollectionKey} (${visibleProducts.length})',
                        style: const TextStyle(
                            color: _dark,
                            fontSize: 16.5,
                            fontWeight: FontWeight.w900),
                      ),
                    ),
                    if (_selectedCollectionKey != 'All')
                      TextButton.icon(
                        onPressed: () =>
                            setState(() => _selectedCollectionKey = 'All'),
                        icon: const Icon(Icons.grid_view_rounded, size: 15),
                        label: Text('Show All'.tr,
                            style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                  ],
                ),
              ),
            ),
            if (visibleProducts.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(
                    child: Text('No matching items found.'.tr,
                        style: TextStyle(color: Colors.grey, fontSize: 14)),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                sliver: SliverLayoutBuilder(builder: (context, box) => SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    mainAxisExtent: productGridRowHeight(box.crossAxisExtent),
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (_, i) {
                      final p = visibleProducts[i];
                      return CustomerProductTile(
                        product: p,
                        subtitle: p.description.trim().isNotEmpty
                            ? p.description.trim()
                            : p.category,
                        onOpen: () => Get.to(
                            () => ProductDetailScreen(product: p.toJson())),
                        onAdd: () {
                          // Size / colour must be picked on the product page.
                          if (p.sizes.isNotEmpty || p.colors.isNotEmpty) {
                            Get.to(() => ProductDetailScreen(product: p.toJson()));
                            return;
                          }
                          cart.addItem(p.toJson());
                          showQuickAddAddonsSheet(productId: p.id.toString(), name: p.name, vendorId: p.vendorId.toString(), category: p.category);
                          Get.snackbar(
                            'Added to Cart'.tr,
                            '${p.name.trd} ${'added successfully'.trd}',
                            backgroundColor: _green,
                            colorText: Colors.white,
                            snackPosition: SnackPosition.BOTTOM,
                            margin: const EdgeInsets.all(16),
                          );
                        },
                        green: _green,
                        cardColor: Colors.white,
                        textColor: _dark,
                        textSubColor: const Color(0xFF6B6B8A),
                      );
                    },
                    childCount: visibleProducts.length,
                  ),
                )),
              ),
          ],
        );
      }),
    );
  }
}
