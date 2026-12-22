import 'package:bili_benchmark/features/benchmark/domain/month_stats.dart';
import 'package:bili_benchmark/features/benchmark/domain/up_video.dart';
import 'package:flutter_test/flutter_test.dart';

UpVideo _v(String bvid, DateTime created, {int play = 1000}) => UpVideo(
  bvid: bvid,
  title: '测试视频 $bvid',
  pic: '',
  created: created.millisecondsSinceEpoch ~/ 1000,
  length: 600,
  play: play,
  danmaku: 10,
  comment: 5,
);

FetchMeta _meta({int fetched = 20}) => FetchMeta(
  pages: 1,
  fetched: fetched,
  total: fetched,
  truncated: false,
  exhausted: true,
  oldestCreated: 0,
  prevComplete: true,
  coveredDays: 500,
);

void main() {
  final DateTime now = DateTime(2026, 12, 21, 12);

  test('近 30 天有投稿时保持 30 天窗口', () {
    final MonthStats s = MonthStats.compute(
      <UpVideo>[
        _v('BV1', now.subtract(const Duration(days: 2))),
        _v('BV2', now.subtract(const Duration(days: 12))),
        _v('BV3', now.subtract(const Duration(days: 40))),
      ],
      _meta(),
      now: now,
    );
    expect(s.windowDays, 30);
    expect(s.expanded, isFalse);
    expect(s.windowLabel, '近 30 天');
    expect(s.countWindow, 2);
    expect(s.calendar.length, 30);
    expect(s.topVideos.length, 2);
  });

  test('近 30 天无更新时自动扩展到 60 天', () {
    final MonthStats s = MonthStats.compute(
      <UpVideo>[
        _v('BV1', now.subtract(const Duration(days: 40)), play: 5000),
        _v('BV2', now.subtract(const Duration(days: 50)), play: 1000),
        _v('BV3', now.subtract(const Duration(days: 100)), play: 3000),
      ],
      _meta(),
      now: now,
    );
    expect(s.windowDays, 60);
    expect(s.expanded, isTrue);
    expect(s.windowLabel, '近 60 天');
    expect(s.windowShort, '60 天');
    expect(s.countWindow, 2);
    expect(s.topVideos.map((UpVideo v) => v.bvid), <String>['BV1', 'BV2']);
    expect(s.lowVideos, isEmpty);
    expect(s.calendar.length, 60);
    expect(s.momDesc, contains('已自动扩展'));
    expect(s.avgWeekly, closeTo(2 / 60 * 7, 1e-9));
  });

  test('半年内无投稿但一年内有投稿时使用一年窗口', () {
    final MonthStats s = MonthStats.compute(
      <UpVideo>[
        _v('BV1', now.subtract(const Duration(days: 200))),
        _v('BV2', now.subtract(const Duration(days: 250))),
      ],
      _meta(),
      now: now,
    );
    expect(s.windowDays, 365);
    expect(s.expanded, isTrue);
    expect(s.windowLabel, '近一年');
    expect(s.windowShort, '一年');
    expect(s.countWindow, 2);
    expect(s.calendar.length, 365);
    expect(s.topVideos.length, 2);
  });

  test('一年以上没有投稿时回退最近 30 条历史投稿避免空白', () {
    final List<UpVideo> old = List<UpVideo>.generate(
      40,
      (int i) => _v(
        'BV$i',
        now.subtract(Duration(days: 400 + i * 10)),
        play: 1000 + i * 100,
      ),
    );
    final MonthStats s = MonthStats.compute(old, _meta(fetched: 40), now: now);
    expect(s.historyFallback, isTrue);
    expect(s.expanded, isTrue);
    expect(s.windowLabel, '历史');
    expect(s.windowShort, '历史');
    expect(s.countWindow, 30);
    expect(s.topVideos.length, 5);
    expect(s.lowVideos.length, 3);
    expect(s.calendar, isEmpty);
    expect(s.momDesc, contains('已自动扩展'));
  });
}
