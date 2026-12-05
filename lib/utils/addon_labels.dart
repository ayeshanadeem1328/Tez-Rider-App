import 'package:flutter/material.dart';
import '../services/complementary_matcher.dart';

/// Heading for the add-on / extras block, worded for the product's category,
/// so clothes don't say "Complete your meal".
class AddonLabels {
  AddonLabels._();

  static ({String title, IconData icon}) of(String category) {
    switch (ComplementaryMatcher.familyOf(category)) {
      case 'food':
        return (title: 'Complete your meal', icon: Icons.restaurant_menu_rounded);
      case 'icecream':
        return (title: 'Add toppings', icon: Icons.icecream_rounded);
      case 'fashion':
        return (title: 'Complete your look', icon: Icons.checkroom_rounded);
      case 'electronics':
        return (title: 'Add accessories', icon: Icons.devices_other_rounded);
      default:
        return (title: 'Add extras', icon: Icons.add_circle_outline_rounded);
    }
  }
}
