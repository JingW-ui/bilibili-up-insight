import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'image_cache_store.dart';

/// 头像/封面图片缓存：内存 LRU + 应用私有目录磁盘缓存。
class AppImageCache {
  static const int _maxMemoryBytes = 28 * 1024 * 1024;
  static final LinkedHashMap<String, Uint8List> _memory =
      LinkedHashMap<String, Uint8List>();
  static int _memoryBytes = 0;
  static final Map<String, Future<Uint8List>> _inflight =
      <String, Future<Uint8List>>{};

  static String keyOf(String url) => sha1.convert(utf8.encode(url)).toString();

  static Uint8List? peek(String key) {
    final Uint8List? cached = _memory.remove(key);
    if (cached == null) return null;
    _memory[key] = cached;
    return cached;
  }

  static void _put(String key, Uint8List bytes) {
    if (bytes.isEmpty) return;
    final Uint8List? old = _memory.remove(key);
    if (old != null) _memoryBytes -= old.lengthInBytes;
    _memory[key] = bytes;
    _memoryBytes += bytes.lengthInBytes;
    while (_memoryBytes > _maxMemoryBytes && _memory.isNotEmpty) {
      final String oldestKey = _memory.keys.first;
      final Uint8List? removed = _memory.remove(oldestKey);
      if (removed != null) _memoryBytes -= removed.lengthInBytes;
    }
  }

  static Future<Uint8List> load(String url) {
    final String key = keyOf(url);
    final Uint8List? cached = peek(key);
    if (cached != null) return Future<Uint8List>.value(cached);
    final Future<Uint8List>? pending = _inflight[key];
    if (pending != null) return pending;
    final Future<Uint8List> future = _load(key, url);
    _inflight[key] = future;
    future.whenComplete(() {
      if (identical(_inflight[key], future)) _inflight.remove(key);
    });
    return future;
  }

  static Future<Uint8List> _load(String key, String url) async {
    final Uint8List? disk = await readImageCacheBytes(key);
    if (disk != null && disk.isNotEmpty) {
      _put(key, disk);
      return disk;
    }
    final Uint8List bytes = await fetchImageBytes(url);
    _put(key, bytes);
    unawaited(_persist(key, bytes));
    return bytes;
  }

  static Future<void> _persist(String key, Uint8List bytes) async {
    try {
      await writeImageCacheBytes(key, bytes);
    } catch (_) {}
  }

  static bool isCachedInMemory(String url) => _memory.containsKey(keyOf(url));

  static Future<void> clear() async {
    _memory.clear();
    _memoryBytes = 0;
    _inflight.clear();
    await clearImageCacheStore();
  }
}
