import 'dart:convert';
import 'dart:typed_data';

import 'package:bili_benchmark/features/danmaku/domain/danmaku_document.dart';
import 'package:bili_benchmark/features/subtitle/domain/subtitle_word_cloud.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> _varint(int value) {
  final List<int> out = <int>[];
  int v = value;
  while (v >= 0x80) {
    out.add((v & 0x7f) | 0x80);
    v >>= 7;
  }
  out.add(v);
  return out;
}

List<int> _lenField(int field, List<int> bytes) {
  return <int>[
    ..._varint((field << 3) | 2),
    ..._varint(bytes.length),
    ...bytes,
  ];
}

List<int> _varintField(int field, int value) {
  return <int>[..._varint(field << 3), ..._varint(value)];
}

List<int> _elem(int progressMs, String content) {
  return <int>[
    ..._varintField(2, progressMs),
    ..._lenField(7, utf8.encode(content)),
  ];
}

Uint8List _segment(List<List<int>> elems) {
  final List<int> bytes = <int>[];
  for (final List<int> e in elems) {
    bytes.addAll(_lenField(1, e));
  }
  return Uint8List.fromList(bytes);
}

void main() {
  test('解析弹幕分段 protobuf 的进度与文本', () {
    final Uint8List data = _segment(<List<int>>[
      _elem(1500, '前方高能'),
      // 带未知字段（wire type 0 与 1）也应能跳过
      <int>[
        ..._varintField(1, 999),
        ..._varintField(3, 123456789),
        ..._varintField(2, 95453),
        ...<int>[_varint((4 << 3) | 1)[0], 1, 2, 3, 4, 5, 6, 7, 8],
        ..._lenField(7, utf8.encode('泪目')),
      ],
      _elem(125000, '  80年代迪厅必放金曲  '),
    ]);
    final List<DanmakuEntry> entries = parseDanmakuSegment(data);
    expect(entries.length, 3);
    expect(entries[0].progressMs, 1500);
    expect(entries[0].content, '前方高能');
    expect(entries[1].progressMs, 95453);
    expect(entries[1].content, '泪目');
    expect(entries[2].progressMs, 125000);
    expect(entries[2].content, '80年代迪厅必放金曲');
  });

  test('分段尾部损坏时保留已解析的弹幕', () {
    final Uint8List good = _segment(<List<int>>[
      _elem(1000, '好耶'),
      _elem(2000, '来了'),
    ]);
    final Uint8List broken = Uint8List.fromList(<int>[
      ...good,
      0x0a,
      0x40,
      1,
      2,
    ]);
    final List<DanmakuEntry> entries = parseDanmakuSegment(broken);
    expect(entries.map((DanmakuEntry e) => e.content), <String>['好耶', '来了']);
    expect(parseDanmakuSegment(Uint8List.fromList(<int>[0x0a, 0x80])), isEmpty);
  });

  test('弹幕统计：密度、时间分段与峰值', () {
    const List<DanmakuEntry> entries = <DanmakuEntry>[
      DanmakuEntry(progressMs: 1000, content: '好耶'),
      DanmakuEntry(progressMs: 9500, content: '前方高能'),
      DanmakuEntry(progressMs: 15000, content: '泪目'),
      DanmakuEntry(progressMs: 75000, content: '再见'),
    ];
    final DanmakuMetrics m = DanmakuMetrics.analyze(entries, 80);
    expect(m.count, 4);
    expect(m.perMinute, closeTo(3.0, 1e-9));
    expect(m.buckets, <int>[2, 1, 0, 0, 0, 0, 0, 1]);
    expect(m.peakBucket, 0);
    expect(m.peakCount, 2);
    expect(m.peakStartSec, 0);
    expect(m.peakEndSec, 10);
    final DanmakuMetrics empty = DanmakuMetrics.analyze(<DanmakuEntry>[], 100);
    expect(empty.count, 0);
    expect(empty.buckets, everyElement(0));
  });

  test('整行重复的短弹幕可进入词云高频词', () {
    final List<SubtitleWordFreq> freqs = extractTextWordFrequencies(<String>[
      '泪目',
      '泪目',
      '泪目',
      '好喜欢',
      '好喜欢',
      '前方高能',
      '前方高能',
    ]);
    final Map<String, int> map = <String, int>{
      for (final SubtitleWordFreq f in freqs) f.word: f.count,
    };
    expect(map['泪目'], 3);
    expect(map['好喜欢'], 2);
    expect(map['前方高能'], 2);
  });

  test('弹幕导出支持 XML / JSON / TXT / ASS', () {
    const DanmakuVideoData data = DanmakuVideoData(
      bvid: 'BV1test',
      cid: 123,
      title: '测试视频',
      owner: '测试 UP',
      cover: '',
      play: 10,
      duration: 90,
      totalDanmaku: 2,
      entries: <DanmakuEntry>[
        DanmakuEntry(progressMs: 62000, content: 'a<b>&"'),
        DanmakuEntry(progressMs: 1000, content: '好耶'),
      ],
      segmentsFetched: 1,
      truncated: false,
    );

    final String xml = buildDanmakuXml(data);
    expect(xml, contains('<chatid>123</chatid>'));
    expect(xml, contains('p="1.000,1,25,16777215,'));
    expect(xml, contains('好耶</d>'));
    expect(xml, contains('a&lt;b&gt;&amp;&quot;</d>'));

    final Map<String, dynamic> json =
        jsonDecode(buildDanmakuJson(data)) as Map<String, dynamic>;
    expect(json['count'], 2);
    final List<dynamic> list = json['danmaku'] as List<dynamic>;
    expect((list.first as Map<String, dynamic>)['content'], '好耶');
    expect((list.last as Map<String, dynamic>)['progressMs'], 62000);

    final String txt = buildDanmakuTxt(data);
    expect(txt, contains('[00:01] 好耶'));
    expect(txt, contains('[01:02] a<b>&"'));

    final String ass = buildDanmakuAss(data);
    expect(ass, contains('[Script Info]'));
    expect(ass, contains('Dialogue: 0,0:00:01.00,'));
    expect(ass, contains(',好耶'));
    expect(ass, contains(',a<b>&"'));
  });
}
