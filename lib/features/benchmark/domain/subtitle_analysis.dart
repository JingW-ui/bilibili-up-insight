import 'dart:math' as math;

class SubtitleCue {
  const SubtitleCue({
    required this.from,
    required this.to,
    required this.content,
  });
  final double from;
  final double to;
  final String content;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'from': from,
    'to': to,
    'content': content,
  };
  factory SubtitleCue.fromJson(Map<String, dynamic> j) => SubtitleCue(
    from: (j['from'] as num?)?.toDouble() ?? 0,
    to: (j['to'] as num?)?.toDouble() ?? 0,
    content: '${j['content'] ?? ''}',
  );
}

int _cleanLen(String s) => s
    .replaceAll(
      RegExp(r"""[\s\u3000，。！？、；：,.!?;:"'“”‘’（）()《》<>〈〉【】\[\]{}…—\-~·]"""),
      '',
    )
    .length;

double _median(List<int> vals) {
  if (vals.isEmpty) return 0;
  final List<int> a = List<int>.from(vals)..sort();
  final int m = a.length ~/ 2;
  return a.length.isOdd ? a[m].toDouble() : (a[m - 1] + a[m]) / 2;
}

double _percentile(List<int> vals, double p) {
  if (vals.isEmpty) return 0;
  final List<int> a = List<int>.from(vals)..sort();
  final int idx = math.min(
    a.length - 1,
    math.max(0, (p * a.length).ceil() - 1),
  );
  return a[idx].toDouble();
}

double _round(double v, int digits) {
  final num factor = math.pow(10, digits);
  return (v * factor).round() / factor;
}

class SubtitleMetrics {
  const SubtitleMetrics({
    required this.nCues,
    required this.totalChars,
    required this.totalDur,
    required this.gapSum,
    required this.gapCount,
    required this.lens,
    required this.buckets,
    required this.opening,
    required this.avgChars,
    required this.medianChars,
    required this.p90Chars,
    required this.cps,
    required this.cuesPerMin,
    required this.avgCueDur,
    required this.avgGap,
  });

  final int nCues;
  final int totalChars;
  final double totalDur;
  final double gapSum;
  final int gapCount;
  final List<int> lens;
  final List<int> buckets;
  final List<SubtitleCue> opening;
  final double avgChars;
  final double medianChars;
  final double p90Chars;
  final double cps;
  final double cuesPerMin;
  final double avgCueDur;
  final double avgGap;

  static SubtitleMetrics analyzeCues(List<SubtitleCue> cues) {
    final List<int> lens = <int>[];
    final List<int> buckets = List<int>.filled(6, 0);
    double totalDur = 0;
    double gapSum = 0;
    int gapCount = 0;
    final List<SubtitleCue> opening = <SubtitleCue>[];
    for (int i = 0; i < cues.length; i++) {
      final SubtitleCue c = cues[i];
      final int len = _cleanLen(c.content);
      if (len > 0) {
        lens.add(len);
        if (len <= 5) {
          buckets[0]++;
        } else if (len <= 10) {
          buckets[1]++;
        } else if (len <= 15) {
          buckets[2]++;
        } else if (len <= 20) {
          buckets[3]++;
        } else if (len <= 25) {
          buckets[4]++;
        } else {
          buckets[5]++;
        }
      }
      final double dur = c.to - c.from;
      if (dur > 0 && dur < 120) totalDur += dur;
      if (i > 0) {
        final double gap = math.max(0, c.from - cues[i - 1].to);
        if (gap >= 0 && gap <= 30) {
          gapSum += gap;
          gapCount++;
        }
      }
      if (i < 3) {
        opening.add(
          SubtitleCue(from: c.from, to: c.to, content: c.content.trim()),
        );
      }
    }
    final int n = lens.length;
    final int totalChars = lens.fold<int>(0, (int a, int b) => a + b);
    return SubtitleMetrics(
      nCues: n,
      totalChars: totalChars,
      totalDur: _round(totalDur, 2),
      gapSum: _round(gapSum, 2),
      gapCount: gapCount,
      lens: lens,
      buckets: buckets,
      opening: opening,
      avgChars: n > 0 ? _round(totalChars / n, 1) : 0,
      medianChars: _round(_median(lens), 1),
      p90Chars: _percentile(lens, 0.9),
      cps: totalDur > 0 ? _round(totalChars / totalDur, 2) : 0,
      cuesPerMin: totalDur > 0 ? _round(n / (totalDur / 60), 1) : 0,
      avgCueDur: n > 0 && totalDur > 0 ? _round(totalDur / n, 2) : 0,
      avgGap: gapCount > 0 ? _round(gapSum / gapCount, 2) : 0,
    );
  }
}

