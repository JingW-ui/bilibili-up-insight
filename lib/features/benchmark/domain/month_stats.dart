import 'dart:math' as math;

import 'up_video.dart';

double _median(List<int> values) {
  if (values.isEmpty) return 0;
  final List<int> a = List<int>.from(values)..sort();
  final int m = a.length ~/ 2;
  return a.length.isOdd ? a[m].toDouble() : (a[m - 1] + a[m]) / 2;
}

double _percentile(List<int> values, double p) {
  if (values.isEmpty) return 0;
  final List<int> a = List<int>.from(values)..sort();
  final int idx = math.min(
    a.length - 1,
    math.max(0, (p * a.length).ceil() - 1),
  );
  return a[idx].toDouble();
}

const List<DurationBucketDef> kDurationBucketDefs = <DurationBucketDef>[
  DurationBucketDef(key: 'lt1', label: '< 1 分钟', min: 0, max: 60),
  DurationBucketDef(key: '1-5', label: '1–5 分钟', min: 60, max: 300),
  DurationBucketDef(key: '5-10', label: '5–10 分钟', min: 300, max: 600),
  DurationBucketDef(key: '10-20', label: '10–20 分钟', min: 600, max: 1200),
  DurationBucketDef(key: '20-60', label: '20–60 分钟', min: 1200, max: 3600),
  DurationBucketDef(key: '60+', label: '60 分钟+', min: 3600, max: 2147483647),
];

class DurationBucketDef {
  const DurationBucketDef({
    required this.key,
    required this.label,
    required this.min,
    required this.max,
  });
  final String key;
  final String label;
  final int min;
  final int max;
}

int durationBucketIndex(int sec) {
  if (sec <= 0) return -1;
  for (int i = 0; i < kDurationBucketDefs.length; i++) {
    final DurationBucketDef b = kDurationBucketDefs[i];
    if (sec >= b.min && sec < b.max) return i;
  }
  return kDurationBucketDefs.length - 1;
}

String durationBucketLabel(int sec) {
  final int i = durationBucketIndex(sec);
  return i >= 0 ? kDurationBucketDefs[i].label : '';
}

class DurationBucket {
  const DurationBucket({
    required this.key,
    required this.label,
    required this.count,
    required this.pct,
    required this.medPlay,
  });
  final String key;
  final String label;
  final int count;
  final double pct;
  final int medPlay;
}

class CalendarDay {
  const CalendarDay({
    required this.key,
    required this.label,
    required this.count,
    required this.titles,
  });
  final String key;
  final String label;
  final int count;
  final List<String> titles;
}

class WordCount {
  const WordCount(this.word, this.count);
  final String word;
  final int count;
}

class MonthStats {
  MonthStats._({
    required this.nowSec,
    required this.windowDays,
    required this.historyFallback,
    required this.countWindow,
    required this.countPrev,
    required this.prevComplete,
    required this.momPct,
    required this.avgPlay,
    required this.medianPlay,
    required this.maxPlay,
    required this.hitCount,
    required this.interactRate,
    required this.avgWeekly,
    required this.totalDur,
    required this.avgDur,
    required this.medDur,
    required this.p90Dur,
    required this.durCount,
    required this.buckets,
    required this.weekdayCounts,
    required this.slotCounts,
    required this.topWeekday,
    required this.topWeekdayN,
    required this.topSlot,
    required this.topSlotN,
    required this.avgGap,
    required this.medGap,
    required this.maxGap,
    required this.lastVideo,
    required this.lastAgeDays,
    required this.titleAvgLen,
    required this.topWords,
    required this.calendar,
    required this.topVideos,
    required this.lowVideos,
    required this.meta,
  });

  final double nowSec;
  final int windowDays;
  final bool historyFallback;
  final int countWindow;
  final int countPrev;
  final bool prevComplete;
  final double? momPct;
  final int avgPlay;
  final int medianPlay;
  final int maxPlay;
  final int hitCount;
  final double interactRate;
  final double avgWeekly;
  final int totalDur;
  final double avgDur;
  final double medDur;
  final double p90Dur;
  final int durCount;
  final List<DurationBucket> buckets;
  final List<int> weekdayCounts;
  final List<List<int>> slotCounts;
  final String topWeekday;
  final int topWeekdayN;
  final String topSlot;
  final int topSlotN;
  final double? avgGap;
  final double? medGap;
  final double? maxGap;
  final UpVideo? lastVideo;
  final double? lastAgeDays;
  final double titleAvgLen;
  final List<WordCount> topWords;
  final List<CalendarDay> calendar;
  final List<UpVideo> topVideos;
  final List<UpVideo> lowVideos;
  final FetchMeta meta;

