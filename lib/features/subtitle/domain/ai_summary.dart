class AiSummaryChapter {
  const AiSummaryChapter({required this.time, required this.title});

  final String time;
  final String title;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'time': time,
    'title': title,
  };

  static AiSummaryChapter? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final String time = '${raw['time'] ?? ''}'.trim();
    final String title = '${raw['title'] ?? ''}'.trim();
    if (time.isEmpty && title.isEmpty) return null;
    return AiSummaryChapter(time: time, title: title);
  }
}

class AiSummary {
  const AiSummary({
    required this.tldr,
    required this.points,
    required this.chapters,
    required this.keywords,
    required this.createdAt,
  });

  final String tldr;
  final List<String> points;
  final List<AiSummaryChapter> chapters;
  final List<String> keywords;
  final DateTime createdAt;

  bool get isNotEmpty =>
      tldr.isNotEmpty ||
      points.isNotEmpty ||
      chapters.isNotEmpty ||
      keywords.isNotEmpty;

  static AiSummary? fromApi(dynamic raw) {
    if (raw is! Map) return null;
    final String tldr = '${raw['tldr'] ?? ''}'.trim();
    final List<String> points = _stringList(raw['points']);
    final List<AiSummaryChapter> chapters = <AiSummaryChapter>[];
    final dynamic rawChapters = raw['chapters'];
    if (rawChapters is List) {
      for (final dynamic item in rawChapters) {
        final AiSummaryChapter? chapter = AiSummaryChapter.fromJson(item);
        if (chapter != null) chapters.add(chapter);
      }
    }
    final List<String> keywords = _stringList(raw['keywords']);
    final AiSummary summary = AiSummary(
      tldr: tldr,
      points: points,
      chapters: chapters,
      keywords: keywords,
      createdAt: DateTime.now(),
    );
    return summary.isNotEmpty ? summary : null;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'tldr': tldr,
    'points': points,
    'chapters': chapters.map((AiSummaryChapter c) => c.toJson()).toList(),
    'keywords': keywords,
    'createdAt': createdAt.millisecondsSinceEpoch,
  };

  static AiSummary? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final String tldr = '${raw['tldr'] ?? ''}'.trim();
    final List<String> points = _stringList(raw['points']);
    final List<AiSummaryChapter> chapters = <AiSummaryChapter>[];
    final dynamic rawChapters = raw['chapters'];
    if (rawChapters is List) {
      for (final dynamic item in rawChapters) {
        final AiSummaryChapter? chapter = AiSummaryChapter.fromJson(item);
        if (chapter != null) chapters.add(chapter);
      }
    }
    final List<String> keywords = _stringList(raw['keywords']);
    final int createdMs =
        (raw['createdAt'] as num?)?.toInt() ??
        (raw['ts'] as num?)?.toInt() ??
        0;
    final AiSummary summary = AiSummary(
      tldr: tldr,
      points: points,
      chapters: chapters,
      keywords: keywords,
      createdAt: DateTime.fromMillisecondsSinceEpoch(createdMs),
    );
    return summary.isNotEmpty ? summary : null;
  }
}

List<String> _stringList(dynamic raw) {
  if (raw is! List) return const <String>[];
  return raw
      .map((dynamic e) => '$e'.trim())
      .where((String e) => e.isNotEmpty)
      .toList(growable: false);
}

/// 复制/导出用的纯文本排版。
String formatAiSummaryText(AiSummary summary, {String? title}) {
  final StringBuffer buffer = StringBuffer();
  final String cleanTitle = (title ?? '').trim();
  if (cleanTitle.isNotEmpty) {
    buffer.writeln(cleanTitle);
    buffer.writeln();
  }
  if (summary.tldr.isNotEmpty) {
    buffer.writeln('一句话总结');
    buffer.writeln(summary.tldr);
  }
  if (summary.points.isNotEmpty) {
    if (buffer.isNotEmpty) buffer.writeln();
    buffer.writeln('核心要点');
    for (int i = 0; i < summary.points.length; i++) {
      buffer.writeln('${i + 1}. ${summary.points[i]}');
    }
  }
  if (summary.chapters.isNotEmpty) {
    if (buffer.isNotEmpty) buffer.writeln();
    buffer.writeln('章节时间线');
    for (final AiSummaryChapter chapter in summary.chapters) {
      buffer.writeln('${chapter.time} ${chapter.title}'.trim());
    }
  }
  if (summary.keywords.isNotEmpty) {
    if (buffer.isNotEmpty) buffer.writeln();
    buffer.writeln('关键词：${summary.keywords.join('、')}');
  }
  return buffer.toString().trim();
}
