import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../core/dynamic_translator.dart';
import '../../models/personal_errand_model.dart';
import '../../screens/customer/personal_errand_tracking_screen.dart';
import '../../screens/customer/personal_errands_screen.dart';
import '../../screens/product_screen.dart';
import 'customer_categories_bar.dart';
import 'customer_home_palette.dart';
import '../category_icon.dart';

class CustomerServiceEntry {
  final String title;
  final String description;
  final IconData icon;
  final String actionLabel;
  final VoidCallback onOpen;

  const CustomerServiceEntry({
    required this.title,
    required this.description,
    required this.icon,
    required this.actionLabel,
    required this.onOpen,
  });
}

class PersonalServicesSection extends StatelessWidget {
  final List<PersonalErrand> errands;
  final Color cardColor;
  final Color textColor;
  final Color textSubColor;

  final bool showHeader;
  final EdgeInsetsGeometry padding;

  const PersonalServicesSection({
    super.key,
    required this.errands,
    required this.cardColor,
    required this.textColor,
    required this.textSubColor,
    this.showHeader = true,
    this.padding = const EdgeInsets.fromLTRB(20, 20, 20, 0),
  });

  static const _accent = Color(0xFF1B5E20);

  static List<CustomerServiceEntry> get services => [
        CustomerServiceEntry(
          title: 'Personal Errands'.tr,
          description: 'Shopping, documents, tailor and store pickups — a rider does it for you.'.tr,
          icon: Icons.two_wheeler_rounded,
          actionLabel: 'Request a Rider'.tr,
          onOpen: () => Get.to(() => const PersonalErrandsScreen()),
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final live = errands.where((e) => e.isLive).toList();
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showHeader) ...[
          Semantics(
            header: true,
            child: Text(
              'Personal Services'.tr,
              style: TextStyle(color: textColor, fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 2),
          Text('Tasks a rider does for you'.tr, style: TextStyle(color: textSubColor, fontSize: 13)),
          const SizedBox(height: 12),
          ],
          for (final s in services) ...[
            CustomerServiceCard(
              entry: s,
              accent: _accent,
              cardColor: cardColor,
              textColor: textColor,
              textSubColor: textSubColor,
            ),
            const SizedBox(height: 10),
          ],
          if (live.isNotEmpty)
            _ActiveErrandRow(errand: live.first, textSubColor: textSubColor, extraCount: live.length - 1),
        ],
      ),
    );
  }
}

class CustomerServiceCard extends StatelessWidget {
  final CustomerServiceEntry entry;
  final Color accent;
  final Color cardColor;
  final Color textColor;
  final Color textSubColor;

