import 'dart:convert';

import 'package:bili_benchmark/core/network/relay_client.dart';
import 'package:bili_benchmark/core/storage/preferences.dart';
import 'package:bili_benchmark/core/widgets/video_card_actions.dart';
import 'package:bili_benchmark/features/ai_package/domain/local_library.dart';
import 'package:bili_benchmark/features/subtitle/data/audio_download_repository.dart';
import 'package:bili_benchmark/features/subtitle/domain/subtitle_document.dart';
import 'package:bili_benchmark/features/music/application/music_player_controller.dart';
import 'package:bili_benchmark/features/music/data/music_source_repository.dart';
import 'package:bili_benchmark/features/music/domain/music_classifier.dart';
import 'package:bili_benchmark/features/music/domain/music_library.dart';
import 'package:bili_benchmark/features/music/domain/music_meta.dart';
import 'package:bili_benchmark/features/music/domain/music_track.dart';
import 'package:bili_benchmark/features/music/presentation/music_library_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

MusicTrack _track(String bvid, int cid, String title, {bool cached = true}) {
  return MusicTrack(
    bvid: bvid,
    cid: cid,
    title: title,
    owner: '测试 UP',
    cover: '',
    audioPath: cached ? '/tmp/$bvid.m4a' : '',
    durationMs: 180000,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel playerChannel = MethodChannel(
    'com.jingwui.bili_benchmark/audio_player',
  );
  final List<MethodCall> calls = <MethodCall>[];
  bool playing = false;
  int positionMs = 0;
  double speed = 1.0;
  late SharedPreferences prefs;

  Map<String, dynamic> snapshot() => <String, dynamic>{
    'loaded': true,
    'positionMs': positionMs,
    'durationMs': 180000,
    'playing': playing,
    'completed': false,
    'speed': speed,
  };

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
    calls.clear();
    playing = false;
    positionMs = 0;
    speed = 1.0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(playerChannel, (MethodCall call) async {
          calls.add(call);
          switch (call.method) {
            case 'load':
              return snapshot();
            case 'play':
              playing = true;
              return snapshot();
            case 'pause':
              playing = false;
              return snapshot();
            case 'seek':
              positionMs =
                  ((call.arguments as Map<dynamic, dynamic>)['positionMs']
                          as num)
                      .toInt();
              return snapshot();
            case 'setSpeed':
              speed =
                  ((call.arguments as Map<dynamic, dynamic>)['speed'] as num)
                      .toDouble();
              return snapshot();
            case 'state':
              return snapshot();
            case 'stop':
              return true;
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(playerChannel, null);
  });

  test('全局播放控制器支持队列、上一首/下一首、倍速、模式与喜欢', () async {
    final ProviderContainer container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    final MusicPlayerController controller = container.read(
      musicPlayerProvider.notifier,
    );
    final MusicTrack a = _track('BV1', 1, '第一首');
    final MusicTrack b = _track('BV2', 2, '第二首');

    await controller.playQueue(<MusicTrack>[a, b], startIndex: 0);
    MusicPlayerState state = container.read(musicPlayerProvider);
    expect(state.current?.key, 'BV1_1');
    expect(state.playing, isTrue);
    expect(state.loaded, isTrue);
    expect(state.duration, const Duration(seconds: 180));
    expect(calls.any((MethodCall c) => c.method == 'load'), isTrue);

    await controller.toggle();
    expect(container.read(musicPlayerProvider).playing, isFalse);
    await controller.toggle();
    expect(container.read(musicPlayerProvider).playing, isTrue);

    await controller.next();
    state = container.read(musicPlayerProvider);
    expect(state.current?.key, 'BV2_2');
    expect(state.queue.length, 2);

    await controller.previous();
    state = container.read(musicPlayerProvider);
    expect(state.current?.key, 'BV1_1');

    await controller.seek(const Duration(seconds: 12));
    expect(container.read(musicPlayerProvider).position.inSeconds, 12);

    await controller.seekBy(15000);
    expect(container.read(musicPlayerProvider).position.inSeconds, 27);

    await controller.cycleSpeed();
    expect(container.read(musicPlayerProvider).speed, 1.25);

    expect(container.read(musicPlayerProvider).mode, PlaybackMode.repeatAll);
    controller.cycleMode();
    expect(container.read(musicPlayerProvider).mode, PlaybackMode.repeatOne);
    controller.cycleMode();
    expect(container.read(musicPlayerProvider).mode, PlaybackMode.shuffle);
    controller.cycleMode();
    expect(container.read(musicPlayerProvider).mode, PlaybackMode.repeatAll);

    final MusicMetaNotifier meta = container.read(musicMetaProvider.notifier);
    meta.toggleFavorite(a);
    final MusicMeta? saved = container.read(musicMetaProvider)[a.key];
    expect(saved?.favorite, isTrue);
    expect(prefs.getString('music_meta_v1'), contains('"favorite":true'));

    await controller.dismiss();
    state = container.read(musicPlayerProvider);
    expect(state.current, isNull);
    expect(calls.any((MethodCall c) => c.method == 'stop'), isTrue);
  });

  testWidgets('音乐库页展示单曲/喜欢/最近并支持搜索与播放全部', (WidgetTester tester) async {
    final MusicTrack favorite = _track('BV1', 1, '慢慢喜欢你').copyWith(
      favorite: true,
      lastPlayedAt: 2000,
      positionMs: 60000,
      durationMs: 180000,
    );
    final MusicTrack normal = _track(
      'BV2',
      2,
      '普通的一天',
    ).copyWith(lastPlayedAt: 1000);
    final MusicLibraryData data = MusicLibraryData(
      tracks: <MusicTrack>[favorite, normal],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          musicLibraryProvider.overrideWith((Ref ref) async => data),
        ],
        child: const MaterialApp(home: MusicLibraryPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('音乐库'), findsOneWidget);
    expect(find.text('2 首 · 2 首已缓存'), findsOneWidget);
    expect(find.text('继续收听'), findsOneWidget);
    expect(find.text('慢慢喜欢你'), findsWidgets);
    expect(find.text('普通的一天'), findsOneWidget);
    expect(find.text('单曲 2'), findsOneWidget);
    expect(find.text('喜欢 1'), findsOneWidget);
    expect(find.text('最近 2'), findsOneWidget);
    expect(find.text('播放全部'), findsOneWidget);

    // 搜索过滤。
    await tester.enterText(find.byType(TextField), '普通');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('普通的一天'), findsOneWidget);
    expect(find.text('慢慢喜欢你'), findsNothing);
    expect(find.text('1 首'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '');
    await tester.pump(const Duration(milliseconds: 50));

    // 切到「喜欢」只剩收藏歌曲。
    await tester.tap(find.text('喜欢 1'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('慢慢喜欢你'), findsOneWidget);
    expect(find.text('普通的一天'), findsNothing);
  });

  test('显式加入音乐库后无需本地缓存也能进入音乐库', () async {
    final ProviderContainer container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localLibraryProvider.overrideWith(
          (Ref ref) async => const LocalLibrary(
            videos: <SubtitleSource>[],
            audios: <CachedAudio>[],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final MusicMetaNotifier meta = container.read(musicMetaProvider.notifier);
    const MusicTrack track = MusicTrack(
      bvid: 'BV1xx411c7mD',
      cid: 888,
      title: '测试歌曲',
      owner: '测试 UP',
      cover: '',
      durationMs: 180000,
    );
    meta.addToLibrary(track);
    expect(container.read(musicMetaProvider)[track.key]?.inLibrary, isTrue);
    expect(prefs.getString('music_meta_v1'), contains('"inLibrary":true'));

    final ProviderSubscription<AsyncValue<MusicLibraryData>> sub = container
        .listen<AsyncValue<MusicLibraryData>>(musicLibraryProvider, (_, _) {});
    addTearDown(sub.close);
    final MusicLibraryData data = await container.read(
      musicLibraryProvider.future,
    );
    expect(data.tracks.length, 1);
    expect(data.tracks.single.bvid, 'BV1xx411c7mD');
    expect(data.tracks.single.cid, 888);
    expect(data.tracks.single.isCached, isFalse);
  });

  testWidgets('紧凑视频卡片操作行在 156 / 164 宽度下不溢出', (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                SizedBox(
                  width: 156,
                  child: VideoCardActions(
                    compact: true,
                    bvid: 'BV1',
                    title: '最近投稿',
                  ),
                ),
                SizedBox(
                  width: 164,
                  child: Row(
                    children: <Widget>[
                      VideoCardActions(
                        compact: true,
                        bvid: 'BV2',
                        title: '新晋动态',
                      ),
                      const Spacer(),
                      const Text('1.2万', style: TextStyle(fontSize: 10)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('视频卡片点击加入音乐后立即标记已加入', (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          musicSourceRepositoryProvider.overrideWithValue(
            _FakeMusicSourceRepository(),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: VideoCardActions(
              bvid: 'BV1xx411c7mD',
              title: '晴天',
              owner: '周杰伦',
              durationSec: 269,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('字幕分析'), findsOneWidget);
    expect(find.text('弹幕分析'), findsOneWidget);
    expect(find.text('加入音乐'), findsOneWidget);

    await tester.tap(find.text('加入音乐'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('已加入'), findsOneWidget);
    expect(prefs.getString('music_meta_v1'), contains('"cid":12345'));
    expect(prefs.getString('music_meta_v1'), contains('"inLibrary":true'));
    expect(find.text('已加入音乐库'), findsOneWidget);
    final SnackBar snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snackBar.persist, isFalse);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('已加入音乐库'), findsNothing);
  });

  testWidgets('非音乐仍保留手动加入入口，确认后可加入音乐库', (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          musicSourceRepositoryProvider.overrideWithValue(
            _FakeMusicSourceRepository(
              kind: MusicMediaKind.nonMusic,
              reason: '标题含“教程”',
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: VideoCardActions(
              bvid: 'BV1tutorial',
              title: '吉他入门教程',
              owner: '测试 UP',
              durationSec: 600,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('加入音乐'));
    await tester.pumpAndSettle();
    expect(find.text('看起来不是音乐'), findsOneWidget);
    expect(find.textContaining('标题含“教程”'), findsOneWidget);

    await tester.tap(find.text('仍要加入'));
    await tester.pumpAndSettle(const Duration(seconds: 3));
    expect(find.text('已加入'), findsOneWidget);
    expect(prefs.getString('music_meta_v1'), contains('"inLibrary":true'));
    expect(
      prefs.getString('music_meta_v1'),
      contains('"mediaKind":"nonMusic"'),
    );
  });

  test('字幕分析缓存不会自动进入音乐库，删除后重新加入可恢复', () async {
    const SubtitleSource analyzed = SubtitleSource(
      bvid: 'BVsong',
      title: '周杰伦《晴天》官方MV',
      owner: 'UP',
      cover: '',
      duration: 269,
      cid: 11,
      tracks: <SubtitleTrackOption>[],
    );
    final ProviderContainer container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localLibraryProvider.overrideWith(
          (Ref ref) async => const LocalLibrary(
            videos: <SubtitleSource>[analyzed],
            audios: <CachedAudio>[],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final ProviderSubscription<AsyncValue<MusicLibraryData>> sub = container
        .listen<AsyncValue<MusicLibraryData>>(musicLibraryProvider, (_, _) {});
    addTearDown(sub.close);
    final MusicLibraryData empty = await container.read(
      musicLibraryProvider.future,
    );
    expect(empty.tracks, isEmpty);

    final MusicMetaNotifier meta = container.read(musicMetaProvider.notifier);
    const MusicTrack track = MusicTrack(
      bvid: 'BVsong',
      cid: 11,
      title: '周杰伦《晴天》官方MV',
      owner: 'UP',
      cover: '',
      durationMs: 269000,
    );
    meta.addToLibrary(track);
    final MusicLibraryData before = await container.read(
      musicLibraryProvider.future,
    );
    expect(before.tracks.single.key, track.key);

    meta.removeFromLibrary(track);
    expect(
      container.read(musicMetaProvider)[track.key]?.hiddenFromLibrary,
      isTrue,
    );
    final ProviderContainer reloaded = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(reloaded.dispose);
    expect(
      reloaded.read(musicMetaProvider)[track.key]?.hiddenFromLibrary,
      isTrue,
    );
    expect(
      prefs.getString('music_meta_v1'),
      contains('"hiddenFromLibrary":true'),
    );
    container.invalidate(musicLibraryProvider);
    final MusicLibraryData hidden = await container.read(
      musicLibraryProvider.future,
    );
    expect(hidden.tracks, isEmpty);

    meta.addToLibrary(track);
    expect(
      container.read(musicMetaProvider)[track.key]?.hiddenFromLibrary,
      isFalse,
    );
    container.invalidate(musicLibraryProvider);
    final MusicLibraryData restored = await container.read(
      musicLibraryProvider.future,
    );
    expect(restored.tracks.single.key, track.key);
  });

  testWidgets('音乐库菜单支持从音乐库删除歌曲', (WidgetTester tester) async {
    const SubtitleSource song = SubtitleSource(
      bvid: 'BVsong',
      title: '周杰伦《晴天》官方MV',
      owner: 'UP',
      cover: '',
      duration: 269,
      cid: 11,
      tracks: <SubtitleTrackOption>[],
    );
    await _seedLibrary(prefs, <MusicTrack>[
      const MusicTrack(
        bvid: 'BVsong',
        cid: 11,
        title: '周杰伦《晴天》官方MV',
        owner: 'UP',
        cover: '',
        durationMs: 269000,
      ),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          localLibraryProvider.overrideWith(
            (Ref ref) async => const LocalLibrary(
              videos: <SubtitleSource>[song],
              audios: <CachedAudio>[],
            ),
          ),
        ],
        child: const MaterialApp(home: MusicLibraryPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('晴天'), findsWidgets);

    await tester.tap(find.byIcon(Icons.more_horiz_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('从音乐库删除'), findsOneWidget);

    await tester.tap(find.text('从音乐库删除'));
    await tester.pumpAndSettle();
    expect(find.text('从音乐库删除？'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();

    expect(find.textContaining('晴天'), findsNothing);
    expect(
      prefs.getString('music_meta_v1'),
      contains('"hiddenFromLibrary":true'),
    );
    expect(find.text('已从音乐库删除'), findsOneWidget);
  });

  testWidgets('音乐库支持多选批量喜欢和移出音乐库', (WidgetTester tester) async {
    const List<SubtitleSource> songs = <SubtitleSource>[
      SubtitleSource(
        bvid: 'BVsong1',
        title: '周杰伦《晴天》官方MV',
        owner: 'UP',
        cover: '',
        duration: 269,
        cid: 11,
        tracks: <SubtitleTrackOption>[],
      ),
      SubtitleSource(
        bvid: 'BVsong2',
        title: '林俊杰《江南》官方MV',
        owner: 'UP',
        cover: '',
        duration: 268,
        cid: 12,
        tracks: <SubtitleTrackOption>[],
      ),
      SubtitleSource(
        bvid: 'BVsong3',
        title: '邓紫棋《光年之外》官方MV',
        owner: 'UP',
        cover: '',
        duration: 235,
        cid: 13,
        tracks: <SubtitleTrackOption>[],
      ),
    ];
    await _seedLibrary(prefs, <MusicTrack>[
      for (final SubtitleSource s in songs)
        MusicTrack(
          bvid: s.bvid,
          cid: s.cid,
          title: s.title,
          owner: s.owner,
          cover: s.cover,
          durationMs: s.duration * 1000,
        ),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          localLibraryProvider.overrideWith(
            (Ref ref) async =>
                const LocalLibrary(videos: songs, audios: <CachedAudio>[]),
          ),
        ],
        child: const MaterialApp(home: MusicLibraryPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('多选'), findsOneWidget);
    expect(find.textContaining('晴天'), findsOneWidget);

    await tester.longPress(find.textContaining('晴天'));
    await tester.pumpAndSettle();
    expect(find.text('已选 1 首'), findsOneWidget);
    expect(find.text('取消全选'), findsNothing);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.text('多选'), findsOneWidget);

    await tester.tap(find.text('多选'));
    await tester.pumpAndSettle();
    expect(find.text('已选 0 首'), findsOneWidget);
    await tester.tap(find.text('全选'));
    await tester.pumpAndSettle();
    expect(find.text('已选 3 首'), findsOneWidget);
    expect(find.text('取消全选'), findsOneWidget);
    await tester.tap(find.text('喜欢'));
    await tester.pumpAndSettle();

    expect(find.text('已喜欢 3 首'), findsOneWidget);
    expect(find.text('多选'), findsOneWidget);
    expect(find.text('喜欢 3'), findsOneWidget);

    await tester.tap(find.text('多选'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('晴天'));
    await tester.tap(find.textContaining('江南'));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 首'), findsOneWidget);

    await tester.tap(find.text('移出音乐库'));
    await tester.pumpAndSettle();
    expect(find.text('从音乐库删除 2 首？'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();

    expect(find.textContaining('晴天'), findsNothing);
    expect(find.textContaining('江南'), findsNothing);
    expect(find.textContaining('光年之外'), findsOneWidget);
    expect(find.text('已从音乐库删除 2 首'), findsOneWidget);
    expect(find.text('音乐库'), findsOneWidget);
  });

  test('音乐元数据能从持久化列表恢复喜欢与隐藏状态', () async {
    const String key = 'BVsong_11';
    await prefs.setString(
      'music_meta_v1',
      jsonEncode(<Map<String, dynamic>>[
        <String, dynamic>{
          'key': key,
          'bvid': 'BVsong',
          'cid': 11,
          'title': '周杰伦《晴天》官方MV',
          'owner': 'UP',
          'cover': '',
          'durationMs': 269000,
          'favorite': true,
          'inLibrary': false,
          'hiddenFromLibrary': true,
          'mediaKind': 'music',
        },
      ]),
    );
    final ProviderContainer container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    final MusicMeta? meta = container.read(musicMetaProvider)[key];
    expect(meta?.favorite, isTrue);
    expect(meta?.hiddenFromLibrary, isTrue);
  });

  test('字幕/缓存音频不自动进音乐库，显式加入才出现并补全缓存信息', () async {
    const SubtitleSource tutorial = SubtitleSource(
      bvid: 'BVtutorial',
      title: 'Python 入门教程',
      owner: 'UP',
      cover: '',
      duration: 600,
      cid: 10,
      tracks: <SubtitleTrackOption>[],
    );
    const SubtitleSource song = SubtitleSource(
      bvid: 'BVsong',
      title: '周杰伦《晴天》官方MV',
      owner: 'UP',
      cover: '',
      duration: 269,
      cid: 11,
      tracks: <SubtitleTrackOption>[],
    );
    const SubtitleSource film = SubtitleSource(
      bvid: 'BVfilm',
      title: '电影里的菜都是真的吗？国宴大厨点评美食电影',
      owner: '影视飓风',
      cover: '',
      duration: 952,
      cid: 12,
      tracks: <SubtitleTrackOption>[],
    );
    final ProviderContainer container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localLibraryProvider.overrideWith(
          (Ref ref) async => const LocalLibrary(
            videos: <SubtitleSource>[tutorial, song, film],
            audios: <CachedAudio>[
              CachedAudio(
                path: '/tmp/film.m4a',
                bvid: 'BVfilm',
                cid: 12,
                title: '电影里的菜都是真的吗？国宴大厨点评美食电影',
                owner: '影视飓风',
                cover: '',
                sizeBytes: 2048,
                cachedAt: 100,
              ),
              CachedAudio(
                path: '/tmp/song.m4a',
                bvid: 'BVsong',
                cid: 11,
                title: '周杰伦《晴天》官方MV',
                owner: 'UP',
                cover: '',
                sizeBytes: 4096,
                cachedAt: 200,
              ),
            ],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final ProviderSubscription<AsyncValue<MusicLibraryData>> sub = container
        .listen<AsyncValue<MusicLibraryData>>(musicLibraryProvider, (_, _) {});
    addTearDown(sub.close);

    MusicLibraryData data = await container.read(musicLibraryProvider.future);
    expect(data.tracks, isEmpty);

    final MusicMetaNotifier meta = container.read(musicMetaProvider.notifier);
    meta.addToLibrary(
      const MusicTrack(
        bvid: 'BVsong',
        cid: 11,
        title: '周杰伦《晴天》官方MV',
        owner: 'UP',
        cover: '',
        durationMs: 269000,
      ),
    );
    data = await container.read(musicLibraryProvider.future);
    expect(data.tracks.length, 1);
    expect(data.tracks.single.bvid, 'BVsong');
    expect(data.tracks.single.isCached, isTrue);
    expect(data.tracks.single.audioPath, '/tmp/song.m4a');
    expect(data.cachedCount, 1);

    meta.addToLibrary(
      const MusicTrack(
        bvid: 'BVtutorial',
        cid: 10,
        title: 'Python 入门教程',
        owner: 'UP',
        cover: '',
        durationMs: 600000,
        mediaKind: MusicMediaKind.nonMusic,
      ),
    );
    data = await container.read(musicLibraryProvider.future);
    expect(data.tracks.map((MusicTrack t) => t.bvid).toSet(), <String>{
      'BVsong',
      'BVtutorial',
    });
    expect(
      data.tracks.map((MusicTrack t) => t.bvid),
      isNot(contains('BVfilm')),
    );
  });

  test('在播放页点喜欢会把曲目显式加入音乐库', () async {
    final ProviderContainer container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localLibraryProvider.overrideWith(
          (Ref ref) async => const LocalLibrary(
            videos: <SubtitleSource>[],
            audios: <CachedAudio>[],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final ProviderSubscription<AsyncValue<MusicLibraryData>> sub = container
        .listen<AsyncValue<MusicLibraryData>>(musicLibraryProvider, (_, _) {});
    addTearDown(sub.close);
    const MusicTrack track = MusicTrack(
      bvid: 'BVsingle',
      cid: 21,
      title: '单曲播放页里的歌',
      owner: 'UP',
      cover: '',
      durationMs: 1000,
    );
    final MusicMetaNotifier meta = container.read(musicMetaProvider.notifier);
    meta.setFavorite(track, true);
    expect(meta.metaFor(track.key)?.inLibrary, isTrue);
    expect(meta.metaFor(track.key)?.favorite, isTrue);
    expect(meta.metaFor(track.key)?.addedAt, greaterThan(0));

    MusicLibraryData data = await container.read(musicLibraryProvider.future);
    expect(data.tracks.single.key, track.key);
    expect(data.favorites.single.key, track.key);

    meta.setFavorite(track, false);
    data = await container.read(musicLibraryProvider.future);
    expect(data.tracks.length, 1);
    expect(data.favorites, isEmpty);
  });
}

Future<void> _seedLibrary(
  SharedPreferences prefs,
  List<MusicTrack> tracks,
) async {
  await prefs.setString(
    'music_meta_v1',
    jsonEncode(<Map<String, dynamic>>[
      for (final MusicTrack t in tracks)
        MusicMeta(
          key: t.key,
          bvid: t.bvid,
          cid: t.cid,
          title: t.title,
          owner: t.owner,
          cover: t.cover,
          durationMs: t.durationMs,
          inLibrary: true,
          addedAt: 1000,
          mediaKind: t.mediaKind,
        ).toJson(),
    ]),
  );
}

class _FakeMusicSourceRepository extends MusicSourceRepository {
  _FakeMusicSourceRepository({
    this.kind = MusicMediaKind.unknown,
    this.reason = '',
  }) : super(RelayClient());

  final MusicMediaKind kind;
  final String reason;

  @override
  Future<MusicTrack> resolveTrack({
    required String bvid,
    String title = '',
    String owner = '',
    String cover = '',
    int durationSec = 0,
  }) async {
    return MusicTrack(
      bvid: bvid,
      cid: 12345,
      title: title,
      owner: owner,
      cover: cover,
      durationMs: durationSec * 1000,
      mediaKind: kind,
      mediaReason: reason,
    );
  }
}
