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

/// 本地封面风格分析：默认官方 YOLO26 分割模型负责人物/物件分割，
/// ML Kit 中文 + 英文 OCR 负责文本框；测试版会把分割掩码和文本框叠加回封面。
class CoverStyleAnalyzer {
  CoverStyleAnalyzer([this._prefs]);

  static const String _fallbackModelPath =
      'assets/models/yolo26n-seg_int8.tflite';
  static const String _cachePrefix = 'bili_cover_style_v2_';

  final SharedPreferences? _prefs;
  YOLO? _yolo;
  Future<void>? _loading;
  bool _disposed = false;
  String _modelLabel = '';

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
    // 测试版优先加载官方默认模型（不额外设置阈值/限制），失败再回退内置权重。
    final String? official =
        YOLO.defaultOfficialModel(task: YOLOTask.segment);
    if (official != null && official.isNotEmpty) {
      try {
        final YOLO yolo = YOLO(
          modelPath: official,
          task: YOLOTask.segment,
        );
        final bool ok = await yolo.loadModel();
        if (ok) {
          _yolo = yolo;
          _modelLabel = '$official（官方默认模型）';
          return;
        }
        await yolo.dispose();
      } catch (_) {
        // 设备无法访问 GitHub 时回退到 APK 内置的同一模型。
      }
    }
    final YOLO yolo = YOLO(
      modelPath: _fallbackModelPath,
      task: YOLOTask.segment,
    );
    final bool ok = await yolo.loadModel();
    if (!ok) {
      await yolo.dispose();
      throw const CoverStyleException('YOLO26 分割模型加载失败');
    }
    _yolo = yolo;
    _modelLabel = 'yolo26n-seg（APK 内置权重）';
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
    onProgress(0, videos.length, '正在加载默认 YOLO26 分割模型…');
    await _ensureModel();
    if (_disposed) {
      throw const CoverStyleException('分析器已释放');
    }

