import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

class DanmakuEntry {
  const DanmakuEntry({required this.progressMs, required this.content});

  final int progressMs;
  final String content;
}

/// 解析 B 站弹幕分段 protobuf（DmSegMobileReply）中需要的 progress 与 content。
List<DanmakuEntry> parseDanmakuSegment(Uint8List data) {
  final List<DanmakuEntry> out = <DanmakuEntry>[];
  int i = 0;
  try {
    while (i < data.length) {
      final (int tag, int next) = _readVarint(data, i);
      i = next;
      final int field = tag >> 3;
      final int wire = tag & 7;
      if (wire == 2) {
        final (int len, int contentStart) = _readVarint(data, i);
        final int end = contentStart + len;
        if (end > data.length || end < contentStart) break;
        if (field == 1) {
          final DanmakuEntry? entry = _parseElem(data, contentStart, end);
          if (entry != null) out.add(entry);
        }
        i = end;
      } else if (wire == 0) {
        final (int _, int n) = _readVarint(data, i);
        i = n;
      } else if (wire == 1) {
        i += 8;
      } else if (wire == 5) {
        i += 4;
      } else {
        break;
      }
      if (i < 0 || i > data.length) break;
    }
  } on FormatException {
    // 分段尾部损坏时保留已解析的弹幕
  }
  return out;
}

DanmakuEntry? _parseElem(Uint8List data, int start, int end) {
  int i = start;
  int progress = 0;
  String content = '';
  try {
    while (i < end) {
      final (int tag, int next) = _readVarint(data, i);
      i = next;
      final int field = tag >> 3;
      final int wire = tag & 7;
      if (wire == 0) {
        final (int value, int n) = _readVarint(data, i);
        if (field == 2) progress = value;
        i = n;
      } else if (wire == 2) {
        final (int len, int valueStart) = _readVarint(data, i);
        final int valueEnd = valueStart + len;
        if (valueEnd > end || valueEnd < valueStart) return null;
        if (field == 7) {
          content = _decodeUtf8(data, valueStart, valueEnd).trim();
        }
        i = valueEnd;
      } else if (wire == 1) {
        i += 8;
      } else if (wire == 5) {
        i += 4;
      } else {
        return null;
      }
      if (i < 0 || i > end) return null;
    }
  } on FormatException {
    return null;
  }
  if (content.isEmpty) return null;
  return DanmakuEntry(
    progressMs: progress < 0 ? 0 : progress,
    content: content,
  );
}

String _decodeUtf8(Uint8List data, int start, int end) {
  return utf8.decode(data.sublist(start, end), allowMalformed: true);
}

(int, int) _readVarint(Uint8List data, int index) {
  int value = 0;
  int shift = 0;
  int i = index;
  while (i < data.length) {
    final int b = data[i++];
    value |= (b & 0x7f) << shift;
    if ((b & 0x80) == 0) return (value, i);
    shift += 7;
    if (shift > 63) throw const FormatException('varint too long');
  }
  throw const FormatException('truncated varint');
}

class DanmakuVideoData {
  const DanmakuVideoData({
    required this.bvid,
    required this.cid,
    required this.title,
    required this.owner,
    this.ownerMid = '',
    required this.cover,
    required this.play,
    required this.duration,
    required this.totalDanmaku,
    required this.entries,
    required this.segmentsFetched,
    required this.truncated,
  });

  final String bvid;
  final int cid;
  final String title;
  final String owner;
  final String ownerMid;
  final String cover;
  final int play;
  final int duration;
  final int totalDanmaku;
  final List<DanmakuEntry> entries;
  final int segmentsFetched;
  final bool truncated;
}

class DanmakuMetrics {
  const DanmakuMetrics({
    required this.count,
    required this.durationSec,
    required this.perMinute,
    required this.avgChars,
    required this.buckets,
    required this.bucketSec,
    required this.peakBucket,
    required this.peakCount,
  });

  final int count;
  final double durationSec;
  final double perMinute;
  final double avgChars;
  final List<int> buckets;
  final double bucketSec;
  final int peakBucket;
  final int peakCount;

  double get peakStartSec => peakBucket * bucketSec;
  double get peakEndSec => math.min(durationSec, (peakBucket + 1) * bucketSec);

  static DanmakuMetrics analyze(
    List<DanmakuEntry> entries,
    int durationSec, {
    int bucketCount = 8,
  }) {
    final List<int> buckets = List<int>.filled(bucketCount, 0);
    if (entries.isEmpty) {
      return DanmakuMetrics(
        count: 0,
        durationSec: durationSec.toDouble(),
        perMinute: 0,
        avgChars: 0,
        buckets: buckets,
        bucketSec: bucketCount > 0 && durationSec > 0
            ? durationSec / bucketCount
            : 0,
        peakBucket: 0,
        peakCount: 0,
      );
    }
    int maxProgress = 0;
    int chars = 0;
    for (final DanmakuEntry e in entries) {
      if (e.progressMs > maxProgress) maxProgress = e.progressMs;
      chars += e.content.trim().length;
    }
    final double dur = durationSec > 0
        ? durationSec.toDouble()
        : (maxProgress / 1000 + 30).clamp(30, 86400).toDouble();
    final double slice = dur / bucketCount;
    for (final DanmakuEntry e in entries) {
      final double sec = e.progressMs / 1000;
      final int idx = (sec / slice).floor().clamp(0, bucketCount - 1);
      buckets[idx]++;
    }
    int peakBucket = 0;
    for (int i = 1; i < buckets.length; i++) {
      if (buckets[i] > buckets[peakBucket]) peakBucket = i;
    }
    return DanmakuMetrics(
      count: entries.length,
      durationSec: dur,
      perMinute: dur > 0 ? entries.length / (dur / 60) : 0,
      avgChars: entries.isEmpty ? 0 : chars / entries.length,
      buckets: buckets,
      bucketSec: slice,
      peakBucket: peakBucket,
      peakCount: buckets[peakBucket],
    );
  }
}

