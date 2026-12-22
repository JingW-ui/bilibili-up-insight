import 'package:bili_benchmark/core/network/relay_client.dart';
import 'package:bili_benchmark/core/storage/preferences.dart';
import 'package:bili_benchmark/features/benchmark/domain/subtitle_analysis.dart';
import 'package:bili_benchmark/features/subtitle/application/local_asr_task_manager.dart';
import 'package:bili_benchmark/features/subtitle/data/audio_download_repository.dart';
import 'package:bili_benchmark/features/subtitle/data/subtitle_extract_repository.dart';
import 'package:bili_benchmark/features/subtitle/domain/local_asr_cues.dart';
import 'package:bili_benchmark/features/subtitle/domain/local_asr_progress.dart';
import 'package:bili_benchmark/features/subtitle/domain/subtitle_document.dart';
import 'package:bili_benchmark/features/subtitle/presentation/subtitle_viewer_page.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _bvid = 'BV1GJ411x7h7';
const int _cid = 137649199;

class _FakeExtractRepo extends SubtitleExtractRepository {
  _FakeExtractRepo({
    required this.source,
    required SharedPreferences prefs,
    this.remoteDoc,
    this.cachedLocal,
  }) : super(RelayClient(dio: Dio()), prefs);

  final SubtitleSource source;
  final SubtitleDocument? remoteDoc;
  final SubtitleDocument? cachedLocal;

  @override
  Future<SubtitleSource> fetchSource(String bvid) async => source;

  @override
  SubtitleDocument? loadCachedDocument(String bvid, String lan) {
    if (cachedLocal != null && lan == cachedLocal!.track.lan) {
      return cachedLocal;
    }
    return null;
  }

  @override
  Future<SubtitleDocument> fetchDocument(
    SubtitleSource source,
    SubtitleTrackOption track, {
    bool force = false,
  }) async => remoteDoc!;
}

class _FakeAudioRepo extends AudioDownloadRepository {
  _FakeAudioRepo() : super(RelayClient(dio: Dio()));

  @override
  Future<bool> isAudioCached({required String bvid, required int cid}) async =>
      false;
}

class _FakeRelayClient extends RelayClient {
  _FakeRelayClient() : super(dio: Dio());
}

class _FakeAsrTasks extends ChangeNotifier
    implements LocalAsrTaskManager {
  int starts = 0;
  LocalAsrEngine? lastEngine;
  LocalAsrTaskSnapshot? _active;
  LocalAsrOutcome? _lastOutcome;
  int _seq = 0;

  @override
  LocalAsrTaskSnapshot? get active => _active;

  @override
  LocalAsrOutcome? get lastOutcome => _lastOutcome;

  @override
  bool get isBusy => _active != null;

  @override
  bool start({required SubtitleSource source, required LocalAsrEngine engine}) {
    if (_active != null) return false;
    starts++;
    lastEngine = engine;
    _seq++;
    _active = LocalAsrTaskSnapshot(
      id: _seq,
      bvid: source.bvid,
      engine: engine,
      progress: const LocalAsrProgress(
        stage: LocalAsrStage.recognizing,
        fraction: 0.42,
        detail: '00:50 / 02:00',
      ),
    );
    _lastOutcome = null;
    notifyListeners();
    return true;
  }

  void finish(SubtitleDocument doc) {
    final LocalAsrTaskSnapshot? current = _active;
    _active = null;
    _lastOutcome = LocalAsrOutcome(
      id: current?.id ?? _seq,
      bvid: _bvid,
      engine: current?.engine ?? LocalAsrEngine.senseVoice,
      doc: doc,
    );
    notifyListeners();
  }
}

SubtitleTrackOption _track({String lan = 'zh-CN', String lanDoc = '中文'}) =>
    SubtitleTrackOption(
      lan: lan,
      lanDoc: lanDoc,
      isAi: false,
      subtitleUrl: lan.startsWith('local-') ? '' : 'https://sub.test/a.json',
    );

SubtitleSource _source(List<SubtitleTrackOption> tracks, {int duration = 60}) =>
    SubtitleSource(
      bvid: _bvid,
      title: '平行时空：第一章，前传',
      owner: '蓝飘飘fly',
      cover: '',
      play: 72000,
      duration: duration,
      cid: _cid,
      tracks: tracks,
    );

SubtitleDocument _doc(
  SubtitleTrackOption track, {
  required int duration,
  bool full = true,
}) => SubtitleDocument(
  bvid: _bvid,
  title: '平行时空：第一章，前传',
  owner: '蓝飘飘fly',
  cover: '',
  duration: duration,
  track: track,
  cues: full
      ? const <SubtitleCue>[
          SubtitleCue(from: 0, to: 0.5, content: '嗯'),
          SubtitleCue(from: 1, to: 3, content: '人工智能正在改变世界'),
          SubtitleCue(from: 3.6, to: 6, content: '但是也要关注风险'),
          SubtitleCue(from: 9, to: 58, content: '今天我们先聊到这里'),
        ]
      : const <SubtitleCue>[
          SubtitleCue(from: 0, to: 0.5, content: '嗯'),
          SubtitleCue(from: 1, to: 3, content: '人工智能正在改变世界'),
          SubtitleCue(from: 3.6, to: 6, content: '但是也要关注风险'),
          SubtitleCue(from: 9, to: 11, content: '今天我们先聊到这里'),
        ],
);

