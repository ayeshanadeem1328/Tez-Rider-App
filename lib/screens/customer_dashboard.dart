import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../controllers/current_user_controller.dart';
import '../controllers/auth_controller.dart';
import '../controllers/tez_order_controller.dart';
import '../controllers/cart_controller.dart';
import '../controllers/product_controller.dart';
import '../controllers/notification_controller.dart';
import '../controllers/vendor_info_controller.dart';
import '../controllers/personal_errand_controller.dart';
import '../controllers/voice_controller.dart';
import '../core/feature_flags.dart';
import '../models/product_model.dart';
import '../services/category_service.dart';
import '../services/coupon_service.dart';
import '../widgets/tab_entrance.dart';
import '../widgets/app_drawer.dart';
import '../widgets/customer/customer_bottom_nav.dart';
import '../widgets/customer/customer_categories_bar.dart';
import '../services/local_cache.dart';
import '../widgets/customer/customer_errands_widgets.dart';
import '../widgets/customer/customer_home_palette.dart';
import '../widgets/customer/customer_home_sections.dart';
import '../widgets/customer/customer_orders_widgets.dart';
import '../widgets/customer/customer_product_card.dart';
import '../widgets/customer/customer_profile_tab.dart';
import '../widgets/customer/customer_track_tab.dart';
import '../services/product_mixer.dart';
import '../services/location_personalizer.dart';
import 'customer/saved_addresses_screen.dart';
import 'ai_assistant_screen.dart';
import 'product_screen.dart';
import 'search_screen.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/dynamic_translator.dart';

Color get _kBg => Get.isDarkMode ? const Color(0xFF0B1410) : const Color(0xFFF4F8F5);
Color get _kCard => Get.isDarkMode ? const Color(0xFF141F19) : Colors.white;
Color get _kCardSub => Get.isDarkMode ? const Color(0xFF1B2C22) : const Color(0xFFEFF6F1);
const _kPurple = CustomerHomePalette.green;
const _kPurpleL = CustomerHomePalette.greenLight;
const _kSaffron = Color(0xFFF59E0B);
const _kGreen = Color(0xFF10B981);
const _kPink = Color(0xFFEC4899);
const _kTeal = Color(0xFF06B6D4);
Color get _kText => Get.isDarkMode ? const Color(0xFFE5EEE8) : const Color(0xFF10231A);
Color get _kTextSub => Get.isDarkMode ? const Color(0xFFADBCB1) : const Color(0xFF5F6F66);

class CustomerDashboard extends StatefulWidget {
  const CustomerDashboard({super.key});
  @override
  State<CustomerDashboard> createState() => _CustomerDashboardState();
}

class _CustomerDashboardState extends State<CustomerDashboard> with TickerProviderStateMixin {
  int _tab = 0;
  int _selectedCatIndex = 0;
  int _ordersSubTab = 0;
  List<Map<String, dynamic>> _orders = [];
  List<Map<String, dynamic>> _dbCategories = [];
  bool _ordersLoading = true;
  int? _userId;
  String _profileName = '';
  String _profileImageUrl = '';
  Set<dynamic> _favIds = {};
  Set<String> _iceCreamVendorIds = {};

  final AuthController auth = Get.find<AuthController>();
  final TezOrderController tezCtrl = Get.put(TezOrderController());
  final CartController cart = Get.put(CartController());
  final NotificationController notifCtrl = Get.put(NotificationController());
  final ProductController productCtrl = Get.put(ProductController());
  final VendorInfoController vendorInfoCtrl = Get.put(VendorInfoController());
  final PersonalErrandController errandCtrl = Get.put(PersonalErrandController());
  final _supabase = Supabase.instance.client;

  late AnimationController _heroAnim;
  late AnimationController _navAnim;
  late List<AnimationController> _cardAnims;

  late Animation<double> _heroFade;
  late Animation<Offset> _heroSlide;
  late Animation<double> _navFade;

  final _scrollCtrl = ScrollController();
  int _visibleCount = 12;

  Map<String, dynamic>? _offer;

  bool _showAllStores = true;

  List<ProductModel> _productsFor(String cat) {
    final raw = productCtrl.getProductsByCategory(cat).where(productCtrl.isCustomerVisible).toList();
    final list = _showAllStores
        ? LocationPersonalizer.prioritize(raw, at: vendorInfoCtrl.deliveryPoint.value, reachOf: vendorInfoCtrl.reachOf)
        : LocationPersonalizer.personalize(
            raw,
            at: vendorInfoCtrl.deliveryPoint.value,
            reachOf: vendorInfoCtrl.reachOf,
          );
    return cat == 'All' ? ProductMixer.mix(list, (p) => p.category) : list;
  }