List<DanmakuEntry> sortedDanmakuEntries(List<DanmakuEntry> entries) {
  final List<int> order = List<int>.generate(entries.length, (int i) => i);
  order.sort((int a, int b) {
    final int c = entries[a].progressMs.compareTo(entries[b].progressMs);
    return c != 0 ? c : a.compareTo(b);
  });
  return <DanmakuEntry>[for (final int i in order) entries[i]];
}

String _xmlEscape(String input) => input
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

String _formatClock(int ms, {bool withMillis = false}) {
  final int safe = ms < 0 ? 0 : ms;
  final int totalSec = safe ~/ 1000;
  final int h = totalSec ~/ 3600;
  final int m = (totalSec % 3600) ~/ 60;
  final int s = totalSec % 60;
  final String base = h > 0
      ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}'
      : '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  if (!withMillis) return base;
  final int milli = safe % 1000;
  return '$base.${milli.toString().padLeft(3, '0')}';
}

String _assTime(int ms) {
  final int safe = ms < 0 ? 0 : ms;
  final int totalCs = safe ~/ 10;
  final int h = totalCs ~/ 360000;
  final int m = (totalCs % 360000) ~/ 6000;
  final int s = (totalCs % 6000) ~/ 100;
  final int cs = totalCs % 100;
  return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}.${cs.toString().padLeft(2, '0')}';
}

String _assEscape(String input) => input
    .replaceAll('\r\n', ' ')
    .replaceAll('\n', ' ')
    .replaceAll('\r', ' ')
    .replaceAll('\\', r'\\')
    .replaceAll('{', r'\{')
    .replaceAll('}', r'\}');

/// 导出为 B 站标准弹幕 XML（可直接被多数播放器/弹幕工具导入）。
String buildDanmakuXml(DanmakuVideoData data, {DateTime? exportedAt}) {
  final StringBuffer sb = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<i>')
    ..writeln('  <chatserver>chat.bilibili.com</chatserver>')
    ..writeln('  <chatid>${data.cid}</chatid>')
    ..writeln('  <mission>0</mission>')
    ..writeln(
      '  <maxlimit>${data.totalDanmaku > 0 ? data.totalDanmaku : data.entries.length}</maxlimit>',
    )
    ..writeln('  <state>0</state>')
    ..writeln('  <real_name>0</real_name>')
    ..writeln('  <source>k-v</source>');
  final int stamp = ((exportedAt ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000);
  final List<DanmakuEntry> list = sortedDanmakuEntries(data.entries);
  for (int i = 0; i < list.length; i++) {
    final DanmakuEntry e = list[i];
    final String time = (e.progressMs / 1000).toStringAsFixed(3);
    sb.writeln(
      '  <d p="$time,1,25,16777215,$stamp,0,0,${i + 1}">${_xmlEscape(e.content)}</d>',
    );
  }
  sb.writeln('</i>');
  return sb.toString();
}

/// 导出为带视频元信息的 JSON。
String buildDanmakuJson(DanmakuVideoData data) {
  final List<DanmakuEntry> list = sortedDanmakuEntries(data.entries);
  final Map<String, dynamic> payload = <String, dynamic>{
    'bvid': data.bvid,
    'cid': data.cid,
    'title': data.title,
    'owner': data.owner,
    'duration': data.duration,
    'count': list.length,
    'danmaku': <Map<String, dynamic>>[
      for (final DanmakuEntry e in list)
        <String, dynamic>{
          'progressMs': e.progressMs,
          'time': e.progressMs / 1000,
          'content': e.content,
        },
    ],
  };
  return const JsonEncoder.withIndent('  ').convert(payload);
}

/// 导出为按时间排序的纯文本：`[mm:ss] 弹幕内容`。
String buildDanmakuTxt(DanmakuVideoData data) {
  final List<DanmakuEntry> list = sortedDanmakuEntries(data.entries);
  final StringBuffer sb = StringBuffer();
  for (final DanmakuEntry e in list) {
    sb.writeln('[${_formatClock(e.progressMs)}] ${e.content}');
  }
  return sb.toString();
}

/// 导出为 ASS 字幕弹幕（可在剪辑软件/播放器中直接叠加）。
String buildDanmakuAss(DanmakuVideoData data) {
  final StringBuffer sb = StringBuffer()
    ..writeln('[Script Info]')
    ..writeln('ScriptType: v4.00+')
    ..writeln('PlayResX: 1920')
    ..writeln('PlayResY: 1080')
    ..writeln('WrapStyle: 2')
    ..writeln('ScaledBorderAndShadow: yes')
    ..writeln()
    ..writeln('[V4+ Styles]')
    ..writeln(
      'Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding',
    )
    ..writeln(
      'Style: Default,Microsoft YaHei,44,&H00FFFFFF,&H000000FF,&H00000000,&H80000000,0,0,0,0,100,100,0,0,1,2,1,2,20,20,36,1',
    )
    ..writeln()
    ..writeln('[Events]')
    ..writeln(
      'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text',
    );
  final List<DanmakuEntry> list = sortedDanmakuEntries(data.entries);
  for (final DanmakuEntry e in list) {
    final int duration = (3000 + e.content.length * 120).clamp(3000, 8000).toInt();
    final int start = e.progressMs < 0 ? 0 : e.progressMs;
    sb.writeln(
      'Dialogue: 0,${_assTime(start)},${_assTime(start + duration)},Default,,0,0,0,,${_assEscape(e.content)}',
    );
  }
  return sb.toString();
}
