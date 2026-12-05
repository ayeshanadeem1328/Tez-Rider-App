import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// One customer review of a product.
class ProductReview {
  final int id;
  final int rating;
  final String? comment;
  final DateTime? createdAt;
  final String reviewerName;
  final bool isMine;

  const ProductReview({
    required this.id,
    required this.rating,
    this.comment,
    this.createdAt,
    required this.reviewerName,
    this.isMine = false,
  });

  factory ProductReview.fromJson(Map<String, dynamic> j) => ProductReview(
        id: (j['id'] as num?)?.toInt() ?? 0,
        rating: ((j['rating'] as num?)?.toInt() ?? 0).clamp(0, 5),
        comment: (j['comment'] as String?)?.trim().isEmpty ?? true ? null : (j['comment'] as String).trim(),
        createdAt: DateTime.tryParse(j['created_at']?.toString() ?? '')?.toLocal(),
        reviewerName: (j['reviewer_name'] ?? 'Customer').toString(),
        isMine: j['is_mine'] == true,
      );
}

/// Average rating of a product and whether the signed-in customer may review it.
class ProductReviewSummary {
  final double average;
  final int count;
  final bool canReview;
  const ProductReviewSummary({this.average = 0, this.count = 0, this.canReview = false});

  factory ProductReviewSummary.fromJson(Map<String, dynamic> j) => ProductReviewSummary(
        average: (j['average'] as num?)?.toDouble() ?? 0,
        count: (j['count'] as num?)?.toInt() ?? 0,
        canReview: j['can_review'] == true,
      );
}

/// A product in a delivered order, with the review already given (if any).
class ReviewableProduct {
  final int productId;
  final String name;
  final String? imageUrl;
  final int? myRating;
  final String? myComment;

  const ReviewableProduct({
    required this.productId,
    required this.name,
    this.imageUrl,
    this.myRating,
    this.myComment,
  });

  factory ReviewableProduct.fromJson(Map<String, dynamic> j) => ReviewableProduct(
        productId: (j['product_id'] as num).toInt(),
        name: (j['name'] ?? 'Item').toString(),
        imageUrl: j['image_url'] as String?,
        myRating: (j['my_rating'] as num?)?.toInt(),
        myComment: j['my_comment'] as String?,
      );
}

/// Product reviews from customers who received the product.
/// All calls go through Supabase functions in
/// migrations/push_reviews_cod_change_migration.sql.
class ProductReviewService {
  ProductReviewService._();

  static SupabaseClient get _db => Supabase.instance.client;

  static int? _id(dynamic v) => v is int ? v : int.tryParse(v?.toString() ?? '');

  static Future<ProductReviewSummary> summary(dynamic productId) async {
    final id = _id(productId);
    if (id == null) return const ProductReviewSummary();
    try {
      final res = await _db.rpc('get_product_review_summary', params: {'p_product_id': id});
      if (res is Map) return ProductReviewSummary.fromJson(Map<String, dynamic>.from(res));
    } catch (e) {
      debugPrint('Review summary failed: $e');
    }
    return const ProductReviewSummary();
  }

  static Future<List<ProductReview>> list(dynamic productId, {int limit = 30}) async {
    final id = _id(productId);
    if (id == null) return const [];
    try {
      final res = await _db.rpc('get_product_reviews', params: {'p_product_id': id, 'p_limit': limit});
      return (res as List? ?? const [])
          .whereType<Map>()
          .map((e) => ProductReview.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (e) {
      debugPrint('Review list failed: $e');
      return const [];
    }
  }

  static Future<List<ReviewableProduct>> forOrder(dynamic orderId) async {
    final id = _id(orderId);
    if (id == null) return const [];
    try {
      final res = await _db.rpc('get_order_reviewable_products', params: {'p_order_id': id});
      return (res as List? ?? const [])
          .whereType<Map>()
          .map((e) => ReviewableProduct.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (e) {
      debugPrint('Reviewable products failed: $e');
      return const [];
    }
  }

  /// Saves (or updates) the customer's review. Returns null on success, or a
  /// message to show.
  static Future<String?> submit({
    required dynamic productId,
    required int rating,
    String? comment,
    dynamic orderId,
  }) async {
    final id = _id(productId);
    if (id == null) return 'Could not save your review.';
    try {
      final res = await _db.rpc('submit_product_review', params: {
        'p_product_id': id,
        'p_rating': rating,
        'p_comment': comment,
        'p_order_id': _id(orderId),
      });
      if (res is Map && res['success'] == true) return null;
      return (res is Map ? res['message'] : null)?.toString() ?? 'Could not save your review.';
    } catch (e) {
      debugPrint('Submit review failed: $e');
      return 'Could not save your review. Check your connection and try again.';
    }
  }
}
