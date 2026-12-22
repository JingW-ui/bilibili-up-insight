import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../cache/image_cache.dart';
import '../cache/image_cache_store.dart';

/// 带内存 + 磁盘缓存的网络图片：再次进入页面时直接复用，不再重新下载。
class CachedImage extends StatefulWidget {
  const CachedImage(
    this.url, {
    super.key,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.cacheWidth,
    this.errorBuilder,
    this.placeholderBuilder,
  });

  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final int? cacheWidth;
  final ImageErrorWidgetBuilder? errorBuilder;
  final WidgetBuilder? placeholderBuilder;

  @override
  State<CachedImage> createState() => _CachedImageState();
}

class _CachedImageState extends State<CachedImage> {
  Uint8List? _bytes;
  Object? _error;
  StackTrace? _stack;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void didUpdateWidget(covariant CachedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _prepare();
    }
  }

  void _prepare() {
    _seq++;
    _bytes = null;
    _error = null;
    _stack = null;
    if (!kImageDiskCacheSupported || widget.url.isEmpty) return;
    final Uint8List? cached = AppImageCache.peek(
      AppImageCache.keyOf(widget.url),
    );
    if (cached != null) {
      _bytes = cached;
      return;
    }
    _fetch(_seq);
  }

  Future<void> _fetch(int seq) async {
    try {
      final Uint8List bytes = await AppImageCache.load(widget.url);
      if (!mounted || seq != _seq) return;
      setState(() {
        _bytes = bytes;
        _error = null;
        _stack = null;
      });
    } catch (e, s) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _error = e;
        _stack = s;
      });
    }
  }

  Widget _fallback(BuildContext context) {
    if (widget.errorBuilder != null) {
      return widget.errorBuilder!(context, _error ?? 'error', _stack);
    }
    return SizedBox(width: widget.width, height: widget.height);
  }

  @override
  Widget build(BuildContext context) {
    if (!kImageDiskCacheSupported) {
      return Image.network(
        widget.url,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        cacheWidth: widget.cacheWidth,
        gaplessPlayback: true,
        errorBuilder: widget.errorBuilder,
      );
    }
    final Uint8List? bytes = _bytes;
    if (bytes != null) {
      return Image.memory(
        bytes,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        cacheWidth: widget.cacheWidth,
        gaplessPlayback: true,
        errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
            _fallback(context),
      );
    }
    if (_error != null) return _fallback(context);
    return widget.placeholderBuilder?.call(context) ??
        SizedBox(width: widget.width, height: widget.height);
  }
}