class VideoSubtitleRow {
  VideoSubtitleRow({
    required this.bvid,
    required this.title,
    required this.pic,
    required this.play,
    this.ok = false,
    this.hasSub = false,
    this.note = '',
    this.error = '',
    this.lan = '',
    this.nCues = 0,
    this.totalChars = 0,
    this.totalDur = 0,
    this.gapSum = 0,
    this.gapCount = 0,
    List<int>? lens,
    List<int>? buckets,
    List<SubtitleCue>? opening,
    this.avgChars = 0,
    this.medianChars = 0,
    this.p90Chars = 0,
    this.cps = 0,
    this.cuesPerMin = 0,
    this.avgCueDur = 0,
    this.avgGap = 0,
  }) : lens = lens ?? <int>[],
       buckets = buckets ?? List<int>.filled(6, 0),
       opening = opening ?? <SubtitleCue>[];

  String bvid;
  String title;
  String pic;
  int play;
  bool ok;
  bool hasSub;
  String note;
  String error;
  String lan;
  int nCues;
  int totalChars;
  double totalDur;
  double gapSum;
  int gapCount;
  List<int> lens;
  List<int> buckets;
  List<SubtitleCue> opening;
  double avgChars;
  double medianChars;
  double p90Chars;
  double cps;
  double cuesPerMin;
  double avgCueDur;
  double avgGap;

  void applyMetrics(SubtitleMetrics m) {
    nCues = m.nCues;
    totalChars = m.totalChars;
    totalDur = m.totalDur;
    gapSum = m.gapSum;
    gapCount = m.gapCount;
    lens = m.lens;
    buckets = m.buckets;
    opening = m.opening;
    avgChars = m.avgChars;
    medianChars = m.medianChars;
    p90Chars = m.p90Chars;
    cps = m.cps;
    cuesPerMin = m.cuesPerMin;
    avgCueDur = m.avgCueDur;
    avgGap = m.avgGap;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'bvid': bvid,
    'title': title,
    'pic': pic,
    'play': play,
    'ok': ok,
    'hasSub': hasSub,
    'note': note,
    'error': error,
    'lan': lan,
    'nCues': nCues,
    'totalChars': totalChars,
    'totalDur': totalDur,
    'gapSum': gapSum,
    'gapCount': gapCount,
    'lens': lens,
    'buckets': buckets,
    'opening': opening.map((SubtitleCue c) => c.toJson()).toList(),
    'avgChars': avgChars,
    'medianChars': medianChars,
    'p90Chars': p90Chars,
    'cps': cps,
    'cuesPerMin': cuesPerMin,
    'avgCueDur': avgCueDur,
    'avgGap': avgGap,
  };

  factory VideoSubtitleRow.fromJson(Map<String, dynamic> j) => VideoSubtitleRow(
    bvid: '${j['bvid'] ?? ''}',
    title: '${j['title'] ?? ''}',
    pic: '${j['pic'] ?? ''}',
    play: (j['play'] as num?)?.toInt() ?? 0,
    ok: j['ok'] == true,
    hasSub: j['hasSub'] == true,
    note: '${j['note'] ?? ''}',
    error: '${j['error'] ?? ''}',
    lan: '${j['lan'] ?? ''}',
    nCues: (j['nCues'] as num?)?.toInt() ?? 0,
    totalChars: (j['totalChars'] as num?)?.toInt() ?? 0,
    totalDur: (j['totalDur'] as num?)?.toDouble() ?? 0,
    gapSum: (j['gapSum'] as num?)?.toDouble() ?? 0,
    gapCount: (j['gapCount'] as num?)?.toInt() ?? 0,
    lens: ((j['lens'] as List<dynamic>?) ?? const <dynamic>[])
        .whereType<num>()
        .map((num n) => n.toInt())
        .toList(),
    buckets: ((j['buckets'] as List<dynamic>?) ?? const <dynamic>[])
        .whereType<num>()
        .map((num n) => n.toInt())
        .toList(),
    opening: ((j['opening'] as List<dynamic>?) ?? const <dynamic>[])
        .whereType<Map>()
        .map((Map e) => SubtitleCue.fromJson(Map<String, dynamic>.from(e)))
        .toList(),
    avgChars: (j['avgChars'] as num?)?.toDouble() ?? 0,
    medianChars: (j['medianChars'] as num?)?.toDouble() ?? 0,
    p90Chars: (j['p90Chars'] as num?)?.toDouble() ?? 0,
    cps: (j['cps'] as num?)?.toDouble() ?? 0,
    cuesPerMin: (j['cuesPerMin'] as num?)?.toDouble() ?? 0,
    avgCueDur: (j['avgCueDur'] as num?)?.toDouble() ?? 0,
    avgGap: (j['avgGap'] as num?)?.toDouble() ?? 0,
  );
}

