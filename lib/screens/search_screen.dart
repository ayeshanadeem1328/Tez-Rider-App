import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../widgets/app_network_image.dart';
import '../controllers/cart_controller.dart';
import '../controllers/product_controller.dart';
import '../models/product_model.dart';
import '../services/category_service.dart';
import '../services/product_matcher.dart';
import '../services/voice_intents.dart';
import '../widgets/pressable_scale.dart';
import 'product_detail_screen.dart';
import '../core/dynamic_translator.dart';
import '../widgets/category_icon.dart';
import '../widgets/customer/customer_home_palette.dart';
import '../widgets/quick_add_addons_sheet.dart';

// Same scheme as the customer home page.
const _kPurple = CustomerHomePalette.green;
Color get _kBg =>
    Get.isDarkMode ? const Color(0xFF0B1410) : const Color(0xFFF4F8F5);
Color get _kCard => Get.isDarkMode ? const Color(0xFF141F19) : Colors.white;
Color get _kText =>
    Get.isDarkMode ? const Color(0xFFE5EEE8) : const Color(0xFF10231A);
Color get _kTextSub =>
    Get.isDarkMode ? const Color(0xFFADBCB1) : const Color(0xFF5F6F66);
const _kSaffron = Color(0xFFF2994A);
const _kGreen = CustomerHomePalette.greenLight;

class SearchScreen extends StatefulWidget {
  final String? initialQuery;

  final String? initialCategory;

  final List<ProductModel>? voiceResults;

  final String? voiceNote;

  final String? highlightId;

  const SearchScreen({
    super.key,
    this.initialQuery,
    this.initialCategory,
    this.voiceResults,
    this.voiceNote,
    this.highlightId,
  });
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _supabase = Supabase.instance.client;
  final _searchCtrl = TextEditingController();
  final _focusNode = FocusNode();

  List<Map<String, dynamic>> _results = [];
  List<ShopCategory> _categories = CategoryService.fallback;
  bool _loading = false;
  bool _searched = false;

  String? _selectedCategory;
  String? _note;
  String? _highlightId;

  int _resultsVersion = 0;

