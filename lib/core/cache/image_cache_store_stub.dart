import 'dart:typed_data';

/// Web 端不落盘，直接回退 Flutter 自带 Image.network。
const bool kImageDiskCacheSupported = false;

Future<Uint8List?> readImageCacheBytes(String key) async => null;

Future<void> writeImageCacheBytes(String key, Uint8List bytes) async {}

Future<Uint8List> fetchImageBytes(String url) async {
  throw UnsupportedError('image disk cache is not supported on web');
}

Future<void> clearImageCacheStore() async {}
