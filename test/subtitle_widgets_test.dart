import 'package:bili_benchmark/features/benchmark/domain/subtitle_analysis.dart';
import 'package:bili_benchmark/features/subtitle/application/local_asr_task_manager.dart';
import 'package:bili_benchmark/features/subtitle/domain/ai_summary.dart';
import 'package:bili_benchmark/features/subtitle/domain/local_asr_progress.dart';
import 'package:bili_benchmark/features/subtitle/domain/subtitle_document.dart';
import 'package:bili_benchmark/features/subtitle/domain/subtitle_script.dart';
import 'package:bili_benchmark/features/subtitle/presentation/widgets/subtitle_action_bar.dart';
import 'package:bili_benchmark/features/subtitle/presentation/widgets/subtitle_ai_summary_view.dart';
import 'package:bili_benchmark/features/subtitle/presentation/widgets/subtitle_pending_view.dart';
import 'package:bili_benchmark/features/subtitle/presentation/widgets/subtitle_style_analysis_view.dart';
import 'package:bili_benchmark/features/subtitle/presentation/widgets/subtitle_text_views.dart';
import 'package:bili_benchmark/features/subtitle/presentation/widgets/subtitle_video_header.dart';
import 'package:bili_benchmark/features/subtitle/presentation/widgets/subtitle_view_mode.dart';
import 'package:bili_benchmark/features/subtitle/presentation/widgets/subtitle_word_cloud_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const String _bvid = 'BV1GJ411x7h7';
const int _cid = 137649199;

SubtitleTrackOption _track({String lan = 'zh-CN', String lanDoc = '中文'}) =>
    SubtitleTrackOption(
      lan: lan,
      lanDoc: lanDoc,
      isAi: false,
      subtitleUrl: lan.startsWith('local-') ? '' : 'https://sub.test/a.json',
    );

SubtitleSource _source(List<SubtitleTrackOption> tracks) => SubtitleSource(
  bvid: _bvid,
  title: '平行时空：第一章，前传',
  owner: '蓝飘飘fly',
  ownerMid: '12345',
  cover: '',
  play: 72000,
  pubdate: DateTime(2026, 12, 20).millisecondsSinceEpoch ~/ 1000,
  duration: 12,
  cid: _cid,
  tracks: tracks,
);

SubtitleDocument _doc({SubtitleTrackOption? track, List<SubtitleCue>? cues}) =>
    SubtitleDocument(
      bvid: _bvid,
      title: '平行时空：第一章，前传',
      owner: '蓝飘飘fly',
      cover: '',
      duration: 12,
      track: track ?? _track(),
      cues:
          cues ??
          const <SubtitleCue>[
            SubtitleCue(from: 0, to: 0.5, content: '嗯'),
            SubtitleCue(from: 1, to: 3, content: '人工智能正在改变世界'),
            SubtitleCue(from: 3.6, to: 6, content: '但是也要关注风险'),
            SubtitleCue(from: 9, to: 11, content: '今天我们先聊到这里'),
          ],
    );

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(body: Center(child: child)),
);

Widget _sized(Widget child) =>
    _wrap(SizedBox(width: 380, height: 640, child: child));

