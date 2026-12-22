import 'dart:convert';
import 'dart:typed_data';

import 'package:bili_benchmark/core/network/relay_client.dart';
import 'package:bili_benchmark/features/subtitle/data/ai_summary_repository.dart';
import 'package:bili_benchmark/features/subtitle/domain/ai_summary.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SummaryAdapter implements HttpClientAdapter {
  _SummaryAdapter({this.status = 200, this.body});

  final int status;
  final Map<String, dynamic>? body;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode(
        body ??
            <String, dynamic>{
              'code': 0,
              'data': <String, dynamic>{
                'tldr': '视频介绍了沙漠设施农业中的水稻种植尝试。',
                'points': <String>['垂直立体栽培缩短生长周期', '试点产量达到 1051.5kg'],
                'chapters': <Map<String, dynamic>>[
                  <String, dynamic>{'time': '00:12', 'title': '沙漠种水稻'},
                ],
                'keywords': <String>['水稻', '沙漠农业'],
              },
            },
      ),
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

AiSummary _summary() => AiSummary(
  tldr: '视频介绍了沙漠设施农业中的水稻种植尝试。',
  points: const <String>['垂直立体栽培缩短生长周期', '试点产量达到 1051.5kg'],
  chapters: const <AiSummaryChapter>[
    AiSummaryChapter(time: '00:12', title: '沙漠种水稻'),
  ],
  keywords: const <String>['水稻', '沙漠农业'],
  createdAt: DateTime.fromMillisecondsSinceEpoch(1766400000000),
);

Dio _dio(_SummaryAdapter adapter) {
  final Dio dio = Dio(BaseOptions(baseUrl: 'https://relay.test'));
  dio.httpClientAdapter = adapter;
  return dio;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('AI 总结可按视频与字幕轨在本机保存、读取与删除', () async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final AiSummaryRepository repo = AiSummaryRepository(prefs);
    final AiSummary summary = _summary();

    await repo.save('BV1GJ411x7h7', 'zh-CN', summary);
    await repo.save('BV1GJ411x7h7', 'ai-zh', summary);

    final AiSummary? loaded = repo.load('BV1GJ411x7h7', 'zh-CN');
    expect(loaded, isNotNull);
    expect(loaded!.tldr, summary.tldr);
    expect(loaded.points, summary.points);
    expect(loaded.chapters.single.time, '00:12');
    expect(loaded.chapters.single.title, '沙漠种水稻');
    expect(loaded.keywords, summary.keywords);
    expect(repo.load('BV1GJ411x7h7', 'en-US'), isNull);

    await repo.remove('BV1GJ411x7h7', 'zh-CN');
    expect(repo.load('BV1GJ411x7h7', 'zh-CN'), isNull);
    expect(repo.load('BV1GJ411x7h7', 'ai-zh'), isNotNull);
  });

  test('本地总结缓存损坏时忽略且不影响后续保存', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'bili_ai_summary_cache_v1': 'not-json',
    });
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final AiSummaryRepository repo = AiSummaryRepository(prefs);
    expect(repo.load('BV1GJ411x7h7', 'zh-CN'), isNull);

    await repo.save('BV1GJ411x7h7', 'zh-CN', _summary());
    expect(repo.load('BV1GJ411x7h7', 'zh-CN')?.tldr, _summary().tldr);
  });

  test('AI 返回内容解析会过滤空字段与无效章节', () {
    final AiSummary? summary = AiSummary.fromApi(<String, dynamic>{
      'tldr': ' 一句话 ',
      'points': <dynamic>[' 要点一 ', '', 42],
      'chapters': <dynamic>[
        <String, dynamic>{'time': '00:10', 'title': ' 开场 '},
        <String, dynamic>{'time': '', 'title': ''},
        'bad',
      ],
      'keywords': <dynamic>[' 关键词 '],
    });
    expect(summary, isNotNull);
    expect(summary!.tldr, '一句话');
    expect(summary.points, <String>['要点一', '42']);
    expect(summary.chapters.length, 1);
    expect(summary.chapters.single.title, '开场');
    expect(summary.keywords, <String>['关键词']);
    expect(AiSummary.fromApi(<String, dynamic>{'tldr': ''}), isNull);
  });

  test('formatAiSummaryText 输出可复制的完整排版', () {
    final String text = formatAiSummaryText(_summary(), title: '测试视频');
    expect(text, contains('测试视频'));
    expect(text, contains('一句话总结'));
    expect(text, contains('1. 垂直立体栽培缩短生长周期'));
    expect(text, contains('00:12 沙漠种水稻'));
    expect(text, contains('关键词：水稻、沙漠农业'));
  });

  test('postAiSummary 携带登录 Cookie 和参数并解析成功响应', () async {
    final _SummaryAdapter adapter = _SummaryAdapter();
    final RelayClient client = RelayClient(
      dio: _dio(adapter),
      cookieHeader: 'SESSDATA=abc',
    );
    final Map<String, dynamic> data = await client.postAiSummary(
      bvid: 'BV1GJ411x7h7',
      cid: 137649199,
      lan: 'zh-CN',
    );
    expect(data['tldr'], contains('沙漠'));
    expect(adapter.requests.length, 1);
    final RequestOptions req = adapter.requests.single;
    expect(req.method, 'POST');
    expect(req.uri.path, '/ai/summary');
    expect(req.headers['x-bili-cookie'], 'SESSDATA=abc');
    expect(req.data, <String, dynamic>{
      'bvid': 'BV1GJ411x7h7',
      'cid': 137649199,
      'lan': 'zh-CN',
    });
  });

  test('postAiSummary 会把服务端限流文案原样抛出', () async {
    final _SummaryAdapter adapter = _SummaryAdapter(
      status: 429,
      body: <String, dynamic>{'code': -1, 'message': '今日 AI 总结额度已用完，请明天再试'},
    );
    final RelayClient client = RelayClient(
      dio: _dio(adapter),
      cookieHeader: 'SESSDATA=abc',
    );
    await expectLater(
      client.postAiSummary(bvid: 'BV1GJ411x7h7', cid: 137649199, lan: 'zh-CN'),
      throwsA(
        isA<RelayException>()
            .having((RelayException e) => e.code, 'code', 429)
            .having(
              (RelayException e) => e.message,
              'message',
              '今日 AI 总结额度已用完，请明天再试',
            ),
      ),
    );
  });
}
