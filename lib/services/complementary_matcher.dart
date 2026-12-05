import '../models/product_model.dart';

class ComplementaryMatcher {
  ComplementaryMatcher._();

  static const _families = <String, Set<String>>{
    'food': {'food', 'restaurant', 'fast food', 'bakery', 'cafe'},
    'icecream': {'ice cream', 'icecream', 'ice-cream', 'desserts'},
    'fashion': {'shopping', 'fashion', 'clothing', 'clothes', 'thrift', 'preloved', 'pre-loved'},
    'electronics': {'electronics', 'electronic', 'gadgets', 'mobiles'},
    'grocery': {'grocery', 'groceries', 'mart', 'supermarket'},
    'pharmacy': {'pharmacy', 'medicines', 'medicine', 'health'},
  };

  static const _roleWords = <String, Map<String, List<String>>>{
    'food': {
      'drink': ['drink', 'juice', 'cola', 'coke', 'pepsi', 'sprite', '7up', 'fanta', 'shake', 'lassi', 'tea', 'chai',
        'coffee', 'water', 'soda', 'smoothie', 'lemonade', 'mojito', 'margarita'],
      'side': ['fries', 'sauce', 'dip', 'mayo', 'ketchup', 'raita', 'salad', 'naan', 'roti', 'bread', 'garlic',
        'nuggets', 'wings', 'coleslaw', 'chutney', 'samosa', 'samosi', 'pakora', 'spring roll'],
      'dessert': ['dessert', 'cake', 'brownie', 'kheer', 'gulab', 'jamun', 'halwa', 'ice cream', 'sundae', 'pastry',
        'donut', 'cookie', 'custard', 'trifle'],
      'main': ['burger', 'pizza', 'biryani', 'karahi', 'handi', 'broast', 'pasta', 'sandwich', 'wrap', 'shawarma',
        'roll', 'steak', 'pulao', 'kebab', 'tikka', 'qorma', 'korma', 'nihari', 'haleem', 'platter', 'meal'],
    },
    'icecream': {
      'addon': ['waffle', 'brownie', 'topping', 'cone', 'sprinkle', 'syrup', 'sauce', 'nuts', 'cookie'],
    },
    'fashion': {
      'accessory': ['bag', 'purse', 'handbag', 'clutch', 'wallet', 'shoe', 'sneaker', 'heel', 'sandal', 'slipper',
        'belt', 'watch', 'cap', 'hat', 'scarf', 'dupatta', 'stole', 'jewel', 'earring', 'necklace', 'bracelet',
        'ring', 'sunglass', 'glasses'],
      'clothing': ['shirt', 'kurta', 'kurti', 'dress', 'jeans', 'trouser', 'pant', 'top', 'shalwar', 'kameez',
        'jacket', 'hoodie', 'sweater', 'frock', 'abaya', 'suit', 'coat', 'skirt', 'blouse', 'tee'],
    },
    'electronics': {
      'accessory': ['charger', 'cable', 'case', 'cover', 'protector', 'earbud', 'earphone', 'headphone', 'airpod',
        'mouse', 'keyboard', 'adapter', 'power bank', 'powerbank', 'stand', 'strap', 'memory', 'sd card', 'usb',
        'bag', 'sleeve', 'hub'],
      'device': ['laptop', 'phone', 'mobile', 'tablet', 'ipad', 'iphone', 'watch', 'tv', 'camera', 'console',
        'computer', 'pc', 'speaker', 'macbook'],
    },
  };

  static const _complements = <String, Map<String, Set<String>>>{
    'food': {
      'main': {'drink', 'side', 'dessert'},
      'side': {'drink', 'main'},
      'drink': {'side', 'dessert', 'main'},
      'dessert': {'drink'},
      '': {'drink', 'side', 'dessert'},
    },
    'icecream': {'': {'addon'}, 'addon': {''}},
    'fashion': {
      'clothing': {'accessory', 'clothing'},
      'accessory': {'clothing', 'accessory'},
      '': {'accessory', 'clothing'},
    },
    'electronics': {
      'device': {'accessory'},
      'accessory': {'device', 'accessory'},
      '': {'accessory'},
    },
  };

  static String familyOf(String category) {
    final c = category.trim().toLowerCase();
    for (final e in _families.entries) {
      if (e.value.contains(c)) return e.key;
    }
    return '';
  }

  static String roleOf(ProductModel p, String family) {
    final text = ' ${p.name} ${p.description} '.toLowerCase();
    final roles = _roleWords[family];
    if (roles == null) return '';
    final order = roles.keys.toList()..sort((a, b) => (b == 'accessory' || b == 'addon' ? 1 : 0)
        .compareTo(a == 'accessory' || a == 'addon' ? 1 : 0));
    for (final role in order) {
      for (final w in roles[role]!) {
        if (RegExp('(^|[^a-z])${RegExp.escape(w)}').hasMatch(text)) return role;
      }
    }
    return '';
  }

  static List<ProductModel> pick(ProductModel main, Iterable<ProductModel> candidates,
      {int limit = 8, bool forceSameStore = false}) {
    final family = familyOf(main.category);
    if (family.isEmpty) return const [];
    final mainRole = roleOf(main, family);
    final sameStoreOnly = forceSameStore || family == 'food' || family == 'icecream';
    final wanted = _complements[family]?[mainRole] ?? _complements[family]?[''];

    final scored = <(ProductModel, int, int)>[];
    var i = 0;
    for (final c in candidates) {
      i++;
      if (c.id == main.id || !c.isAvailable) continue;
      if (familyOf(c.category) != family) continue;
      final sameStore = c.vendorId == main.vendorId;
      if (sameStoreOnly && !sameStore) continue;
      if (family == 'pharmacy' && c.requiresPrescription) continue;

      int score;
      if (wanted == null) {
        score = sameStore ? 2 : 1;
      } else {
        final role = roleOf(c, family);
        if (wanted.contains(role)) {
          score = 3;
        } else if (family == 'food' && sameStore && role != mainRole) {
          score = 1;
        } else {
          continue;
        }
        if (sameStore) score += 1;
      }
      scored.add((c, score, i));
    }
    scored.sort((a, b) {
      final s = b.$2.compareTo(a.$2);
      return s != 0 ? s : a.$3.compareTo(b.$3);
    });
    return [for (final e in scored.take(limit)) e.$1];
  }
}
