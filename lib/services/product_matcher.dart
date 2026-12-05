import '../models/product_model.dart';

class ProductMatchResult {
  final List<ProductModel> exact;

  final List<ProductModel> close;

  final String? category;

  final List<String> tokens;

  const ProductMatchResult({
    this.exact = const [],
    this.close = const [],
    this.category,
    this.tokens = const [],
  });

  bool get isEmpty => exact.isEmpty && close.isEmpty;
  bool get isExact => exact.isNotEmpty;
  List<ProductModel> get products => exact.isNotEmpty ? exact : close;
  String get query => tokens.join(' ');
}

class ProductMatcher {
  ProductMatcher._();

  static const stopWords = <String>{
    'show', 'me', 'my', 'i', 'want', 'wanna', 'to', 'see', 'the', 'a', 'an', 'some', 'any',
    'please', 'plz', 'can', 'you', 'could', 'would', 'find', 'search', 'for', 'look', 'looking',
    'get', 'give', 'open', 'display', 'list', 'is', 'are', 'there', 'available', 'do', 'have',
    'order', 'buy', 'need', 'like', 'id', 'all', 'of', 'in', 'on', 'with', 'and', 'it', 'this',
    'that', 'product', 'products', 'item', 'items', 'tell', 'about', 'check', 'let', 'what',
    'mujhe', 'mjhe', 'muje', 'mere', 'mera', 'meri', 'liye', 'lie', 'dikhao', 'dikhado', 'dikha',
    'dikhaen', 'dikhain', 'dikhawo', 'dekhna', 'dekhao', 'chahiye', 'chahye', 'chaiye', 'chahie',
    'karo', 'kar', 'kardo', 'karke', 'kro', 'krdo', 'de', 'dena', 'dedo', 'hai', 'hain', 'kya',
    'ka', 'ki', 'ke', 'ko', 'se', 'mein', 'main', 'pe', 'par', 'koi', 'wala', 'wali', 'wale',
    'show karo', 'batao', 'bata', 'dhoondo', 'dhundo', 'talash', 'mangwao', 'mangwa', 'lao',
    'available hai', 'hy', 'ha',
    // Joining words and ordering phrases, so "biryani aur coke order karna
    // hai" leaves only the product words.
    'aur', 'or', 'und', 'plus', 'also', 'bhi', 'sath', 'saath', 'اور',
    'karna', 'krna', 'kerna', 'karni', 'karne', 'krne', 'karwana', 'mangwana', 'mangwani',
    'lena', 'leni', 'lene', 'chahta', 'chahti', 'chahte', 'hun', 'hoon', 'hu', 'ho', 'he',
    'ye', 'yeh', 'wo', 'woh', 'abhi', 'ich', 'möchte', 'mochte', 'bitte', 'will',
    'hätte', 'gern', 'gerne', 'bestellen', 'kaufen',
  };

  /// Quantity words; they say how many, not which product.
  static const numberWords = <String>{
    'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten',
    'ek', 'aik', 'teen', 'char', 'chaar', 'panch', 'paanch', 'chhe', 'che', 'saat', 'aath', 'nau', 'das',
    'ein', 'eine', 'einen', 'zwei', 'drei', 'vier', 'fünf', 'funf',
  };

  static bool _isQuantity(String t) => numberWords.contains(t) || RegExp(r'^\d+$').hasMatch(t);

  /// Splits a request that names several products ("pizza aur coke",
  /// "2 burgers, fries and a shake") into one piece per product. Pieces
  /// without a product word are dropped. Returns one piece for a single item.
  static List<String> splitItems(String text) {
    final padded = ' ${text.toLowerCase().replaceAll(RegExp(r'[,،;&+]'), ' , ')} ';
    final parts = padded.split(
      RegExp(r'\s(?:and|aur|or|und|plus|also|sath|saath|اور)\s|\s,\s', unicode: true),
    );
    return [
      for (final p in parts)
        if (tokens(p).any((w) => !_isQuantity(w))) p.trim(),
    ];
  }

