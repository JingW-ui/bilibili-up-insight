import 'package:bili_benchmark/core/storage/preferences.dart';
import 'package:bili_benchmark/features/benchmark/domain/month_stats.dart';
import 'package:bili_benchmark/features/benchmark/domain/up_video.dart';
import 'package:bili_benchmark/features/benchmark/presentation/widgets/month_stats_section.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('时长分布用饼图展示有投稿的分档，0 条分档不出现', (WidgetTester tester) async {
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

    expect(find.text('时长分布'), findsOneWidget);
    expect(find.byKey(const Key('duration_pie_chart')), findsOneWidget);
    expect(find.text('条投稿'), findsOneWidget);
    expect(find.text('投稿占比'), findsNothing);
    expect(find.text('0 条'), findsNothing);
    expect(find.textContaining('其余'), findsNothing);
    expect(find.text('62.5%'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
    expect(find.text('12.5%'), findsOneWidget);
    expect(find.text('5 条 · 中位 460万'), findsOneWidget);
    expect(find.text('2 条 · 中位 520万 · 样本少'), findsOneWidget);
    expect(find.text('1 条 · 中位 300万 · 样本少'), findsOneWidget);
    expect(find.textContaining('天有投稿'), findsOneWidget);
    expect(find.text('发布时间热力'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