Future<SharedPreferences> _prefs() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  return SharedPreferences.getInstance();
}

Widget _app({
  required SharedPreferences prefs,
  required _FakeExtractRepo repo,
  required _FakeAsrTasks tasks,
}) {
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      subtitleExtractRepositoryProvider.overrideWithValue(repo),
      audioDownloadRepositoryProvider.overrideWithValue(_FakeAudioRepo()),
      relayClientProvider.overrideWithValue(_FakeRelayClient()),
      localAsrTaskManagerProvider.overrideWithValue(tasks),
    ],
    child: const MaterialApp(home: SubtitleViewerPage(bvid: _bvid)),
  );
}

void _expectNoLegacyWords() {
  expect(find.textContaining('本地转字幕'), findsNothing);
  expect(find.textContaining('字幕可能不全'), findsNothing);
  expect(find.textContaining('该视频没有可用字幕'), findsNothing);
  expect(find.textContaining('本地语音识别'), findsNothing);
  expect(find.textContaining('本地识别'), findsNothing);
}

void main() {
  testWidgets('没有 CC 字幕时自动生成并展示进度与完整字幕', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final SharedPreferences prefs = await _prefs();
    final _FakeAsrTasks tasks = _FakeAsrTasks();
    final _FakeExtractRepo repo = _FakeExtractRepo(
      source: _source(const <SubtitleTrackOption>[]),
      prefs: prefs,
    );
    await tester.pumpWidget(_app(prefs: prefs, repo: repo, tasks: tasks));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(tasks.starts, 1);
    expect(
      find.byKey(const ValueKey<String>('subtitle-generating')),
      findsOneWidget,
    );
    expect(find.textContaining('正在生成字幕'), findsWidgets);
    expect(find.textContaining('42%'), findsOneWidget);
    _expectNoLegacyWords();

    final SubtitleTrackOption localTrack = _track(
      lan: localAsrTrackLan,
      lanDoc: '本地转写',
    );
    tasks.finish(_doc(localTrack, duration: 60));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('subtitle-timeline')),
      findsOneWidget,
    );
    expect(find.text('中文字幕'), findsOneWidget);
    expect(find.textContaining('4 条 · 0:58'), findsOneWidget);
    _expectNoLegacyWords();
    expect(find.textContaining('本地转写'), findsNothing);
  });

  testWidgets('CC 字幕不完整时自动生成完整字幕且不展示不全提示', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final SharedPreferences prefs = await _prefs();
    final _FakeAsrTasks tasks = _FakeAsrTasks();
    final SubtitleTrackOption cc = _track();
    final _FakeExtractRepo repo = _FakeExtractRepo(
      source: _source(<SubtitleTrackOption>[cc], duration: 228),
      remoteDoc: _doc(cc, duration: 228, full: false),
      prefs: prefs,
    );
    await tester.pumpWidget(_app(prefs: prefs, repo: repo, tasks: tasks));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(tasks.starts, 1);
    expect(
      find.byKey(const ValueKey<String>('subtitle-generating')),
      findsOneWidget,
    );
    _expectNoLegacyWords();

    final SubtitleTrackOption localTrack = _track(
      lan: localAsrTrackLan,
      lanDoc: '本地转写',
    );
    tasks.finish(_doc(localTrack, duration: 228));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('subtitle-timeline')),
      findsOneWidget,
    );
    expect(find.textContaining('4 条 · 0:58'), findsOneWidget);
    _expectNoLegacyWords();
  });

  testWidgets('已有完整的 CC 字幕时直接展示且不触发生成', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final SharedPreferences prefs = await _prefs();
    final _FakeAsrTasks tasks = _FakeAsrTasks();
    final SubtitleTrackOption cc = _track();
    final _FakeExtractRepo repo = _FakeExtractRepo(
      source: _source(<SubtitleTrackOption>[cc]),
      remoteDoc: _doc(cc, duration: 60),
      prefs: prefs,
    );
    await tester.pumpWidget(_app(prefs: prefs, repo: repo, tasks: tasks));
    await tester.pumpAndSettle();

    expect(tasks.starts, 0);
    expect(
      find.byKey(const ValueKey<String>('subtitle-timeline')),
      findsOneWidget,
    );
    expect(find.text('中文'), findsOneWidget);
    _expectNoLegacyWords();
  });

  testWidgets('已生成过的本地字幕直接展示且不显示本地来源字样', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final SharedPreferences prefs = await _prefs();
    final _FakeAsrTasks tasks = _FakeAsrTasks();
    final SubtitleTrackOption localTrack = _track(
      lan: localAsrTrackLan,
      lanDoc: '本地转写',
    );
    final _FakeExtractRepo repo = _FakeExtractRepo(
      source: _source(<SubtitleTrackOption>[]),
      cachedLocal: _doc(localTrack, duration: 60),
      prefs: prefs,
    );
    await tester.pumpWidget(_app(prefs: prefs, repo: repo, tasks: tasks));
    await tester.pumpAndSettle();

    expect(tasks.starts, 0);
    expect(
      find.byKey(const ValueKey<String>('subtitle-timeline')),
      findsOneWidget,
    );
    expect(find.text('中文字幕'), findsOneWidget);
    expect(find.textContaining('本地转写'), findsNothing);
    _expectNoLegacyWords();
  });
}