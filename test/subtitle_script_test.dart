import 'package:bili_benchmark/features/benchmark/domain/subtitle_analysis.dart';
import 'package:bili_benchmark/features/subtitle/domain/subtitle_script.dart';
import 'package:flutter_test/flutter_test.dart';

SubtitleCue _cue(String text, double from, double to) =>
    SubtitleCue(from: from, to: to, content: text);

void main() {
  test('文稿整理会去掉独立语气词与重复行', () {
    final SubtitleScript script = buildSubtitleScript(<SubtitleCue>[
      _cue('嗯', 0, 0.5),
      _cue('同一句', 1, 2),
      _cue('同一句', 2.1, 3),
      _cue('后续内容', 4.5, 6),
    ]);
    expect(script.originalCueCount, 4);
    expect(script.removedFillerCount, 1);
    expect(script.paragraphs.length, 1);
    expect(script.paragraphs.single, '同一句。后续内容。');
    expect('同一句'.allMatches(script.text).length, 1);
    expect(script.text.contains('嗯'), isFalse);
  });

  test('按停顿和转折补标点，长停顿自动分段', () {
    final SubtitleScript script = buildSubtitleScript(<SubtitleCue>[
      _cue('今天聊聊人工智能', 0, 1.5),
      _cue('它正在改变我们的生活', 1.6, 2.8),
      _cue('但是风险也需要被看见', 3.0, 5.0),
      _cue('第二段从停顿开始', 8.0, 9.5),
    ]);
    expect(script.paragraphs.length, 2);
    expect(script.paragraphs[0], '今天聊聊人工智能它正在改变我们的生活。但是风险也需要被看见。');
    expect(script.paragraphs[1], '第二段从停顿开始。');
    expect(script.text, script.paragraphs.join('\n\n'));
  });

  test('连续短句没有停顿时会按长度补逗号', () {
    final List<SubtitleCue> cues = <SubtitleCue>[
      for (int i = 0; i < 5; i++) _cue('一二三四五六七$i', i * 1.0, i + 0.9),
    ];
    final SubtitleScript script = buildSubtitleScript(cues);
    expect(script.paragraphs.length, 1);
    expect(script.paragraphs.single.contains('，'), isTrue);
    expect(script.paragraphs.single.endsWith('。'), isTrue);
  });

  test('分段时行尾逗号会转换为句号', () {
    final SubtitleScript script = buildSubtitleScript(<SubtitleCue>[
      _cue('先看第一部分，', 0, 1),
      _cue('再开始第二部分', 4, 5),
    ]);
    expect(script.paragraphs, <String>['先看第一部分。', '再开始第二部分。']);
  });

  test('没有有效字幕时返回空文稿', () {
    final SubtitleScript script = buildSubtitleScript(<SubtitleCue>[
      _cue('嗯', 0, 0.5),
      _cue('   ', 1, 2),
    ]);
    expect(script.isEmpty, isTrue);
    expect(script.text, isEmpty);
    expect(script.removedFillerCount, 1);
  });
}