void main() {
  testWidgets('SubtitleActionBar 只保留复制与下载，下载菜单提供 SRT 与 TXT', (
    WidgetTester tester,
  ) async {
    int copies = 0;
    int srts = 0;
    int txts = 0;

    Widget build({required bool saving}) => _wrap(
      SizedBox(
        width: 380,
        child: SubtitleActionBar(
          copyLabel: '复制全文',
          saving: saving,
          onCopy: () => copies++,
          onDownloadSrt: () => srts++,
          onDownloadTxt: () => txts++,
        ),
      ),
    );

    await tester.pumpWidget(build(saving: false));
    expect(find.text('复制全文'), findsOneWidget);
    expect(find.text('下载'), findsOneWidget);
    expect(find.text('下载 SRT'), findsNothing);
    expect(find.text('下载 TXT'), findsNothing);
    await tester.tap(find.text('复制全文'));
    expect(copies, 1);

    await tester.tap(find.text('下载'));
    await tester.pumpAndSettle();
    expect(find.text('下载当前字幕'), findsOneWidget);
    expect(find.text('下载 SRT 字幕'), findsOneWidget);
    expect(find.text('下载 TXT 文本'), findsOneWidget);
    await tester.tap(find.text('下载 SRT 字幕'));
    await tester.pumpAndSettle();
    expect(srts, 1);

    await tester.tap(find.text('下载'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下载 TXT 文本'));
    await tester.pumpAndSettle();
    expect(txts, 1);

    await tester.pumpWidget(build(saving: true));
    expect(find.text('保存中…'), findsOneWidget);
    await tester.tap(find.text('保存中…'));
    await tester.pumpAndSettle();
    expect(find.text('下载当前字幕'), findsNothing);
    expect(srts, 1);
    expect(txts, 1);
  });

  testWidgets('SubtitleModeTabs 展示五种模式并移除词云入口', (WidgetTester tester) async {
    SubtitleViewMode? picked;
    await tester.pumpWidget(
      _wrap(
        SubtitleModeTabs(
          selected: SubtitleViewMode.timeline,
          onSelect: (SubtitleViewMode mode) => picked = mode,
        ),
      ),
    );
    expect(SubtitleViewMode.values.length, 5);
    for (final SubtitleViewMode mode in SubtitleViewMode.values) {
      expect(find.text(mode.label), findsOneWidget);
    }
    expect(find.text('词云分析'), findsNothing);
    await tester.tap(find.text('风格分析'));
    expect(picked, SubtitleViewMode.style);
    await tester.tap(find.text('文稿模式'));
    expect(picked, SubtitleViewMode.script);
  });

  testWidgets('SubtitleHeaderCard 展示视频信息、字幕轨与音频状态', (
    WidgetTester tester,
  ) async {
    int videoTaps = 0;
    int trackPicks = 0;
    int audioTaps = 0;
    final SubtitleSource source = _source(<SubtitleTrackOption>[
      _track(),
      _track(lan: 'ai-zh', lanDoc: 'AI 字幕'),
    ]);

    Widget build({
      required bool audioBusy,
      required bool audioCached,
      double? audioFraction,
      String? docMeta = '4 条 · 00:11',
    }) => _wrap(
      SizedBox(
        width: 380,
        child: SubtitleHeaderCard(
          source: source,
          title: source.title,
          trackName: '中文',
          showTrackRow: true,
          showTrackPicker: true,
          docMeta: docMeta,
          audioCached: audioCached,
          audioBusy: audioBusy,
          audioFraction: audioFraction,
          onTapVideo: () => videoTaps++,
          onPickTrack: () => trackPicks++,
          onAudioTap: () => audioTaps++,
        ),
      ),
    );

    await tester.pumpWidget(build(audioBusy: false, audioCached: false));
    expect(find.text('平行时空：第一章，前传'), findsOneWidget);
    expect(find.text('蓝飘飘fly'), findsOneWidget);
    expect(find.text('7.2万 播放 · 0:12'), findsOneWidget);
    expect(find.text('2026-12-20 发布'), findsOneWidget);
    expect(find.text('中文'), findsOneWidget);
    expect(find.text('4 条 · 00:11'), findsOneWidget);
    expect(find.text('下载音频'), findsOneWidget);
    expect(find.byIcon(Icons.expand_more_rounded), findsOneWidget);

    await tester.tap(find.text('平行时空：第一章，前传'));
    await tester.tap(find.text('中文'));
    await tester.tap(find.text('下载音频'));
    expect(videoTaps, 1);
    expect(trackPicks, 1);
    expect(audioTaps, 1);

    await tester.pumpWidget(
      build(audioBusy: true, audioCached: true, audioFraction: 0.42),
    );
    expect(find.text('下载中 42%'), findsOneWidget);
    expect(find.text('正在缓存音频，完成后可播放或导出'), findsOneWidget);

    await tester.pumpWidget(build(audioBusy: false, audioCached: true));
    expect(find.text('已缓存 · 播放'), findsOneWidget);
    expect(find.text('应用内缓存 · 可重复播放或导出'), findsOneWidget);
  });

  testWidgets('SubtitlePendingView 覆盖加载、失败重试与生成进度', (
    WidgetTester tester,
  ) async {
    int retries = 0;

    Widget build({
      bool loadingDoc = false,
      String error = '',
      LocalAsrTaskSnapshot? activeAsr,
      bool autoAsrPending = false,
    }) => _wrap(
      SubtitlePendingView(
        loadingDoc: loadingDoc,
        error: error,
        onRetry: () => retries++,
        activeAsr: activeAsr,
        bvid: _bvid,
        autoAsrPending: autoAsrPending,
      ),
    );

    await tester.pumpWidget(build(loadingDoc: true));
    expect(find.text('正在加载字幕…'), findsOneWidget);

    await tester.pumpWidget(build(error: '模型下载失败：网络超时'));
    expect(find.text('字幕生成失败：模型下载失败：网络超时'), findsOneWidget);
    await tester.tap(find.text('重试'));
    expect(retries, 1);

    await tester.pumpWidget(build(autoAsrPending: true));
    expect(
      find.byKey(const ValueKey<String>('subtitle-generating')),
      findsOneWidget,
    );
    expect(find.text('正在生成字幕…'), findsOneWidget);

    await tester.pumpWidget(
      build(
        activeAsr: LocalAsrTaskSnapshot(
          id: 1,
          bvid: _bvid,
          engine: LocalAsrEngine.senseVoice,
          progress: const LocalAsrProgress(
            stage: LocalAsrStage.downloadingModel,
            fraction: 0.5,
            detail: '正在校验模型文件',
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('正在校验字幕模型 50%'), findsOneWidget);
    expect(find.text('正在校验模型文件'), findsOneWidget);

    // 其他视频的任务进度不显示在本页
    await tester.pumpWidget(
      build(
        autoAsrPending: true,
        activeAsr: LocalAsrTaskSnapshot(
          id: 2,
          bvid: 'BV1other',
          engine: LocalAsrEngine.senseVoice,
          progress: const LocalAsrProgress(
            stage: LocalAsrStage.recognizing,
            fraction: 0.8,
            detail: '',
          ),
        ),
      ),
    );
    expect(find.textContaining('80%'), findsNothing);
    expect(find.text('正在生成字幕…'), findsOneWidget);
  });

  testWidgets('SubtitleAiSummaryView 错误时展示重试而非一直加载', (
    WidgetTester tester,
  ) async {
    int retries = 0;
    final SubtitleDocument doc = _doc();
    await tester.pumpWidget(
      _sized(
        SubtitleAiSummaryView(
          doc: doc,
          trackName: '中文',
          summary: null,
          loading: false,
          error: 'AI 总结生成失败，请稍后重试',
          onRegenerate: () => retries++,
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey<String>('subtitle-ai-summary-error')),
      findsOneWidget,
    );
    expect(find.text('AI 总结生成失败，请稍后重试'), findsOneWidget);
    await tester.tap(find.text('重试'));
    expect(retries, 1);
  });

  testWidgets('SubtitleAiSummaryView 展示总结结果且不再重复放复制按钮', (
    WidgetTester tester,
  ) async {
    int regenerates = 0;
    final SubtitleDocument doc = _doc();
    final AiSummary summary = AiSummary(
      tldr: '人工智能既带来改变也带来风险。',
      points: const <String>['人工智能正在改变世界', '需要关注风险'],
      chapters: const <AiSummaryChapter>[
        AiSummaryChapter(time: '00:01', title: '人工智能与风险'),
      ],
      keywords: const <String>['人工智能', '风险'],
      createdAt: DateTime.fromMillisecondsSinceEpoch(1766400000000),
    );
    await tester.pumpWidget(
      _sized(
        SubtitleAiSummaryView(
          doc: doc,
          trackName: '中文',
          summary: summary,
          loading: false,
          error: '',
          onRegenerate: () => regenerates++,
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey<String>('subtitle-ai-summary-result')),
      findsOneWidget,
    );
    expect(find.text('当前字幕：中文'), findsOneWidget);
    expect(find.text('人工智能既带来改变也带来风险。'), findsOneWidget);
    expect(find.text('人工智能正在改变世界'), findsOneWidget);
    expect(find.text('人工智能与风险'), findsOneWidget);
    expect(find.text('人工智能'), findsOneWidget);

    expect(find.text('复制'), findsNothing);

    await tester.tap(find.text('重新生成'));
    expect(regenerates, 1);
  });

  testWidgets('SubtitleStyleAnalysisView 展示指标与词云并移除重复的 Top 词统计', (
    WidgetTester tester,
  ) async {
    final SubtitleDocument doc = _doc(
      cues: const <SubtitleCue>[
        SubtitleCue(from: 0, to: 2, content: '人工智能正在改变世界'),
        SubtitleCue(from: 2, to: 4, content: '人工智能也带来新的风险'),
        SubtitleCue(from: 4, to: 6, content: '人工智能需要规范发展'),
        SubtitleCue(from: 6, to: 8, content: '今天聊聊人工智能的未来'),
      ],
    );
    SubtitleAgg? copied;
    await tester.pumpWidget(
      _sized(
        SubtitleStyleAnalysisView(
          doc: doc,
          play: 72000,
          onCopyMetrics: (SubtitleAgg agg) => copied = agg,
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey<String>('subtitle-style')),
      findsOneWidget,
    );
    expect(find.text('核心指标'), findsOneWidget);
    expect(find.text('字幕条数'), findsOneWidget);
    expect(find.textContaining('有效字幕时长'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('subtitle-word-cloud')),
      findsOneWidget,
    );
    expect(find.text('字幕词云'), findsOneWidget);
    expect(find.textContaining('高频词 Top'), findsNothing);

    await tester.tap(find.text('复制指标'));
    expect(copied, isNotNull);
    expect(copied!.totalCues, 4);
  });

  testWidgets('SubtitleWordCloudSection 在有效文本不足时展示提示', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _sized(
        SingleChildScrollView(
          child: SubtitleWordCloudSection(
            doc: _doc(cues: const <SubtitleCue>[
              SubtitleCue(from: 0, to: 1, content: '嗯'),
            ]),
          ),
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey<String>('subtitle-word-cloud-empty')),
      findsOneWidget,
    );
    expect(find.textContaining('暂时无法生成词云'), findsOneWidget);
  });

  testWidgets(
    'SubtitleTimelineView、SubtitleScriptView 与 SubtitlePlainView 展示字幕内容',
    (WidgetTester tester) async {
      final SubtitleDocument doc = _doc();

      await tester.pumpWidget(_sized(SubtitleTimelineView(doc: doc)));
      expect(
        find.byKey(const ValueKey<String>('subtitle-timeline')),
        findsOneWidget,
      );
      expect(find.text('人工智能正在改变世界'), findsOneWidget);

      await tester.pumpWidget(
        _sized(SubtitleScriptView(script: buildSubtitleScript(doc.cues))),
      );
      expect(
        find.byKey(const ValueKey<String>('subtitle-script')),
        findsOneWidget,
      );
      expect(find.textContaining('已把 4 条字幕整理为 2 段'), findsOneWidget);
      expect(find.textContaining('人工智能正在改变世界。但是也要关注风险。'), findsOneWidget);

      await tester.pumpWidget(_sized(SubtitlePlainView(doc: doc)));
      expect(
        find.byKey(const ValueKey<String>('subtitle-plain')),
        findsOneWidget,
      );
      expect(find.textContaining('人工智能正在改变世界'), findsOneWidget);
    },
  );
}
