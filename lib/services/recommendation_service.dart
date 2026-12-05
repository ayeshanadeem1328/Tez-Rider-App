import 'package:flutter/foundation.dart';
import '../models/product_model.dart';

class RecommendationService {
  Future<List<ProductModel>> getSmartRecommendations(
    ProductModel product,
    List<ProductModel> allProducts,
  ) async {
    try {
      final productCat = product.category.toLowerCase().trim();

      final recommendations = allProducts
          .where((p) =>
              p.id != product.id &&
              p.category.toLowerCase().trim() == productCat)
          .take(5)
          .toList();

      return recommendations;
    } catch (e) {
      debugPrint('RecommendationService error: $e');
      return [];
    }
  }
}