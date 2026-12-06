import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lottie/lottie.dart';

import '../../controllers/cart_controller.dart';
import '../../controllers/notification_controller.dart';
import '../../controllers/voice_controller.dart';
import '../../core/feature_flags.dart';
import '../../controllers/vendor_info_controller.dart';
import '../../models/product_model.dart';
import '../../screens/customer/cart_screen.dart';
import '../../screens/customer/coupons_screen.dart';
import '../../screens/customer/notifications_screen.dart';
import '../../screens/product_detail_screen.dart';
import '../../screens/search_screen.dart';
import '../../services/location_personalizer.dart';
import '../../core/dynamic_translator.dart';
import '../app_network_image.dart';
import '../pressable_scale.dart';
import 'customer_categories_bar.dart';
import 'customer_home_palette.dart';
import '../category_icon.dart';
import '../quick_add_addons_sheet.dart';

class CustomerHomeHeader extends StatelessWidget {
  final String userName;
  final String profileImageUrl;
  final NotificationController notifCtrl;
  final CartController cart;
  final Color green;
  final Color textColor;
  final Color textSubColor;
  final Color cardColor;

  const CustomerHomeHeader({
    super.key,
    required this.userName,
    required this.profileImageUrl,
    required this.notifCtrl,
    required this.cart,
    required this.green,
    required this.textColor,
    required this.textSubColor,
    required this.cardColor,
  });

  static String greetingFor(DateTime now) {
    final h = now.hour;
    if (h < 12) return 'Good morning'.tr;
    if (h < 17) return 'Good afternoon'.tr;
    return 'Good evening'.tr;
  }

