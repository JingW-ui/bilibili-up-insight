import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

const bool kImageDiskCacheSupported = true;

const int _maxEntries = 500;
const int _maxBytesPerImage = 12 * 1024 * 1024;

Directory? _cacheDir;
Future<Directory?>? _cacheDirFuture;
bool _pruned = false;

Future<Directory?> _resolveDir() async {
  if (_cacheDir != null) return _cacheDir;
  _cacheDirFuture ??= () async {
    try {
      Directory base;
      try {
        base = await getApplicationSupportDirectory();
      } catch (_) {
        base = Directory.systemTemp;
      }
      final Directory dir = Directory('${base.path}/image_cache');
      await dir.create(recursive: true);
      _cacheDir = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }();
  return _cacheDirFuture;
}

Future<Uint8List?> readImageCacheBytes(String key) async {
  try {
    final Directory? dir = await _resolveDir();
    if (dir == null) return null;
    final File file = File('${dir.path}/$key.img');
    if (!await file.exists()) return null;
    final Uint8List bytes = await file.readAsBytes();
    if (bytes.isEmpty) return null;
    return bytes;
  } catch (_) {
    return null;
  }
}

Future<void> writeImageCacheBytes(String key, Uint8List bytes) async {
  try {
    final Directory? dir = await _resolveDir();
    if (dir == null || bytes.isEmpty) return;
    final File target = File('${dir.path}/$key.img');
    if (await target.exists()) return;
    final File tmp = File(
      '${dir.path}/$key.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    await tmp.writeAsBytes(bytes, flush: false);
    await tmp.rename(target.path);
    if (!_pruned) {
      _pruned = true;
      unawaited(_prune(dir));
    }
  } catch (_) {
    // 缓存写入失败不影响本次显示
  }
}

Future<void> _prune(Directory dir) async {
  try {
    final List<File> files = <File>[];
    await for (final FileSystemEntity e in dir.list(followLinks: false)) {
      if (e is File && e.path.endsWith('.img')) files.add(e);
    }
    if (files.length <= _maxEntries) return;
    final List<MapEntry<File, DateTime>> dated = <MapEntry<File, DateTime>>[];
    for (final File f in files) {
      try {
        dated.add(MapEntry<File, DateTime>(f, await f.lastModified()));
      } catch (_) {}
    }
    dated.sort(
      (MapEntry<File, DateTime> a, MapEntry<File, DateTime> b) =>
          a.value.compareTo(b.value),
    );
    final int removeCount = dated.length - _maxEntries;
    for (int i = 0; i < removeCount; i++) {
      try {
        await dated[i].key.delete();
      } catch (_) {}
    }
  } catch (_) {}
}

Future<Uint8List> fetchImageBytes(String url) async {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) {
    throw const FormatException('invalid image url');
  }
  final HttpClient client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 12);
  try {
    final HttpClientRequest req = await client
        .getUrl(uri)
        .timeout(const Duration(seconds: 15));
    req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 UPBenchmark/1.9');
    req.headers.set(HttpHeaders.refererHeader, 'https://www.bilibili.com/');
    final HttpClientResponse res = await req.close().timeout(
      const Duration(seconds: 18),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      await res.drain<void>();
      throw HttpException('image HTTP ${res.statusCode}');
    }
    if (res.contentLength > _maxBytesPerImage) {
      await res.drain<void>();
      throw HttpException('image too large');
    }
    final BytesBuilder builder = BytesBuilder(copy: false);
    await for (final List<int> chunk in res.timeout(
      const Duration(seconds: 18),
    )) {
      builder.add(chunk);
      if (builder.length > _maxBytesPerImage) {
        throw HttpException('image too large');
      }
    }
    final Uint8List bytes = builder.takeBytes();
    if (bytes.isEmpty) throw const HttpException('empty image');
    return bytes;
  } finally {
    client.close(force: true);
  }
}

Future<void> clearImageCacheStore() async {
  try {
    final Directory? dir = await _resolveDir();
    if (dir == null) return;
    await for (final FileSystemEntity e in dir.list(followLinks: false)) {
      try {
        await e.delete(recursive: true);
      } catch (_) {}
    }
  } catch (_) {}
}
