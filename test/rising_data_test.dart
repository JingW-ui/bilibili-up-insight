import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:bili_benchmark/features/benchmark/domain/up_video.dart';
import 'package:bili_benchmark/features/featured/domain/rising_up.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('头部名单只保留影视飓风主账号且不含矩阵分类', () async {
    final String raw = await rootBundle.loadString('assets/data/featured.json');
    final Map<String, dynamic> json = jsonDecode(raw) as Map<String, dynamic>;
    final List<dynamic> ups = json['ups'] as List<dynamic>;
    expect(ups.length, 80);
    final Map<String, int> tagCounts = <String, int>{};
    for (final dynamic e in ups) {
      final Map<String, dynamic> m = Map<String, dynamic>.from(e as Map);
      final String tag = '${m['tag'] ?? ''}';
      expect(tag.isNotEmpty, isTrue);
      expect('${m['mid'] ?? ''}'.isNotEmpty, isTrue);
      expect('${m['name'] ?? ''}'.isNotEmpty, isTrue);
      expect('${m['face'] ?? ''}'.startsWith('https://'), isTrue);
      expect('${m['reason'] ?? ''}'.isNotEmpty, isTrue);
      tagCounts[tag] = (tagCounts[tag] ?? 0) + 1;
    }
    expect(tagCounts.length, 8);
    for (final String tag in <String>[
      '科技数码',
      'AI/编程',
      '知识科普',
      '生活美食',
      '影视解说',
      '游戏',
      '财经商业',
      '动画/音乐',
    ]) {
      expect(tagCounts[tag], 10, reason: '$tag 应有 10 位头部 UP 主');
    }
    final List<dynamic> ysjf = ups
        .where((dynamic e) => (e as Map)['mid'] == '946974')
        .toList();
    expect(ysjf.length, 1);
    for (final dynamic e in ups) {
      final Map<String, dynamic> m = Map<String, dynamic>.from(e as Map);
      expect('${m['group'] ?? ''}'.contains('影视飓风矩阵'), isFalse);
      expect(m['name'] == '亿点点不一样', isFalse);
    }
  });

  test('新晋榜种子包含百大新面孔与涨粉新星且 UID 唯一', () async {
    final String raw = await rootBundle.loadString(
      'assets/data/rising_ups.json',
    );
    final Map<String, dynamic> json = jsonDecode(raw) as Map<String, dynamic>;
    final List<dynamic> ups = json['ups'] as List<dynamic>;
    expect(ups.length, greaterThanOrEqualTo(8));
    final Set<String> mids = <String>{};
    final Set<String> tags = <String>{};
    for (final dynamic e in ups) {
      final Map<String, dynamic> m = Map<String, dynamic>.from(e as Map);
      final String mid = '${m['mid']}';
      expect(mid.isNotEmpty, isTrue);
      expect(mids.add(mid), isTrue);
      expect('${m['reason']}'.isNotEmpty, isTrue);
      tags.add('${m['tag']}');
    }
    expect(tags.contains('新晋百大'), isTrue);
    expect(tags.contains('涨粉新星'), isTrue);
    final Set<String> sectors = <String>{};
    for (final dynamic e in ups) {
      final Map<String, dynamic> m = Map<String, dynamic>.from(e as Map);
      final String sector = '${m['sector'] ?? ''}';
      expect(sector.isNotEmpty, isTrue);
      sectors.add(sector);
    }
    expect(sectors.length, 5);
    final Map<String, int> sectorCounts = <String, int>{};
    for (final dynamic e in ups) {
      final Map<String, dynamic> m = Map<String, dynamic>.from(e as Map);
      final String sector = '${m['sector']}';
      sectorCounts[sector] = (sectorCounts[sector] ?? 0) + 1;
    }
    for (final String sector in <String>['游戏', '知识', '动画', '科技', '生活']) {
      expect(sectorCounts[sector], 8, reason: '$sector 应有 8 位新晋 UP 主');
    }
    expect(ups.length, 40);
  });

  test('按最近投稿的发布时间计算日均点赞与互动速度', () {
    final int now = 1800000000;
    UpVideo video(String bvid, int ageDays) => UpVideo(
      bvid: bvid,
      title: bvid,
      pic: '',
      created: now - ageDays * 86400,
      length: 60,
      play: 1000,
      danmaku: 10,
      comment: 20,
    );
    final List<RisingDynamic> dynamics = <RisingDynamic>[
      RisingDynamic(mid: 'm1', upName: 'UP1', video: video('BV1', 10)),
      RisingDynamic(mid: 'm1', upName: 'UP1', video: video('BV2', 2)),
    ];
    final Map<String, VideoEngagement> engagements = <String, VideoEngagement>{
      'BV1': const VideoEngagement(
        view: 1000,
        like: 100,
        coin: 10,
        favorite: 20,
        reply: 30,
        danmaku: 20,
        share: 20,
      ),
      'BV2': const VideoEngagement(
        view: 3000,
        like: 300,
        coin: 30,
        favorite: 60,
        reply: 90,
        danmaku: 30,
        share: 90,
      ),
    };
    final Map<String, RisingInsight> result = computeRisingInsights(
      dynamics: dynamics,
      engagements: engagements,
      nowSec: now,
    );
    final RisingInsight insight = result['m1']!;
    expect(insight.sampleCount, 2);
    expect(insight.likeTotal, 400);
    expect(insight.interactTotal, 800);
    // 日均点赞 = (100/10 + 300/2) / 2 = 80；日均互动 = (200/10 + 600/2) / 2 = 160
    expect(insight.likePerDay, closeTo(80, 0.001));
    expect(insight.interactPerDay, closeTo(160, 0.001));
    expect(insight.likeRate, closeTo(400 / 4000, 0.0001));
    expect(insight.interactRate, closeTo(800 / 4000, 0.0001));
  });
}
