import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultralytics_yolo/ultralytics_yolo.dart';

import '../../../core/cache/image_cache.dart';
import '../../../core/storage/preferences.dart';
import '../domain/cover_style_analysis.dart';
import '../domain/up_video.dart';

/// 本地封面风格分析：YOLO26 实例分割统计人物面积，ML Kit 中文 OCR 统计文字面积，
/// 再结合色彩采样生成 AI 可参考的封面设计规范。
class CoverStyleAnalyzer {
  CoverStyleAnalyzer([this._prefs]);

  static const String _modelPath = 'assets/models/yolo26n-seg_int8.tflite';
  static const String _cachePrefix = 'bili_cover_style_v1_';

  final SharedPreferences? _prefs;
  YOLO? _yolo;
  Future<void>? _loading;
  bool _disposed = false;

  Future<void> _ensureModel() async {
    if (_yolo != null) return;
    final Future<void> future = _loadModel();
    _loading = future;
    try {
      await future;
    } finally {
      if (identical(_loading, future)) _loading = null;
    }
  }

  Future<void> _loadModel() async {
    final YOLO yolo = YOLO(modelPath: _modelPath, task: YOLOTask.segment);
    final bool ok = await yolo.loadModel();
    if (!ok) {
      await yolo.dispose();
      throw const CoverStyleException('本地 YOLO 分割模型加载失败');
    }
    _yolo = yolo;
  }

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
    onProgress(0, videos.length, '正在加载本地 YOLO26 分割模型…');
    await _ensureModel();
    if (_disposed) {
      throw const CoverStyleException('分析器已释放');
    }