  /// The quantity said in one item piece: "2 biryani", "do burger", "three coke".
  static int quantityOf(String piece) {
    final words = normalize(piece).split(' ');
    const values = <String, int>{
      'one': 1, 'ek': 1, 'aik': 1, 'ein': 1, 'eine': 1, 'einen': 1,
      'two': 2, 'zwei': 2, 'three': 3, 'teen': 3, 'drei': 3,
      'four': 4, 'char': 4, 'chaar': 4, 'vier': 4, 'five': 5, 'panch': 5, 'paanch': 5,
      'fünf': 5, 'funf': 5, 'six': 6, 'chhe': 6, 'che': 6, 'seven': 7, 'saat': 7,
      'eight': 8, 'aath': 8, 'nine': 9, 'nau': 9, 'ten': 10, 'das': 10,
    };
    for (final w in words) {
      final n = int.tryParse(w) ?? values[w];
      if (n != null) return n.clamp(1, 20);
    }
    // "do" means two only before the item ("do burger"), not in "kar do".
    if (words.isNotEmpty && words.first == 'do' && words.length > 1) return 2;
    return 1;
  }

  static const synonyms = <String, String>{
    'crd': 'cord', 'coord': 'cord', 'kord': 'cord', 'chord': 'cord', 'co-ord': 'cord',
    'dress': 'frock', 'frok': 'frock', 'frack': 'frock',
    'humus': 'hummus', 'hommus': 'hummus', 'houmous': 'hummus', 'hamus': 'hummus',
    'tshirt': 't-shirt', 'tee': 't-shirt',
  };