  @override
  Widget build(BuildContext context) {
    final first = userName.trim().split(' ').first.trd;
    final named = first.isNotEmpty && first.toLowerCase() != 'there';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Row(
        children: [
          Builder(
            builder: (ctx) => Semantics(
              button: true,
              label: 'Open menu'.tr,
              child: GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  Scaffold.of(ctx).openDrawer();
                },
                child: Container(
                  width: 50,
                  height: 50,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: cardColor,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.10),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Container(
                    decoration: BoxDecoration(shape: BoxShape.circle, color: green),
                    clipBehavior: Clip.antiAlias,
                    child: profileImageUrl.isNotEmpty
                        ? AppNetworkImage(
                            imageUrl: profileImageUrl,
                            width: 44,
                            height: 44,
                            fit: BoxFit.cover,
                            memCacheWidth: 144,
                          )
                        : const Icon(Icons.person_outline_rounded, color: Colors.white, size: 26),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${greetingFor(DateTime.now())}${named ? ', $first' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: textSubColor, fontSize: 12.5, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(
                  'Welcome to Tez Rider'.tr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: textColor, fontSize: 17.5, fontWeight: FontWeight.w800, letterSpacing: -0.2),
                ),
              ],
            ),
          ),
          if (FeatureFlags.enableAppWideVoice) ...[
            HeaderVoiceMic(green: green, cardColor: cardColor),
            const SizedBox(width: 6),
          ],
          Obx(
            () => _roundAction(
              icon: Icons.notifications_none_rounded,
              tooltip: 'Notifications'.tr,
              badge: notifCtrl.unreadCount.value,
              onTap: () => Get.to(() => NotificationsScreen()),
            ),
          ),
          const SizedBox(width: 6),
          _roundAction(icon: Icons.search_rounded, tooltip: 'Search'.tr, onTap: () => Get.to(() => const SearchScreen())),
          const SizedBox(width: 6),
          Obx(
            () => _roundAction(
              icon: Icons.shopping_bag_outlined,
              tooltip: 'Cart'.tr,
              badge: cart.totalItems,
              filled: true,
              onTap: () => Get.to(() => const CartScreen()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _roundAction({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    int badge = 0,
    bool filled = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: PressableScale(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: SizedBox(
          width: 42,
          height: 42,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: filled ? green : cardColor,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: filled ? green.withValues(alpha: 0.30) : Colors.black.withValues(alpha: 0.07),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Icon(icon, color: filled ? Colors.white : textColor, size: 20),
              ),
              if (badge > 0)
                PositionedDirectional(
                  end: -2,
                  top: -2,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: CustomerHomePalette.saffron,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: cardColor, width: 1.5),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      badge > 99 ? '99+' : '$badge',
                      style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small mic in the home header (next to the bell). Same action as the
/// floating mic; changes colour while listening / thinking / speaking.
class HeaderVoiceMic extends StatelessWidget {
  final Color green;
  final Color cardColor;
  const HeaderVoiceMic({super.key, required this.green, required this.cardColor});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<VoiceController>()) {
      Get.put(VoiceController(), permanent: true);
    }
    final voice = VoiceController.to;
    return Obx(() {
      if (!voice.isVoiceEnabled.value) return const SizedBox.shrink();
      final s = voice.status.value;
      final active = s == VoiceStatus.listening || s == VoiceStatus.speaking;
      final busy = s == VoiceStatus.thinking;
      final error = s == VoiceStatus.error;
      final bg = active
          ? green
          : busy
              ? CustomerHomePalette.orange
              : error
                  ? const Color(0xFFD64545)
                  : green.withValues(alpha: 0.12);
      final fg = (active || busy || error) ? Colors.white : green;
      final icon = s == VoiceStatus.speaking
          ? Icons.volume_up_rounded
          : busy
              ? Icons.hourglass_top_rounded
              : error
                  ? Icons.mic_off_rounded
                  : Icons.mic_rounded;
      return Tooltip(
        message: 'Voice assistant'.tr,
        child: Semantics(
          button: true,
          label: 'Voice assistant'.tr,
          child: PressableScale(
            onTap: () {
              HapticFeedback.selectionClick();
              voice.toggleListening();
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: bg,
                shape: BoxShape.circle,
                border: Border.all(color: cardColor, width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: (active ? green : Colors.black).withValues(alpha: active ? 0.30 : 0.06),
                    blurRadius: active ? 12 : 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Icon(icon, size: 18, color: fg),
            ),
          ),
        ),
      );
    });
  }
}

class CustomerHomeHeadline extends StatelessWidget {
  final Color textColor;
  final Color green;
  const CustomerHomeHeadline({super.key, required this.textColor, required this.green});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final size = width < 360 ? 25.0 : 29.0;
    final style = TextStyle(
      color: textColor,
      fontSize: size,
      fontStyle: FontStyle.italic,
      fontWeight: FontWeight.w900,
      height: 1.22,
      letterSpacing: -0.6,
    );
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
      child: Semantics(
        header: true,
        child: RichText(
          textScaler: scaler,
          text: TextSpan(
            style: style,
            children: [
              TextSpan(text: 'One fleet. '.tr),
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: CustomerHomePalette.highlight,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'Every errand.'.tr,
                    textScaler: scaler,
                    style: style.copyWith(color: green),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CustomerSectionHeader extends StatelessWidget {
  final String title;
  final String? count;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Widget? trailing;
  final Color textColor;
  final Color textSubColor;
  final Color green;

  const CustomerSectionHeader({
    super.key,
    required this.title,
    this.count,
    this.actionLabel,
    this.onAction,
    this.trailing,
    required this.textColor,
    required this.textSubColor,
    required this.green,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 12, 10),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: title.trd),
                  if (count != null)
                    TextSpan(
                      text: ' ($count)',
                      style: TextStyle(color: textSubColor, fontWeight: FontWeight.w700),
                    ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: textColor, fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.2),
            ),
          ),
          if (trailing != null) Padding(padding: const EdgeInsetsDirectional.only(end: 8), child: trailing!),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(foregroundColor: green, padding: const EdgeInsets.symmetric(horizontal: 8)),
              child: Text('${actionLabel!.trd} →', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
            ),
        ],
      ),
    );
  }
}

const double kProductTileHeight = 222;

const double _kTileChrome = 110;

double productTileImageHeight(double tileWidth) => ((tileWidth - 16) * 0.8).clamp(112.0, 200.0).toDouble();

double productTileHeightFor(double tileWidth) => productTileImageHeight(tileWidth) + _kTileChrome;

double productGridRowHeight(double gridWidth, {double spacing = 12}) => productTileHeightFor((gridWidth - spacing) / 2);

class CustomerProductTile extends StatelessWidget {
  final ProductModel product;
  final VoidCallback onAdd;
  final VoidCallback onOpen;
  final VendorInfoController? vendorInfoCtrl;

  final String? subtitle;
  final VoidCallback? onStoreTap;
  final bool? isFavourite;
  final VoidCallback? onToggleFavourite;
  final Color green;
  final Color cardColor;
  final Color textColor;
  final Color textSubColor;
  final double? width;
  final int? accentIndex;

  const CustomerProductTile({
    super.key,
    required this.product,
    required this.onAdd,
    required this.onOpen,
    this.vendorInfoCtrl,
    this.subtitle,
    this.onStoreTap,
    this.isFavourite,
    this.onToggleFavourite,
    required this.green,
    required this.cardColor,
    required this.textColor,
    required this.textSubColor,
    this.width,
    this.accentIndex,
  });

  static String displayName(String n) {
    final t = n.trim();
    return t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
  }

  static const _pink = Color(0xFFEC4899);

  Widget _imageFallback(String category) {
    final icon = CustomerCategoriesBar.iconFor(category);
    return Container(
      color: green.withValues(alpha: 0.10),
      alignment: Alignment.center,
      child: CategoryIcon(
        category: category,
        size: 72,
        radius: 16,
        fallback: icon != null
            ? Icon(icon, color: green, size: 40)
            : Text(CustomerCategoriesBar.emojiFor(category), style: const TextStyle(fontSize: 36)),
      ),
    );
  }

  Widget _subtitleLine() {
    final style = TextStyle(color: textSubColor, fontSize: 11.5);
    if (subtitle != null) {
      return Text(subtitle!.trd, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    }
    final ctrl = vendorInfoCtrl;
    if (ctrl == null) {
      return Text(product.category.trd, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    }
    return Obx(() {
      final info = ctrl.infoFor(product.vendorId);
      ctrl.deliveryPoint.value;
      final reach = ctrl.reachOf(product.vendorId);
      final pos = ctrl.customerPosition.value;
      final km = reach?.distanceKm ?? info?.nearestBranch(pos?.latitude, pos?.longitude)?.distanceKm;
      final parts = <String>[
        ((info?.storeName.isNotEmpty == true) ? info!.storeName : product.category).trd,
        if (info?.rating != null) '★ ${info!.rating!.toStringAsFixed(1)}',
        if (km != null) '${km.toStringAsFixed(1)} km',
      ];
      final text = Text(parts.join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
      return onStoreTap == null ? text : GestureDetector(onTap: onStoreTap, child: text);
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w =
            width ?? (constraints.hasBoundedWidth && constraints.maxWidth.isFinite ? constraints.maxWidth : 156.0);
        if (accentIndex != null) return _pickCard(w, productTileHeightFor(w));
        return _card(productTileImageHeight(w), productTileHeightFor(w));
      },
    );
  }

  Widget _addButton() => Semantics(
    button: true,
    label: '${'Add'.tr} ${product.name.trd} ${'to cart'.tr}',
    child: Material(
      color: green,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onAdd,
        child: const SizedBox(width: 34, height: 34, child: Icon(Icons.add_rounded, color: Colors.white, size: 20)),
      ),
    ),
  );

  Widget _pickCard(double w, double tileHeight) {
    final p = product;
    final panel = CustomerHomePalette.accent(accentIndex!);
    final panelHeight = (tileHeight - 106).clamp(104.0, 200.0).toDouble();
    final circle = (panelHeight - 18).clamp(84.0, w - 28).toDouble();
    return PressableScale(
      onTap: onOpen,
      child: Container(
        width: width,
        height: tileHeight,
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.07), blurRadius: 14, offset: const Offset(0, 5)),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: panelHeight,
              width: double.infinity,
              color: panel,
              alignment: Alignment.center,
              child: Container(
                width: circle,
                height: circle,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  border: Border.all(color: Colors.white, width: 4),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 12, offset: const Offset(0, 5)),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: p.imageUrl.isNotEmpty
                    ? AppNetworkImage(
                        imageUrl: p.imageUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 360,
                        errorWidget: (_, __, ___) => _imageFallback(p.category),
                      )
                    : _imageFallback(p.category),
              ),
            ),
            Expanded(
              child: Builder(
                builder: (context) => MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.15,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName(p.name).trd,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: textColor, fontWeight: FontWeight.w800, fontSize: 15),
                        ),
                        Padding(padding: const EdgeInsets.only(top: 2), child: _subtitleLine()),
                        const Spacer(),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'PKR ${p.price.toStringAsFixed(0)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: green, fontWeight: FontWeight.w900, fontSize: 15),
                              ),
                            ),
                            _addButton(),
                          ],
                        ),
                      ],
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

  Widget _card(double imageHeight, double tileHeight) {
    final p = product;
    return PressableScale(
      onTap: onOpen,
      child: Container(
        width: width,
        height: tileHeight,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 12, offset: const Offset(0, 4)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                height: imageHeight,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (p.imageUrl.isNotEmpty)
                      ColoredBox(
                        color: Colors.white,
                        // contain: the whole product shows inside the card, nothing cut off.
                        child: SizedBox.expand(
                          child: AppNetworkImage(
                            imageUrl: p.imageUrl,
                            fit: BoxFit.contain,
                            memCacheWidth: 480,
                            errorWidget: (_, __, ___) => _imageFallback(p.category),
                          ),
                        ),
                      )
                    else
                      _imageFallback(p.category),
                    if (onToggleFavourite != null)
                      PositionedDirectional(
                        top: 6,
                        end: 6,
                        child: Semantics(
                          button: true,
                          label: isFavourite == true ? 'Remove from favourites'.trd : 'Add to favourites'.trd,
                          child: Material(
                            color: Colors.white.withValues(alpha: 0.92),
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                onToggleFavourite!();
                              },
                              child: Padding(
                                padding: const EdgeInsets.all(6),
                                child: Icon(
                                  isFavourite == true ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                  color: _pink,
                                  size: 18,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                displayName(p.name).trd,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: textColor, fontWeight: FontWeight.w700, fontSize: 14),
              ),
            ),
            Padding(padding: const EdgeInsets.fromLTRB(2, 2, 2, 0), child: _subtitleLine()),
            const Spacer(),
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 2),
                    child: Text(
                      'PKR ${p.price.toStringAsFixed(0)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: green, fontWeight: FontWeight.w800, fontSize: 14),
                    ),
                  ),
                ),
                _addButton(),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

void customerQuickAdd(CartController cart, ProductModel p, Color green) {
  HapticFeedback.mediumImpact();
  // Clothes etc. need a size / colour picked on the product page first.
  if (p.sizes.isNotEmpty || p.colors.isNotEmpty) {
    customerOpenProduct(p);
    return;
  }
  cart.addItem({
    'product_id': p.id,
    'name': p.name,
    'price': p.price,
    'image_url': p.imageUrl,
    'vendor_id': p.vendorId,
  });
  showQuickAddAddonsSheet(productId: p.id.toString(), name: p.name, vendorId: p.vendorId.toString(), category: p.category);
  Get.snackbar(
    '',
    '${p.name.trd} ${'added to cart!'.trd} 🛒',
    titleText: const SizedBox.shrink(),
    messageText: Text(
      '${p.name.trd} ${'added to cart!'.trd} 🛒',
      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
    ),
    backgroundColor: green,
    snackPosition: SnackPosition.BOTTOM,
    margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
    borderRadius: 16,
    duration: const Duration(seconds: 2),
    icon: const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
  );
}

void customerOpenProduct(ProductModel p) => Get.to(
  () => ProductDetailScreen(product: p.toJson()),
);

class CustomerProductCarousel extends StatelessWidget {
  final List<ProductModel> products;
  final CartController cart;
  final VendorInfoController vendorInfoCtrl;
  final Color green;
  final Color cardColor;
  final Color textColor;
  final Color textSubColor;

  const CustomerProductCarousel({
    super.key,
    required this.products,
    required this.cart,
    required this.vendorInfoCtrl,
    required this.green,
    required this.cardColor,
    required this.textColor,
    required this.textSubColor,
  });

  static const double _kPickWidth = 168;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: productTileHeightFor(_kPickWidth) + 16,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 2, 20, 14),
        itemCount: products.length,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (_, i) {
          final p = products[i];
          return CustomerProductTile(
            width: _kPickWidth,
            accentIndex: i,
            product: p,
            vendorInfoCtrl: vendorInfoCtrl,
            onAdd: () => customerQuickAdd(cart, p, green),
            onOpen: () => customerOpenProduct(p),
            green: green,
            cardColor: cardColor,
            textColor: textColor,
            textSubColor: textSubColor,
          );
        },
      ),
    );
  }
}

class CustomerOfferCard extends StatelessWidget {
  final Map<String, dynamic> offer;
  final Color green;
  const CustomerOfferCard({super.key, required this.offer, required this.green});

