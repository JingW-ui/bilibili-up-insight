import 'package:bili_benchmark/features/benchmark/domain/subtitle_analysis.dart';
import 'package:bili_benchmark/features/subtitle/domain/subtitle_style_copy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('核心指标复制文本包含完整字幕风格要求且不包含风格指纹', () {
    const List<SubtitleCue> cues = <SubtitleCue>[
      SubtitleCue(from: 0, to: 2, content: '这是第一条测试字幕'),
      SubtitleCue(from: 2.1, to: 4, content: '这是第二条测试字幕'),
      SubtitleCue(from: 4.2, to: 6.5, content: '这是第三条测试字幕内容'),
    ];
    final SubtitleMetrics metrics = SubtitleMetrics.analyzeCues(cues);
    final VideoSubtitleRow row = VideoSubtitleRow(
      bvid: 'BV1test',
      title: '测试视频',
      pic: '',
      play: 0,
      ok: true,
      hasSub: true,
      lan: 'zh-CN',
    )..applyMetrics(metrics);
    final SubtitleAgg agg = SubtitleAgg.aggregate(<VideoSubtitleRow>[row]);

    final String text = buildSubtitleStyleCopyText(agg: agg, trackName: '中文');

    expect(text, contains('请按以下字幕风格要求制作字幕（参考字幕轨「中文」）：'));
    expect(text, contains('- 字幕条数：3 条'));
    expect(text, contains('- 有效字幕时长：0:06'));
    expect(text, contains('- 有效字数：29 字'));
    expect(text, contains('- 平均每条字数：9.7 字（中位数 9.0 字）'));
    expect(text, contains('- 字数 P90：11 字'));
    expect(text, contains('- 语速：4.7 字/秒'));
    expect(text, contains('- 字幕密度：29.0 条/分钟'));
    expect(text, contains('- 条间停顿：0.15 秒'));
    expect(text.contains('风格指纹'), isFalse);
  });

  test('字幕轨为空时使用默认轨名称', () {
    const List<SubtitleCue> cues = <SubtitleCue>[
      SubtitleCue(from: 0, to: 2, content: '测试字幕'),
    ];
    final SubtitleMetrics metrics = SubtitleMetrics.analyzeCues(cues);
    final VideoSubtitleRow row = VideoSubtitleRow(
      bvid: 'BV1test',
      title: '测试视频',
      pic: '',
      play: 0,
      ok: true,
      hasSub: true,
      lan: 'zh-CN',
    )..applyMetrics(metrics);
    final String text = buildSubtitleStyleCopyText(
      agg: SubtitleAgg.aggregate(<VideoSubtitleRow>[row]),
      trackName: '   ',
    );
    expect(text, contains('参考字幕轨「当前字幕轨」'));
  });
}