  static String normalize(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}\s-]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static final RegExp _urduLetters = RegExp(r'[؀-ۿ]');

  /// True when [s] contains Urdu / Arabic script.
  static bool hasUrduScript(String s) => _urduLetters.hasMatch(s);

  static const Map<String, String> _urduToRoman = {
    'آ': 'aa', 'ا': 'a', 'ب': 'b', 'پ': 'p', 'ت': 't', 'ٹ': 't', 'ث': 's', 'ج': 'j', 'چ': 'ch',
    'ح': 'h', 'خ': 'kh', 'د': 'd', 'ڈ': 'd', 'ذ': 'z', 'ر': 'r', 'ڑ': 'r', 'ز': 'z', 'ژ': 'zh',
    'س': 's', 'ش': 'sh', 'ص': 's', 'ض': 'z', 'ط': 't', 'ظ': 'z', 'ع': 'a', 'غ': 'gh', 'ف': 'f',
    'ق': 'q', 'ک': 'k', 'ك': 'k', 'گ': 'g', 'ل': 'l', 'م': 'm', 'ن': 'n', 'ں': 'n', 'و': 'o',
    'ہ': 'h', 'ه': 'h', 'ھ': 'h', 'ۃ': 'h', 'ة': 'h', 'ء': '', 'ی': 'i', 'ي': 'i', 'ئ': 'i',
    'ے': 'e', 'ۓ': 'e', 'ؤ': 'o', 'أ': 'a', 'إ': 'i',
  };

  /// Urdu script to rough Roman letters (ماسک → mask, بریانی → bryani), so a
  /// product named in English can still be found when the speech recogniser
  /// writes Urdu. Close spellings are then caught by [wordMatches].
  static String romanizeUrdu(String s) {
    final b = StringBuffer();
    for (final ch in s.split('')) {
      b.write(_urduToRoman[ch] ?? (_urduLetters.hasMatch(ch) ? '' : ch));
    }
    return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String singular(String t) {
    if (t.length > 4 && t.endsWith('ies')) return '${t.substring(0, t.length - 3)}y';
    if (t.length > 4 &&
        (t.endsWith('sses') || t.endsWith('shes') || t.endsWith('ches') || t.endsWith('xes'))) {
      return t.substring(0, t.length - 2);
    }
    if (t.length > 3 && t.endsWith('s') && !t.endsWith('ss') && !t.endsWith('us') && !t.endsWith('is')) {
      return t.substring(0, t.length - 1);
    }
    return t;
  }

  static String _canon(String t) {
    final s = singular(t);
    return synonyms[s] ?? synonyms[t] ?? s;
  }

  static List<String> tokens(String text, {bool dropStopWords = true}) {
    final out = <String>[];
    for (final raw in normalize(text).split(' ')) {
      if (raw.isEmpty) continue;
      if (dropStopWords && stopWords.contains(raw)) continue;
      out.add(_canon(raw));
    }
    return out;
  }

  static String phonetic(String t) {
    var s = t.toLowerCase().replaceAll('ph', 'f').replaceAll('ck', 'k');
    s = s.replaceAll(RegExp('[cq]'), 'k').replaceAll('z', 's').replaceAll('w', 'v');
    if (s.isEmpty) return s;
    final first = s[0];
    final rest = s.substring(1).replaceAll(RegExp('[aeiouyh]'), '');
    final b = StringBuffer(first);
    for (final ch in rest.split('')) {
      if (b.toString().endsWith(ch)) continue;
      b.write(ch);
    }
    return b.toString();
  }

  static int levenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    final row = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      var prev = row[0];
      row[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final old = row[j];
        final sub = prev + (a[i - 1] == b[j - 1] ? 0 : 1);
        final ins = row[j] + 1;
        final del = row[j - 1] + 1;
        row[j] = sub < ins ? (sub < del ? sub : del) : (ins < del ? ins : del);
        prev = old;
      }
    }
    return row[b.length];
  }

  static bool wordMatches(String q, String p) {
    if (q == p) return true;
    if (q.length >= 3 && p.length >= 3 && phonetic(q) == phonetic(p)) {
      if (levenshtein(q, p) <= (q.length >= 6 ? 2 : 1)) return true;
    }
    if (q.length >= 5 && p.length >= 5 && levenshtein(q, p) <= 1) return true;
    if (q.length >= 8 && p.length >= 8 && levenshtein(q, p) <= 2) return true;
    if (q.length >= 4 && p.startsWith(q)) return true;
    return false;
  }

  static bool _anyWord(String q, List<String> words) => words.any((p) => wordMatches(q, p));

  static String? detectCategory(List<String> queryTokens, Iterable<String> categoryNames) {
    String? best;
    var bestLen = 0;
    for (final c in categoryNames) {
      final ct = tokens(c, dropStopWords: false);
      if (ct.isEmpty) continue;
      if (ct.every((w) => queryTokens.contains(w)) && ct.length > bestLen) {
        best = c;
        bestLen = ct.length;
      }
    }
    return best;
  }

  static ProductMatchResult match(
    String request,
    Iterable<ProductModel> products, {
    Iterable<String> categoryNames = const [],
    String? preferredCategory,
  }) {
    var q = tokens(request).where((w) => !_isQuantity(w)).toList();
    if (q.isEmpty) return const ProductMatchResult();

    final category = detectCategory(q, categoryNames);
    if (category != null) {
      final ct = tokens(category, dropStopWords: false).toSet();
      final rest = q.where((w) => !ct.contains(w)).toList();
      if (rest.isEmpty) {
        return ProductMatchResult(category: category, tokens: q);
      }
      q = rest;
    }

    final exact = <(ProductModel, double)>[];
    final close = <(ProductModel, double)>[];
    final pref = preferredCategory?.trim().toLowerCase();

    for (final p in products) {
      if (!p.isAvailable) continue;
      if (category != null && p.category.trim().toLowerCase() != category.trim().toLowerCase()) continue;

      final name = tokens(p.name, dropStopWords: false);
      if (name.isEmpty) continue;
      final desc = tokens(p.description);
      final cat = tokens(p.category, dropStopWords: false);

      final inName = q.where((w) => _anyWord(w, name)).length;
      final inAll = q.where((w) => _anyWord(w, name) || _anyWord(w, desc) || _anyWord(w, cat)).length;

      final exactWords = q.where(name.contains).length;
      var score = inName * 10 + exactWords * 2 - name.length * 0.5;
      if (pref != null && p.category.trim().toLowerCase() == pref) score += 3;

      if (inName == q.length) {
        exact.add((p, score + 100));
      } else if (inAll == q.length && inName >= 1 && inName * 2 >= q.length) {
        exact.add((p, score + 50));
      } else if (q.length >= 2 && inName >= 1 && inName / q.length >= 0.6) {
        close.add((p, score));
      }
    }

    int cmp((ProductModel, double) a, (ProductModel, double) b) {
      final c = b.$2.compareTo(a.$2);
      return c != 0 ? c : a.$1.name.toLowerCase().compareTo(b.$1.name.toLowerCase());
    }

    exact.sort(cmp);
    close.sort(cmp);
    return ProductMatchResult(
      exact: [for (final e in exact) e.$1],
      close: [for (final e in close) e.$1],
      category: category,
      tokens: q,
    );
  }
}
