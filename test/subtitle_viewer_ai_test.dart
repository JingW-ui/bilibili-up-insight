import 'dart:convert';

import 'package:bili_benchmark/core/network/relay_client.dart';
import 'package:bili_benchmark/core/storage/preferences.dart';
import 'package:bili_benchmark/features/benchmark/domain/subtitle_analysis.dart';
import 'package:bili_benchmark/features/subtitle/data/ai_summary_repository.dart';
import 'package:bili_benchmark/features/subtitle/data/audio_download_repository.dart';
import 'package:bili_benchmark/features/subtitle/data/subtitle_extract_repository.dart';
import 'package:bili_benchmark/features/subtitle/domain/ai_summary.dart';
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
  _FakeExtractRepo(this.source, this.doc, SharedPreferences prefs)
    : super(RelayClient(dio: Dio()), prefs);

  final SubtitleSource source;
  final SubtitleDocument doc;

  @override
  Future<SubtitleSource> fetchSource(String bvid) async => source;

  @override
  SubtitleDocument? loadCachedDocument(String bvid, String lan) =>
      lan == doc.track.lan ? doc : null;

  @override
  Future<SubtitleDocument> fetchDocument(
    SubtitleSource source,
    SubtitleTrackOption track, {
    bool force = false,
  }) async => doc;
}

class _FakeAudioRepo extends AudioDownloadRepository {
  _FakeAudioRepo() : super(RelayClient(dio: Dio()));

  @override
  Future<bool> isAudioCached({required String bvid, required int cid}) async =>
      false;
}

class _FakeRelayClient extends RelayClient {
  _FakeRelayClient() : super(dio: Dio());

  final List<Map<String, dynamic>> calls = <Map<String, dynamic>>[];
  Map<String, dynamic> response = <String, dynamic>{
    'tldr': '视频介绍了沙漠设施农业中的水稻种植尝试。',
    'points': <String>['垂直立体栽培缩短生长周期', '试点产量达到 1051.5kg'],
    'chapters': <Map<String, dynamic>>[
      <String, dynamic>{'time': '00:12', 'title': '沙漠种水稻'},
    ],
    'keywords': <String>['水稻', '沙漠农业'],
  };

  @override
  Future<Map<String, dynamic>> postAiSummary({
    required String bvid,
    required int cid,
    required String lan,
  }) async {
    calls.add(<String, dynamic>{'bvid': bvid, 'cid': cid, 'lan': lan});
    return response;
  }
}

SubtitleTrackOption _track({String lan = 'zh-CN', String lanDoc = '中文'}) =>
    SubtitleTrackOption(
      lan: lan,
      lanDoc: lanDoc,
      isAi: false,
      subtitleUrl: lan.startsWith('local-') ? '' : 'https://sub.test/a.json',
    );

SubtitleSource _source(SubtitleTrackOption track) => SubtitleSource(
  bvid: _bvid,
  title: '平行时空：第一章，前传',
  owner: '蓝飘飘fly',
  cover: '',
  play: 72000,
  duration: 12,
  cid: _cid,
  tracks: <SubtitleTrackOption>[track],
);

SubtitleDocument _doc(SubtitleTrackOption track) => SubtitleDocument(
  bvid: _bvid,
  title: '平行时空：第一章，前传',
  owner: '蓝飘飘fly',
  cover: '',
  duration: 12,
  track: track,
  cues: const <SubtitleCue>[
    SubtitleCue(from: 0, to: 0.5, content: '嗯'),
    SubtitleCue(from: 1, to: 3, content: '人工智能正在改变世界'),
    SubtitleCue(from: 3.6, to: 6, content: '但是也要关注风险'),
    SubtitleCue(from: 9, to: 11, content: '今天我们先聊到这里'),
  ],
);

Future<SharedPreferences> _loggedInPrefs() async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'bili_bench_login_v1': jsonEncode(<String, dynamic>{
      'sessdata': 'test-sessdata',
      'dede': '12345',
      'uname': '测试用户',
      'face': '',
    }),
  });
  return SharedPreferences.getInstance();
}

Widget _app({
  required SharedPreferences prefs,
  required _FakeExtractRepo extractRepo,
  required _FakeRelayClient relay,
}) {
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      subtitleExtractRepositoryProvider.overrideWithValue(extractRepo),
      audioDownloadRepositoryProvider.overrideWithValue(_FakeAudioRepo()),
      relayClientProvider.overrideWithValue(relay),
    ],
    child: const MaterialApp(home: SubtitleViewerPage(bvid: _bvid)),
  );
}