  static const List<String> weekdayLabels = <String>[
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];
  static const List<String> slotLabels = <String>[
    '0–4 点',
    '4–8 点',
    '8–12 点',
    '12–16 点',
    '16–20 点',
    '20–24 点',
  ];

  bool get expanded => windowDays > 30 || historyFallback;

  String get windowShort {
    if (historyFallback) return '历史';
    if (windowDays == 180) return '半年';
    if (windowDays == 365) return '一年';
    if (windowDays > 365 && windowDays % 365 == 0) {
      return '${windowDays ~/ 365} 年';
    }
    return '$windowDays 天';
  }

  String get windowLabel {
    if (historyFallback) return '历史';
    if (windowDays == 180) return '近半年';
    if (windowDays == 365) return '近一年';
    if (windowDays > 365 && windowDays % 365 == 0) {
      return '近 ${windowDays ~/ 365} 年';
    }
    return '近 $windowDays 天';
  }

  String get momDesc {
    if (expanded) return '近 30 天 0 条 · 已自动扩展';
    if (!prevComplete) return '前 30 天数据未完整覆盖';
    if (countPrev == 0) return '前 30 天 0 条 · 本期新增';
    if (momPct == null) return '前 30 天 $countPrev 条';
    final double v = momPct!;
    return '前 30 天 $countPrev 条 · 环比 ${v > 0 ? '+' : ''}${v.toStringAsFixed(0)}%';
  }

