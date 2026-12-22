import '../../benchmark/domain/up_video.dart';

/// 新晋 / 涨粉榜种子账号：核心信息来自离线策展快照，粉丝与头像等会实时刷新。
class RisingSeed {
  const RisingSeed({
    required this.mid,
    required this.name,
    required this.tag,
    required this.badge,
    required this.reason,
    required this.face,
    required this.fans,
    required this.archiveCount,
    required this.likes,
    this.sector = '其他',
    this.snapshotAt = 0,
  });

  final String mid;
  final String name;
  final String tag;
  final String badge;
  final String reason;
  final String face;
  final int fans;
  final int archiveCount;
  final int likes;

  /// 内容分区，用于按分区筛选与榜单细化。
  final String sector;

  /// 快照日期时间戳（秒），用于计算较快照的新增粉丝。
  final int snapshotAt;

  factory RisingSeed.fromJson(
    Map<String, dynamic> json, {
    int snapshotAt = 0,
  }) => RisingSeed(
    mid: '${json['mid'] ?? ''}',
    name: '${json['name'] ?? ''}',
    tag: '${json['tag'] ?? ''}',
    badge: '${json['badge'] ?? ''}',
    reason: '${json['reason'] ?? ''}',
    face: '${json['face'] ?? ''}',
    fans: (json['fans'] as num?)?.toInt() ?? 0,
    archiveCount: (json['archiveCount'] as num?)?.toInt() ?? 0,
    likes: (json['likes'] as num?)?.toInt() ?? 0,
    sector: '${json['sector'] ?? '其他'}',
    snapshotAt: (json['snapshotAt'] as num?)?.toInt() ?? snapshotAt,
  );

  RisingSeed withSnapshotAt(int value) => RisingSeed(
    mid: mid,
    name: name,
    tag: tag,
    badge: badge,
    reason: reason,
    face: face,
    fans: fans,
    archiveCount: archiveCount,
    likes: likes,
    sector: sector,
    snapshotAt: value,
  );
}

/// 新晋 UP 主的一条最新投稿。
class RisingDynamic {
  const RisingDynamic({
    required this.mid,
    required this.upName,
    required this.video,
  });

  final String mid;
  final String upName;
  final UpVideo video;
}

/// 新晋 UP 主最近投稿的点赞 / 互动速度指标（按发布时间折算成日均值）。
class RisingInsight {
  const RisingInsight({
    required this.mid,
    required this.likePerDay,
    required this.interactPerDay,
    required this.likeRate,
    required this.interactRate,
    required this.sampleCount,
    required this.likeTotal,
    required this.interactTotal,
  });

  final String mid;
  final double likePerDay;
  final double interactPerDay;
  final double likeRate;
  final double interactRate;
  final int sampleCount;
  final int likeTotal;
  final int interactTotal;

  bool get hasData => sampleCount > 0;

  static const RisingInsight empty = RisingInsight(
    mid: '',
    likePerDay: 0,
    interactPerDay: 0,
    likeRate: 0,
    interactRate: 0,
    sampleCount: 0,
    likeTotal: 0,
    interactTotal: 0,
  );
}

/// 根据每位 UP 最近投稿的 view/stat 汇总点赞与互动速度。
Map<String, RisingInsight> computeRisingInsights({
  required List<RisingDynamic> dynamics,
  required Map<String, VideoEngagement> engagements,
  required int nowSec,
}) {
  final Map<String, List<_InsightAccumulator>> byMid =
      <String, List<_InsightAccumulator>>{};
  for (final RisingDynamic d in dynamics) {
    final VideoEngagement? eng = engagements[d.video.bvid];
    if (eng == null || eng.view <= 0) continue;
    final double rawAge = (nowSec - d.video.created) / 86400.0;
    final double ageDays = rawAge.clamp(1.0, 365.0);
    byMid
        .putIfAbsent(d.mid, () => <_InsightAccumulator>[])
        .add(_InsightAccumulator(eng, ageDays));
  }
  final Map<String, RisingInsight> out = <String, RisingInsight>{};
  byMid.forEach((String mid, List<_InsightAccumulator> samples) {
    int likeTotal = 0;
    int interactTotal = 0;
    int viewTotal = 0;
    double likePerDaySum = 0;
    double interactPerDaySum = 0;
    for (final _InsightAccumulator s in samples) {
      likeTotal += s.eng.like;
      interactTotal += s.eng.interactions;
      viewTotal += s.eng.view;
      likePerDaySum += s.eng.like / s.ageDays;
      interactPerDaySum += s.eng.interactions / s.ageDays;
    }
    final int count = samples.length;
    out[mid] = RisingInsight(
      mid: mid,
      likePerDay: likePerDaySum / count,
      interactPerDay: interactPerDaySum / count,
      likeRate: viewTotal > 0 ? likeTotal / viewTotal : 0,
      interactRate: viewTotal > 0 ? interactTotal / viewTotal : 0,
      sampleCount: count,
      likeTotal: likeTotal,
      interactTotal: interactTotal,
    );
  });
  return out;
}

class _InsightAccumulator {
  const _InsightAccumulator(this.eng, this.ageDays);

  final VideoEngagement eng;
  final double ageDays;
}
