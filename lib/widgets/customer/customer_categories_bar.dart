import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:shimmer/shimmer.dart';
import '../../screens/customer/personal_errands_screen.dart';
import '../../services/category_service.dart';
import '../app_network_image.dart';
import 'customer_home_palette.dart';
import '../../core/dynamic_translator.dart';

class CustomerCategoriesBar extends StatelessWidget {
  final List<Map<String, dynamic>> categories;
  final int selectedIndex;
  final ValueChanged<int> onSelectIndex;
  final Color purple;
  final Color cardSubColor;
  final Color textColor;
  final Color textSubColor;

  const CustomerCategoriesBar({
    super.key,
    required this.categories,
    required this.selectedIndex,
    required this.onSelectIndex,
    required this.purple,
    required this.cardSubColor,
    required this.textColor,
    required this.textSubColor,
  });

  static String emojiFor(String name) {
    const map = {
      'All': '🛍️',
      'Food': '🍔',
      'Grocery': '🥦',
      'Pharmacy': '💊',
      'Ice Cream': '🍦',
      'Thrift': '👗',
      'Preloved': '♻️',
      'Personal Errands': '🛵',
      'Errands': '🛵',
      'Tailoring': '✂️',
    };
    return map[name] ?? '🛍️';
  }

  static IconData? iconFor(String name) {
    final n = name.toLowerCase();
    if (n == 'all') return Icons.shopping_bag_outlined;
    if (n.contains('food') || n.contains('restaurant')) return Icons.restaurant_rounded;
    if (n.contains('electronic') || n.contains('mobile') || n.contains('gadget')) return Icons.laptop_rounded;
    if (n.contains('preloved')) return Icons.sell_outlined;
    if (n.contains('thrift') || n.contains('fashion') || n.contains('cloth')) return Icons.checkroom_rounded;
    if (n.contains('pharma') || n.contains('medic')) return Icons.medication_outlined;
    if (n.contains('grocer') || n.contains('mart')) return Icons.local_grocery_store_outlined;
    if (n.contains('ice cream')) return Icons.icecream_outlined;
    if (n.contains('flower')) return Icons.local_florist_outlined;
    if (n.contains('bak') || n.contains('cake')) return Icons.cake_outlined;
    if (n.contains('errand') || n.contains('tailor')) return Icons.two_wheeler_rounded;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return SizedBox(
      height: 118,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
        itemCount: categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, i) {
          final c = categories[i];
          final name = c['name'] as String;
          final imageUrl = (c['image_url'] as String?)?.trim();
          // Icons bundled in the app win over downloaded ones.
          final asset = CategoryService.localIconAsset(name);
          final hasImage = asset != null || (imageUrl != null && imageUrl.isNotEmpty);
          final sel = selectedIndex == i;
          final icon = iconFor(name);
          // Tiles cycle through three colours so neighbours never match.
          final catColor = CustomerHomePalette.categoryColor(i);
          final tint = CustomerHomePalette.categoryTint(i);

          final fallback = Center(
            child: icon != null
                ? Icon(icon, size: 28, color: catColor)
                : Text(emojiFor(name), style: const TextStyle(fontSize: 28)),
          );

          return Semantics(
            button: true,
            selected: sel,
            label: '$name category',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                final low = name.toLowerCase().trim();
                if (low == 'personal errands' || low == 'tailoring' || low == 'tailor') {
                  Get.to(
                    () => PersonalErrandsScreen(
                      initialCategory: low.contains('tailor') ? 'Tailor' : null,
                    ),
                  );
                  return;
                }
                onSelectIndex(i);
              },
              child: SizedBox(
                width: 76,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedScale(
                      scale: sel && !reduceMotion ? 1.05 : 1,
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutBack,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        width: 72,
                        height: 72,
                        // Round tile with a thin outline; pictures fill the
                        // circle instead of sitting inside a thick tinted frame.
                        // Coloured disc and ring; pictures sit on a white
                        // centre so their own white backgrounds blend in.
                        decoration: BoxDecoration(
                          color: tint,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: sel ? catColor : catColor.withValues(alpha: 0.45),
                            width: sel ? 2.5 : 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: catColor.withValues(alpha: sel ? 0.30 : 0.10),
                              blurRadius: sel ? 12 : 6,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: asset != null
                            ? Padding(
                                padding: const EdgeInsets.all(5),
                                child: ClipOval(
                                  child: ColoredBox(
                                    color: Colors.white,
                                    // Small inset so the corners of square
                                    // pictures aren't cut by the circle;
                                    // contain keeps tall ones (ice cream) whole.
                                    child: Padding(
                                      padding: const EdgeInsets.all(6),
                                      child: Image.asset(
                                        asset,
                                        width: double.infinity,
                                        height: double.infinity,
                                        fit: BoxFit.contain,
                                        cacheWidth: 200,
                                        errorBuilder: (_, __, ___) => fallback,
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            : hasImage
                            ? Padding(
                                padding: const EdgeInsets.all(5),
                                child: ClipOval(
                                  child: AppNetworkImage(
                                    imageUrl: imageUrl!,
                                    memCacheWidth: 200,
                                    fit: BoxFit.cover,
                                    placeholder: (_, __) => Shimmer.fromColors(
                                      baseColor: Colors.grey.shade200,
                                      highlightColor: Colors.grey.shade100,
                                      child: Container(color: Colors.white),
                                    ),
                                    errorWidget: (_, __, ___) => fallback,
                                  ),
                                ),
                              )
                            : fallback,
                      ),
                    ),
                    const SizedBox(height: 8),
                    AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 220),
                      style: TextStyle(
                        color: sel ? catColor : textSubColor,
                        fontSize: 12,
                        fontWeight: sel ? FontWeight.w800 : FontWeight.w500,
                      ),
                      child: Text(name.trd, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
