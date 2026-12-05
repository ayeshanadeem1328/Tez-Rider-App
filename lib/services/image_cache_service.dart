import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// One on-device image cache for the whole app.
///
/// * Images are kept on disk for 60 days (up to 2000 files), so opening the
///   app again shows product photos, store logos and add-on pictures from
///   the phone instead of downloading them.
/// * [prefetch] downloads images in the background as soon as their URLs are
///   known (e.g. right after the product list loads), so they appear
///   instantly when the user scrolls to them.
///
/// On web the browser's own HTTP cache is used instead.
class AppImageCache {
  AppImageCache._();

  static const _key = 'tezrider_images';

  static final CacheManager manager = CacheManager(
    Config(
      _key,
      stalePeriod: const Duration(days: 60),
      maxNrOfCacheObjects: 2000,
    ),
  );

  static final Set<String> _queued = {};

  /// Downloads up to [max] images into the disk cache, [parallel] at a time.
  /// Already-cached files are not downloaded again. Never throws.
  static Future<void> prefetch(Iterable<String?> urls, {int max = 150, int parallel = 4}) async {
    if (kIsWeb) return;
    final todo = <String>[];
    for (final raw in urls) {
      final u = raw?.trim() ?? '';
      // Unsplash URLs are resized per widget, so their cache key differs.
      if (!u.startsWith('http') || u.contains('images.unsplash.com')) continue;
      if (!_queued.add(u)) continue;
      todo.add(u);
      if (todo.length >= max) break;
    }
    if (todo.isEmpty) return;

    var next = 0;
    Future<void> worker() async {
      while (next < todo.length) {
        final url = todo[next++];
        try {
          await manager.getSingleFile(url);
        } catch (e) {
          _queued.remove(url); // try again next time
          debugPrint('Image prefetch skipped: $e');
        }
      }
    }

    await Future.wait(List.generate(parallel, (_) => worker()));
  }
}
