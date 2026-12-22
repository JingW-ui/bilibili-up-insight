import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/storage/preferences.dart';
import '../../benchmark/data/up_data_repository.dart';
import '../../benchmark/data/up_profile_repository.dart';
import '../../benchmark/domain/up_profile.dart';
import '../../benchmark/domain/up_video.dart';
import '../domain/featured_up.dart';
import '../domain/rising_up.dart';

/// 新晋 / 涨粉榜：种子名单离线圈定方向，粉丝、头像、获赞和最新投稿实时读取。
class RisingRepository {
  const RisingRepository(this._prefs);

  final SharedPreferences _prefs;
  static const String _fansBaseKey = 'bili_bench_rising_fans_base_v1';

  Future<List<RisingSeed>> loadSeeds() async {
    final String raw = await rootBundle.loadString(
      'assets/data/rising_ups.json',
    );
    final Map<String, dynamic> json = jsonDecode(raw) as Map<String, dynamic>;
    final List<dynamic> list =
        json['ups'] as List<dynamic>? ?? const <dynamic>[];
    final DateTime? snapshotDate = DateTime.tryParse(
      '${json['snapshot'] ?? ''}'.trim(),
    );
    final int snapshotAt = snapshotDate == null
        ? 0
        : snapshotDate.millisecondsSinceEpoch ~/ 1000;
    return list
        .whereType<Map>()
        .map(
          (Map e) => RisingSeed.fromJson(
            Map<String, dynamic>.from(e),
            snapshotAt: snapshotAt,
          ),
        )
        .map(
          (RisingSeed s) => s.snapshotAt > 0 ? s : s.withSnapshotAt(snapshotAt),
        )
        .toList(growable: false);
  }

  Map<String, int> loadFansBase() {
    final String? raw = _prefs.getString(_fansBaseKey);
    if (raw == null || raw.isEmpty) return <String, int>{};
    try {
      final Map<String, dynamic> json = jsonDecode(raw) as Map<String, dynamic>;
      return json.map(
        (String k, dynamic v) =>
            MapEntry<String, int>(k, (v as num?)?.toInt() ?? 0),
      );
    } catch (_) {
      return <String, int>{};
    }
  }

  Future<void> saveFansBase(Map<String, int> map) async {
    await _prefs.setString(_fansBaseKey, jsonEncode(map));
  }
}

/// 资源与本地偏好都就绪后加载种子名单。
final risingSeedsProvider = FutureProvider<List<RisingSeed>>((Ref ref) async {
  final SharedPreferences prefs = ref.watch(sharedPreferencesProvider);
  return RisingRepository(prefs).loadSeeds();
});

