import '../../core/dynamic_translator.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../screens/search_screen.dart';
import '../app_network_image.dart';

class CustomerFeaturedSection extends StatelessWidget {
  final List<Map<String, dynamic>> featured;
  final PageController pageController;
  final int featuredIndex;
  final ValueChanged<int> onPageChanged;
  final Color purple;
  final Color saffron;
  final Color textColor;

  const CustomerFeaturedSection({
    super.key,
    required this.featured,
    required this.pageController,
    required this.featuredIndex,
    required this.onPageChanged,
    required this.purple,
    required this.saffron,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 28, 22, 14),
          child: Row(
            children: [
              Text(
                'Featured'.tr,
                style: TextStyle(
                  color: textColor,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [saffron, const Color(0xFFD97706)],
                  ),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'HOT'.tr,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => Get.to(() => const SearchScreen()),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'See all'.tr,
                      style: TextStyle(
                        color: purple,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.arrow_forward_rounded,
                      color: purple,
                      size: 14,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 196,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 360;
              return PageView.builder(
                controller: pageController,
                onPageChanged: onPageChanged,
                itemCount: featured.length,
                padEnds: false,
                physics: const BouncingScrollPhysics(),
                itemBuilder: (_, i) => RepaintBoundary(
                  child: _buildFeaturedCard(featured[i], i, compact),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(
            featured.length,
            (i) => AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: featuredIndex == i ? 22 : 6,
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: featuredIndex == i
                    ? purple
                    : purple.withValues(alpha: 0.20),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFeaturedCard(Map<String, dynamic> item, int index, bool compact) {
    final gradColors = item['gradient'] as List<Color>;
    return AnimatedScale(
      scale: featuredIndex == index ? 1.0 : 0.95,
      duration: const Duration(milliseconds: 300),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(
            colors: gradColors,
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
          ),
          boxShadow: [
            BoxShadow(
              color: gradColors[0].withValues(alpha: 0.35),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Stack(
          children: [
            PositionedDirectional(
              end: -30,
              top: -30,
              child: Container(
                width: 130,
                height: 130,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.10),
                ),
              ),
            ),
            PositionedDirectional(
              end: compact ? 10 : 16,
              top: compact ? 24 : 18,
              bottom: compact ? 24 : 18,
              width: compact ? 112 : 138,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(compact ? 18 : 22),
                child: Builder(
                  builder: (_) {
                    final imageUrl = (item['imageUrl'] as String?) ?? '';
                    if (imageUrl.isEmpty) {
                      return ColoredBox(
                        color: Colors.white.withValues(alpha: 0.10),
                        child: Center(
                          child: Text(
                            item['emoji'] as String,
                            style: TextStyle(fontSize: compact ? 56 : 66),
                          ),
                        ),
                      );
                    }
                    return AppNetworkImage(
                      key: ValueKey('feat_${item['title']}_$imageUrl'),
                      imageUrl: imageUrl,
                      width: compact ? 112 : 138,
                      memCacheWidth: compact ? 224 : 276,
                      fit: BoxFit.cover,
                      fadeInDuration: const Duration(milliseconds: 180),
                      placeholder: (_, __) => ColoredBox(
                        color: Colors.white.withValues(alpha: 0.10),
                        child: const Center(
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white70,
                            ),
                          ),
                        ),
                      ),
                      errorWidget: (_, url, err) {
                        debugPrint('FEATURED IMG ERR: $url -> $err');
                        return ColoredBox(
                          color: Colors.white.withValues(alpha: 0.10),
                          child: Center(
                            child: Text(
                              item['emoji'] as String,
                              style: TextStyle(fontSize: compact ? 56 : 66),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      (item['sub'] as String).trd,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: compact ? 142 : 170,
                    child: Text(
                      (item['title'] as String).trd,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        height: 1.2,
                      ),
                      maxLines: 2,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Text(
                        'PKR ${item['price']}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.add_rounded, size: 13),
                            const SizedBox(width: 3),
                            Text(
                              'Order'.tr,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: gradColors[0],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