class SubtitleAgg {
  const SubtitleAgg({
    required this.total,
    required this.okVideos,
    required this.hasSubVideos,
    required this.noSubVideos,
    required this.failedVideos,
    required this.coverage,
    required this.totalCues,
    required this.totalChars,
    required this.totalDur,
    required this.lens,
    required this.buckets,
    required this.avgChars,
    required this.medianChars,
    required this.p90Chars,
    required this.cps,
    required this.cuesPerMin,
    required this.avgCueDur,
    required this.avgGap,
  });

  final int total;
  final int okVideos;
  final int hasSubVideos;
  final int noSubVideos;
  final int failedVideos;
  final int coverage;
  final int totalCues;
  final int totalChars;
  final double totalDur;
  final List<int> lens;
  final List<int> buckets;
  final double avgChars;
  final double medianChars;
  final double p90Chars;
  final double cps;
  final double cuesPerMin;
  final double avgCueDur;
  final double avgGap;

  static SubtitleAgg aggregate(List<VideoSubtitleRow> results) {
    final List<VideoSubtitleRow> okRows = results
        .where((VideoSubtitleRow r) => r.ok && r.hasSub)
        .toList();
    final List<int> allLens = <int>[];
    final List<int> buckets = List<int>.filled(6, 0);
    int totalChars = 0;
    double totalDur = 0;
    int totalCues = 0;
    double gapSum = 0;
    int gapCount = 0;
    for (final VideoSubtitleRow r in okRows) {
      allLens.addAll(r.lens);
      for (int i = 0; i < 6; i++) {
        buckets[i] += i < r.buckets.length ? r.buckets[i] : 0;
      }
      totalChars += r.totalChars;
      totalDur += r.totalDur;
      totalCues += r.nCues;
      gapSum += r.gapSum;
      gapCount += r.gapCount;
    }
    return SubtitleAgg(
      total: results.length,
      okVideos: results.where((VideoSubtitleRow r) => r.ok).length,
      hasSubVideos: okRows.length,
      noSubVideos: results
          .where((VideoSubtitleRow r) => r.ok && !r.hasSub)
          .length,
      failedVideos: results.where((VideoSubtitleRow r) => !r.ok).length,
      coverage: results.isEmpty
          ? 0
          : (okRows.length / results.length * 100).round(),
      totalCues: totalCues,
      totalChars: totalChars,
      totalDur: _round(totalDur, 2),
      lens: allLens,
      buckets: buckets,
      avgChars: totalCues > 0 ? _round(totalChars / totalCues, 1) : 0,
      medianChars: _round(_median(allLens), 1),
      p90Chars: _percentile(allLens, 0.9),
      cps: totalDur > 0 ? _round(totalChars / totalDur, 2) : 0,
      cuesPerMin: totalDur > 0 ? _round(totalCues / (totalDur / 60), 1) : 0,
      avgCueDur: totalCues > 0 && totalDur > 0
          ? _round(totalDur / totalCues, 2)
          : 0,
      avgGap: gapCount > 0 ? _round(gapSum / gapCount, 2) : 0,
    );
  }

  String get styleFingerprint {
    if (totalCues == 0) return '';
    final String lenTxt = avgChars <= 10
        ? '短句为主'
        : (avgChars <= 16 ? '句中长度' : '长句为主');
    final String paceTxt = cps >= 5 ? '语速偏快' : (cps >= 3.5 ? '语速适中' : '语速偏慢');
    final String densTxt = cuesPerMin >= 24
        ? '高密度快节奏'
        : (cuesPerMin >= 16 ? '节奏紧凑' : '节奏舒缓');
    return '风格指纹：$lenTxt（平均每条 ${avgChars.toStringAsFixed(1)} 字）· $paceTxt（${cps.toStringAsFixed(1)} 字/秒）· $densTxt（${cuesPerMin.toStringAsFixed(1)} 条/分钟）';
  }
}

class SubtitleAnalysis {
  const SubtitleAnalysis({
    required this.scopeName,
    required this.results,
    required this.agg,
    required this.at,
    required this.truncated,
  });

  final String scopeName;
  final List<VideoSubtitleRow> results;
  final SubtitleAgg agg;
  final int at;
  final bool truncated;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'scopeName': scopeName,
    'results': results.map((VideoSubtitleRow r) => r.toJson()).toList(),
    'at': at,
    'truncated': truncated,
  };

  factory SubtitleAnalysis.fromJson(Map<String, dynamic> j) {
    final List<VideoSubtitleRow> rows =
        ((j['results'] as List<dynamic>?) ?? const <dynamic>[])
            .whereType<Map>()
            .map(
              (Map e) =>
                  VideoSubtitleRow.fromJson(Map<String, dynamic>.from(e)),
            )
            .toList();
    return SubtitleAnalysis(
      scopeName: '${j['scopeName'] ?? ''}',
      results: rows,
      agg: SubtitleAgg.aggregate(rows),
      at: (j['at'] as num?)?.toInt() ?? 0,
      truncated: j['truncated'] == true,
    );
  }
}
