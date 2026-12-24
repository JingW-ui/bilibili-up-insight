import 'dart:math' as math;

/// 一张封面的风格分析结果。
///
/// 主体占比来自 u2netp 分割掩码；文字占比来自 PP-OCRv6 检测框并集；
/// 背景为两者之外的剩余画面。
class CoverStyleResult {
  const CoverStyleResult({
    required this.bvid,
    required this.title,
    required this.pic,
    required this.created,
    required this.personRatio,
    required this.textRatio,
    required this.backgroundRatio,
    required this.position,
    required this.palette,
    required this.textBlocks,
    required this.textChars,
    this.textRects = const <CoverRect>[],
    this.detections = const <CoverDetection>[],
    this.maskWidth = 0,
    this.maskHeight = 0,
    this.maskBits = '',
    this.textMaskWidth = 0,
    this.textMaskHeight = 0,
    this.textMaskBits = '',
    this.recognizedText = '',
    this.ok = true,
    this.note = '',
  });

  final String bvid;
  final String title;
  final String pic;
  final int created;

  /// 人物 / 文字 / 背景占整张封面的比例，0–1。
  final double personRatio;
  final double textRatio;
  final double backgroundRatio;

  /// 人物主体位置，例如「画面左侧」「画面下方居中」；无人物时为空。
  final String position;

  /// 封面主色（按面积从高到低）。
  final List<CoverPaletteColor> palette;

  final int textBlocks;
  final int textChars;
  final List<CoverRect> textRects;
  final List<CoverDetection> detections;

  /// 人物分割掩码：压缩后的位图，用于在封面上叠加显示。
  final int maskWidth;
  final int maskHeight;
  final String maskBits;

  /// 文字像素掩码：来自 PP-OCRv6 检测概率图，用于展示真实文字笔画区域。
  final int textMaskWidth;
  final int textMaskHeight;
  final String textMaskBits;
  final String recognizedText;
  final bool ok;
  final String note;

