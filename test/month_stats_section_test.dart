import 'package:bili_benchmark/core/storage/preferences.dart';
import 'package:bili_benchmark/core/utils/formatters.dart';
import 'package:bili_benchmark/features/benchmark/domain/month_stats.dart';
import 'package:bili_benchmark/features/benchmark/domain/up_video.dart';
import 'package:bili_benchmark/features/benchmark/presentation/widgets/month_stats_section.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('创作画像展示 KPI、更新节奏、时长结构、发布时间与标题高频词', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final int now = DateTime(2026, 12, 24, 16).millisecondsSinceEpoch ~/ 1000;
    final List<UpVideo> videos = <UpVideo>[
      for (int i = 0; i < 5; i++)
        UpVideo(
          bvid: 'BV1durA$i',
          title: '影视飓风 相机 测评 $i',
          pic: '',
          created: now - (i + 1) * 86400,
          length: 900,
          play: 4000000 + i * 300000,
          danmaku: 15000,
          comment: 2000,
        ),
      for (int i = 0; i < 2; i++)
        UpVideo(
          bvid: 'BV1durB$i',
          title: '影视飓风 相机 长视频 $i',
          pic: '',
          created: now - (i + 7) * 86400,
          length: 1500,
          play: 5000000 + i * 400000,
          danmaku: 15000,
          comment: 2000,
        ),
      UpVideo(
        bvid: 'BV1durC0',
        title: '影视飓风 相机 直播回放',
        pic: '',
        created: now - 10 * 86400,
        length: 4200,
        play: 3000000,
        danmaku: 15000,
        comment: 2000,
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
              padding: const EdgeInsets.all(20),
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

    expect(find.text('近 30 天创作画像'), findsOneWidget);
    expect(find.text('近 30 天 8 条'), findsOneWidget);

    // KPI 四宫格。
    expect(find.text('平均播放'), findsOneWidget);
    expect(find.text('爆款'), findsOneWidget);
    expect(find.text('互动率'), findsOneWidget);
    expect(find.text(fmtCount(stats.avgPlay)), findsOneWidget);
    expect(
      find.text(
        '中位 ${fmtCount(stats.medianPlay)} · 最高 ${fmtCount(stats.maxPlay)}',
      ),
      findsOneWidget,
    );
    expect(find.text(stats.interactRate.toStringAsFixed(1)), findsOneWidget);

    // 更新节奏与时长、发布时间结构。
    expect(find.text('更新节奏'), findsOneWidget);
    expect(
      find.text('约每周 ${stats.avgWeekly.toStringAsFixed(1)} 条'),
      findsOneWidget,
    );
    expect(find.text('中位间隔'), findsOneWidget);
    expect(find.text('最长断更'), findsOneWidget);
    expect(find.text('最近更新'), findsOneWidget);
    expect(find.text('时长结构'), findsOneWidget);
    expect(find.text('10–20 分钟'), findsOneWidget);
    expect(find.textContaining('62.5%'), findsOneWidget);
    expect(find.text('20–60 分钟'), findsOneWidget);
    expect(find.textContaining('25%'), findsOneWidget);
    expect(find.text('60 分钟+'), findsOneWidget);
    expect(find.text('发布时间'), findsOneWidget);

    // 高频词 chips。
    expect(find.text('标题高频词'), findsOneWidget);
    expect(find.text('相机'), findsOneWidget);
    expect(find.text('×8'), findsWidgets);

    expect(tester.takeException(), isNull);
  });
}
