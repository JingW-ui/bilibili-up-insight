import 'package:bili_benchmark/features/benchmark/domain/subtitle_analysis.dart';
import 'package:bili_benchmark/features/subtitle/domain/subtitle_word_cloud.dart';
import 'package:bili_benchmark/features/subtitle/presentation/widgets/word_cloud_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('从字幕文案提取高频词并过滤常见虚词', () {
    const List<SubtitleCue> cues = <SubtitleCue>[
      SubtitleCue(from: 0, to: 2, content: '今天我们聊聊影视飓风这个频道'),
      SubtitleCue(from: 2, to: 4, content: '影视飓风拍了很多有趣的视频'),
      SubtitleCue(from: 4, to: 6, content: '每一期视频我们都花很多时间'),
      SubtitleCue(from: 6, to: 8, content: '影视飓风希望你能够喜欢这些视频'),
      SubtitleCue(from: 8, to: 10, content: '我们下期再见'),
      SubtitleCue(from: 10, to: 12, content: '下期再见，影视飓风'),
    ];
    final List<SubtitleWordFreq> freqs = extractSubtitleWordFrequencies(cues);
    final Map<String, int> map = <String, int>{
      for (final SubtitleWordFreq f in freqs) f.word: f.count,
    };

    expect(map['影视飓风'], 4);
    expect(map['视频'], 3);
    expect(map['下期再见'], 2);
    expect(map.containsKey('我们'), isFalse);
    expect(map.containsKey('这个'), isFalse);
    expect(map.containsKey('很多'), isFalse);
    expect(freqs.first.word, '影视飓风');
    for (final SubtitleWordFreq f in freqs) {
      expect(f.word.length, inInclusiveRange(2, 6));
    }
  });

  test('英文缩写按整词统计且不区分大小写', () {
    const List<SubtitleCue> cues = <SubtitleCue>[
      SubtitleCue(from: 0, to: 2, content: 'AI 正在改变我们的工具'),
      SubtitleCue(from: 2, to: 4, content: 'OpenAI 也发布了新的 AI 能力'),
      SubtitleCue(from: 4, to: 6, content: 'ai 工具越来越常见'),
    ];
    final List<SubtitleWordFreq> freqs = extractSubtitleWordFrequencies(cues);
    final Map<String, int> map = <String, int>{
      for (final SubtitleWordFreq f in freqs) f.word: f.count,
    };
    expect(map['AI'], 3);
    expect(map.containsKey('the'), isFalse);
  });

  testWidgets('词云画布可以正常绘制高频词', (WidgetTester tester) async {
    const List<SubtitleWordFreq> words = <SubtitleWordFreq>[
      SubtitleWordFreq(word: '影视飓风', count: 12),
      SubtitleWordFreq(word: '视频', count: 8),
      SubtitleWordFreq(word: '下期再见', count: 5),
      SubtitleWordFreq(word: '观众', count: 3),
    ];
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 328,
            child: WordCloudCanvas(words: words, height: 260),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(WordCloudCanvas), findsOneWidget);
  });
}
