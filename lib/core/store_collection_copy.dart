import '../services/category_service.dart';

class StoreCollectionCopy {
  final bool isFood;
  const StoreCollectionCopy._(this.isFood);

  static const food = StoreCollectionCopy._(true);
  static const general = StoreCollectionCopy._(false);

  factory StoreCollectionCopy.forCategories(Iterable<String> productCategories, List<ShopCategory>? cats) {
    if (cats == null) return general;
    final names = productCategories.map((c) => c.trim()).where((c) => c.isNotEmpty).toSet();
    if (names.isEmpty) return general;
    return names.every((n) => CategoryService.isFoodCategory(n, cats)) ? food : general;
  }

  String get allTitle => isFood ? 'Main Menu' : 'All Items';
  String allSubtitle(int count, int fromPrice) =>
      isFood ? '$count fresh items · From Rs. $fromPrice' : '$count items · From Rs. $fromPrice';

  String get lowTitle => isFood ? 'Express Picks' : 'Best Value';
  String lowSubtitle(int fromPrice) =>
      isFood ? 'Quick prep · Starting Rs. $fromPrice' : 'Great prices · Starting Rs. $fromPrice';

  String get highTitle => isFood ? 'Chef\'s Specials' : 'Premium Picks';
  String highSubtitle(int fromPrice) =>
      isFood ? 'Signature favourites · From Rs. $fromPrice' : 'Top of the range · From Rs. $fromPrice';

  String get itemsWord => isFood ? 'menu' : 'items';
  String get allItemsHeader => isFood ? 'All Menu Items' : 'All Items';
  String get emptyTitle => isFood ? 'No menu items available yet' : 'No items available yet';
  String searchHint(String store) => isFood ? 'Search in $store menu...' : 'Search in $store...';
}
