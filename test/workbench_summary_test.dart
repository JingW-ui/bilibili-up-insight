import 'package:bili_benchmark/core/utils/formatters.dart';
import 'package:bili_benchmark/features/benchmark/domain/month_stats.dart';
import 'package:bili_benchmark/features/benchmark/domain/up_video.dart';
import 'package:bili_benchmark/features/benchmark/presentation/widgets/workbench_summary.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

UpVideo _v(String bvid, int dayAgo, int play) => UpVideo(
  bvid: bvid,
  title: '测试视频 $bvid',
  pic: '',
  created:
      DateTime(2026, 12, 24).millisecondsSinceEpoch ~/ 1000 - dayAgo * 86400,
  length: 600,
  play: play,
  danmaku: 1000,
  comment: 200,
);

void main() {
  testWidgets('工作台数据快照展示核心指标并支持点击进入画像', (WidgetTester tester) async {
    final MonthStats stats = MonthStats.compute(
      <UpVideo>[
        _v('BV1', 1, 1000000),
        _v('BV2', 3, 1000000),
        _v('BV3', 5, 5000000),
        _v('BVprev', 45, 500000),
      ],
      const FetchMeta(
        pages: 1,
        fetched: 4,
        total: 4,
        truncated: false,
        exhausted: true,
        oldestCreated: 0,
        prevComplete: true,
        coveredDays: 60,
      ),
    );
    int taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(20),
            child: WorkbenchSummary(stats: stats, onTap: () => taps++),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('近 30 天更新'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('+200%'), findsOneWidget);
    expect(find.text('平均播放'), findsOneWidget);
    expect(find.text(fmtCount(stats.avgPlay)), findsOneWidget);
    expect(find.text('中位 ${fmtCount(stats.medianPlay)}'), findsOneWidget);
    expect(find.text('爆款'), findsOneWidget);
    expect(find.text('互动率'), findsOneWidget);
    expect(find.text('≥2× 中位'), findsOneWidget);

    await tester.tap(find.byKey(const Key('workbench_summary')));
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });
}
