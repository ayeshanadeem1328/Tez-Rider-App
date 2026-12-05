import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:flutter/material.dart';

import '../services/image_cache_service.dart';

class AppNetworkImage extends StatelessWidget {
  final String imageUrl;
  final double? width;
  final double? height;
  final BoxFit? fit;
  final int? memCacheWidth;
  final Duration fadeInDuration;
  final Widget Function(BuildContext context, String url)? placeholder;
  final Widget Function(BuildContext context, String url, Object error)? errorWidget;

  const AppNetworkImage({
    super.key,
    required this.imageUrl,
    this.width,
    this.height,
    this.fit,
    this.memCacheWidth,
    this.fadeInDuration = const Duration(milliseconds: 120),
    this.placeholder,
    this.errorWidget,
  });

  String _optimizedUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.contains('images.unsplash.com')) {
      final targetW = _effectiveCacheWidth().clamp(200, 640);
      final uri = Uri.tryParse(trimmed);
      if (uri != null) {
        final params = Map<String, String>.from(uri.queryParameters);
        params['w'] = targetW.toString();
        params['q'] ??= '75';
        params['auto'] ??= 'format';
        return uri.replace(queryParameters: params).toString();
      }
    }
    return trimmed;
  }

  int _effectiveCacheWidth() {
    if (memCacheWidth != null && memCacheWidth! > 0) return memCacheWidth!;
    if (width != null && width!.isFinite && width! > 0) {
      return (width! * 2).round().clamp(140, 720);
    }
    return 440;
  }

  @override
  Widget build(BuildContext context) {
    final resolvedUrl = _optimizedUrl(imageUrl);
    if (resolvedUrl.isEmpty) {
      return errorWidget == null
          ? const SizedBox.shrink()
          : errorWidget!(context, imageUrl, 'Empty image URL');
    }

    if (kIsWeb) {
      final img = Image.network(
        resolvedUrl,
        key: ValueKey('web_img_$resolvedUrl'),
        width: width,
        height: height,
        fit: fit,
        gaplessPlayback: false,
        filterQuality: FilterQuality.low,
        webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
        errorBuilder: (context, error, stack) {
          debugPrint('IMG ERR: $resolvedUrl -> $error');
          return errorWidget == null
              ? const SizedBox.shrink()
              : errorWidget!(context, resolvedUrl, error);
        },
      );
      if (placeholder == null) return img;
      return Stack(
        key: ValueKey('web_stack_$resolvedUrl'),
        fit: StackFit.passthrough,
        alignment: Alignment.center,
        children: [
          placeholder!(context, resolvedUrl),
          img,
        ],
      );
    }

    final cacheW = _effectiveCacheWidth();
    return CachedNetworkImage(
      imageUrl: resolvedUrl,
      cacheManager: AppImageCache.manager,
      width: width,
      height: height,
      fit: fit,
      memCacheWidth: cacheW,
      maxWidthDiskCache: (cacheW * 1.5).round().clamp(240, 960),
      fadeInDuration: fadeInDuration,
      fadeOutDuration: const Duration(milliseconds: 80),
      placeholder: placeholder,
      errorWidget: errorWidget,
    );
  }
}