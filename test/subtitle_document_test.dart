import 'package:bili_benchmark/features/benchmark/domain/subtitle_analysis.dart';
import 'package:bili_benchmark/features/subtitle/domain/subtitle_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('字幕文档生成纯文本与标准 SRT', () {
    const SubtitleDocument doc = SubtitleDocument(
      bvid: 'BV1xx411c7mD',
      title: '测试视频',
      owner: '影视飓风',
      cover: '',
      duration: 62,
      track: SubtitleTrackOption(
        lan: 'ai-zh',
        lanDoc: '中文（自动生成）',
        isAi: true,
        subtitleUrl: 'https://example.com/sub.json',
      ),
      cues: <SubtitleCue>[
        SubtitleCue(from: 0, to: 1.5, content: '你好'),
        SubtitleCue(from: 61.25, to: 62.0, content: '世界'),
      ],
    );

    expect(doc.plainText, '你好\n世界');
    expect(doc.srt, contains('1\n00:00:00,000 --> 00:00:01,500\n你好'));
    expect(doc.srt, contains('2\n00:01:01,250 --> 00:01:02,000\n世界'));
    expect(doc.track.shortName, 'AI 字幕');
  });

  test('字幕时间轴明显短于视频时长时标记为不全', () {
    const SubtitleDocument partial = SubtitleDocument(
      bvid: 'BV1partial',
      title: '11 分钟视频',
      owner: 'UP',
      cover: '',
      duration: 671,
      track: SubtitleTrackOption(
        lan: 'ai-zh',
        lanDoc: '中文（自动生成）',
        isAi: true,
        subtitleUrl: 'https://example.com/sub.json',
      ),
      cues: <SubtitleCue>[
        SubtitleCue(from: 0, to: 2, content: '兄弟们啊'),
        SubtitleCue(from: 27.5, to: 29, content: '哈哈24给我'),
      ],
    );
    expect(partial.coveredUntil, 29);
    expect(partial.coverageRatio, closeTo(29 / 671, 0.0001));
    expect(partial.isIncomplete, isTrue);

    const SubtitleDocument full = SubtitleDocument(
      bvid: 'BV1full',
      title: '完整视频',
      owner: 'UP',
      cover: '',
      duration: 671,
      track: SubtitleTrackOption(
        lan: 'ai-zh',
        lanDoc: '中文（自动生成）',
        isAi: true,
        subtitleUrl: 'https://example.com/sub.json',
      ),
      cues: <SubtitleCue>[
        SubtitleCue(from: 0, to: 2, content: '开头'),
        SubtitleCue(from: 660, to: 670, content: '结尾'),
      ],
    );
    expect(full.isIncomplete, isFalse);
  });

  test('文件名过滤非法字符并限制长度', () {
    expect(safeFilePart('a/b:c*d?e"f<g>h|i'), 'a b c d e f g h i');
    expect(safeFilePart('   '), '字幕');
    expect(safeFilePart('长' * 60).length, 48);
  });

  test('多字幕轨默认优先 AI 中文', () {
    const SubtitleSource source = SubtitleSource(
      bvid: 'BV1xx411c7mD',
      title: '',
      owner: '',
      cover: '',
      duration: 0,
      cid: 1,
      tracks: <SubtitleTrackOption>[
        SubtitleTrackOption(
          lan: 'en-US',
          lanDoc: 'English',
          isAi: false,
          subtitleUrl: 'https://example.com/en.json',
        ),
        SubtitleTrackOption(
          lan: 'zh-CN',
          lanDoc: '中文（中国）',
          isAi: false,
          subtitleUrl: 'https://example.com/zh.json',
        ),
        SubtitleTrackOption(
          lan: 'ai-zh',
          lanDoc: '中文（自动生成）',
          isAi: true,
          subtitleUrl: 'https://example.com/ai.json',
        ),
      ],
    );

    expect(source.preferredTrack?.lan, 'ai-zh');
  });

  test('单条字幕可以独立计算风格指标与指纹', () {
    const List<SubtitleCue> cues = <SubtitleCue>[
      SubtitleCue(from: 0, to: 4, content: '一二三四五六七八九十'),
      SubtitleCue(from: 4.5, to: 8.5, content: '一二三四五'),
    ];
    final SubtitleMetrics metrics = SubtitleMetrics.analyzeCues(cues);
    expect(metrics.totalChars, 15);
    expect(metrics.avgChars, 7.5);
    expect(metrics.cuesPerMin, 15.0);
    expect(metrics.avgGap, 0.5);

    final VideoSubtitleRow row = VideoSubtitleRow(
      bvid: 'BV1xx411c7mD',
      title: '单条测试',
      pic: '',
      play: 12345,
      ok: true,
      hasSub: true,
      lan: 'ai-zh',
    )..applyMetrics(metrics);
    final SubtitleAgg agg = SubtitleAgg.aggregate(<VideoSubtitleRow>[row]);
    expect(agg.totalCues, 2);
    expect(agg.hasSubVideos, 1);
    expect(agg.styleFingerprint, contains('平均每条 7.5 字'));
    expect(agg.styleFingerprint, contains('语速偏慢'));
    expect(agg.styleFingerprint, contains('节奏舒缓'));
  });

  test('字幕来源缓存保留封面与播放量', () {
    const SubtitleSource source = SubtitleSource(
      bvid: 'BV1xx411c7mD',
      title: '测试视频',
      owner: 'UP',
      ownerMid: '946974',
      cover: 'https://example.com/cover.jpg',
      play: 98765,
      duration: 62,
      cid: 1,
      tracks: <SubtitleTrackOption>[],
    );
    final SubtitleSource restored = SubtitleSource.fromJson(source.toJson());
    expect(restored.cover, source.cover);
    expect(restored.play, 98765);
    expect(restored.ownerMid, '946974');
  });
}
