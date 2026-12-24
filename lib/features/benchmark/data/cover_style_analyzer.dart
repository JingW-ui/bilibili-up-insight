import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/cache/image_cache.dart';
import '../../../core/storage/preferences.dart';
import '../domain/cover_style_analysis.dart';
import '../domain/up_video.dart';

/// 本地封面风格分析：Android 端离线调用 u2netp 主体分割 + PP-OCRv6 small
/// 中英文检测/识别，不联网；掩码与文本框会叠加回封面用于核对。
class CoverStyleAnalyzer {
  CoverStyleAnalyzer([this._prefs]);

  static const String _cachePrefix = 'bili_cover_style_v3_';
  static const MethodChannel _channel = MethodChannel(
    'com.jingwui.bili_benchmark/cover_vision',
  );
  static const String _modelLabel = 'u2netp + PP-OCRv6 small（离线）';

  final SharedPreferences? _prefs;
  bool _disposed = false;

  CoverStyleAnalysis? loadAnalysis(String mid) {
    final String? raw = _prefs?.getString('$_cachePrefix$mid');
    if (raw == null || raw.isEmpty) return null;
    try {
      return CoverStyleAnalysis.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> saveAnalysis(CoverStyleAnalysis analysis) async {
    await _prefs?.setString(
      '$_cachePrefix${analysis.mid}',
      jsonEncode(analysis.toJson()),
    );
  }

  Future<CoverStyleAnalysis> analyze({
    required String mid,
    required String scopeName,
    required List<UpVideo> videos,
    required void Function(int done, int total, String stage) onProgress,
  }) async {
    if (videos.isEmpty) {
      throw const CoverStyleException('没有可分析的封面');
    }
    onProgress(0, videos.length, '正在加载本地 OCR 与分割模型…');
    final List<CoverStyleResult> results = <CoverStyleResult>[];
    for (int i = 0; i < videos.length; i++) {
      if (_disposed) break;
      final UpVideo v = videos[i];
      onProgress(
        i,
        videos.length,
        '正在分析第 ${i + 1} 张封面 · 本地 OCR + 主体分割…',
      );
      try {
        final CoverStyleResult r = await _analyzeOne(v);
        results.add(r);
      } catch (e) {
        results.add(
          CoverStyleResult(
            bvid: v.bvid,
            title: v.title,
            pic: v.pic,
            created: v.created,
            personRatio: 0,
            textRatio: 0,
            backgroundRatio: 1,
            position: '',
            palette: const <CoverPaletteColor>[],
            textBlocks: 0,
            textChars: 0,
            ok: false,
            note: _shortError(e),
          ),
        );
      }
      onProgress(i + 1, videos.length, '已完成 ${i + 1}/${videos.length} 张');
    }

    final CoverStyleAnalysis analysis = CoverStyleAnalysis(
      mid: mid,
      scopeName: scopeName,
      at: DateTime.now().millisecondsSinceEpoch,
      modelName: _modelLabel,
      results: results,
    );
    await saveAnalysis(analysis);
    return analysis;
  }

  Future<CoverStyleResult> _analyzeOne(UpVideo video) async {
    if (video.pic.isEmpty) {
      throw const CoverStyleException('封面地址为空');
    }
    final Uint8List bytes = await AppImageCache.load(video.pic);
    if (bytes.isEmpty) {
      throw const CoverStyleException('封面下载为空');
    }

    final List<CoverPaletteColor> palette = await _decodePalette(bytes);
    final Map<dynamic, dynamic>? raw = await _channel
        .invokeMethod<Map<dynamic, dynamic>>(
          'analyze',
          <String, dynamic>{'bytes': bytes},
        );
    if (raw == null) {
      throw const CoverStyleException('本地视觉模型返回为空');
    }
    final Map<String, dynamic> data = Map<String, dynamic>.from(raw);
    double readNum(String key) => (data[key] as num?)?.toDouble() ?? 0;

    final double personRatio = readNum('subjectRatio').clamp(0.0, 1.0);
    final int maskWidth = (data['maskWidth'] as num?)?.toInt() ?? 0;
    final int maskHeight = (data['maskHeight'] as num?)?.toInt() ?? 0;
    final String maskBits = '${data['maskBits'] ?? ''}';
    final double maskLeft = readNum('maskLeft').clamp(0.0, 1.0);
    final double maskTop = readNum('maskTop').clamp(0.0, 1.0);
    final double maskRight = readNum('maskRight').clamp(0.0, 1.0);
    final double maskBottom = readNum('maskBottom').clamp(0.0, 1.0);

    String position = '';
    if (personRatio >= 0.03 && maskRight > maskLeft && maskBottom > maskTop) {
      position = coverPositionLabel(
        centerX: (maskLeft + maskRight) / 2,
        centerY: (maskTop + maskBottom) / 2,
        width: maskRight - maskLeft,
      );
    }

    final List<CoverRect> textRects = <CoverRect>[];
    final StringBuffer textBuf = StringBuffer();
    int textBlocks = 0;
    int textChars = 0;
    final List<dynamic> rawBoxes =
        data['textBoxes'] as List<dynamic>? ?? const <dynamic>[];
    for (final dynamic item in rawBoxes) {
      if (item is! Map) continue;
      final Map<String, dynamic> box = Map<String, dynamic>.from(item);
      final double l = (box['left'] as num?)?.toDouble().clamp(0.0, 1.0) ?? 0;
      final double t = (box['top'] as num?)?.toDouble().clamp(0.0, 1.0) ?? 0;
      final double r = (box['right'] as num?)?.toDouble().clamp(0.0, 1.0) ?? 0;
      final double b = (box['bottom'] as num?)?.toDouble().clamp(0.0, 1.0) ?? 0;
      final String text = '${box['text'] ?? ''}'.trim();
      if (r <= l || b <= t || text.isEmpty) continue;
      textBlocks++;
      textRects.add(CoverRect(left: l, top: t, right: r, bottom: b));
      if (textBuf.isNotEmpty) textBuf.write('\n');
      textBuf.write(text);
      textChars += text.replaceAll(RegExp(r'\s+'), '').length;
    }
    final double textRatio = readNum('textRatio').clamp(0.0, 1.0);
    final int textMaskWidth = (data['textMaskWidth'] as num?)?.toInt() ?? 0;
    final int textMaskHeight = (data['textMaskHeight'] as num?)?.toInt() ?? 0;
    final String textMaskBits = '${data['textMaskBits'] ?? ''}';
    final double bg = (1 - personRatio - textRatio).clamp(0.0, 1.0);

    return CoverStyleResult(
      bvid: video.bvid,
      title: video.title,
      pic: video.pic,
      created: video.created,
      personRatio: personRatio,
      textRatio: textRatio,
      backgroundRatio: bg,
      position: position,
      palette: palette,
      textBlocks: textBlocks,
      textChars: textChars,
      textRects: textRects,
      maskWidth: maskWidth,
      maskHeight: maskHeight,
      maskBits: maskBits,
      textMaskWidth: textMaskWidth,
      textMaskHeight: textMaskHeight,
      textMaskBits: textMaskBits,
      recognizedText: textBuf.toString(),
    );
  }

  static String _shortError(Object e) {
    final String s = '$e'.replaceAll('\n', ' ').trim();
    return s.length > 120 ? '${s.substring(0, 120)}…' : s;
  }

  Future<List<CoverPaletteColor>> _decodePalette(Uint8List bytes) async {
    try {
      final ui.Codec codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 48,
      );
      final ui.FrameInfo frame = await codec.getNextFrame();
      final ui.Image image = frame.image;
      final int width = image.width;
      final int height = image.height;
      final ByteData? data = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      image.dispose();
      codec.dispose();
      if (data == null || width <= 0 || height <= 0) {
        return const <CoverPaletteColor>[];
      }
      final Uint8List rgba = data.buffer.asUint8List();
      final Map<int, int> buckets = <int, int>{};
      int total = 0;
      for (int i = 0; i + 3 < rgba.length; i += 4) {
        final int a = rgba[i + 3];
        if (a < 128) continue;
        final int r = rgba[i];
        final int g = rgba[i + 1];
        final int b = rgba[i + 2];
        final int key = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
        buckets[key] = (buckets[key] ?? 0) + 1;
        total++;
      }
      final List<MapEntry<int, int>> entries = buckets.entries.toList()
        ..sort(
          (MapEntry<int, int> a, MapEntry<int, int> b) =>
              b.value.compareTo(a.value),
        );
      return entries.take(4).map((e) {
        final int r = (((e.key >> 8) & 0xF) * 16 + 8).clamp(0, 255);
        final int g = (((e.key >> 4) & 0xF) * 16 + 8).clamp(0, 255);
        final int b = ((e.key & 0xF) * 16 + 8).clamp(0, 255);
        return CoverPaletteColor(
          hex: '#${_hex2(r)}${_hex2(g)}${_hex2(b)}',
          ratio: total == 0 ? 0 : e.value / total,
        );
      }).toList();
    } catch (_) {
      return const <CoverPaletteColor>[];
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    try {
      await _channel.invokeMethod<void>('dispose');
    } catch (_) {}
  }
}

class CoverStyleException implements Exception {
  const CoverStyleException(this.message);

  final String message;

  @override
  String toString() => message;
}

String _hex2(int v) => v.toRadixString(16).padLeft(2, '0').toUpperCase();

final coverStyleAnalyzerProvider = Provider<CoverStyleAnalyzer>((Ref ref) {
  final CoverStyleAnalyzer analyzer = CoverStyleAnalyzer(
    ref.watch(sharedPreferencesProvider),
  );
  ref.onDispose(() {
    unawaited(analyzer.dispose());
  });
  return analyzer;
});