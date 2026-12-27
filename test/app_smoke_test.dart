import 'package:bili_benchmark/app/app.dart';
import 'package:bili_benchmark/core/theme/app_colors.dart';
import 'package:bili_benchmark/core/theme/app_theme.dart';
import 'package:bili_benchmark/core/network/relay_client.dart';
import 'package:bili_benchmark/core/storage/preferences.dart';
import 'package:bili_benchmark/features/favorites/data/favorites_repository.dart';
import 'package:bili_benchmark/features/favorites/domain/fav_models.dart';
import 'package:bili_benchmark/features/favorites/presentation/favorites_folder_page.dart';
import 'package:bili_benchmark/features/featured/data/rising_repository.dart';
import 'package:bili_benchmark/features/featured/domain/featured_up.dart';
import 'package:bili_benchmark/features/featured/domain/rising_up.dart';
import 'package:bili_benchmark/features/featured/presentation/widgets/featured_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('提示条主题为白底黑字', () {
    final ThemeData theme = buildAppTheme();
    expect(theme.snackBarTheme.backgroundColor, Colors.white);
    expect(theme.snackBarTheme.contentTextStyle?.color, AppColors.ink);
  });

  testWidgets('推荐页展示头部 UP 主并支持横向滑动分类与新晋榜', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    PackageInfo.setMockInitialValues(
      appName: 'UP主解析',
      packageName: 'com.jingwui.bili_benchmark',
      version: '9.9.9',
      buildNumber: '1',
      buildSignature: '',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          risingUpsProvider.overrideWith((Ref ref) async => <FeaturedUp>[]),
          risingDynamicsProvider.overrideWith(
            (Ref ref) async => <RisingDynamic>[],
          ),
          risingInsightsProvider.overrideWith(
            (Ref ref) async => <String, RisingInsight>{},
          ),
        ],
        child: const BiliBenchmarkApp(),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();

    expect(find.text('头部 UP 主'), findsOneWidget);
    expect(find.text('80 位'), findsOneWidget);
    expect(find.text('影视飓风矩阵'), findsNothing);
    expect(find.text('新晋/涨粉'), findsOneWidget);
    expect(find.text('粉丝'), findsWidgets);
    expect(find.text('投稿'), findsWidgets);
    expect(find.text('获赞'), findsWidgets);
    expect(find.byIcon(Icons.emoji_events_rounded), findsWidgets);

    await tester.tap(find.text('科技数码').first);
    await tester.pumpAndSettle();
    expect(find.text('10 位'), findsOneWidget);
    final ScrollableState tabScroll = tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('featured-category-tabs')),
        matching: find.byType(Scrollable),
      ),
    );
    for (int i = 0; i < 3; i++) {
      await tester.drag(find.byType(PageView), const Offset(-320, 0));
      await tester.pumpAndSettle();
    }
    expect(tabScroll.position.pixels, greaterThan(0));

    for (int i = 0; i < 4; i++) {
      await tester.drag(find.byType(PageView), const Offset(320, 0));
      await tester.pumpAndSettle();
    }
    expect(find.text('新晋 / 涨粉 UP 主'), findsOneWidget);
    expect(find.text('40 位'), findsOneWidget);
    expect(find.text('新晋动态'), findsNothing);

    await tester.drag(find.byType(PageView), const Offset(320, 0));
    await tester.pumpAndSettle();
    expect(find.text('80 位'), findsOneWidget);

    await tester.tap(find.text('设置').last);
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump();
    expect(find.text('未登录 B 站账号'), findsOneWidget);
    expect(find.text('B 站登录'), findsOneWidget);
    expect(find.text('缓存与数据'), findsOneWidget);
    expect(find.text('字幕分析默认条数'), findsOneWidget);
    final Finder settingsScroll = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(
      find.text('ASR 设置'),
      220,
      scrollable: settingsScroll,
    );
    expect(find.text('ASR 设置'), findsOneWidget);
    // 版本号来自 package_info_plus（单一来源 pubspec.yaml），不再写死在 Dart 代码里。
    await tester.scrollUntilVisible(
      find.text('v9.9.9 · 个人自用 Android 版'),
      220,
      scrollable: settingsScroll,
    );
    expect(find.text('v9.9.9 · 个人自用 Android 版'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('品牌卡片登录态展示总播放与徽章', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 160,
              height: 154,
              child: FeaturedCard(
                up: const FeaturedUp(
                  mid: '946974',
                  name: '影视飓风',
                  tag: '科技数码',
                  face: '',
                  fans: 19349791,
                  reason: '影视飓风主账号，用极限实验和电影级制作讲科技，适合学大制作怎么选题和拆合集',
                  archiveCount: 962,
                  likes: 135044913,
                  badge: '百大UP主',
                ),
                loggedIn: true,
                totalViews: 123456789,
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('总播放'), findsOneWidget);
    expect(find.text('1.2亿'), findsOneWidget);
    expect(find.byIcon(Icons.emoji_events_rounded), findsOneWidget);
    expect(find.text('粉丝'), findsOneWidget);
    expect(find.text('获赞'), findsOneWidget);
  });

  testWidgets('收藏视频卡片提供字幕、弹幕分析与加入音乐快捷入口', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          favoritesRepositoryProvider.overrideWithValue(
            _FakeFavoritesRepository(),
          ),
        ],
        child: const MaterialApp(home: FavoritesFolderPage(mediaId: 1)),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();

    expect(find.text('收藏视频'), findsOneWidget);
    expect(find.text('字幕分析'), findsOneWidget);
    expect(find.text('弹幕分析'), findsOneWidget);
    expect(find.text('加入音乐'), findsOneWidget);
    expect(find.text('分析 UP 主'), findsOneWidget);
    expect(find.byIcon(Icons.subtitles_rounded), findsOneWidget);
    expect(find.byIcon(Icons.forum_outlined), findsOneWidget);
  });
}

class _FakeFavoritesRepository extends FavoritesRepository {
  _FakeFavoritesRepository() : super(RelayClient());

  @override
  Future<FavPageData> fetchFolderVideos(
    int mediaId, {
    int pn = 1,
    int ps = 20,
  }) async {
    return const FavPageData(
      folderTitle: '测试收藏夹',
      mediaCount: 1,
      hasMore: false,
      videos: <FavVideo>[
        FavVideo(
          aid: 1,
          bvid: 'BV1xx411c7mD',
          title: '测试视频',
          cover: '',
          duration: 125,
          pubdate: 0,
          play: 1234,
          danmaku: 0,
          upperMid: '946974',
          upperName: '影视飓风',
          upperFace: '',
          favTime: 0,
        ),
      ],
    );
  }
}
