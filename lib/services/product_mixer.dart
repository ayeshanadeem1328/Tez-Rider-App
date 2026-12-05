class ProductMixer {
  ProductMixer._();

  static const fashionCategories = <String>{
    'thrift',
    'preloved',
    'shopping',
    'fashion',
    'clothing',
    'clothes',
    'apparel',
  };

  static String _norm(String c) => c.trim().toLowerCase();

  static bool isFood(String category) => _norm(category) == 'food';

  static bool isFashion(String category) => fashionCategories.contains(_norm(category));

  static List<T> mix<T>(List<T> items, String Function(T) categoryOf, {int lead = 8}) {
    if (items.length < 2) return List<T>.of(items);

    final buckets = <String, List<T>>{};
    for (final it in items) {
      buckets.putIfAbsent(_norm(categoryOf(it)), () => <T>[]).add(it);
    }
    if (buckets.length < 2) return List<T>.of(items);

    final cursor = <String, int>{for (final k in buckets.keys) k: 0};
    bool hasNext(String k) => cursor[k]! < buckets[k]!.length;
    T take(String k) {
      final i = cursor[k]!;
      cursor[k] = i + 1;
      return buckets[k]![i];
    }

    final food = buckets.keys.where(isFood).toList();
    final fashion = buckets.keys.where(isFashion).toList();
    final out = <T>[];

    if (food.isNotEmpty && fashion.isNotEmpty) {
      var f = 0;
      var nextFood = true;
      while (out.length < lead) {
        if (nextFood) {
          final k = food.firstWhere(hasNext, orElse: () => '');
          if (k.isEmpty) break;
          out.add(take(k));
        } else {
          String? k;
          for (var i = 0; i < fashion.length; i++) {
            final cand = fashion[(f + i) % fashion.length];
            if (hasNext(cand)) {
              k = cand;
              f = (f + i + 1) % fashion.length;
              break;
            }
          }
          if (k == null) break;
          out.add(take(k));
        }
        nextFood = !nextFood;
      }
    }

    final order = <String>[
      ...food,
      ...fashion,
      ...buckets.keys.where((k) => !isFood(k) && !isFashion(k)),
    ];
    while (out.length < items.length) {
      for (final k in order) {
        if (hasNext(k)) out.add(take(k));
      }
    }
    return out;
  }
}