  static MonthStats compute(
    List<UpVideo> videos,
    FetchMeta meta, {
    DateTime? now,
  }) {
    final DateTime nowDt = now ?? DateTime.now();
    final double nowSec = nowDt.millisecondsSinceEpoch / 1000;
    final List<UpVideo> all = List<UpVideo>.from(videos)
      ..sort((UpVideo a, UpVideo b) => b.created.compareTo(a.created));

    // 近 30 天没有投稿时自动扩展窗口：30 → 60 → 180 → 365 天；
    // 如果一年内都没有投稿，则退回统计最近 30 条历史投稿。
    bool hasVideoIn(int days) => all.any(
      (UpVideo v) =>
          v.created >= nowSec - days * 86400 && v.created <= nowSec + 300,
    );
    int windowDays = 30;
    bool historyFallback = false;
    bool found = false;
    for (final int candidate in const <int>[30, 60, 180, 365]) {
      if (hasVideoIn(candidate)) {
        windowDays = candidate;
        found = true;
        break;
      }
    }
    if (!found) {
      historyFallback = true;
      windowDays = 365;
    }
    final double cutoffWindow = nowSec - windowDays * 86400;
    final double cutoffPrevStart = nowSec - windowDays * 2 * 86400;
    final List<UpVideo> recent = historyFallback
        ? all.take(30).toList()
        : all
              .where(
                (UpVideo v) =>
                    v.created >= cutoffWindow && v.created <= nowSec + 300,
              )
              .toList();
    final List<UpVideo> prev = windowDays == 30
        ? all
              .where(
                (UpVideo v) =>
                    v.created >= cutoffPrevStart && v.created < cutoffWindow,
              )
              .toList()
        : <UpVideo>[];
    final int rateDays = historyFallback && recent.isNotEmpty
        ? math.max(30, ((nowSec - recent.last.created) / 86400).ceil())
        : windowDays;
    final double avgWeekly = recent.isEmpty ? 0 : recent.length / rateDays * 7;

    final List<UpVideo> durVids = recent
        .where((UpVideo v) => v.length > 0)
        .toList();
    final List<int> durs = durVids.map((UpVideo v) => v.length).toList();
    final int totalDur = durs.fold<int>(0, (int a, int b) => a + b);
    final double avgDur = durs.isEmpty ? 0 : totalDur / durs.length;
    final double medDur = _median(durs);
    final double p90Dur = _percentile(durs, 0.9);
    final List<DurationBucket> buckets = <DurationBucket>[];
    for (int i = 0; i < kDurationBucketDefs.length; i++) {
      final DurationBucketDef def = kDurationBucketDefs[i];
      final List<UpVideo> items = durVids
          .where((UpVideo v) => durationBucketIndex(v.length) == i)
          .toList();
      buckets.add(
        DurationBucket(
          key: def.key,
          label: def.label,
          count: items.length,
          pct: durVids.isEmpty ? 0 : items.length / durVids.length * 100,
          medPlay: items.isEmpty
              ? 0
              : _median(items.map((UpVideo v) => v.play).toList()).round(),
        ),
      );
    }

    final List<UpVideo> asc = List<UpVideo>.from(recent)
      ..sort((UpVideo a, UpVideo b) => a.created.compareTo(b.created));
    final List<double> gaps = <double>[];
    for (int i = 1; i < asc.length; i++) {
      final double d = (asc[i].created - asc[i - 1].created) / 86400;
      if (d >= 0) gaps.add(d);
    }
    final double? avgGap = gaps.isEmpty
        ? null
        : gaps.reduce((double a, double b) => a + b) / gaps.length;
    final double? medGap = gaps.isEmpty
        ? null
        : _median(gaps.map((double e) => (e * 1000).round()).toList()) / 1000;
    final double? maxGap = gaps.isEmpty ? null : gaps.reduce(math.max);
    final UpVideo? lastVideo = all.isEmpty ? null : all.first;
    final double? lastAgeDays = (lastVideo != null && lastVideo.created > 0)
        ? math.max(0, nowSec - lastVideo.created) / 86400
        : null;

    final List<int> weekdayCounts = List<int>.filled(7, 0);
    final List<List<int>> slotCounts = List<List<int>>.generate(
      7,
      (_) => List<int>.filled(6, 0),
    );
    for (final UpVideo v in recent) {
      final DateTime d = DateTime.fromMillisecondsSinceEpoch(v.created * 1000);
      final int wi = d.weekday - 1;
      final int ti = math.max(0, math.min(5, d.hour ~/ 4));
      weekdayCounts[wi]++;
      slotCounts[wi][ti]++;
    }
    String topWeekday = '';
    int topWeekdayN = 0;
    for (int i = 0; i < 7; i++) {
      if (weekdayCounts[i] > topWeekdayN) {
        topWeekdayN = weekdayCounts[i];
        topWeekday = weekdayLabels[i];
      }
    }
    final List<int> flatSlots = List<int>.filled(6, 0);
    for (final List<int> row in slotCounts) {
      for (int i = 0; i < 6; i++) {
        flatSlots[i] += row[i];
      }
    }
    String topSlot = '';
    int topSlotN = 0;
    for (int i = 0; i < 6; i++) {
      if (flatSlots[i] > topSlotN) {
        topSlotN = flatSlots[i];
        topSlot = slotLabels[i];
      }
    }

    final double titleAvgLen = recent.isEmpty
        ? 0
        : recent.fold<double>(
                0,
                (double a, UpVideo v) =>
                    a + v.title.replaceAll(RegExp(r'\s+'), '').length,
              ) /
              recent.length;
    final List<WordCount> topWords = _extractTitleWords(recent);

    final List<int> plays = recent.map((UpVideo v) => v.play).toList();
    final int sumPlay = plays.fold<int>(0, (int a, int b) => a + b);
    final double medPlay = _median(plays);
    final double avgPlay = recent.isEmpty ? 0 : sumPlay / recent.length;
    final int maxPlay = plays.isEmpty ? 0 : plays.reduce(math.max);
    final int hitCount = medPlay > 0
        ? recent
              .where((UpVideo v) => v.play > 0 && v.play >= medPlay * 2)
              .length
        : 0;
    int sumDm = 0;
    int sumCm = 0;
    for (final UpVideo v in recent) {
      sumDm += v.danmaku;
      sumCm += v.comment;
    }
    final double interactRate = sumPlay > 0
        ? (sumDm + sumCm) / sumPlay * 100
        : 0;

    final DateTime today = DateTime(nowDt.year, nowDt.month, nowDt.day);
    final Map<String, List<UpVideo>> byDay = <String, List<UpVideo>>{};
    for (final UpVideo v in recent) {
      final DateTime d = DateTime.fromMillisecondsSinceEpoch(v.created * 1000);
      final String key =
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      byDay.putIfAbsent(key, () => <UpVideo>[]).add(v);
    }
    final List<CalendarDay> calendar = <CalendarDay>[];
    final int calendarDays = historyFallback ? 0 : windowDays;
    for (int i = calendarDays - 1; i >= 0; i--) {
      final DateTime d = DateTime(today.year, today.month, today.day - i);
      final String key =
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final List<UpVideo> vids = List<UpVideo>.from(
        byDay[key] ?? const <UpVideo>[],
      )..sort((UpVideo a, UpVideo b) => b.play.compareTo(a.play));
      calendar.add(
        CalendarDay(
          key: key,
          label: '${d.month}/${d.day}',
          count: vids.length,
          titles: vids.map((UpVideo v) => v.title).toList(),
        ),
      );
    }

    final List<UpVideo> byPlayDesc = List<UpVideo>.from(recent)
      ..sort((UpVideo a, UpVideo b) {
        final int c = b.play.compareTo(a.play);
        return c != 0 ? c : b.created.compareTo(a.created);
      });
    final List<UpVideo> topVideos = byPlayDesc.take(5).toList();
    final List<UpVideo> lowVideos = recent.length > 3
        ? (List<UpVideo>.from(recent)..sort((UpVideo a, UpVideo b) {
                final int c = a.play.compareTo(b.play);
                return c != 0 ? c : a.created.compareTo(b.created);
              }))
              .take(3)
              .toList()
        : <UpVideo>[];

    final bool prevComplete = windowDays == 30 && meta.prevComplete;
    final int countWindow = recent.length;
    final int countPrev = prev.length;
    final double? momPct = prevComplete && countPrev > 0
        ? (countWindow - countPrev) / countPrev * 100
        : null;

    return MonthStats._(
      nowSec: nowSec,
      windowDays: windowDays,
      historyFallback: historyFallback,
      countWindow: countWindow,
      countPrev: countPrev,
      prevComplete: prevComplete,
      momPct: momPct,
      avgPlay: avgPlay.round(),
      medianPlay: medPlay.round(),
      maxPlay: maxPlay,
      hitCount: hitCount,
      interactRate: interactRate,
      avgWeekly: avgWeekly,
      totalDur: totalDur,
      avgDur: avgDur,
      medDur: medDur,
      p90Dur: p90Dur,
      durCount: durVids.length,
      buckets: buckets,
      weekdayCounts: weekdayCounts,
      slotCounts: slotCounts,
      topWeekday: topWeekday,
      topWeekdayN: topWeekdayN,
      topSlot: topSlot,
      topSlotN: topSlotN,
      avgGap: avgGap,
      medGap: medGap,
      maxGap: maxGap,
      lastVideo: lastVideo,
      lastAgeDays: lastAgeDays,
      titleAvgLen: titleAvgLen,
      topWords: topWords,
      calendar: calendar,
      topVideos: topVideos,
      lowVideos: lowVideos,
      meta: meta,
    );
  }
}

