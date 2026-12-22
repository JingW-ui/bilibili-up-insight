import 'package:bili_benchmark/core/network/relay_client.dart';
import 'package:bili_benchmark/core/storage/preferences.dart';
import 'package:bili_benchmark/core/widgets/video_card_actions.dart';
import 'package:bili_benchmark/features/ai_package/domain/local_library.dart';
import 'package:bili_benchmark/features/subtitle/data/audio_download_repository.dart';
import 'package:bili_benchmark/features/subtitle/domain/subtitle_document.dart';
import 'package:bili_benchmark/features/music/application/music_player_controller.dart';
import 'package:bili_benchmark/features/music/data/music_source_repository.dart';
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
        .listen<AsyncValue<MusicLibraryData>>(
          musicLibraryProvider,
          (_, _) {},
        );
    addTearDown(sub.close);
    final MusicLibraryData data = await container.read(
      musicLibraryProvider.future,
    );
    expect(data.tracks.length, 1);
    expect(data.tracks.single.bvid, 'BV1xx411c7mD');
    expect(data.tracks.single.cid, 888);
    expect(data.tracks.single.isCached, isFalse);
  });

  testWidgets('紧凑视频卡片操作行在 156 / 164 宽度下不溢出', (
    WidgetTester tester,
  ) async {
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
                      const Text(
                        '1.2万',
                        style: TextStyle(fontSize: 10),
                      ),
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
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });
}

class _FakeMusicSourceRepository extends MusicSourceRepository {
  _FakeMusicSourceRepository() : super(RelayClient());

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
    );
  }
}
