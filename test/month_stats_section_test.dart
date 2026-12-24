import 'package:bili_benchmark/core/storage/preferences.dart';
import 'package:bili_benchmark/features/benchmark/domain/month_stats.dart';
import 'package:bili_benchmark/features/benchmark/domain/up_video.dart';
import 'package:bili_benchmark/features/benchmark/presentation/widgets/month_stats_section.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('创作画像浓缩为两句话，不再展示 KPI 方块与饼图/日历/热力组件', (WidgetTester tester) async {
    final int now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final List<UpVideo> videos = <UpVideo>[
      for (int i = 0; i < 5; i++)
        UpVideo(
          bvid: 'BV1durA$i',
          title: '十到二十分钟视频 $i',
          pic: '',
          created: now - (i + 1) * 86400,
          length: 900,
          play: 4000000 + i * 300000,
          danmaku: 1000,
          comment: 200,
        ),
      for (int i = 0; i < 2; i++)
        UpVideo(
          bvid: 'BV1durB$i',
          title: '二十到六十分钟视频 $i',
          pic: '',
          created: now - (i + 7) * 86400,
          length: 1500,
          play: 5000000 + i * 400000,
          danmaku: 1500,
          comment: 300,
        ),
      UpVideo(
        bvid: 'BV1durC0',
        title: '超长视频',
        pic: '',
        created: now - 10 * 86400,
        length: 4200,
        play: 3000000,
        danmaku: 800,
        comment: 100,
      ),
    ];
    const FetchMeta meta = FetchMeta(
      pages: 1,
      fetched: 8,
      total: 8,
      truncated: false,
      exhausted: true,
      oldestCreated: 0,
      prevComplete: true,
      coveredDays: 30,
    );
    final MonthStats stats = MonthStats.compute(videos, meta);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 360,
                child: MonthStatsSection(stats: stats),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final Text tempo = tester.widget<Text>(
      find.byKey(const Key('month_stats_tempo')),
    );
    final Text play = tester.widget<Text>(
      find.byKey(const Key('month_stats_play')),
    );
    final String tempoText = tempo.data!;
    final String playText = play.data!;

    // 每段恰好一句话（只在结尾出现一个句号）。
    expect('。'.allMatches(tempoText).length, 1);
    expect(tempoText.endsWith('。'), isTrue);
    expect('。'.allMatches(playText).length, 1);
    expect(playText.endsWith('。'), isTrue);

    // 第一句：更新节奏 + 时长结构。
    expect(tempoText, contains('近 30 天更新 8 条'));
    expect(tempoText, contains('前 30 天 0 条，本期新增'));
    expect(tempoText, contains('约每周 1.9 条'));
    expect(tempoText, contains('中位 1.0 天一条（最长断更 2.0 天）'));
    expect(tempoText, contains('最近 1 天前更新'));
    expect(tempoText, contains('平均时长 24 分 23 秒'));
    expect(tempoText, contains('以 10–20 分钟（62.5%）和 20–60 分钟（25%）为主'));

    // 第二句：播放与互动 + 发布时段 + 高频词。
    expect(playText, contains('平均播放 455万（中位 475万、最高 540万）'));
    expect(playText, contains('爆款 0 条、互动率 0.0%'));
    expect(playText, contains('最常在'));

    // 旧的密集组件全部移除。
    expect(find.byKey(const Key('duration_pie_chart')), findsNothing);
    expect(find.text('时长分布'), findsNothing);
    expect(find.text('发布时间热力'), findsNothing);
    expect(find.text('平均标题字数'), findsNothing);
    expect(find.textContaining('条投稿'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
