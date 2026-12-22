import 'package:bili_benchmark/features/music/domain/music_classifier.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('音乐分区与歌曲标题判为音乐', () {
    final MusicClassification a = MusicClassifier.classify(
      title: '周杰伦《晴天》',
      tname: '音乐综合',
      durationSec: 269,
    );
    expect(a.kind, MusicMediaKind.music);
    expect(a.score, greaterThanOrEqualTo(55));

    final MusicClassification b = MusicClassifier.classify(
      title: '翻唱合集',
      tname: '翻唱',
      durationSec: 200,
    );
    expect(b.isMusic, isTrue);
  });

  test('教程、解说等明显非音乐内容即使挂音乐分区也不算音乐', () {
    final MusicClassification a = MusicClassifier.classify(
      title: '吉他翻唱教学：零基础入门',
      tname: '音乐综合',
      durationSec: 600,
    );
    expect(a.kind, MusicMediaKind.nonMusic);

    final MusicClassification b = MusicClassifier.classify(
      title: '电影最TOP：复联5到底行不行',
      tname: '影视',
      durationSec: 588,
    );
    expect(b.kind, MusicMediaKind.nonMusic);
  });

  test('缺少元数据时不误杀，归为待确认', () {
    final MusicClassification a = MusicClassifier.classify(
      title: '晴天',
      durationSec: 269,
    );
    expect(a.kind, MusicMediaKind.uncertain);

    final MusicClassification b = MusicClassifier.classify(
      title: '周杰伦《晴天》官方MV',
      durationSec: 269,
    );
    expect(b.kind, MusicMediaKind.music);
  });
}