  const CustomerServiceCard({
    super.key,
    required this.entry,
    required this.accent,
    required this.cardColor,
    required this.textColor,
    required this.textSubColor,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${entry.title}. ${entry.description}',
      excludeSemantics: true,
      onTap: entry.onOpen,
      child: Material(
        color: cardColor,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: entry.onOpen,
          child: Ink(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: accent.withValues(alpha: 0.18)),
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 12, offset: const Offset(0, 4)),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      // Bundled errands picture; the icon stays as the fallback.
                      clipBehavior: Clip.antiAlias,
                      child: CategoryIcon(
                        category: 'Personal Errands',
                        size: 52,
                        radius: 14,
                        fallback: Icon(entry.icon, color: accent, size: 28),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(entry.title,
                              style: TextStyle(color: textColor, fontSize: 16, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 4),
                          Text(entry.description,
                              style: TextStyle(color: textSubColor, fontSize: 13, height: 1.35)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: entry.onOpen,
                    icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                    label: Text(entry.actionLabel, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActiveErrandRow extends StatelessWidget {
  final PersonalErrand errand;
  final Color textSubColor;
  final int extraCount;

  const _ActiveErrandRow({required this.errand, required this.textSubColor, required this.extraCount});

  @override
  Widget build(BuildContext context) {
    final color = ErrandStatuses.statusColor(errand.status);
    return Semantics(
      button: true,
      label: 'Active errand ${errand.title}, ${ErrandStatuses.label(errand.status)}. Open tracking.',
      excludeSemantics: true,
      child: Material(
        color: const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Get.to(() => PersonalErrandTrackingScreen(errandId: errand.id)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Icon(Icons.circle, size: 10, color: color),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${'Active'.trd}: ${errand.title.trd}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: Color(0xFF14532D)),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${ErrandStatuses.label(errand.status)}'
                          '${extraCount > 0 ? ' · +$extraCount ${'more'.tr}' : ''} · ${'Tap to track'.trd}',
                          style: const TextStyle(fontSize: 12.5, color: Color(0xFF166534)),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: Color(0xFF14532D)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class CustomerErrandsList extends StatelessWidget {
  final List<PersonalErrand> errands;
  final Color cardColor;
  final Color textColor;
  final Color textSubColor;

  const CustomerErrandsList({
    super.key,
    required this.errands,
    required this.cardColor,
    required this.textColor,
    required this.textSubColor,
  });

  static const _purple = Color(0xFF1B5E20);

  @override
  Widget build(BuildContext context) {
    if (errands.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('🛵', style: TextStyle(fontSize: 52)),
              const SizedBox(height: 12),
              Text(
                'No Personal Errands Yet'.tr,
                style: TextStyle(
                    color: textColor,
                    fontSize: 18,
                    fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                'Book a rider for Bazaar shopping, tailor pick & drop, documents or parcels.'.tr,
                textAlign: TextAlign.center,
                style: TextStyle(color: textSubColor, fontSize: 13),
              ),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: () => Get.to(() => const PersonalErrandsScreen()),
                icon: const Icon(Icons.add_rounded),
                label: Text('Book Personal Errand'.tr),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _purple,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
      physics: const BouncingScrollPhysics(),
      itemCount: errands.length,
      itemBuilder: (_, i) {
        final e = errands[i];
        final col = ErrandStatuses.statusColor(e.status);
        return GestureDetector(
          onTap: () =>
              Get.to(() => PersonalErrandTrackingScreen(errandId: e.id)),
          child: Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: col.withValues(alpha: 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(ErrandCategories.emoji(e.category),
                        style: const TextStyle(fontSize: 22)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.title.trd,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: textColor,
                              fontWeight: FontWeight.w800,
                              fontSize: 14.5,
                            ),
                          ),
                          Text(
                            '${'Errand'.trd} #${e.id} · ${e.category.trd}',
                            style: TextStyle(color: textSubColor, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: col.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        ErrandStatuses.label(e.status),
                        style: TextStyle(
                          color: col,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '${e.pickupAddress} → ${e.dropoffAddress}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: textSubColor),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      e.purchasingBudget > 0
                          ? '${'Total'.trd} PKR ${e.totalPayable.toStringAsFixed(0)} (${'incl.'.trd} PKR ${e.purchasingBudget.toStringAsFixed(0)} ${'budget'.trd})'
                          : '${'Total'.trd} PKR ${e.totalPayable.toStringAsFixed(0)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                        color: _purple,
                      ),
                    ),
                    Text(
                      'Track →'.tr,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        color: _purple,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class ShopBarItem {
  final String vendorId;
  final String storeName;
  final int itemCount;
  final String rating;

  const ShopBarItem({
    required this.vendorId,
    required this.storeName,
    required this.itemCount,
    required this.rating,
  });
}

class CategoryShopsBarList extends StatelessWidget {
  final String categoryName;
  final List<ShopBarItem> shops;
  final Color cardColor;
  final Color textColor;
  final Color textSubColor;

  final int? totalItems;

  const CategoryShopsBarList({
    super.key,
    required this.categoryName,
    required this.shops,
    required this.cardColor,
    required this.textColor,
    required this.textSubColor,
    this.totalItems,
  });

  static const _purple = Color(0xFF1B5E20);
  static const _purpleL = Color(0xFF388E3C);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: categoryName.toLowerCase() == 'ice cream'
                          ? 'Ice Cream Parlours & Shops'.trd
                          : '$categoryName Shops'.trd,
                    ),
                    TextSpan(
                      text: ' (${shops.length})',
                      style: TextStyle(color: textSubColor, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: textColor,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              ),
            ),
            if (totalItems != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _purple.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '$totalItems ${totalItems == 1 ? 'item'.tr : 'items'.tr}',
                  style: const TextStyle(color: _purple, fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 92,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: shops.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, idx) {
              final s = shops[idx];
              final accent = CustomerHomePalette.accent(idx);
              return GestureDetector(
                onTap: () => Get.to(
                  () => ProductScreen(
                    vendor: {'id': s.vendorId, 'name': s.storeName},
                    initialCategory: categoryName,
                  ),
                ),
                child: Container(
                  width: 284,
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  decoration: BoxDecoration(
                    color: CustomerHomePalette.softTint(idx.isEven ? 0 : 2),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: cardColor,
                          border: Border.all(color: cardColor, width: 3),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.10),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: CategoryIcon(
                          category: categoryName,
                          size: 40,
                          radius: 12,
                          fallback: Icon(
                            CustomerCategoriesBar.iconFor(categoryName) ?? Icons.storefront_rounded,
                            color: _purpleL,
                            size: 26,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              s.storeName.trd,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: textColor,
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${s.itemCount} ${s.itemCount == 1 ? 'item'.tr : 'items'.tr} • ${s.rating.trd}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: textSubColor,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: accent,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: accent.withValues(alpha: 0.30),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Text(
                          'Menu →'.tr,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
