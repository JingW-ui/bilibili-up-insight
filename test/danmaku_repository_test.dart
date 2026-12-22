import 'dart:convert';
import 'dart:typed_data';

import 'package:bili_benchmark/core/network/relay_client.dart';
import 'package:bili_benchmark/features/danmaku/data/danmaku_repository.dart';
import 'package:dio/dio.dart';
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

List<int> _lenField(int field, List<int> bytes) => <int>[
  ..._varint((field << 3) | 2),
  ..._varint(bytes.length),
  ...bytes,
];

List<int> _varintField(int field, int value) => <int>[
  ..._varint(field << 3),
  ..._varint(value),
];

Uint8List _segment(List<String> contents) {
  final List<int> bytes = <int>[];
  for (int i = 0; i < contents.length; i++) {
    final List<int> elem = <int>[
      ..._varintField(2, (i + 1) * 1000),
      ..._lenField(7, utf8.encode(contents[i])),
    ];
    bytes.addAll(_lenField(1, elem));
  }
  return Uint8List.fromList(bytes);
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter({
    required this.segments,
    this.failSegments = const <int>{},
    this.duration = 720,
  });

  final Map<int, Uint8List> segments;
  final int duration;
  final Set<int> failSegments;
  final Map<int, int> calls = <int, int>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path.contains('x/web-interface/view')) {
      return ResponseBody.fromString(
        jsonEncode(<String, dynamic>{
          'code': 0,
          'data': <String, dynamic>{
            'cid': 42,
            'title': '测试视频',
            'duration': duration,
            'pic': '',
            'owner': <String, dynamic>{'name': '测试UP'},
            'stat': <String, dynamic>{'view': 100, 'danmaku': 10},
          },
        }),
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        },
      );
    }
    if (options.path.contains('x/v2/dm/web/seg.so')) {
      final int seg = (options.queryParameters['segment_index'] as num).toInt();
      calls[seg] = (calls[seg] ?? 0) + 1;
      if (failSegments.contains(seg) && calls[seg] == 1) {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionTimeout,
        );
      }
      return ResponseBody.fromBytes(segments[seg] ?? Uint8List(0), 200);
    }
    return ResponseBody.fromBytes(Uint8List(0), 404);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('按分段回报进度，单段偶发失败会自动重试并继续', () async {
    final _FakeAdapter adapter = _FakeAdapter(
      segments: <int, Uint8List>{
        1: _segment(<String>['一']),
        2: _segment(<String>['二', '三']),
      },
      failSegments: <int>{2},
    );
    final RelayClient client = RelayClient(
      dio: Dio()..httpClientAdapter = adapter,
    );
    final DanmakuRepository repo = DanmakuRepository(client);
    final List<String> progress = <String>[];
    final data = await repo.fetch(
      'BV1test',
      onProgress: (int done, int total, int entries) {
        progress.add('$done/$total/$entries');
      },
    );
    expect(adapter.calls[1], 1);
    expect(adapter.calls[2], 2);
    expect(data.entries.length, 3);
    expect(data.segmentsFetched, 2);
    expect(data.truncated, isFalse);
    expect(progress, <String>['0/2/0', '1/2/1', '2/2/3']);
  });

  test('中间分段持续失败时不中断后续分段，并标记为部分取样', () async {
    final _FakeAdapter adapter = _FakeAdapter(
      duration: 1080,
      segments: <int, Uint8List>{
        1: _segment(<String>['一']),
        3: _segment(<String>['三']),
      },
    );
    // 模拟第 2 段每次都失败。
    final _AlwaysFailSegment adapter2 = _AlwaysFailSegment(adapter);
    final RelayClient client = RelayClient(
      dio: Dio()..httpClientAdapter = adapter2,
    );
    final DanmakuRepository repo = DanmakuRepository(client);
    final List<String> progress = <String>[];
    final data = await repo.fetch(
      'BV1test',
      onProgress: (int done, int total, int entries) {
        progress.add('$done/$total/$entries');
      },
    );
    expect(adapter2.failCalls[2], 3);
    expect(data.entries.map((e) => e.content), <String>['一', '三']);
    expect(data.segmentsFetched, 2);
    expect(data.truncated, isTrue);
    expect(progress, <String>['0/3/0', '1/3/1', '2/3/1', '3/3/2']);
  });
}

class _AlwaysFailSegment implements HttpClientAdapter {
  _AlwaysFailSegment(this.inner);

  final _FakeAdapter inner;
  final Map<int, int> failCalls = <int, int>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path.contains('x/v2/dm/web/seg.so')) {
      final int seg = (options.queryParameters['segment_index'] as num).toInt();
      if (seg == 2) {
        failCalls[seg] = (failCalls[seg] ?? 0) + 1;
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionTimeout,
        );
      }
    }
    return inner.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}