  Future<void> _changeAddress() async {
    await Get.to(() => const SavedAddressesScreen());
    await vendorInfoCtrl.loadDeliveryPoint();
    if (mounted) setState(() => _visibleCount = 12);
  }

  final List<Map<String, dynamic>> _categories = [
    {'name': 'All', 'icon': '🛍️', 'color': _kPurple},
    {'name': 'Food', 'icon': '🍔', 'color': _kSaffron},
    {'name': 'Thrift', 'icon': '👗', 'color': _kPink},
    {'name': 'Preloved', 'icon': '♻️', 'color': Color(0xFF8B5CF6)},
    {'name': 'Pharmacy', 'icon': '💊', 'color': _kTeal},
    {'name': 'Grocery', 'icon': '🥦', 'color': _kGreen},
    {'name': 'Ice Cream', 'icon': '🍦', 'color': _kPink},
    {'name': 'Personal Errands', 'icon': '🛵', 'color': Color(0xFF0EA5E9)},
  ];

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(statusBarColor: Colors.transparent, statusBarIconBrightness: Brightness.dark),
    );

    // After the first frame the header mic exists (it registers the voice controller).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncHeaderMic();
    });

    _heroAnim = AnimationController(vsync: this, duration: const Duration(milliseconds: 350));
    _navAnim = AnimationController(vsync: this, duration: const Duration(milliseconds: 280));

    _cardAnims = List.generate(8, (i) => AnimationController(vsync: this, duration: const Duration(milliseconds: 220)));

    _scrollCtrl.addListener(_onScroll);
    vendorInfoCtrl.loadDeliveryPoint();
    ever(productCtrl.products, (_) {
      final vendorIds = productCtrl.products.map((p) => p.vendorId).toSet();
      vendorInfoCtrl.loadVendorInfo(vendorIds);
    });
    if (productCtrl.products.isNotEmpty) {
      vendorInfoCtrl.loadVendorInfo(productCtrl.products.map((p) => p.vendorId).toSet());
    }

    _heroFade = CurvedAnimation(parent: _heroAnim, curve: Curves.easeOut);
    _heroSlide = Tween<Offset>(
      begin: const Offset(0, -0.12),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _heroAnim, curve: Curves.easeOutCubic));
    _navFade = CurvedAnimation(parent: _navAnim, curve: Curves.easeOut);

    _heroAnim.forward();
    _navAnim.forward();
    for (int i = 0; i < _cardAnims.length; i++) {
      Future.delayed(Duration(milliseconds: i * 25), () {
        if (mounted) _cardAnims[i].forward();
      });
    }

    _loadOrders();
    _loadCustomerName();
    _loadCategories();
    _loadFavourites();
    Future.delayed(const Duration(milliseconds: 800), () {
      if (mounted) _loadOffer();
    });
  }

  Future<void> _loadOffer() async {
    try {
      final offers = await CouponService.getActiveCoupons();
      final unlocked = offers.where((o) => o['unlocked'] != false).toList();
      if (unlocked.isEmpty) return;
      final pick = unlocked.firstWhere(
        (o) => o['first_order_only'] == true,
        orElse: () => unlocked.firstWhere((o) => o['is_loyalty'] != true, orElse: () => unlocked.first),
      );
      if (mounted && (pick['title'] ?? '').toString().trim().isNotEmpty) {
        setState(() => _offer = pick);
      }
    } catch (_) {}
  }

  /// The signed-in customer's `users.id`, from the shared, cached
  /// CurrentUserController (one lookup for the whole app, and it copes with
  /// an email that has more than one role row, where `.maybeSingle()` throws).
  Future<dynamic> _customerId() async {
    final cu = CurrentUserController.to;
    await cu.ensureLoaded();
    return cu.appUserId.value;
  }

  Future<void> _loadFavourites() async {
    try {
      final id = await _customerId();
      if (id == null) return;
      _userId = id;
      final favs = await _supabase.from('favourite').select('product_id').eq('user_id', _userId!) as List;
      if (mounted) {
        setState(() => _favIds = favs.map((f) => f['product_id']).toSet());
      }
    } catch (_) {}
  }

  Future<void> _toggleFavourite(dynamic productId) async {
    if (_userId == null || int.tryParse(productId.toString()) == null) return;
    final pid = int.parse(productId.toString());
    final isFav = _favIds.contains(pid);
    setState(() {
      isFav ? _favIds.remove(pid) : _favIds.add(pid);
    });
    try {
      if (isFav) {
        await _supabase.from('favourite').delete().eq('user_id', _userId!).eq('product_id', pid);
      } else {
        await _supabase.from('favourite').insert({'user_id': _userId!, 'product_id': pid});
      }
    } catch (_) {
      setState(() {
        isFav ? _favIds.add(pid) : _favIds.remove(pid);
      });
    }
  }

  @override
  void dispose() {
    _heroAnim.dispose();
    _navAnim.dispose();
    for (final c in _cardAnims) {
      c.dispose();
    }
    _scrollCtrl.dispose();
    _ordersSub?.cancel();
    if (Get.isRegistered<VoiceController>()) VoiceController.to.micInHeader.value = false;
    super.dispose();
  }

  /// The Home tab has its own mic next to the bell; hide the floating one there.
  void _syncHeaderMic() {
    if (!FeatureFlags.enableAppWideVoice || !Get.isRegistered<VoiceController>()) return;
    VoiceController.to.micInHeader.value = _tab == 0;
  }

  StreamSubscription? _ordersSub;

  void _listenToMyOrders(dynamic userId) {
    if (_ordersSub != null || userId == null) return;
    _ordersSub = _supabase.from('orders').stream(primaryKey: ['id']).eq('user_id', userId).listen((rows) {
      if (!mounted) return;
      final list = rows.map((e) => Map<String, dynamic>.from(e)).toList()
        ..sort((a, b) => (b['created_at'] ?? '').toString().compareTo((a['created_at'] ?? '').toString()));
      setState(() => _orders = list);
    }, onError: (_) {});
  }

  Future<void> _loadOrders() async {
    setState(() => _ordersLoading = true);
    try {
      final id = await _customerId();
      if (id == null) return;
      _userId ??= id;
      errandCtrl.bindCustomerErrands();
      final data =
          await _supabase.from('orders').select().eq('user_id', id).order('created_at', ascending: false) as List;
      if (mounted) setState(() => _orders = data.cast<Map<String, dynamic>>());
      _listenToMyOrders(id);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _ordersLoading = false);
    }
  }

  static const _categoriesCacheKey = 'home_categories';

  Future<void> _loadCategories() async {
    // Last visit's categories first, so the row is there at once.
    if (_dbCategories.isEmpty) {
      final saved = await LocalCache.readRows(_categoriesCacheKey);
      if (saved.isNotEmpty && mounted && _dbCategories.isEmpty) _applyCategoryRows(saved);
    }
    try {
      final data = await _supabase.from('categories').select('name, image_url').order('sort_order') as List;
      if (data.isNotEmpty && mounted) {
        final rows = data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _applyCategoryRows(rows);
        LocalCache.write(_categoriesCacheKey, rows);
      }
    } catch (_) {}
    try {
      final Set<String> iceIds = {};
      try {
        final vRows = await _supabase.from('vendors').select('user_id').ilike('category', '%ice%cream%') as List;
        for (final r in vRows) {
          final vid = r['user_id']?.toString();
          if (vid != null && vid.isNotEmpty) iceIds.add(vid);
        }
      } catch (_) {}
      try {
        final uRows =
            await _supabase.from('users').select('id').eq('role', 'vendor').ilike('store_type', '%ice%cream%') as List;
        for (final r in uRows) {
          final vid = r['id']?.toString();
          if (vid != null && vid.isNotEmpty) iceIds.add(vid);
        }
      } catch (_) {}
      if (iceIds.isNotEmpty && mounted) {
        setState(() => _iceCreamVendorIds = iceIds);
      }
    } catch (_) {}
  }

  String get _myPhoto {
    final shared = CurrentUserController.to.profileImage.value;
    return shared.isNotEmpty ? shared : _profileImageUrl;
  }

  String get _userName =>
      (_profileName.isNotEmpty
              ? _profileName
              : (_supabase.auth.currentUser?.userMetadata?['name'] as String? ?? 'there'))
          .trim()
          .replaceAll(RegExp(r'\s+'), ' ');

  /// Turns category rows (saved or fresh) into the home category row.
  void _applyCategoryRows(List<Map<String, dynamic>> data) {
    final merged = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final raw in data) {
      final rawName = (raw['name'] ?? '').toString().trim();
      final low = rawName.toLowerCase();
      if (CategoryService.isRemoved(low)) continue;
      final normalized = (low == 'tailoring' || low == 'tailor')
          ? <String, dynamic>{'name': 'Personal Errands', 'image_url': null}
          : raw;
      final key = (normalized['name'] ?? '').toString().trim().toLowerCase();
      if (key.isNotEmpty && seen.add(key)) {
        merged.add(normalized);
      }
    }
    for (final f in _categories) {
      final name = (f['name'] ?? '').toString();
      if (name != 'All' && seen.add(name.toLowerCase())) {
        merged.add({
          'name': name,
          'image_url': name == 'Ice Cream'
              ? 'https://images.unsplash.com/photo-1563805042-7684c019e1cb?w=200&h=200&fit=crop'
              : null,
        });
      }
    }
    setState(() => _dbCategories = merged);
  }

  Future<void> _loadCustomerName() async {
    if (_supabase.auth.currentUser?.email == null) return;
    try {
      final cu = CurrentUserController.to;
      await cu.ensureLoaded();
      final name = cu.name.value.trim();
      final imageUrl = cu.profileImage.value.trim();
      if (imageUrl.isNotEmpty && CurrentUserController.to.profileImage.value.isEmpty) {
        CurrentUserController.to.setProfileImage(imageUrl);
      }
      if (mounted && name.isNotEmpty) {
        setState(() {
          if (name.isNotEmpty) _profileName = name.replaceAll(RegExp(r'\s+'), ' ');
          _profileImageUrl = imageUrl;
        });
      }
    } catch (e) {
      debugPrint('Could not load customer display name: $e');
    }
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels > pos.maxScrollExtent - 800) {
      final total = _productsFor(_selectedCatName).length;
      if (_visibleCount < total) setState(() => _visibleCount += 12);
    }
  }

  static bool _isServiceCategory(dynamic name) {
    final low = (name ?? '').toString().trim().toLowerCase();
    return low == 'personal errands' || low == 'tailoring' || low == 'tailor';
  }

  List<Map<String, dynamic>> get _homeCategories {
    final list = _dbCategories.isNotEmpty
        ? [
            <String, dynamic>{'name': 'All', 'image_url': null},
            ..._dbCategories.where((c) => !_isServiceCategory(c['name'])),
          ]
        : _categories
              .where((c) => !_isServiceCategory(c['name']))
              .map((c) => <String, dynamic>{'name': c['name'], 'image_url': null})
              .toList();
    int rank(Map<String, dynamic> c) {
      final n = (c['name'] ?? '').toString().trim().toLowerCase();
      final i = _kCategoryOrder.indexOf(_kCategoryAliases[n] ?? n);
      return i < 0 ? _kCategoryOrder.length : i;
    }

    final indexed = list.asMap().entries.toList()
      ..sort((a, b) {
        final c = rank(a.value).compareTo(rank(b.value));
        return c != 0 ? c : a.key.compareTo(b.key);
      });
    return [for (final e in indexed) e.value];
  }

  static const _kCategoryOrder = <String>[
    'all',
    'food',
    'thrift',
    'preloved',
    'shopping',
    'electronics',
    'pharmacy',
    'grocery',
    'ice cream',
  ];
  static const _kCategoryAliases = <String, String>{
    'groceries': 'grocery',
    'medicines': 'pharmacy',
    'medicine': 'pharmacy',
    'pre-loved': 'preloved',
    'ice-cream': 'ice cream',
    'icecream': 'ice cream',
  };

  String get _selectedCatName {
    final all = _homeCategories;
    return _selectedCatIndex < all.length ? all[_selectedCatIndex]['name'] as String : 'All';
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(statusBarColor: Colors.transparent, statusBarIconBrightness: Brightness.dark),
      child: Scaffold(
        backgroundColor: _kBg,
        drawer: const AppDrawer(),
        extendBody: true,
        body: DecoratedBox(
          // Light mode: mint-to-peach page gradient. Dark mode keeps the flat colour.
          decoration: BoxDecoration(
            color: Get.isDarkMode ? _kBg : null,
            gradient: Get.isDarkMode ? null : CustomerHomePalette.bgGradient,
          ),
          child: IndexedStack(
            index: _tab,
            children: TabEntrance.wrapAll(_tab, [
              _homeTab(),
              _ordersTab(),
              Obx(
                () => CustomerTrackTab(
                  errands: errandCtrl.myErrands.toList(),
                  cardColor: _kCard,
                  textColor: _kText,
                  textSubColor: _kTextSub,
                ),
              ),
              Obx(
                () => CustomerProfileTab(
                  userName: _userName,
                  email: _supabase.auth.currentUser?.email ?? '',
                  ordersCount: _orders.length,
                  profileImageUrl: _myPhoto,
                  purple: _kPurple,
                  purpleLight: _kPurpleL,
                  pink: _kPink,
                  teal: _kTeal,
                  saffron: _kSaffron,
                  cardColor: _kCard,
                  bgColor: _kBg,
                  textColor: _kText,
                  textSubColor: _kTextSub,
                  onRateApp: _rateApp,
                  onConfirmLogout: _confirmLogout,
                ),
              ),
            ]),
          ),
        ),
        bottomNavigationBar: _buildBottomNav(),
      ),
    );
  }

  Widget _buildBottomNav() {
    return FadeTransition(
      opacity: _navFade,
      child: SafeArea(
        child: CustomerBottomNavBar(
          selectedIndex: _tab,
          activeColor: _kPurple,
          inactiveColor: _kTextSub,
          backgroundColor: _kCard,
          onSelect: (index) {
            setState(() => _tab = index);
            _syncHeaderMic();
            if (index == 1) _loadOrders();
          },
        ),
      ),
    );
  }

  Widget _homeTab() {
    return RefreshIndicator(
      color: _kPurple,
      backgroundColor: _kCard,
      onRefresh: () async {
        await productCtrl.refreshProducts();
        _loadOffer();
        setState(() {});
      },
      child: CustomScrollView(
        controller: _scrollCtrl,
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                PositionedDirectional(
                  top: -70,
                  end: -90,
                  child: IgnorePointer(
                    child: Container(
                      width: 300,
                      height: 300,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: CustomerHomePalette.tint(0).withValues(alpha: Get.isDarkMode ? 0.5 : 0.75),
                      ),
                    ),
                  ),
                ),
                PositionedDirectional(
                  top: 170,
                  start: -120,
                  child: IgnorePointer(
                    child: Container(
                      width: 220,
                      height: 220,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: CustomerHomePalette.tint(1).withValues(alpha: Get.isDarkMode ? 0.4 : 0.6),
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  bottom: false,
                  child: FadeTransition(
                    opacity: _heroFade,
                    child: SlideTransition(
                      position: _heroSlide,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Obx(
                            () => CustomerHomeHeader(
                              userName: _userName,
                              profileImageUrl: _myPhoto,
                              notifCtrl: notifCtrl,
                              cart: cart,
                              green: _kPurple,
                              textColor: _kText,
                              textSubColor: _kTextSub,
                              cardColor: _kCard,
                            ),
                          ),
                          CustomerHomeHeadline(textColor: _kText, green: _kPurple),
                          Obx(
                            () => CustomerDeliverToBar(
                              point: vendorInfoCtrl.deliveryPoint.value,
                              needsAddress: vendorInfoCtrl.needsAddress.value,
                              showAllStores: _showAllStores,
                              onToggleAll: () => setState(() {
                                _showAllStores = !_showAllStores;
                                _visibleCount = 12;
                              }),
                              onChangeAddress: _changeAddress,
                              green: _kPurple,
                              cardColor: _kCard,
                              textColor: _kText,
                              textSubColor: _kTextSub,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: CustomerCategoriesBar(
              categories: _homeCategories,
              selectedIndex: _selectedCatIndex,
              onSelectIndex: (i) => setState(() {
                _selectedCatIndex = i;
                _visibleCount = 12;
              }),
              purple: _kPurple,
              cardSubColor: _kCardSub,
              textColor: _kText,
              textSubColor: _kTextSub,
            ),
          ),
          SliverToBoxAdapter(child: Obx(() => _buildTopPicks(_selectedCatName))),
          if (_offer != null)
            SliverToBoxAdapter(
              child: CustomerOfferCard(offer: _offer!, green: _kPurple),
            ),
          SliverToBoxAdapter(
            child: CustomerAssistantCard(
              green: _kPurple,
              cardColor: _kCard,
              textColor: _kText,
              textSubColor: _kTextSub,
              onTap: () => Get.to(() => const AIAssistantScreen()),
            ),
          ),
          SliverToBoxAdapter(child: Obx(() => _buildCategoryShopsSection(_selectedCatName))),
          SliverToBoxAdapter(child: _buildProductsSection()),
          const SliverToBoxAdapter(child: SizedBox(height: 140)),
        ],
      ),
    );
  }

  Widget _buildTopPicks(String catName) {
    if (productCtrl.isLoading.value) {
      return const SizedBox(height: 24);
    }
    final picks = _productsFor(catName).where((p) => p.isAvailable).take(10).toList();
    if (picks.isEmpty) return const SizedBox(height: 8);
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CustomerSectionHeader(
            title: catName == 'All' ? 'Top picks for you'.tr : '${'Top picks in'.tr} ${catName.trd}',
            actionLabel: 'See all',
            onAction: () =>
                Get.to(() => catName == 'All' ? const SearchScreen() : SearchScreen(initialCategory: catName)),
            textColor: _kText,
            textSubColor: _kTextSub,
            green: _kPurple,
          ),
          CustomerProductCarousel(
            products: picks,
            cart: cart,
            vendorInfoCtrl: vendorInfoCtrl,
            green: _kPurple,
            cardColor: _kCard,
            textColor: _kText,
            textSubColor: _kTextSub,
          ),
        ],
      ),
    );
  }

  Widget _buildProductsSection() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                _selectedCatName == 'All'
                    ? 'All items'.tr
                    : ((Get.locale?.languageCode ?? 'en') == 'en'
                          ? 'All $_selectedCatName items'
                          : '${'All items'.tr}: ${_selectedCatName.trd}'),
                style: TextStyle(color: _kText, fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.2),
              ),
              const Spacer(),
              Obx(
                () => Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _kPurple.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${_productsFor(_selectedCatName).length} ${'items'.tr}',
                    style: const TextStyle(color: _kPurple, fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Obx(() {
            if (productCtrl.isLoading.value) return CustomerShimmerGrid(cardSubColor: _kCardSub);
            final products = _productsFor(_selectedCatName);
            if (products.isEmpty) {
              final point = vendorInfoCtrl.deliveryPoint.value;
              final hiddenByLocation =
                  point != null && !_showAllStores && productCtrl.getProductsByCategory(_selectedCatName).isNotEmpty;
              if (hiddenByLocation) {
                final vendorIds = productCtrl.getProductsByCategory(_selectedCatName).map((p) => p.vendorId).toSet();
                return CustomerNoNearbyStores(
                  category: _selectedCatName,
                  placeLabel: point.label,
                  reason: LocationPersonalizer.explainHidden(vendorIds.map(vendorInfoCtrl.reachOf)),
                  green: _kPurple,
                  textColor: _kText,
                  textSubColor: _kTextSub,
                  onShowAll: () => setState(() => _showAllStores = true),
                  onChangeAddress: _changeAddress,
                );
              }
              return CustomerEmptyProductsState(textColor: _kText, textSubColor: _kTextSub);
            }
            return _buildProductGrid(products);
          }),
        ],
      ),
    );
  }

  Widget _buildCategoryShopsSection(String catName) {
    final products = _productsFor(catName);
    final Map<String, List<dynamic>> byVendor = {};
    for (final p in products) {
      byVendor.putIfAbsent(p.vendorId, () => []).add(p);
    }

    if (catName.toLowerCase() == 'ice cream') {
      for (final vid in _iceCreamVendorIds) {
        byVendor.putIfAbsent(vid, () => []);
      }
      for (final v in productCtrl.vendors) {
        final low = v.name.toLowerCase();
        if (low.contains('ice') ||
            low.contains('cream') ||
            low.contains('gelato') ||
            low.contains('kulfi') ||
            low.contains('parlour') ||
            low.contains('scoop')) {
          byVendor.putIfAbsent(v.id, () => []);
        }
      }
      for (final entry in vendorInfoCtrl.vendorInfoMap.entries) {
        final low = entry.value.storeName.toLowerCase();
        if (low.contains('ice') ||
            low.contains('cream') ||
            low.contains('gelato') ||
            low.contains('kulfi') ||
            low.contains('parlour') ||
            low.contains('scoop')) {
          byVendor.putIfAbsent(entry.key, () => []);
        }
      }
    }

    if (!_showAllStores && vendorInfoCtrl.deliveryPoint.value != null) {
      byVendor.removeWhere((vid, _) => vendorInfoCtrl.reachOf(vid)?.serves != true);
    }
    if (catName == 'All' || byVendor.isEmpty) return const SizedBox.shrink();

    final shops = byVendor.entries.map((entry) {
      final vendorId = entry.key;
      final items = entry.value;
      final info = vendorInfoCtrl.infoFor(vendorId);
      final matchedVendor = productCtrl.vendors.where((v) => v.id == vendorId).toList();
      final storeName = (info?.storeName.isNotEmpty == true)
          ? info!.storeName
          : (matchedVendor.isNotEmpty ? matchedVendor.first.name : 'Shop #$vendorId');
      final rating = info?.rating != null ? '${info!.rating!.toStringAsFixed(1)}★' : 'New';
      return ShopBarItem(vendorId: vendorId, storeName: storeName, itemCount: items.length, rating: rating);
    }).toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: CategoryShopsBarList(
        categoryName: catName,
        shops: shops,
        cardColor: _kCard,
        textColor: _kText,
        textSubColor: _kTextSub,
        totalItems: products.length,
      ),
    );
  }

  Widget _buildProductGrid(List products) {
    final shown = products.length > _visibleCount ? products.sublist(0, _visibleCount) : products;

    final grid = LayoutBuilder(
      builder: (context, box) => GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          mainAxisExtent: productGridRowHeight(box.maxWidth),
        ),
        itemCount: shown.length,
        itemBuilder: (_, i) {
          final ProductModel p = shown[i];
          final pid = int.tryParse(p.id);
          return CustomerProductTile(
            product: p,
            vendorInfoCtrl: vendorInfoCtrl,
            onAdd: () => customerQuickAdd(cart, p, _kPurple),
            onOpen: () => customerOpenProduct(p),
            onStoreTap: () {
              final info = vendorInfoCtrl.infoFor(p.vendorId);
              Get.to(
                () => ProductScreen(
                  vendor: {'id': p.vendorId, 'name': (info?.storeName.isNotEmpty == true) ? info!.storeName : 'Store'},
                ),
              );
            },
            isFavourite: pid != null && _favIds.contains(pid),
            onToggleFavourite: () => _toggleFavourite(p.id),
            green: _kPurple,
            cardColor: _kCard,
            textColor: _kText,
            textSubColor: _kTextSub,
          );
        },
      ),
    );

    if (shown.length >= products.length) return grid;
    return Column(
      children: [
        grid,
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
        ),
      ],
    );
  }

  Widget _ordersTab() {
    int completedCount = 0;
    int pendingCount = 0;
    int cancelledCount = 0;
    double totalSpent = 0.0;
    for (final o in _orders) {
      final os = (o['order_status'] ?? 'placed').toString().toLowerCase();
      final ps = (o['payment_status'] ?? 'pending').toString().toLowerCase();
      if (os == 'cancelled' ||
          os == 'rejected' ||
          os == 'refunded' ||
          os == 'failed' ||
          os == 'payment_failed' ||
          ps == 'failed' ||
          ps == 'refunded') {
        cancelledCount++;
      } else if (os == 'delivered') {
        completedCount++;
        totalSpent += (o['amount'] as num?)?.toDouble() ?? 0.0;
      } else {
        pendingCount++;
      }
    }

    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 12),
            child: Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'My Orders'.tr,
                      style: TextStyle(color: _kText, fontSize: 26, fontWeight: FontWeight.w900),
                    ),
                    SizedBox(height: 2),
                    Text(
                      _ordersLoading
                          ? 'Loading live order stats...'
                          : _orders.isEmpty
                          ? '0 orders · No Data Available'
                          : '${_orders.length} total · PKR ${totalSpent.toStringAsFixed(0)} spent',
                      style: TextStyle(color: _kTextSub, fontSize: 13),
                    ),
                  ],
                ),
                const Spacer(),
                GestureDetector(
                  onTap: _loadOrders,
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: _kCard,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(color: _kPurple.withValues(alpha: 0.10), blurRadius: 10, offset: const Offset(0, 4)),
                      ],
                    ),
                    child: Icon(Icons.refresh_rounded, color: _kPurple, size: 20),
                  ),
                ),
              ],
            ),
          ),

          if (!_ordersLoading)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Row(
                children: [
                  CustomerMiniOrderStat(
                    label: 'Done'.tr,
                    value: '$completedCount',
                    color: _kGreen,
                    cardColor: _kCard,
                    textSubColor: _kTextSub,
                  ),
                  const SizedBox(width: 8),
                  CustomerMiniOrderStat(
                    label: 'Active'.tr,
                    value: '$pendingCount',
                    color: _kSaffron,
                    cardColor: _kCard,
                    textSubColor: _kTextSub,
                  ),
                  const SizedBox(width: 8),
                  CustomerMiniOrderStat(
                    label: 'Cancelled'.tr,
                    value: '$cancelledCount',
                    color: _kPink,
                    cardColor: _kCard,
                    textSubColor: _kTextSub,
                  ),
                  const SizedBox(width: 8),
                  CustomerMiniOrderStat(
                    label: 'Spent'.tr,
                    value: 'PKR ${totalSpent.toStringAsFixed(0)}',
                    color: _kPurple,
                    cardColor: _kCard,
                    textSubColor: _kTextSub,
                  ),
                ],
              ),
            ),

          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Row(
              children: [
                Expanded(
                  child: ChoiceChip(
                    label: Center(child: Text('Product Orders (${_orders.length})')),
                    selected: _ordersSubTab == 0,
                    selectedColor: _kPurple,
                    backgroundColor: _kCard,
                    labelStyle: TextStyle(
                      color: _ordersSubTab == 0 ? Colors.white : _kText,
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                    onSelected: (_) => setState(() => _ordersSubTab = 0),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Obx(
                    () => ChoiceChip(
                      label: Center(child: Text('Personal Errands (${errandCtrl.myErrands.length})')),
                      selected: _ordersSubTab == 1,
                      selectedColor: _kPurple,
                      backgroundColor: _kCard,
                      labelStyle: TextStyle(
                        color: _ordersSubTab == 1 ? Colors.white : _kText,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                      onSelected: (_) => setState(() => _ordersSubTab = 1),
                    ),
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: _ordersSubTab == 1
                ? Obx(
                    () => CustomerErrandsList(
                      errands: errandCtrl.myErrands.toList(),
                      cardColor: _kCard,
                      textColor: _kText,
                      textSubColor: _kTextSub,
                    ),
                  )
                : _ordersLoading
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        CircularProgressIndicator(color: _kPurple, strokeWidth: 2),
                        const SizedBox(height: 16),
                        Text('Fetching orders...'.tr, style: TextStyle(color: _kTextSub, fontSize: 14)),
                      ],
                    ),
                  )
                : _orders.isEmpty
                ? CustomerOrdersEmptyState(
                    purple: _kPurple,
                    purpleLight: _kPurpleL,
                    textColor: _kText,
                    textSubColor: _kTextSub,
                    onExploreMenu: () => setState(() => _tab = 0),
                  )
                : RefreshIndicator(
                    color: _kPurple,
                    onRefresh: _loadOrders,
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
                      physics: const BouncingScrollPhysics(),
                      itemCount: _orders.length,
                      itemBuilder: (_, i) => CustomerOrderCard(
                        order: _orders[i],
                        purple: _kPurple,
                        green: _kGreen,
                        saffron: _kSaffron,
                        pink: _kPink,
                        teal: _kTeal,
                        cardColor: _kCard,
                        textColor: _kText,
                        textSubColor: _kTextSub,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _rateApp() async {
    const androidUrl = 'market://details?id=pk.tezrider.app';
    const fallbackUrl = 'https://play.google.com/store/apps/details?id=pk.tezrider.app';
    final uri = Uri.parse(androidUrl);
    final fallback = Uri.parse(fallbackUrl);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      await launchUrl(fallback, mode: LaunchMode.externalApplication);
    }
  }

  void _confirmLogout() {
    HapticFeedback.mediumImpact();
    Get.dialog(
      Dialog(
        backgroundColor: _kCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('🚪', style: TextStyle(fontSize: 48)),
              const SizedBox(height: 16),
              Text(
                'Sign Out?'.tr,
                style: TextStyle(color: _kText, fontSize: 20, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 8),
              Text(
                'You\'ll need to sign in again to access your account.'.tr,
                textAlign: TextAlign.center,
                style: TextStyle(color: _kTextSub, fontSize: 13),
              ),
              const SizedBox(height: 28),
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => Get.back(),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        decoration: BoxDecoration(color: _kBg, borderRadius: BorderRadius.circular(16)),
                        child: Center(
                          child: Text(
                            'Cancel'.tr,
                            style: TextStyle(color: _kTextSub, fontWeight: FontWeight.w700, fontSize: 14),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        Get.back();
                        auth.logout();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        decoration: BoxDecoration(
                          color: _kPink.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: _kPink.withValues(alpha: 0.30)),
                        ),
                        child: Center(
                          child: Text(
                            'Sign Out'.tr,
                            style: TextStyle(color: _kPink, fontWeight: FontWeight.w800, fontSize: 14),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