void main() {
  testWidgets('字幕页支持文稿模式与生成 AI 总结', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final SharedPreferences prefs = await _loggedInPrefs();
    final SubtitleTrackOption track = _track();
    final _FakeRelayClient relay = _FakeRelayClient();
    await tester.pumpWidget(
      _app(
        prefs: prefs,
        extractRepo: _FakeExtractRepo(_source(track), _doc(track), prefs),
        relay: relay,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('时间轴'), findsOneWidget);
    expect(find.text('文稿模式'), findsOneWidget);
    expect(find.text('AI 总结'), findsOneWidget);

    await tester.tap(find.text('文稿模式'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('subtitle-script')),
      findsOneWidget,
    );
    expect(find.textContaining('已把 4 条字幕整理为 2 段'), findsOneWidget);
    expect(find.textContaining('人工智能正在改变世界。但是也要关注风险。'), findsOneWidget);
    expect(find.text('复制文稿'), findsOneWidget);

    await tester.tap(find.text('AI 总结'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('subtitle-ai-summary-empty')),
      findsOneWidget,
    );
    expect(find.text('生成 AI 总结'), findsOneWidget);

    await tester.tap(find.text('生成 AI 总结'));
    await tester.pumpAndSettle();
    expect(relay.calls.single, <String, dynamic>{
      'bvid': _bvid,
      'cid': _cid,
      'lan': 'zh-CN',
    });
    expect(
      find.byKey(const ValueKey<String>('subtitle-ai-summary-result')),
      findsOneWidget,
    );
    expect(find.text('视频介绍了沙漠设施农业中的水稻种植尝试。'), findsOneWidget);
    expect(find.text('核心要点'), findsOneWidget);
    expect(find.text('1. 垂直立体栽培缩短生长周期'), findsNothing);
    expect(find.text('垂直立体栽培缩短生长周期'), findsOneWidget);
    expect(find.text('章节时间线'), findsOneWidget);
    expect(find.text('沙漠种水稻'), findsOneWidget);
    expect(find.text('水稻'), findsOneWidget);
    expect(find.text('AI 总结'), findsOneWidget);
    expect(find.text('复制总结'), findsOneWidget);

    final AiSummary? saved = AiSummaryRepository(prefs).load(_bvid, 'zh-CN');
    expect(saved, isNotNull);
    expect(saved!.tldr, contains('沙漠'));
  });

  testWidgets('已缓存的 AI 总结打开后直接展示且不重复请求', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final SharedPreferences prefs = await _loggedInPrefs();
    await AiSummaryRepository(prefs).save(
      _bvid,
      'zh-CN',
      AiSummary(
        tldr: '缓存的总结内容',
        points: const <String>['缓存要点'],
        chapters: const <AiSummaryChapter>[],
        keywords: const <String>['缓存'],
        createdAt: DateTime.fromMillisecondsSinceEpoch(1766400000000),
      ),
    );
    final SubtitleTrackOption track = _track();
    final _FakeRelayClient relay = _FakeRelayClient();
    await tester.pumpWidget(
      _app(
        prefs: prefs,
        extractRepo: _FakeExtractRepo(_source(track), _doc(track), prefs),
        relay: relay,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('AI 总结'));
    await tester.pumpAndSettle();
    expect(find.text('缓存的总结内容'), findsOneWidget);
    expect(find.text('缓存要点'), findsOneWidget);
    expect(relay.calls, isEmpty);
    expect(find.text('生成 AI 总结'), findsNothing);
  });

  testWidgets('字幕轨不支持 AI 总结时展示中性提示', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final SharedPreferences prefs = await _loggedInPrefs();
    final SubtitleTrackOption track = _track(
      lan: 'local-sensevoice',
      lanDoc: '本地转写',
    );
    final _FakeRelayClient relay = _FakeRelayClient();
    await tester.pumpWidget(
      _app(
        prefs: prefs,
        extractRepo: _FakeExtractRepo(_source(track), _doc(track), prefs),
        relay: relay,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('AI 总结'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('subtitle-ai-summary-local')),
      findsOneWidget,
    );
    expect(find.textContaining('可以使用「文稿模式」查看整理后的全文'), findsOneWidget);
    expect(find.textContaining('本地转写'), findsNothing);
    expect(find.textContaining('B 站字幕轨'), findsNothing);
    expect(find.text('生成 AI 总结'), findsNothing);
    expect(relay.calls, isEmpty);
  });
}