/// 实时刷新新晋 UP 资料；网络失败时回退缩略快照，保证页面不空白。
final risingUpsProvider = FutureProvider<List<FeaturedUp>>((Ref ref) async {
  final List<RisingSeed> seeds = await ref.watch(risingSeedsProvider.future);
  final UpProfileRepository profiles = ref.watch(upProfileRepositoryProvider);
  final SharedPreferences prefs = ref.watch(sharedPreferencesProvider);
  final RisingRepository repo = RisingRepository(prefs);
  final Map<String, int> base = repo.loadFansBase();
  bool dirty = false;

  final List<FeaturedUp> out = <FeaturedUp>[];
  const int batchSize = 4;
  for (int i = 0; i < seeds.length; i += batchSize) {
    final List<RisingSeed> batch = seeds.sublist(
      i,
      i + batchSize > seeds.length ? seeds.length : i + batchSize,
    );
    final List<({RisingSeed seed, UpProfile? profile})> results =
        await Future.wait(
          batch.map((RisingSeed seed) async {
            try {
              return (seed: seed, profile: await profiles.fetch(seed.mid));
            } catch (_) {
              return (seed: seed, profile: null);
            }
          }),
        );
    for (final ({RisingSeed seed, UpProfile? profile}) item in results) {
      final RisingSeed seed = item.seed;
      final UpProfile? profile = item.profile;
      String face = seed.face;
      int fans = seed.fans;
      int archiveCount = seed.archiveCount;
      int likes = seed.likes;
      if (profile != null) {
        if (profile.face.isNotEmpty) face = profile.face;
        if (profile.fans > 0) fans = profile.fans;
        if (profile.archiveCount > 0) archiveCount = profile.archiveCount;
        if (profile.likes > 0) likes = profile.likes;
      }
      if (fans > 0) {
        if (!base.containsKey(seed.mid)) {
          base[seed.mid] = fans;
          dirty = true;
        } else {
          final int baseFans = base[seed.mid] ?? fans;
          final int delta = fans - baseFans;
          if (delta > 0) {
            final String deltaText = delta >= 10000
                ? '${(delta / 10000).toStringAsFixed(1)} 万'
                : '$delta';
            out.add(
              FeaturedUp(
                mid: seed.mid,
                name: seed.name,
                tag: seed.tag,
                face: face,
                fans: fans,
                reason: '${seed.reason}（已追踪 +$deltaText 粉）',
                archiveCount: archiveCount,
                likes: likes,
                badge: seed.badge,
              ),
            );
            continue;
          }
        }
      }
      out.add(
        FeaturedUp(
          mid: seed.mid,
          name: seed.name,
          tag: seed.tag,
          face: face,
          fans: fans,
          reason: seed.reason,
          archiveCount: archiveCount,
          likes: likes,
          badge: seed.badge,
        ),
      );
    }
    if (i + batchSize < seeds.length) {
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
  }
  if (dirty) await repo.saveFansBase(base);
  return out;
});

/// 汇总新晋 UP 主最近 2 条投稿；批次并发拉取，返回全部动态供首页按分区筛选。
final risingDynamicsProvider = FutureProvider<List<RisingDynamic>>((
  Ref ref,
) async {
  final List<RisingSeed> seeds = await ref.watch(risingSeedsProvider.future);
  final UpDataRepository data = ref.watch(upDataRepositoryProvider);
  final List<RisingDynamic> items = <RisingDynamic>[];
  const int batchSize = 3;
  for (int i = 0; i < seeds.length; i += batchSize) {
    final List<RisingSeed> batch = seeds.sublist(
      i,
      i + batchSize > seeds.length ? seeds.length : i + batchSize,
    );
    final List<List<RisingDynamic>> results = await Future.wait(
      batch.map((RisingSeed seed) async {
        try {
          final List<UpVideo> videos = await data.fetchLatestVideos(
            seed.mid,
            limit: 2,
          );
          return videos
              .map(
                (UpVideo v) =>
                    RisingDynamic(mid: seed.mid, upName: seed.name, video: v),
              )
              .toList();
        } catch (_) {
          // 单个账号失败不影响整体动态条。
          return <RisingDynamic>[];
        }
      }),
    );
    for (final List<RisingDynamic> part in results) {
      items.addAll(part);
    }
    if (i + batchSize < seeds.length) {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
  }
  items.sort(
    (RisingDynamic a, RisingDynamic b) =>
        b.video.created.compareTo(a.video.created),
  );
  return items;
});

/// 读取最近投稿的点赞、投币、收藏、评论、弹幕、分享统计，计算每位新晋 UP
/// 近作日均点赞与日均互动。单条失败不影响整体。
final risingInsightsProvider = FutureProvider<Map<String, RisingInsight>>((
  Ref ref,
) async {
  final List<RisingDynamic> dynamics = await ref.watch(
    risingDynamicsProvider.future,
  );
  final UpDataRepository data = ref.watch(upDataRepositoryProvider);
  final List<String> bvids = <String>[];
  final Set<String> seen = <String>{};
  for (final RisingDynamic d in dynamics) {
    final String bvid = d.video.bvid;
    if (bvid.isNotEmpty && seen.add(bvid)) bvids.add(bvid);
  }
  final Map<String, VideoEngagement> engagements = <String, VideoEngagement>{};
  const int batchSize = 6;
  for (int i = 0; i < bvids.length; i += batchSize) {
    final List<String> batch = bvids.sublist(
      i,
      i + batchSize > bvids.length ? bvids.length : i + batchSize,
    );
    final List<MapEntry<String, VideoEngagement?>> results = await Future.wait(
      batch.map((String bvid) async {
        try {
          return MapEntry<String, VideoEngagement?>(
            bvid,
            await data.fetchVideoEngagement(bvid),
          );
        } catch (_) {
          return MapEntry<String, VideoEngagement?>(bvid, null);
        }
      }),
    );
    for (final MapEntry<String, VideoEngagement?> e in results) {
      final VideoEngagement? eng = e.value;
      if (eng != null) engagements[e.key] = eng;
    }
    if (i + batchSize < bvids.length) {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
  }
  return computeRisingInsights(
    dynamics: dynamics,
    engagements: engagements,
    nowSec: DateTime.now().millisecondsSinceEpoch ~/ 1000,
  );
});
