import 'package:bili_benchmark/core/storage/preferences.dart';
import 'package:bili_benchmark/features/benchmark/domain/up_video.dart';
import 'package:bili_benchmark/features/benchmark/presentation/widgets/recent_videos_section.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

UpVideo _video({
  required String bvid,
  required String title,
  required DateTime created,
  int play = 500000,
  int danmaku = 100,
  int comment = 10,
  int length = 600,
}) => UpVideo(
  bvid: bvid,
  title: title,
  pic: '',
  created: created.millisecondsSinceEpoch ~/ 1000,
  length: length,
  play: play,
  danmaku: danmaku,
  comment: comment,
);

bool _isBefore(Offset a, Offset b) =>
    (a.dy - b.dy).abs() < 0.5 ? a.dx < b.dx : a.dy < b.dy;

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: SizedBox(width: 320, child: child),
    ),
  ),
);

void main() {
  testWidgets('投稿卡片展示相对均值倍数并只保留字幕和更多入口', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final UpVideo video = _video(
      bvid: 'BV1test',
      title: '我们拍到了蓝鲸！',
      created: DateTime(2024, 5, 1),
      play: 2699000,
      danmaku: 2179,
      comment: 4383,
      length: 166,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: _wrap(
          RecentVideosSection(videos: <UpVideo>[video], averagePlay: 1000000),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('最近投稿'), findsOneWidget);
    expect(find.text('已加载 1 条 · 可搜索与排序'), findsOneWidget);
    expect(find.text('爆款 2.7×'), findsOneWidget);
    expect(find.text('269.9万'), findsOneWidget);
    expect(find.text('2179'), findsOneWidget);
    expect(find.text('2:46'), findsOneWidget);
    expect(find.text('2024-05-01'), findsOneWidget);
    expect(find.textContaining('4383'), findsNothing);
    expect(find.text('字幕'), findsOneWidget);
    expect(find.text('更多'), findsOneWidget);
    expect(find.text('弹幕'), findsNothing);

    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();
    expect(find.text('单集操作'), findsOneWidget);
    expect(find.text('弹幕分析'), findsOneWidget);
    expect(find.text('加入音乐'), findsOneWidget);
    expect(find.text('复制给 AI（标题 + 封面）'), findsOneWidget);
    expect(find.text('复制封面链接'), findsOneWidget);
    expect(find.text('复制标题'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('投稿工作台支持搜索、按播放/评论/时长排序与分页展开', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final DateTime now = DateTime(2026, 12, 24);
    final List<UpVideo> videos = <UpVideo>[
      _video(
        bvid: 'BVlatest',
        title: '蓝鲸观察 最新视频',
        created: now,
        play: 1000000,
        comment: 10,
        length: 300,
      ),
      _video(
        bvid: 'BVplay',
        title: '高播放相机测评',
        created: now.subtract(const Duration(days: 1)),
        play: 5000000,
        comment: 20,
        length: 400,
      ),
      _video(
        bvid: 'BVcomment',
        title: '高评论视频',
        created: now.subtract(const Duration(days: 2)),
        play: 1200000,
        comment: 900,
        length: 500,
      ),
      _video(
        bvid: 'BVlong',
        title: '超长直播回放',
        created: now.subtract(const Duration(days: 3)),
        play: 800000,
        comment: 5,
        length: 7200,
      ),
      for (int i = 4; i < 12; i++)
        _video(
          bvid: 'BV$i',
          title: '常规视频 $i',
          created: now.subtract(Duration(days: i)),
          play: 500000 - i * 10000,
          comment: 5,
          length: 600,
        ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: _wrap(RecentVideosSection(videos: videos, averagePlay: 1000000)),
      ),
    );
    await tester.pump();

    expect(find.text('已加载 12 条 · 可搜索与排序'), findsOneWidget);
    expect(find.text('爆款 5.0×'), findsOneWidget);
    expect(find.text('常规视频 10'), findsNothing);
    expect(find.text('展开更多（还有 2 条）'), findsOneWidget);

    await _tapVisible(tester, find.text('展开更多（还有 2 条）'));
    expect(find.text('常规视频 10'), findsOneWidget);
    expect(find.text('常规视频 11'), findsOneWidget);
    expect(find.text('展开更多（还有 2 条）'), findsNothing);

    await tester.enterText(find.byType(TextField), '蓝鲸');
    await tester.pump();
    expect(find.text('匹配 1 条'), findsOneWidget);
    expect(find.text('蓝鲸观察 最新视频'), findsOneWidget);
    expect(find.text('高播放相机测评'), findsNothing);

    await _tapVisible(tester, find.byTooltip('清空搜索'));
    expect(find.text('已加载 12 条 · 可搜索与排序'), findsOneWidget);

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('video_sort_play')),
    );
    expect(
      _isBefore(
        tester.getTopLeft(find.text('高播放相机测评')),
        tester.getTopLeft(find.text('蓝鲸观察 最新视频')),
      ),
      isTrue,
    );

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('video_sort_comment')),
    );
    expect(
      _isBefore(
        tester.getTopLeft(find.text('高评论视频')),
        tester.getTopLeft(find.text('高播放相机测评')),
      ),
      isTrue,
    );

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('video_sort_duration')),
    );
    expect(
      _isBefore(
        tester.getTopLeft(find.text('超长直播回放')),
        tester.getTopLeft(find.text('高评论视频')),
      ),
      isTrue,
    );

    expect(tester.takeException(), isNull);
  });
}