  @override
  Widget build(BuildContext context) {
    final title = (offer['title'] ?? '').toString();
    final code = (offer['code'] ?? '').toString();
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 4, 28, 16),
      child: PressableScale(
        onTap: () => Get.to(() => const CouponsScreen()),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(
              colors: [CustomerHomePalette.greenDark, CustomerHomePalette.greenLight],
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
            ),
            boxShadow: [
              BoxShadow(
                color: CustomerHomePalette.green.withValues(alpha: 0.25),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              PositionedDirectional(
                end: -30,
                top: -30,
                child: Container(
                  width: 110,
                  height: 110,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.14)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                child: Row(
                  children: [
                    // Small gift animation on the start side; the text moves
                    // over just enough to keep both clear.
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.10),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: ClipOval(
                        child: Lottie.asset(
                          'assets/lottie/rewards.json',
                          fit: BoxFit.cover,
                          repeat: true,
                          errorBuilder: (_, __, ___) =>
                              const Icon(Icons.card_giftcard_rounded, color: CustomerHomePalette.green, size: 22),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              code.isEmpty ? 'Special for you'.tr : '${'Special for you'.tr} · $code',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            title.trd,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              height: 1.15,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.12),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: const Icon(Icons.arrow_forward_rounded, color: CustomerHomePalette.green, size: 18),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CustomerAssistantCard extends StatelessWidget {
  final Color green;
  final Color cardColor;
  final Color textColor;
  final Color textSubColor;
  final VoidCallback onTap;

  const CustomerAssistantCard({
    super.key,
    required this.green,
    required this.cardColor,
    required this.textColor,
    required this.textSubColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 18),
      child: PressableScale(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: green,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [BoxShadow(color: green.withValues(alpha: 0.28), blurRadius: 16, offset: const Offset(0, 8))],
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: CustomerHomePalette.cream, borderRadius: BorderRadius.circular(13)),
                child: Icon(Icons.auto_awesome_rounded, color: green, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ask Tez AI'.tr,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Get help finding products, stores and orders'.tr,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.82), fontSize: 12, height: 1.25),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 30,
                height: 30,
                decoration: const BoxDecoration(color: CustomerHomePalette.cream, shape: BoxShape.circle),
                child: Icon(Icons.arrow_forward_rounded, color: green, size: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CustomerDeliverToBar extends StatelessWidget {
  final DeliveryPoint? point;
  final bool needsAddress;
  final bool showAllStores;
  final VoidCallback onToggleAll;
  final VoidCallback onChangeAddress;
  final Color green;
  final Color cardColor;
  final Color textColor;
  final Color textSubColor;

  const CustomerDeliverToBar({
    super.key,
    required this.point,
    required this.needsAddress,
    required this.showAllStores,
    required this.onToggleAll,
    required this.onChangeAddress,
    required this.green,
    required this.cardColor,
    required this.textColor,
    required this.textSubColor,
  });

  @override
  Widget build(BuildContext context) {
    final p = point;
    final title = p == null
        ? 'Add your delivery address'.tr
        : (p.fromSavedAddress ? '${'Deliver to'.tr} · ${p.label.trd}' : '${'Deliver to'.tr} · ${'Current location'.tr}');
    final subtitle = p == null
        ? 'See stores that deliver to you'.tr
        : (p.fromSavedAddress
              ? (p.address.isEmpty ? 'Saved address'.tr : p.address)
              : 'Save an address for accurate delivery'.tr);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Row(
        children: [
          Expanded(
            child: PressableScale(
              onTap: onChangeAddress,
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: (needsAddress && p == null) ? Colors.orange.withValues(alpha: 0.5) : Colors.transparent,
                  ),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 14, offset: const Offset(0, 5)),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: CustomerHomePalette.tint(1),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(
                        p == null ? Icons.add_location_alt_outlined : Icons.location_on_rounded,
                        color: green,
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: textColor, fontWeight: FontWeight.w800, fontSize: 13.5),
                          ),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: textSubColor, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.keyboard_arrow_down_rounded, color: textSubColor),
                  ],
                ),
              ),
            ),
          ),
          if (p != null) ...[
            const SizedBox(width: 10),
            Tooltip(
              message: showAllStores ? 'Showing all stores'.trd : 'Showing stores that deliver here'.trd,
              child: PressableScale(
                onTap: onToggleAll,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 21),
                  decoration: BoxDecoration(
                    color: showAllStores ? green : cardColor,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: green.withValues(alpha: showAllStores ? 1 : 0.30)),
                    boxShadow: [
                      BoxShadow(
                        color: showAllStores ? green.withValues(alpha: 0.28) : Colors.black.withValues(alpha: 0.05),
                        blurRadius: 14,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: Text(
                    showAllStores ? 'All stores'.tr : 'Nearby'.tr,
                    style: TextStyle(
                      color: showAllStores ? Colors.white : green,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class CustomerNoNearbyStores extends StatelessWidget {
  final String category;
  final String placeLabel;

  final String? reason;
  final Color green;
  final Color textColor;
  final Color textSubColor;
  final VoidCallback onShowAll;
  final VoidCallback onChangeAddress;

  const CustomerNoNearbyStores({
    super.key,
    required this.category,
    required this.placeLabel,
    this.reason,
    required this.green,
    required this.textColor,
    required this.textSubColor,
    required this.onShowAll,
    required this.onChangeAddress,
  });

  @override
  Widget build(BuildContext context) {
    final what = category == 'All' ? 'stores' : '$category stores';
    final headline = 'No $what deliver to $placeLabel yet'.trd;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        children: [
          Icon(Icons.location_off_outlined, color: textSubColor, size: 44),
          const SizedBox(height: 10),
          Text(
            headline,
            textAlign: TextAlign.center,
            style: TextStyle(color: textColor, fontWeight: FontWeight.w800, fontSize: 15),
          ),
          const SizedBox(height: 4),
          if (reason != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                reason!.trd,
                textAlign: TextAlign.center,
                style: TextStyle(color: textColor, fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          Text(
            'Try another address, or browse all stores.'.tr,
            textAlign: TextAlign.center,
            style: TextStyle(color: textSubColor, fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            children: [
              OutlinedButton(onPressed: onChangeAddress, child: Text('Change address'.tr)),
              ElevatedButton(
                onPressed: onShowAll,
                style: ElevatedButton.styleFrom(backgroundColor: green, foregroundColor: Colors.white),
                child: Text('Show all stores'.tr),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
