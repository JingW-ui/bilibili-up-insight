import 'package:bili_benchmark/features/benchmark/domain/cover_style_analysis.dart';
import 'package:bili_benchmark/features/benchmark/domain/up_video.dart';
import 'package:bili_benchmark/features/benchmark/presentation/widgets/cover_style_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

CoverStyleResult _row({
  double person = 0.34,
  double text = 0.18,
  double bg = 0.48,
  String position = '画面右侧',
  bool ok = true,
}) => CoverStyleResult(
  bvid: 'BV1xx',
  title: '测试视频',
  pic: '',
  created: 1700000000,
  personRatio: person,
  textRatio: text,
  backgroundRatio: bg,
  position: position,
  palette: const <CoverPaletteColor>[
    CoverPaletteColor(hex: '#FB7299', ratio: 0.6),
    CoverPaletteColor(hex: '#222222', ratio: 0.4),
  ],
  textBlocks: 2,
  textChars: 8,
  ok: ok,
  note: ok ? '' : '下载失败',
);

CoverStyleAnalysis _analysis({int failed = 0}) => CoverStyleAnalysis(
  mid: '123',
  scopeName: '最近 6 张封面',
  at: 1700000000,
  results: <CoverStyleResult>[
    _row(),
    _row(person: 0.26, text: 0.22, bg: 0.52, position: '画面左侧'),
    if (failed > 0) _row(person: 0, text: 0, bg: 1, position: '', ok: false),
  ],
);

void main() {
  test('封面汇总计算人物/文字/背景占比并生成设计规范', () {
    final CoverStyleAnalysis a = _analysis();
    expect(a.successCount, 2);
    expect(pct(a.avgPerson), '30%');
    expect(pct(a.avgText), '20%');
    expect(pct(a.avgBackground), '50%');
    expect(a.personCoverage, 1.0);
    expect(a.dominantPosition, isNotEmpty);
    final String spec = a.designSpec;
    expect(spec, contains('最近 6 张封面'));
    expect(spec, contains('人物 30% / 文字 20% / 背景 50%'));
    expect(spec, contains('AI 可参考的封面设计规范'));
    expect(a.aiPrompt, contains('16:9 横版 B 站视频封面'));
    expect(a.aiPrompt, contains('#FB7299'));
  });

  test('封面站位与 JSON 往返保留数据', () {
    expect(
      coverPositionLabel(centerX: 0.2, centerY: 0.5, width: 10),
      '画面左侧',
    );
    expect(
      coverPositionLabel(centerX: 0.5, centerY: 0.8, width: 10),
      '画面下方居中',
    );
    final CoverStyleAnalysis a = _analysis(failed: 1);
    final CoverStyleAnalysis b = CoverStyleAnalysis.fromJson(a.toJson());
    expect(b.results.length, 3);
    expect(b.successCount, 2);
    expect(b.fingerprint, a.fingerprint);
    expect(b.designSpec, a.designSpec);
  });

  testWidgets('封面风格分析区块展示占比、主色与设计规范', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CoverStyleSection(
              videos: <UpVideo>[
                const UpVideo(
                  bvid: 'BV1xx',
                  title: '测试视频',
                  pic: '',
                  created: 1700000000,
                  length: 60,
                  play: 1000,
                  danmaku: 10,
                  comment: 5,
                ),
              ],
              selectedCount: 6,
              onCountChanged: (_) {},
              onStart: () {},
              analysis: _analysis(failed: 1),
              running: false,
              done: 0,
              total: 0,
              stage: '',
              message: '',
              messageIsError: false,
            ),
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('cover_style_fingerprint')), findsOneWidget);
    expect(
      find.text('人物 30% · 文字 20% · 背景 50%'),
      findsOneWidget,
    );
    expect(find.text('AI 封面设计规范'), findsOneWidget);
    expect(find.text('AI 生图提示词'), findsOneWidget);
    expect(find.textContaining('1 张封面分析失败'), findsOneWidget);
  });
}