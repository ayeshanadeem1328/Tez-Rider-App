import 'package:flutter/material.dart';

import '../services/category_service.dart';

/// A category's icon. Categories with a picture bundled in the app (Food)
/// show that picture; every other category shows [fallback] (its existing
/// emoji or Material icon), so nothing changes for them.
class CategoryIcon extends StatelessWidget {
  final String? category;
  final double size;
  final Widget fallback;
  final double radius;

  const CategoryIcon({
    super.key,
    required this.category,
    required this.size,
    required this.fallback,
    this.radius = 10,
  });

  /// True when [category] has a bundled picture.
  static bool hasPicture(String? category) => CategoryService.localIconAsset(category) != null;

  @override
  Widget build(BuildContext context) {
    final asset = CategoryService.localIconAsset(category);
    if (asset == null) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        color: Colors.white,
        // contain: tall pictures (ice cream) are shown whole, not cropped.
        child: Image.asset(
          asset,
          width: size,
          height: size,
          fit: BoxFit.contain,
          cacheWidth: (size * 3).round().clamp(48, 300),
          errorBuilder: (_, __, ___) => fallback,
        ),
      ),
    );
  }
}