const List<String> _stopPhrases = <String>[
  '为什么',
  '怎么样',
  '什么样',
  '一个',
  '一种',
  '一些',
  '我们',
  '你们',
  '他们',
  '这个',
  '那个',
  '怎么',
  '什么',
  '如何',
  '以及',
  '还是',
  '就是',
  '可以',
  '不是',
  '没有',
  '自己',
  '视频',
  '教程',
  '分享',
  '推荐',
  '今天',
  '大家',
  '一起',
  '真的',
  '非常',
  '其实',
  '如果',
  '但是',
  '因为',
  '所以',
  '然后',
  '现在',
  '时候',
  '知道',
  '看看',
  '带你',
  '教你',
  '让你',
  '最高',
  '第一',
  '一次',
  '全部',
  '所有',
  '关于',
  '进行',
  '使用',
  '通过',
  '可能',
  '已经',
  '需要',
  '这样',
  '那样',
  '只是',
  '还有',
  '而且',
  '或者',
  '不过',
  'の',
  '的了',
  '是什么',
  '有多',
  '到底',
  '居然',
  '竟然',
];

List<WordCount> _extractTitleWords(List<UpVideo> videos) {
  final Map<String, int> freq = <String, int>{};
  void add(String raw) {
    String w = raw.trim();
    if (w.length < 2 || RegExp(r'^\d+$').hasMatch(w)) return;
    if (RegExp(r'^[a-zA-Z]+$').hasMatch(w)) w = w.toUpperCase();
    if (w.length > 8) return;
    freq[w] = (freq[w] ?? 0) + 1;
  }

  final RegExp stopRe = RegExp(_stopPhrases.join('|'));
  for (final UpVideo v in videos) {
    String t = v.title.replaceAll(RegExp(r'[\u200b-\u200d\ufeff]'), '');
    t = t.replaceAll(stopRe, ' ');
    t = t.replaceAll(
      RegExp(r'''[【】\[\]（）()《》「」『』“”'’‘!！?？,，。.、:：;；|/\\\-_~·#＃\s]+'''),
      ' ',
    );
    for (final String seg in t.split(' ')) {
      if (seg.isEmpty) continue;
      if (RegExp(r'^[a-zA-Z0-9]+$').hasMatch(seg)) {
        add(seg);
      } else if (seg.length <= 6) {
        add(seg);
      } else {
        for (int i = 0; i < seg.length - 1; i++) {
          add(seg.substring(i, i + 2));
        }
      }
    }
  }
  final List<WordCount> arr =
      freq.entries
          .where((MapEntry<String, int> e) => e.value >= 2)
          .map((MapEntry<String, int> e) => WordCount(e.key, e.value))
          .toList()
        ..sort((WordCount a, WordCount b) {
          final int c = b.count.compareTo(a.count);
          if (c != 0) return c;
          final int l = b.word.length.compareTo(a.word.length);
          if (l != 0) return l;
          return a.word.compareTo(b.word);
        });
  return arr.take(12).toList();
}