    final TextRecognizer zh = TextRecognizer(
      script: TextRecognitionScript.chinese,
    );
    final TextRecognizer en = TextRecognizer(
      script: TextRecognitionScript.latin,
    );
    final List<CoverStyleResult> results = <CoverStyleResult>[];
    try {
      for (int i = 0; i < videos.length; i++) {
        if (_disposed) break;
        final UpVideo v = videos[i];
        onProgress(
          i,
          videos.length,
          '正在分析第 ${i + 1} 张封面 · 默认模型分割 + OCR…',
        );
        try {
          final CoverStyleResult r = await _analyzeOne(v, zh, en);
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
      zh.close();
      en.close();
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

  Future<CoverStyleResult> _analyzeOne(
    UpVideo video,
    TextRecognizer zh,
    TextRecognizer en,
  ) async {
    if (video.pic.isEmpty) {
      throw const CoverStyleException('封面地址为空');
    }
    final Uint8List bytes = await AppImageCache.load(video.pic);
    if (bytes.isEmpty) {
      throw const CoverStyleException('封面下载为空');
    }

    final _ImageSize original = await _readOriginalSize(bytes);
    final List<CoverPaletteColor> palette = await _decodePalette(bytes);

    // 不传 confidenceThreshold，直接使用模型默认输出（测试版）。
    final Map<String, dynamic> yoloResult = await _yolo!.predict(bytes);

    double personRatio = 0;
    String position = '';
    double? unionLeft, unionTop, unionRight, unionBottom;
    final List<dynamic> boxes =
        yoloResult['boxes'] as List<dynamic>? ?? const <dynamic>[];
    final List<dynamic> masks =
        yoloResult['masks'] as List<dynamic>? ?? const <dynamic>[];

    final List<CoverDetection> detections = <CoverDetection>[];
    final List<List<dynamic>> personMasks = <List<dynamic>>[];
    final List<CoverRect> personRects = <CoverRect>[];

    for (int i = 0; i < boxes.length; i++) {
      final dynamic rawBox = boxes[i];
      if (rawBox is! Map) continue;
      final Map<String, dynamic> box = Map<String, dynamic>.from(rawBox);
      final int? classId = _classId(box['class'] ?? box['className']);
      final double conf = (box['confidence'] as num?)?.toDouble() ?? 0;
      final CoverRect rect = _normRect(
        box,
        original.width,
        original.height,
      );
      detections.add(
        CoverDetection(
          label: classId == 0 ? 'person' : 'class#$classId',
          score: conf,
          rect: rect,
        ),
      );

      if (classId != 0) continue;
      personRects.add(rect);
      unionLeft = unionLeft == null
          ? rect.left
          : math.min(unionLeft, rect.left);
      unionTop = unionTop == null ? rect.top : math.min(unionTop, rect.top);
      unionRight = unionRight == null
          ? rect.right
          : math.max(unionRight, rect.right);
      unionBottom = unionBottom == null
          ? rect.bottom
          : math.max(unionBottom, rect.bottom);

      double? maskArea;
      if (i < masks.length && masks[i] is List) {
        final List<dynamic> mask = masks[i] as List<dynamic>;
        maskArea = _maskRatio(mask);
        personMasks.add(mask);
      }
      final double bboxArea =
          ((rect.right - rect.left).clamp(0.0, 1.0) *
                  (rect.bottom - rect.top).clamp(0.0, 1.0))
              .toDouble();
      final double area = (maskArea != null && maskArea > 0)
          ? maskArea
          : bboxArea * 0.65;
      personRatio += area;
    }
    personRatio = personRatio.clamp(0.0, 1.0);

    if (unionLeft != null &&
        unionTop != null &&
        unionRight != null &&
        unionBottom != null) {
      final double w = math.max(0.0, unionRight - unionLeft);
      final double h = math.max(0.0, unionBottom - unionTop);
      position = coverPositionLabel(
        centerX: (unionLeft + unionRight) / 2,
        centerY: (unionTop + unionBottom) / 2,
        width: w,
      );
      if (w <= 0 || h <= 0) position = '';
    }

    final _MaskData maskData = _combineMasks(personMasks);

    double textRatio = 0;
    int textBlocks = 0;
    int textChars = 0;
    List<CoverRect> textRects = const <CoverRect>[];
    String recognizedText = '';
    String note = '';
    File? tempFile;
    try {
      final Directory dir = await getTemporaryDirectory();
      tempFile = File(
        '${dir.path}${Platform.pathSeparator}cover_${DateTime.now().microsecondsSinceEpoch}.jpg',
      );
      await tempFile.writeAsBytes(bytes, flush: true);
      final InputImage input = InputImage.fromFilePath(tempFile.path);
      final _OcrSnapshot zhRes = await _runOcr(
        zh,
        input,
        original.width,
        original.height,
      );
      final _OcrSnapshot enRes = await _runOcr(
        en,
        input,
        original.width,
        original.height,
      );
      final _OcrSnapshot chosen =
          zhRes.blocks >= enRes.blocks ? zhRes : enRes;
      textBlocks = chosen.blocks;
      textChars = chosen.chars;
      textRects = chosen.rects;
      recognizedText = chosen.text;
      textRatio = textRects
          .fold<double>(
            0,
            (double sum, CoverRect r) =>
                sum +
                ((r.right - r.left).clamp(0.0, 1.0) *
                    (r.bottom - r.top).clamp(0.0, 1.0)),
          )
          .clamp(0.0, 1.0);
      if (textBlocks == 0) {
        note =
            'OCR 未识别到文字（中文 ${zhRes.blocks} 块 / 英文 ${enRes.blocks} 块）';
      }
    } catch (e) {
      note = '文字识别失败：${_shortError(e)}';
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
      palette: palette,
      textBlocks: textBlocks,
      textChars: textChars,
      textRects: textRects,
      detections: detections,
      maskWidth: maskData.width,
      maskHeight: maskData.height,
      maskBits: maskData.bits,
      recognizedText: recognizedText,
      note: note,
    );
  }

  Future<_OcrSnapshot> _runOcr(
    TextRecognizer recognizer,
    InputImage input,
    int imageWidth,
    int imageHeight,
  ) async {
    try {
      final RecognizedText recognized = await recognizer.processImage(input);
      final List<CoverRect> rects = <CoverRect>[];
      final StringBuffer text = StringBuffer();
      for (final TextBlock block in recognized.blocks) {
        text.write(block.text);
        final List<TextLine> lines = block.lines;
        final Iterable<ui.Rect> boxes = lines.isNotEmpty
            ? lines.map((TextLine l) => l.boundingBox)
            : <ui.Rect>[block.boundingBox];
        for (final ui.Rect r in boxes) {
          final CoverRect? rect = _normalizeRect(
            r.left,
            r.top,
            r.right,
            r.bottom,
            imageWidth,
            imageHeight,
          );
          if (rect != null) rects.add(rect);
        }
      }
      return _OcrSnapshot(
        blocks: recognized.blocks.length,
        chars: recognized.text.replaceAll(RegExp(r'\s+'), '').length,
        rects: rects,
        text: recognized.text.trim(),
      );
    } catch (_) {
      return const _OcrSnapshot(blocks: 0, chars: 0, rects: <CoverRect>[], text: '');
    }
  }

  static int? _classId(dynamic raw) {
    if (raw == null) return null;
    if (raw is num) return raw.toInt();
    final String s = '$raw'.trim().toLowerCase();
    if (s == 'person') return 0;
    return int.tryParse(s);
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

  /// 把多个人物实例掩码合并、降采样到最长边 64 的位图，用于叠加显示。
  static _MaskData _combineMasks(List<List<dynamic>> masks) {
    int rows = 0;
    int cols = 0;
    for (final List<dynamic> mask in masks) {
      if (mask.isEmpty || mask.first is! List) continue;
      rows = math.max(rows, mask.length);
      cols = math.max(cols, (mask.first as List<dynamic>).length);
    }
    if (rows == 0 || cols == 0) return const _MaskData(0, 0, '');
    final int scale = math.max(1, (math.max(rows, cols) / 64).ceil());
    final int th = (rows / scale).ceil();
    final int tw = (cols / scale).ceil();
    final Uint8List bits = Uint8List((tw * th + 7) ~/ 8);
    for (int y = 0; y < rows; y++) {
      for (int x = 0; x < cols; x++) {
        bool hit = false;
        for (final List<dynamic> mask in masks) {
          if (y >= mask.length) continue;
          final dynamic row = mask[y];
          if (row is! List || x >= row.length) continue;
          final dynamic v = row[x];
          if (v is num && v > 0) {
            hit = true;
            break;
          }
        }
        if (!hit) continue;
        final int tx = x ~/ scale;
        final int ty = y ~/ scale;
        final int idx = ty * tw + tx;
        if (idx >= 0 && idx < tw * th) {
          bits[idx >> 3] |= 1 << (idx & 7);
        }
      }
    }
    return _MaskData(tw, th, base64Encode(bits));
  }

  static CoverRect _normRect(
    Map<String, dynamic> box,
    int imageWidth,
    int imageHeight,
  ) {
    double read(String normKey, String pxKey, int dim) {
      final dynamic n = box[normKey];
      if (n is num) return n.toDouble().clamp(0.0, 1.0);
      final dynamic p = box[pxKey];
      if (p is num && dim > 0) {
        return (p.toDouble() / dim).clamp(0.0, 1.0);
      }
      return 0;
    }

    final double l = read('x1_norm', 'x1', imageWidth);
    final double t = read('y1_norm', 'y1', imageHeight);
    final double r = read('x2_norm', 'x2', imageWidth);
    final double b = read('y2_norm', 'y2', imageHeight);
    return CoverRect(
      left: math.min(l, r),
      top: math.min(t, b),
      right: math.max(l, r),
      bottom: math.max(t, b),
    );
  }

  static CoverRect? _normalizeRect(
    num left,
    num top,
    num right,
    num bottom,
    int imageWidth,
    int imageHeight,
  ) {
    if (imageWidth <= 0 || imageHeight <= 0) return null;
    final double l = (left / imageWidth).clamp(0.0, 1.0);
    final double t = (top / imageHeight).clamp(0.0, 1.0);
    final double r = (right / imageWidth).clamp(0.0, 1.0);
    final double b = (bottom / imageHeight).clamp(0.0, 1.0);
    if (r <= l || b <= t) return null;
    return CoverRect(left: l, top: t, right: r, bottom: b);
  }

  static String _shortError(Object e) {
    final String s = '$e'.replaceAll('\n', ' ').trim();
    return s.length > 120 ? '${s.substring(0, 120)}…' : s;
  }

  Future<_ImageSize> _readOriginalSize(Uint8List bytes) async {
    try {
      final ui.ImmutableBuffer buffer = await ui.ImmutableBuffer.fromUint8List(
        bytes,
      );
      final ui.ImageDescriptor descriptor = await ui.ImageDescriptor.encoded(
        buffer,
      );
      final int w = descriptor.width;
      final int h = descriptor.height;
      descriptor.dispose();
      buffer.dispose();
      if (w > 0 && h > 0) return _ImageSize(w, h);
    } catch (_) {}
    return const _ImageSize(1, 1);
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
    final YOLO? yolo = _yolo;
    _yolo = null;
    if (yolo != null) {
      try {
        await yolo.dispose();
      } catch (_) {}
    }
  }
}

class _ImageSize {
  const _ImageSize(this.width, this.height);

  final int width;
  final int height;
}

class _MaskData {
  const _MaskData(this.width, this.height, this.bits);

  final int width;
  final int height;
  final String bits;
}

class _OcrSnapshot {
  const _OcrSnapshot({
    required this.blocks,
    required this.chars,
    required this.rects,
    required this.text,
  });

  final int blocks;
  final int chars;
  final List<CoverRect> rects;
  final String text;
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