  @override
  void initState() {
    super.initState();
    final initialQuery = widget.initialQuery?.trim() ?? '';
    _searchCtrl.text = initialQuery;
    _loadAllCategories();
    final voice = widget.voiceResults;
    if (voice != null) {
      _results = voice.where((p) => p.isAvailable).map((p) => p.toJson()).toList();
      _searched = true;
      _note = widget.voiceNote;
      _highlightId = widget.highlightId;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (voice != null) return;
      final cat = widget.initialCategory?.trim() ?? '';
      if (cat.isNotEmpty) {
        _selectCategory(cat);
      } else if (initialQuery.isNotEmpty) {
        _search(initialQuery);
      } else {
        _focusNode.requestFocus();
      }
    });
  }

  void _selectCategory(String name) {
    final products = Get.isRegistered<ProductController>()
        ? ProductController.to.getProductsByCategory(name).where((p) => p.isAvailable).toList()
        : <ProductModel>[];
    VoiceContext.showResults(products, category: name);
    setState(() {
      _selectedCategory = name;
      _searchCtrl.text = '';
      _note = products.isEmpty ? 'No products are available in $name right now.' : null;
      _highlightId = null;
      _results = products.map((p) => p.toJson()).toList();
      _searched = true;
      _loading = false;
      _resultsVersion++;
    });
  }

  Future<void> _loadAllCategories() async {
    final loaded = await CategoryService.load(refresh: true);
    final merged = <ShopCategory>[...loaded];
    final seen = merged.map((c) => c.name.toLowerCase()).toSet();

    if (Get.isRegistered<ProductController>()) {
      for (final p in ProductController.to.products) {
        final name = p.category.trim();
        if (name.isNotEmpty && !CategoryService.isRemoved(name) && seen.add(name.toLowerCase())) {
          merged.add(ShopCategory(name, icon: CategoryService.emojiOf(name, merged)));
        }
      }
    }

    if (mounted) {
      setState(() => _categories = merged);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final q = query.trim();
    if (q.isEmpty) {
      setState(() {
        _results = [];
        _searched = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _searched = true;
    });
    try {
      final data =
          await _supabase
                  .from('products')
                  .select()
                  .like(
                    'image_url',
                    '%/storage/v1/object/%',
                  )
                  .or(
                    'name.ilike.%$q%,description.ilike.%$q%,category.ilike.%$q%',
                  )
                  .order('name')
                  .limit(40)
              as List;
      var rows = data
          .cast<Map<String, dynamic>>()
          .where((r) => r['is_available'] != false)
          .toList();
      String? note;
      if (rows.isEmpty && Get.isRegistered<ProductController>()) {
        final m = ProductMatcher.match(q, ProductController.to.allProducts,
            categoryNames: _categories.map((c) => c.name));
        rows = m.products.map((p) => p.toJson()).toList();
        if (rows.isNotEmpty && !m.isExact) {
          note = 'No exact match for "$q". Showing the closest related products.';
        }
      }
      if (!mounted) return;
      setState(() {
        _results = rows;
        _note = note;
        _selectedCategory = null;
        _highlightId = null;
        _resultsVersion++;
      });
    } catch (_) {
      if (mounted) setState(() => _results = []);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = Get.find<CartController>();

    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: _kPurple,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: Colors.white,
            size: 20,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: TextField(
          controller: _searchCtrl,
          focusNode: _focusNode,
          style: const TextStyle(color: Colors.white, fontSize: 15),
          cursorColor: Colors.white70,
          decoration: InputDecoration(
            // Translucent on the green bar so the white text stays readable.
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.16),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.45)),
            ),
            hintText: 'Search food, groceries, stores...'.tr,
            hintStyle: TextStyle(
              color: Colors.white.withValues(alpha: 0.60),
              fontSize: 14,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            suffixIcon: _searchCtrl.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(
                      Icons.clear_rounded,
                      color: Colors.white70,
                      size: 20,
                    ),
                    onPressed: () {
                      _searchCtrl.clear();
                      _search('');
                    },
                  )
                : null,
          ),
          onChanged: _search,
          onSubmitted: _search,
        ),
      ),
      body: DecoratedBox(
        // Light mode: same mint-to-peach background as the home page.
        decoration: BoxDecoration(
          color: Get.isDarkMode ? _kBg : null,
          gradient: Get.isDarkMode ? null : CustomerHomePalette.bgGradient,
        ),
        child: _loading
            ? const Center(
                child: CircularProgressIndicator(color: _kPurple, strokeWidth: 2),
              )
            : !_searched
            ? _buildSuggestions()
            : _results.isEmpty && _selectedCategory == null && _note == null
            ? _buildEmpty()
            : _buildResults(cart),
      ),
    );
  }

  Widget _buildSuggestions() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Browse Categories'.tr,
            style: TextStyle(
              color: _kText,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 14),
          for (var i = 0; i < _categories.length; i++)
            _buildCategoryCard(_categories[i], i),
        ],
      ),
    );
  }

  // Home-page colours: emerald greens alternating with peach / coral.
  static const _cardStyles = <String, (Color, String)>{
    'food': (Color(0xFFF2994A), 'Restaurants & meals'),
    'grocery': (CustomerHomePalette.green, 'Daily essentials'),
    'pharmacy': (CustomerHomePalette.greenLight, 'Medicines & care'),
    'ice cream': (Color(0xFFE5876F), 'Cones, tubs & shakes'),
    'shopping': (Color(0xFFEF9A55), 'Clothes & more'),
    'electronics': (CustomerHomePalette.greenDark, 'Gadgets & accessories'),
    'preloved': (Color(0xFFE27D6A), 'Good as new'),
    'thrift': (CustomerHomePalette.green, 'Budget finds'),
    'personal errands': (Color(0xFFF2994A), 'A rider does it for you'),
  };

  static const _cardFallbackColors = [
    CustomerHomePalette.green,
    Color(0xFFF2994A),
    CustomerHomePalette.greenLight,
    Color(0xFFE5876F),
    CustomerHomePalette.greenDark,
  ];

  Widget _buildCategoryCard(ShopCategory c, int index) {
    final style = _cardStyles[c.name.trim().toLowerCase()];
    final color = style?.$1 ?? _cardFallbackColors[index % _cardFallbackColors.length];
    final subtitle = style?.$2 ?? 'Shop by category';
    final imageFirst = index.isEven;
    // Light card: a pale tint of the category colour with dark text.
    final dark = Get.isDarkMode;
    final bg = dark ? Color.lerp(color, Colors.black, 0.55)! : Color.lerp(color, Colors.white, 0.80)!;
    final titleColor = dark ? Colors.white : _kText;
    final subColor = dark ? Colors.white.withValues(alpha: 0.80) : _kTextSub;

    final image = Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: CategoryService.avatar(c, size: 58),
    );

    final text = Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            c.name.trd,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: titleColor,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle.trd,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: subColor,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PressableScale(
        onTap: () => _selectCategory(c.name),
        child: Container(
          height: 86,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: bg,
            border: Border.all(color: color.withValues(alpha: 0.18)),
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.12),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: imageFirst
                ? [image, const SizedBox(width: 14), text]
                : [text, const SizedBox(width: 14), image],
          ),
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text('🔍', style: TextStyle(fontSize: 60)),
          const SizedBox(height: 16),
          Text(
            'No results for "${_searchCtrl.text}"',
            style: TextStyle(
              color: _kText,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Try a different name or category.'.tr,
            style: TextStyle(color: _kTextSub, fontSize: 14),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryChips() {
    return SizedBox(
      height: 56,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
        itemCount: _categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final c = _categories[i];
          final sel = _selectedCategory?.toLowerCase() == c.name.toLowerCase();
          return PressableScale(
            onTap: () => _selectCategory(c.name),
            child: AnimatedScale(
              scale: sel ? 1.06 : (_selectedCategory == null ? 1 : 0.95),
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutBack,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                padding: EdgeInsets.symmetric(horizontal: sel ? 16 : 12, vertical: 6),
                decoration: BoxDecoration(
                  color: sel ? _kPurple : _kCard,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: _kPurple.withValues(alpha: sel ? 1 : 0.2)),
                  boxShadow: sel
                      ? [BoxShadow(color: _kPurple.withValues(alpha: 0.25), blurRadius: 10, offset: const Offset(0, 4))]
                      : const [],
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  CategoryService.avatar(c, size: 18),
                  const SizedBox(width: 6),
                  Text(
                    c.name.trd,
                    style: TextStyle(
                      color: sel ? Colors.white : _kPurple,
                      fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
                      fontSize: 12.5,
                    ),
                  ),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildResults(CartController cart) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildCategoryChips(),
        if (_note != null)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: _kPurple.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(children: [
              const Icon(Icons.record_voice_over_rounded, size: 18, color: _kPurple),
              const SizedBox(width: 8),
              Expanded(
                child: Text(_note!, style: TextStyle(color: _kText, fontSize: 12.5, fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          child: Text(
            _selectedCategory != null
                ? '$_selectedCategory · ${_results.length} product${_results.length == 1 ? '' : 's'}'
                : '${_results.length} result${_results.length == 1 ? '' : 's'}',
            style: TextStyle(
              color: _kTextSub,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: AnimatedSwitcher(
            duration: Duration(milliseconds: reduceMotion ? 0 : 280),
            switchInCurve: Curves.easeOutCubic,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween(begin: const Offset(0, 0.03), end: Offset.zero).animate(anim),
                child: child,
              ),
            ),
            child: ListView.builder(
              key: ValueKey(_resultsVersion),
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              itemCount: _results.length,
              itemBuilder: (_, i) {
                final tile = _buildProductTile(_results[i], cart);
                if (reduceMotion || i > 8) return tile;
                return TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: Duration(milliseconds: 260 + i * 60),
                  curve: Curves.easeOutCubic,
                  builder: (_, t, child) => Opacity(
                    opacity: t,
                    child: Transform.translate(offset: Offset(0, 16 * (1 - t)), child: child),
                  ),
                  child: tile,
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  String _storeName(dynamic vendorId) {
    if (!Get.isRegistered<ProductController>()) return '';
    final id = vendorId?.toString() ?? '';
    for (final v in ProductController.to.vendors) {
      if (v.id == id) return v.name;
    }
    return '';
  }

  Widget _buildProductTile(Map<String, dynamic> p, CartController cart) {
    final imageUrl = p['image_url'] as String? ?? '';
    final price = p['price'];
    final highlighted = _highlightId != null && p['id']?.toString() == _highlightId;
    final store = _storeName(p['vendor_id']);

    return PressableScale(
      onTap: () {
        VoiceContext.focus(ProductModel.fromJson(p));
        Get.to(() => ProductDetailScreen(product: p));
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: _kCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: highlighted ? _kPurple : Colors.transparent,
            width: 2,
          ),
          boxShadow: [
            BoxShadow(
              color: _kPurple.withValues(alpha: highlighted ? 0.18 : 0.07),
              blurRadius: highlighted ? 16 : 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(16),
              ),
              child: imageUrl.isNotEmpty
                  ? AppNetworkImage(
                      imageUrl: imageUrl,
                      width: 80,
                      height: 80,
                      memCacheWidth: 160,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => _placeholder(p['category']),
                      errorWidget: (_, __, ___) => _placeholder(p['category']),
                    )
                  : _placeholder(p['category']),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (highlighted)
                      Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: _kPurple,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text('Best match'.tr,
                            style: TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w800)),
                      ),
                    Text(
                      (p['name'] ?? '').toString().trd,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: _kText,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (store.isNotEmpty)
                      Text(
                        store,
                        style: TextStyle(color: _kTextSub, fontSize: 11, fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    const SizedBox(height: 3),
                    if ((p['description'] ?? '').isNotEmpty)
                      Text(
                        p['description'].toString().trd,
                        style: TextStyle(color: _kTextSub, fontSize: 11),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          'PKR $price',
                          style: const TextStyle(
                            color: _kSaffron,
                            fontWeight: FontWeight.w900,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(width: 8),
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
                            (p['category'] ?? '').toString().trd,
                            style: const TextStyle(
                              color: _kPurple,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              child: Material(
                color: _kPurple,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () {
                    cart.addItem({
                      'product_id': p['id'],
                      'name': p['name'],
                      'price': p['price'],
                      'image_url': imageUrl,
                      'vendor_id': p['vendor_id'],
                    });
                    showQuickAddAddonsSheet(productId: (p['id'] ?? '').toString(), name: p['name'].toString(), vendorId: p['vendor_id']?.toString(), category: p['category']?.toString());
                    Get.snackbar(
                      '',
                      '${p['name'].toString().trd} ${'added!'.trd} 🛒',
                      titleText: const SizedBox.shrink(),
                      messageText: Text(
                        '${p['name'].toString().trd} ${'added!'.trd} 🛒',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      backgroundColor: _kGreen,
                      snackPosition: SnackPosition.BOTTOM,
                      margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                      borderRadius: 16,
                      duration: const Duration(seconds: 2),
                      icon: const Icon(
                        Icons.check_circle_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    );
                  },
                  child: const SizedBox(
                    width: 36,
                    height: 36,
                    child: Icon(
                      Icons.add_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _placeholder(String? cat) {
    const map = {
      'Food': '🍔',
      'Grocery': '🥦',
      'Pharmacy': '💊',
      'Thrift': '👗',
      'Preloved': '♻️',
      'Personal Errands': '🛵',
      'Tailoring': '✂️',
      'Ice Cream': '🍦',
    };
    return Container(
      width: 80,
      height: 80,
      color: _kPurple.withValues(alpha: 0.08),
      child: Center(
        child: CategoryIcon(
          category: cat,
          size: 80,
          radius: 0,
          fallback: Text(map[cat] ?? '🛍️', style: const TextStyle(fontSize: 28)),
        ),
      ),
    );
  }
}
