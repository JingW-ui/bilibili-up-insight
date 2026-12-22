import 'package:bili_benchmark/features/benchmark/domain/subtitle_analysis.dart';
import 'package:bili_benchmark/features/subtitle/data/local_asr_model_repository.dart';
import 'package:bili_benchmark/features/subtitle/domain/local_asr_cues.dart';
import 'package:bili_benchmark/features/subtitle/domain/subtitle_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('buildLocalAsrCues', () {
    test('按标点切句并使用 token 相对时间戳', () {
      final List<SubtitleCue> cues = buildLocalAsrCues(<LocalAsrTimedSegment>[
        const LocalAsrTimedSegment(
          start: 10,
          end: 20,
          text: '你好。世界！',
          tokens: <String>['你', '好', '。', '世', '界', '！'],
          timestamps: <double>[0, 0.3, 0.6, 2.0, 2.2, 2.5],
        ),
      ]);
      expect(cues.length, 2);
      expect(cues[0].content, '你好。');
      expect(cues[0].from, closeTo(10.0, 1e-6));
      expect(cues[0].to, closeTo(11.16, 0.01));
      expect(cues[1].content, '世界！');
      expect(cues[1].from, closeTo(12.0, 1e-6));
      expect(cues[1].to, closeTo(13.06, 0.01));
      expect(cues[0].to, lessThanOrEqualTo(cues[1].from));
    });

    test('没有 token 时间戳时按文本长度在当前段落内分配时间', () {
      final List<SubtitleCue> cues = buildLocalAsrCues(<LocalAsrTimedSegment>[
        const LocalAsrTimedSegment(start: 30, end: 39, text: '第一句话。第二句话！第三句话？'),
      ]);
      expect(cues.length, 3);
      expect(cues.map((SubtitleCue c) => c.content).toList(), <String>[
        '第一句话。',
        '第二句话！',
        '第三句话？',
      ]);
      expect(cues.first.from, closeTo(30.0, 1e-6));
      expect(cues.last.to, closeTo(39.0, 1e-6));
      for (int i = 0; i < cues.length - 1; i++) {
        expect(cues[i].to, lessThanOrEqualTo(cues[i + 1].from + 1e-6));
        expect(cues[i].to, greaterThan(cues[i].from));
      }
    });

    test('超长无标点句按 30 字强制切分', () {
      final List<String> tokens = List<String>.filled(36, '字');
      final List<double> times = List<double>.generate(
        36,
        (int i) => 0.2 + i * 0.1,
      );
      final List<SubtitleCue> cues = buildLocalAsrCues(<LocalAsrTimedSegment>[
        LocalAsrTimedSegment(
          start: 0,
          end: 10,
          text: tokens.join(),
          tokens: tokens,
          timestamps: times,
        ),
      ]);
      expect(cues.length, 2);
      expect(cues[0].content.length, 30);
      expect(cues[1].content.length, 6);
      expect(cues[0].to, closeTo(cues[1].from, 1e-6));
    });

    test('逗号在短句内不断句，达到 16 字后才断句', () {
      final List<String> shortTokens = <String>['好', '的', '，', '走', '吧', '。'];
      final List<SubtitleCue> shortCues = buildLocalAsrCues(
        <LocalAsrTimedSegment>[
          LocalAsrTimedSegment(
            start: 0,
            end: 4,
            text: shortTokens.join(),
            tokens: shortTokens,
            timestamps: const <double>[0, 0.2, 0.4, 0.8, 1.0, 1.2],
          ),
        ],
      );
      expect(shortCues.length, 1);
      expect(shortCues.single.content, '好的，走吧。');

      final List<String> longTokens = <String>[
        ...List<String>.filled(17, '字'),
        '，',
        ...List<String>.filled(4, '词'),
        '。',
      ];
      final List<double> longTimes = List<double>.generate(
        longTokens.length,
        (int i) => 0.2 + i * 0.2,
      );
      final List<SubtitleCue> longCues = buildLocalAsrCues(
        <LocalAsrTimedSegment>[
          LocalAsrTimedSegment(
            start: 0,
            end: 20,
            text: longTokens.join(),
            tokens: longTokens,
            timestamps: longTimes,
          ),
        ],
      );
      expect(longCues.length, 2);
      expect(longCues.first.content.endsWith('，'), isTrue);
      expect(longCues.last.content.endsWith('。'), isTrue);
    });

    test('相邻段落重叠时裁剪时间轴，保证不重叠', () {
      final List<SubtitleCue> cues = buildLocalAsrCues(<LocalAsrTimedSegment>[
        const LocalAsrTimedSegment(
          start: 0,
          end: 5,
          text: '前一句。',
          tokens: <String>['前', '一', '句', '。'],
          timestamps: <double>[0, 1, 2, 4],
        ),
        const LocalAsrTimedSegment(
          start: 3.5,
          end: 8,
          text: '后一句。',
          tokens: <String>['后', '一', '句', '。'],
          timestamps: <double>[0, 1, 2, 3],
        ),
      ]);
      expect(cues.length, 2);
      expect(cues[0].to, lessThanOrEqualTo(cues[1].from + 1e-6));
      expect(cues[0].content, '前一句。');
      expect(cues[1].content, '后一句。');
      expect(cues[1].from, closeTo(cues[0].to, 1e-6));
    });

    test('空文本段落不产生字幕', () {
      final List<SubtitleCue> cues = buildLocalAsrCues(<LocalAsrTimedSegment>[
        const LocalAsrTimedSegment(start: 0, end: 3, text: '   '),
        const LocalAsrTimedSegment(
          start: 4,
          end: 6,
          text: '<|zh|>',
          tokens: <String>['<|zh|>'],
          timestamps: <double>[0],
        ),
      ]);
      expect(cues, isEmpty);
    });
  });

  test('本地字幕轨名称与排序不挤占 B 站官方字幕', () {
    const SubtitleTrackOption local = SubtitleTrackOption(
      lan: localAsrTrackLan,
      lanDoc: localAsrTrackName,
      isAi: true,
      subtitleUrl: '',
    );
    expect(local.shortName, '本地字幕');
    expect(local.displayName, '本地语音识别');
    expect(local.preferenceRank, 5);
    const SubtitleTrackOption officialAi = SubtitleTrackOption(
      lan: 'ai-zh',
      lanDoc: '中文（自动生成）',
      isAi: true,
      subtitleUrl: 'https://example.com/sub.json',
    );
    expect(officialAi.preferenceRank, lessThan(local.preferenceRank));
  });

  test('系统 ASR 实验轨与 SenseVoice 轨分开保存且优先级更低', () {
    const SubtitleTrackOption system = SubtitleTrackOption(
      lan: systemAsrTrackLan,
      lanDoc: systemAsrTrackName,
      isAi: true,
      subtitleUrl: '',
    );
    const SubtitleTrackOption local = SubtitleTrackOption(
      lan: localAsrTrackLan,
      lanDoc: localAsrTrackName,
      isAi: true,
      subtitleUrl: '',
    );
    expect(system.lan.startsWith('local-'), isTrue);
    expect(systemAsrTrackLan, isNot(localAsrTrackLan));
    expect(system.shortName, '系统字幕');
    expect(system.displayName, '系统语音识别（实验）');
    expect(system.preferenceRank, greaterThan(local.preferenceRank));
  });

  group('LocalAsrModelRepository.parseContentRangeTotal', () {
    test('解析 Content-Range 总大小', () {
      expect(
        LocalAsrModelRepository.parseContentRangeTotal(
          'bytes 1000-1999/239233841',
        ),
        239233841,
      );
      expect(
        LocalAsrModelRepository.parseContentRangeTotal('bytes */643854'),
        643854,
      );
      expect(LocalAsrModelRepository.parseContentRangeTotal(null), isNull);
      expect(LocalAsrModelRepository.parseContentRangeTotal('invalid'), isNull);
    });

    test('内置词表与 VAD 资源 SHA-256 与代码常量一致', () {
      expect(
        sha256FileSync('assets/models/tokens.txt'),
        LocalAsrModelRepository.tokensSha256,
      );
      expect(
        sha256FileSync('assets/models/silero_vad.onnx'),
        LocalAsrModelRepository.vadSha256,
      );
      expect(LocalAsrModelRepository.modelUrls, isNotEmpty);
    });

    test('模型规格为 228MB int8 并带 SHA-256', () {
      expect(LocalAsrModelRepository.modelSize, 239233841);
      expect(LocalAsrModelRepository.modelSha256.length, 64);
      expect(LocalAsrModelRepository.modelUrls.length, 2);
      expect(
        LocalAsrModelRepository.modelUrls.first,
        contains('hf-mirror.com'),
      );
      expect(
        LocalAsrModelRepository.modelUrls.last,
        contains('huggingface.co'),
      );
    });
  });
}