    final TextRecognizer recognizer = TextRecognizer(
      script: TextRecognitionScript.chinese,
    );
    final List<CoverStyleResult> results = <CoverStyleResult>[];
    try {
      for (int i = 0; i < videos.length; i++) {
        if (_disposed) break;
        final UpVideo v = videos[i];
        onProgress(i, videos.length, '正在分析第 ${i + 1} 张封面…');
        try {
          final CoverStyleResult r = await _analyzeOne(v, recognizer);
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
    } finally {
      recognizer.close();
    }

    final CoverStyleAnalysis analysis = CoverStyleAnalysis(
      mid: mid,
      scopeName: scopeName,
      at: DateTime.now().millisecondsSinceEpoch,
      results: results,
    );
    await saveAnalysis(analysis);
    return analysis;
  }

  Future<CoverStyleResult> _analyzeOne(
    UpVideo video,
    TextRecognizer recognizer,
  ) async {
    if (video.pic.isEmpty) {
      throw const CoverStyleException('封面地址为空');
    }
    final Uint8List bytes = await AppImageCache.load(video.pic);
    if (bytes.isEmpty) {
      throw const CoverStyleException('封面下载为空');
    }

    final _DecodedInfo decoded = await _decodeInfo(bytes);
    final Map<String, dynamic> yoloResult = await _yolo!.predict(
      bytes,
      confidenceThreshold: 0.25,
    );

    double personRatio = 0;
    String position = '';
    double? left, top, right, bottom;
    final List<dynamic> boxes =
        yoloResult['boxes'] as List<dynamic>? ?? const <dynamic>[];
    final List<dynamic> masks =
        yoloResult['masks'] as List<dynamic>? ?? const <dynamic>[];

    for (int i = 0; i < boxes.length; i++) {
      final dynamic rawBox = boxes[i];
      if (rawBox is! Map) continue;
      final Map<String, dynamic> box = Map<String, dynamic>.from(rawBox);
      if (!_isPersonClass(box['class'] ?? box['className'])) continue;
      final double conf = (box['confidence'] as num?)?.toDouble() ?? 1;
      if (conf < 0.25) continue;

      double bboxArea = _boxArea(box, decoded.width, decoded.height);
      double? maskArea;
      if (i < masks.length && masks[i] is List) {
        maskArea = _maskRatio(masks[i] as List<dynamic>);
      }
      final double area = (maskArea != null && maskArea > 0)
          ? maskArea
          : bboxArea * 0.65;
      personRatio += area;

      final double? x1 = _boxCoord(box, 'x1', 'x1_norm', decoded.width, true);
      final double? y1 = _boxCoord(box, 'y1', 'y1_norm', decoded.height, false);
      final double? x2 = _boxCoord(box, 'x2', 'x2_norm', decoded.width, true);
      final double? y2 = _boxCoord(box, 'y2', 'y2_norm', decoded.height, false);
      if (x1 != null && y1 != null && x2 != null && y2 != null) {
        left = left == null ? x1 : math.min(left, x1);
        top = top == null ? y1 : math.min(top, y1);
        right = right == null ? x2 : math.max(right, x2);
        bottom = bottom == null ? y2 : math.max(bottom, y2);
      }
    }
    personRatio = personRatio.clamp(0.0, 1.0);
    if (left != null && top != null && right != null && bottom != null) {
      final double w = math.max(0.0, right - left);
      final double h = math.max(0.0, bottom - top);
      position = coverPositionLabel(
        centerX: decoded.width <= 0 ? 0.5 : ((left + right) / 2) / decoded.width,
        centerY: decoded.height <= 0
            ? 0.5
            : ((top + bottom) / 2) / decoded.height,
        width: w,
      );
      if (h <= 0 || w <= 0) position = '';
    }

    double textRatio = 0;
    int textBlocks = 0;
    int textChars = 0;
    String note = '';
    File? tempFile;
    try {
      final Directory dir = await getTemporaryDirectory();
      tempFile = File(
        '${dir.path}${Platform.pathSeparator}cover_${DateTime.now().microsecondsSinceEpoch}.jpg',
      );
      await tempFile.writeAsBytes(bytes, flush: true);
      final RecognizedText recognized = await recognizer.processImage(
        InputImage.fromFilePath(tempFile.path),
      );
      textBlocks = recognized.blocks.length;
      for (final TextBlock block in recognized.blocks) {
        final ui.Rect r = block.boundingBox;
        final double area =
            (r.width * r.height) / (decoded.width * decoded.height);
        if (area.isFinite && area > 0) {
          textRatio += area;
        }
        textChars += block.text.replaceAll(RegExp(r'\s+'), '').length;
      }
      textRatio = textRatio.clamp(0.0, 1.0);
    } catch (e) {
      note = '文字识别失败，文字占比按 0 计：${_shortError(e)}';
    } finally {
      if (tempFile != null && tempFile.existsSync()) {
        try {
          tempFile.deleteSync();
        } catch (_) {}
      }
    }

    final double bg = (1 - personRatio - textRatio).clamp(0.0, 1.0);
    return CoverStyleResult(
      bvid: video.bvid,
      title: video.title,
      pic: video.pic,
      created: video.created,
      personRatio: personRatio,
      textRatio: textRatio,
      backgroundRatio: bg,
      position: personRatio >= 0.03 ? position : '',
      palette: decoded.palette,
      textBlocks: textBlocks,
      textChars: textChars,
      note: note,
    );
  }

  static bool _isPersonClass(dynamic raw) {
    if (raw == null) return false;
    if (raw is num) return raw.toInt() == 0;
    final String s = '$raw'.trim().toLowerCase();
    return s == '0' || s == 'person';
  }

  static double _maskRatio(List<dynamic> mask) {
    int total = 0;
    int hit = 0;
    for (final dynamic row in mask) {
      if (row is! List) continue;
      for (final dynamic v in row) {
        total++;
        if (v is num && v > 0) hit++;
      }
    }
    if (total == 0) return 0;
    return hit / total;
  }

  static double _boxArea(
    Map<String, dynamic> box,
    int imageWidth,
    int imageHeight,
  ) {
    final double? x1 = _boxCoord(box, 'x1', 'x1_norm', imageWidth, true);
    final double? y1 = _boxCoord(box, 'y1', 'y1_norm', imageHeight, false);
    final double? x2 = _boxCoord(box, 'x2', 'x2_norm', imageWidth, true);
    final double? y2 = _boxCoord(box, 'y2', 'y2_norm', imageHeight, false);
    if (x1 == null || y1 == null || x2 == null || y2 == null) return 0;
    if (imageWidth <= 0 || imageHeight <= 0) return 0;
    return ((x2 - x1).clamp(0.0, imageWidth.toDouble()) /
            imageWidth *
            (y2 - y1).clamp(0.0, imageHeight.toDouble()) /
            imageHeight)
        .clamp(0.0, 1.0);
  }

  static double? _boxCoord(
    Map<String, dynamic> box,
    String pxKey,
    String normKey,
    int dimension,
    bool isX,
  ) {
    final dynamic norm = box[normKey];
    if (norm is num) return norm.toDouble() * dimension;
    final dynamic px = box[pxKey];
    if (px is num) return px.toDouble();
    return null;
  }

  static String _shortError(Object e) {
    final String s = '$e'.replaceAll('\n', ' ').trim();
    return s.length > 80 ? '${s.substring(0, 80)}…' : s;
  }

  Future<_DecodedInfo> _decodeInfo(Uint8List bytes) async {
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
        return const _DecodedInfo(width: 1, height: 1, palette: <CoverPaletteColor>[]);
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
        ..sort((MapEntry<int, int> a, MapEntry<int, int> b) => b.value.compareTo(a.value));
      final List<CoverPaletteColor> palette = entries.take(4).map((e) {
        final int r = (((e.key >> 8) & 0xF) * 16 + 8).clamp(0, 255);
        final int g = (((e.key >> 4) & 0xF) * 16 + 8).clamp(0, 255);
        final int b = ((e.key & 0xF) * 16 + 8).clamp(0, 255);
        return CoverPaletteColor(
          hex: '#${_hex2(r)}${_hex2(g)}${_hex2(b)}',
          ratio: total == 0 ? 0 : e.value / total,
        );
      }).toList();
      return _DecodedInfo(width: width, height: height, palette: palette);
    } catch (_) {
      return const _DecodedInfo(width: 1, height: 1, palette: <CoverPaletteColor>[]);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    final YOLO? yolo = _yolo;
    _yolo = null;
    if (yolo != null) {
      try {
        await yolo.dispose();
      } catch (_) {}
    }
  }
}

class _DecodedInfo {
  const _DecodedInfo({
    required this.width,
    required this.height,
    required this.palette,
  });

  final int width;
  final int height;
  final List<CoverPaletteColor> palette;
}

class CoverStyleException implements Exception {
  const CoverStyleException(this.message);

  final String message;

  @override
  String toString() => message;
}

String _hex2(int v) => v.toRadixString(16).padLeft(2, '0').toUpperCase();

final coverStyleAnalyzerProvider = Provider<CoverStyleAnalyzer>((Ref ref) {
  final CoverStyleAnalyzer analyzer = CoverStyleAnalyzer(ref.watch(sharedPreferencesProvider));
  ref.onDispose(() {
    unawaited(analyzer.dispose());
  });
  return analyzer;
});