  bool get hasPerson => personRatio >= 0.03;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'bvid': bvid,
    'title': title,
    'pic': pic,
    'created': created,
    'personRatio': personRatio,
    'textRatio': textRatio,
    'backgroundRatio': backgroundRatio,
    'position': position,
    'palette': palette.map((CoverPaletteColor c) => c.toJson()).toList(),
    'textBlocks': textBlocks,
    'textChars': textChars,
    'textRects': textRects.map((CoverRect r) => r.toJson()).toList(),
    'detections': detections.map((CoverDetection d) => d.toJson()).toList(),
    'maskWidth': maskWidth,
    'maskHeight': maskHeight,
    'maskBits': maskBits,
    'textMaskWidth': textMaskWidth,
    'textMaskHeight': textMaskHeight,
    'textMaskBits': textMaskBits,
    'recognizedText': recognizedText,
    'ok': ok,
    'note': note,
  };

  factory CoverStyleResult.fromJson(Map<String, dynamic> json) {
    double readRatio(String key) =>
        ((json[key] as num?)?.toDouble() ?? 0).clamp(0.0, 1.0);
    return CoverStyleResult(
      bvid: '${json['bvid'] ?? ''}',
      title: '${json['title'] ?? ''}',
      pic: '${json['pic'] ?? ''}',
      created: (json['created'] as num?)?.toInt() ?? 0,
      personRatio: readRatio('personRatio'),
      textRatio: readRatio('textRatio'),
      backgroundRatio: readRatio('backgroundRatio'),
      position: '${json['position'] ?? ''}',
      palette: (json['palette'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map>()
          .map(
            (Map e) => CoverPaletteColor.fromJson(
              Map<String, dynamic>.from(e),
            ),
          )
          .toList(),
      textBlocks: (json['textBlocks'] as num?)?.toInt() ?? 0,
      textChars: (json['textChars'] as num?)?.toInt() ?? 0,
      textRects: (json['textRects'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map>()
          .map((Map e) => CoverRect.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      detections:
          (json['detections'] as List<dynamic>? ?? const <dynamic>[])
              .whereType<Map>()
              .map(
                (Map e) => CoverDetection.fromJson(
                  Map<String, dynamic>.from(e),
                ),
              )
              .toList(),
      maskWidth: (json['maskWidth'] as num?)?.toInt() ?? 0,
      maskHeight: (json['maskHeight'] as num?)?.toInt() ?? 0,
      maskBits: '${json['maskBits'] ?? ''}',
      textMaskWidth: (json['textMaskWidth'] as num?)?.toInt() ?? 0,
      textMaskHeight: (json['textMaskHeight'] as num?)?.toInt() ?? 0,
      textMaskBits: '${json['textMaskBits'] ?? ''}',
      recognizedText: '${json['recognizedText'] ?? ''}',
      ok: json['ok'] != false,
      note: '${json['note'] ?? ''}',
    );
  }
}

/// 归一化矩形（0–1），用于在封面上叠加显示文本框/检测框。
class CoverRect {
  const CoverRect({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final double left;
  final double top;
  final double right;
  final double bottom;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'left': left,
    'top': top,
    'right': right,
    'bottom': bottom,
  };

  factory CoverRect.fromJson(Map<String, dynamic> json) => CoverRect(
    left: (json['left'] as num?)?.toDouble() ?? 0,
    top: (json['top'] as num?)?.toDouble() ?? 0,
    right: (json['right'] as num?)?.toDouble() ?? 0,
    bottom: (json['bottom'] as num?)?.toDouble() ?? 0,
  );
}

/// 历史调试字段：早期 YOLO 检测框，新离线方案不再产出。
class CoverDetection {
  const CoverDetection({
    required this.label,
    required this.score,
    required this.rect,
  });

  final String label;
  final double score;
  final CoverRect rect;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'label': label,
    'score': score,
    'rect': rect.toJson(),
  };

  factory CoverDetection.fromJson(Map<String, dynamic> json) => CoverDetection(
    label: '${json['label'] ?? ''}',
    score: (json['score'] as num?)?.toDouble() ?? 0,
    rect:
        json['rect'] is Map
            ? CoverRect.fromJson(
              Map<String, dynamic>.from(json['rect'] as Map),
            )
            : const CoverRect(left: 0, top: 0, right: 0, bottom: 0),
  );
}

class CoverPaletteColor {
  const CoverPaletteColor({required this.hex, required this.ratio});

  final String hex;
  final double ratio;

  Map<String, dynamic> toJson() => <String, dynamic>{'hex': hex, 'ratio': ratio};

  factory CoverPaletteColor.fromJson(Map<String, dynamic> json) =>
      CoverPaletteColor(
        hex: '${json['hex'] ?? '#000000'}',
        ratio: (json['ratio'] as num?)?.toDouble() ?? 0,
      );
}

/// 一个 UP 主最近若干张封面的汇总分析，包含可直接喂给 AI 的设计规范。
class CoverStyleAnalysis {
  const CoverStyleAnalysis({
    required this.mid,
    required this.scopeName,
    required this.at,
    required this.results,
    this.modelName = '',
  });

  final String mid;
  final String scopeName;
  final int at;
  final List<CoverStyleResult> results;
  final String modelName;

  List<CoverStyleResult> get okResults =>
      results.where((CoverStyleResult r) => r.ok).toList();

  int get successCount => okResults.length;

  double get avgPerson =>
      successCount == 0 ? 0 : _avg((CoverStyleResult r) => r.personRatio);

  double get avgText =>
      successCount == 0 ? 0 : _avg((CoverStyleResult r) => r.textRatio);

  double get avgBackground =>
      successCount == 0 ? 0 : _avg((CoverStyleResult r) => r.backgroundRatio);

  double _avg(double Function(CoverStyleResult) pick) {
    final List<CoverStyleResult> rows = okResults;
    return rows.fold<double>(0, (double a, CoverStyleResult r) => a + pick(r)) /
        rows.length;
  }

  /// 有人物的封面比例。
  double get personCoverage {
    final List<CoverStyleResult> rows = okResults;
    if (rows.isEmpty) return 0;
    return rows.where((CoverStyleResult r) => r.hasPerson).length / rows.length;
  }

  /// 最常见的人物站位。
  String get dominantPosition {
    final Map<String, int> counts = <String, int>{};
    for (final CoverStyleResult r in okResults) {
      if (!r.hasPerson || r.position.isEmpty) continue;
      counts[r.position] = (counts[r.position] ?? 0) + 1;
    }
    if (counts.isEmpty) return '无固定人物';
    String best = '';
    int bestN = -1;
    counts.forEach((String k, int v) {
      if (v > bestN) {
        best = k;
        bestN = v;
      }
    });
    return best;
  }

  /// 所有成功封面的文字块平均值。
  double get avgTextBlocks => successCount == 0
      ? 0
      : okResults.fold<int>(0, (int a, CoverStyleResult r) => a + r.textBlocks) /
            successCount;

  /// 汇总主色（每张封面的主色按占比累加后取前 4）。
  List<CoverPaletteColor> get palette {
    final Map<String, double> sums = <String, double>{};
    for (final CoverStyleResult r in okResults) {
      for (final CoverPaletteColor c in r.palette) {
        sums[c.hex] = (sums[c.hex] ?? 0) + c.ratio;
      }
    }
    final double total = sums.values.fold<double>(0, (double a, double b) => a + b);
    if (total <= 0) return const <CoverPaletteColor>[];
    final List<CoverPaletteColor> list = sums.entries
        .map(
          (MapEntry<String, double> e) =>
              CoverPaletteColor(hex: e.key, ratio: e.value / total),
        )
        .toList()
      ..sort((CoverPaletteColor a, CoverPaletteColor b) => b.ratio.compareTo(a.ratio));
    return list.take(4).toList();
  }

  /// 画面整体饱和度（0–1），用于判断是「高饱和强冲击」还是「低饱和克制」。
  double get avgSaturation {
    final List<CoverStyleResult> rows = okResults;
    if (rows.isEmpty) return 0;
    double sum = 0;
    for (final CoverStyleResult r in rows) {
      double s = 0;
      for (final CoverPaletteColor c in r.palette) {
        s += _hsvSaturation(c.hex) * c.ratio;
      }
      sum += s;
    }
    return sum / rows.length;
  }

  String get saturationLabel {
    final double s = avgSaturation;
    if (s >= 0.55) return '高饱和、强冲击';
    if (s >= 0.3) return '中等饱和';
    return '低饱和、简洁';
  }

  String get toneLabel {
    final double bg = avgBackground;
    if (bg >= 0.62) return '背景占主导，画面留白较充足';
    if (bg >= 0.45) return '人物/文字与背景比较均衡';
    return '前景信息密集，背景被压缩得比较厉害';
  }

  String get fingerprint {
    if (successCount == 0) return '暂无封面数据';
    return '人物 ${pct(avgPerson)} · 文字 ${pct(avgText)} · 背景 ${pct(avgBackground)}';
  }

  /// 结构化设计规范，可直接作为 AI 生图/设计的参考。
  String get designSpec {
    if (successCount == 0) return '';
    final List<CoverPaletteColor> p = palette;
    final String colors = p.isEmpty
        ? '沿用账号现有配色'
        : p.map((CoverPaletteColor c) => c.hex).join(' / ');
    final String pos = dominantPosition;
    final String posLine = personCoverage <= 0
        ? '人物封面占比 ${pct(personCoverage)}：可以尝试无人物、纯物件/图形+大标题的构图。'
        : '人物封面占比 ${pct(personCoverage)}：人物平均占画面 ${pct(avgPerson)}，常放在$pos；人物不压住主标题。';
    return '【封面风格画像】$scopeName（$successCount 张有效样本）\n'
        '整体比例：人物 ${pct(avgPerson)} / 文字 ${pct(avgText)} / 背景 ${pct(avgBackground)}；'
        '$saturationLabel，$toneLabel。\n\n'
        '【AI 可参考的封面设计规范】\n'
        '1. 画幅：16:9 横版（建议 1920×1080），主体和文字放在中央安全区，距四边至少留 5%。\n'
        '2. 构图：$posLine\n'
        '3. 文字：文字面积控制在 ${pct(avgText)} 左右，平均 ${avgTextBlocks.toStringAsFixed(1)} 个文字块；'
        '主标题 4–8 字，粗体高对比，避免遮挡人物眼睛和脸部。\n'
        '4. 背景：背景约占 ${pct(avgBackground)}，$toneLabel；保持背景比主体低对比，减少杂乱元素。\n'
        '5. 配色：主色 $colors；整体$saturationLabel，文字与底色要有明显明度差。\n'
        '6. 小图可读：缩到 160px 宽时仍能看清人物轮廓和标题关键词。';
  }

  /// 一段可直接粘贴给 AI 生图模型的提示词。
  String get aiPrompt {
    if (successCount == 0) return '';
    final List<CoverPaletteColor> p = palette;
    final String colors = p.isEmpty
        ? '配色参考账号历史封面'
        : '主色 ${p.map((CoverPaletteColor c) => c.hex).join('、')}';
    final String person = personCoverage <= 0
        ? '无人物主体，用核心物件或图形符号占画面 ${pct(avgPerson)}'
        : '人物主体占画面 ${pct(avgPerson)}，放在$dominantPosition，表情清晰';
    final String text = '文字区域占画面 ${pct(avgText)}，大号粗体中文标题、高对比、不遮挡人脸';
    return '16:9 横版 B 站视频封面，$person，背景简洁占 ${pct(avgBackground)}，'
        '$text，$colors，$saturationLabel，构图干净、主体突出、缩略图可读性强，'
        '高清平面设计感，不要水印，不要多余小字。';
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'mid': mid,
    'scopeName': scopeName,
    'at': at,
    'modelName': modelName,
    'results': results.map((CoverStyleResult r) => r.toJson()).toList(),
  };

  factory CoverStyleAnalysis.fromJson(Map<String, dynamic> json) =>
      CoverStyleAnalysis(
        mid: '${json['mid'] ?? ''}',
        scopeName: '${json['scopeName'] ?? ''}',
        at: (json['at'] as num?)?.toInt() ?? 0,
        modelName: '${json['modelName'] ?? ''}',
        results: (json['results'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map(
              (Map e) => CoverStyleResult.fromJson(
                Map<String, dynamic>.from(e),
              ),
            )
            .toList(),
      );
}

String pct(double ratio) => '${(ratio.clamp(0.0, 1.0) * 100).round()}%';

double _hsvSaturation(String hex) {
  final String h = hex.replaceFirst('#', '');
  if (h.length != 6) return 0;
  final int? rgb = int.tryParse(h, radix: 16);
  if (rgb == null) return 0;
  final int r = (rgb >> 16) & 0xFF;
  final int g = (rgb >> 8) & 0xFF;
  final int b = rgb & 0xFF;
  final int mx = math.max(r, math.max(g, b));
  final int mn = math.min(r, math.min(g, b));
  if (mx == 0) return 0;
  return (mx - mn) / mx;
}

/// 根据人物框中心判断人物站位文案。
String coverPositionLabel({
  required double centerX,
  required double centerY,
  required double width,
}) {
  if (width <= 0) return '';
  final String x = centerX < 0.4
      ? '左侧'
      : (centerX > 0.6 ? '右侧' : '居中');
  final String y = centerY < 0.38
      ? '上方'
      : (centerY > 0.62 ? '下方' : '');
  if (x == '居中' && y.isEmpty) return '画面中央';
  if (x == '居中') return '画面$y居中';
  return '画面$y$x';
}