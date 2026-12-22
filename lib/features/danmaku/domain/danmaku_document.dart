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
