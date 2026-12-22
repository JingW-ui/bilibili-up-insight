import 'dart:convert';
import 'dart:io';

import 'package:bili_benchmark/core/network/relay_client.dart';
import 'package:bili_benchmark/features/subtitle/data/audio_download_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAudioAdapter implements HttpClientAdapter {
  _FakeAudioAdapter({this.allForbidden = false});

  final bool allForbidden;
  final List<String> audioRequests = <String>[];
  final List<Map<String, dynamic>> audioOptions = <Map<String, dynamic>>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final String url = options.uri.toString();
    if (options.uri.path == '/bili/api/x/player/playurl') {
      expect(options.uri.queryParameters['bvid'], 'BV1GJ411x7h7');
      expect(options.uri.queryParameters['cid'], '137649199');
      expect(options.uri.queryParameters['fnval'], '16');
      expect(options.uri.queryParameters['qn'], '80');
      expect(options.uri.queryParameters['fourk'], '1');
      expect(options.headers['x-bili-cookie'], isNull);
      return ResponseBody.fromString(
        jsonEncode(<String, dynamic>{
          'code': 0,
          'data': <String, dynamic>{
            'dash': <String, dynamic>{
              'audio': <dynamic>[
                <String, dynamic>{
                  'id': 30216,
                  'bandwidth': 67000,
                  'codecs': 'mp4a.40.2',
                  'baseUrl': 'https://cdn.test/low.m4s',
                },
                <String, dynamic>{
                  'id': 30280,
                  'bandwidth': 203786,
                  'codecs': 'mp4a.40.2',
                  'baseUrl': 'https://cdn.test/forbidden.m4s',
                  'backupUrl': <String>['https://cdn.test/ok.m4s'],
                },
              ],
            },
          },
        }),
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        },
      );
    }

    audioRequests.add(url);
    audioOptions.add(<String, dynamic>{
      'user-agent': options.headers['User-Agent'],
      'referer': options.headers['Referer'],
      'accept-encoding': options.headers['Accept-Encoding'],
    });
    if (allForbidden || options.uri.path == '/forbidden.m4s') {
      return ResponseBody.fromString(
        '',
        403,
        statusMessage: 'Forbidden',
        headers: <String, List<String>>{
          Headers.contentLengthHeader: <String>['0'],
        },
      );
    }
    if (options.uri.path == '/ok.m4s') {
      return ResponseBody.fromBytes(
        Uint8List.fromList(List<int>.filled(2048, 7)),
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['audio/mp4'],
          Headers.contentLengthHeader: <String>['2048'],
        },
      );
    }
    return ResponseBody.fromString('', 404);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel channel = MethodChannel(
    'com.jingwui.bili_benchmark/files',
  );
  final List<MethodCall> savedCalls = <MethodCall>[];

  setUp(() {
    savedCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          savedCalls.add(call);
          return '下载/UP主解析/${(call.arguments as Map)['fileName']}';
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('经中继取 playurl，主节点 403 后自动切备用节点并用桌面头下载', () async {
    final _FakeAudioAdapter adapter = _FakeAudioAdapter();
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://relay.test'));
    dio.httpClientAdapter = adapter;

    final Directory tempDir = await Directory.systemTemp.createTemp(
      'bili_audio_test_',
    );
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    final AudioDownloadRepository repo = AudioDownloadRepository(
      RelayClient(dio: dio),
      dio: dio,
      tempDirProvider: () async => tempDir,
    );

    final List<int> totals = <int>[];
    final String path = await repo.downloadAudio(
      bvid: 'BV1GJ411x7h7',
      cid: 137649199,
      title: '木鱼水心：刘华强/测试?',
      onProgress: (int received, int total) => totals.add(total),
    );

    expect(path, '下载/UP主解析/木鱼水心：刘华强 测试_音频.m4a');
    expect(adapter.audioRequests, <String>[
      'https://cdn.test/forbidden.m4s',
      'https://cdn.test/ok.m4s',
    ]);
    for (final Map<String, dynamic> opts in adapter.audioOptions) {
      expect(opts['user-agent'], AudioDownloadRepository.desktopUserAgent);
      expect(opts['referer'], AudioDownloadRepository.cdnReferer);
      expect(opts['accept-encoding'], 'identity');
    }
    expect(totals, isNotEmpty);
    expect(savedCalls, hasLength(1));
    final Map<dynamic, dynamic> args =
        savedCalls.single.arguments as Map<dynamic, dynamic>;
    expect(args['fileName'], '木鱼水心：刘华强 测试_音频.m4a');
    expect(args['mimeType'], 'audio/mp4');
    expect(File(args['sourcePath'] as String).existsSync(), isFalse);
    expect(await tempDir.list().toList(), isEmpty);
  });

  test('ensureAudioCached 命中缓存后不重复请求 playurl 与 CDN', () async {
    final _FakeAudioAdapter adapter = _FakeAudioAdapter();
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://relay.test'));
    dio.httpClientAdapter = adapter;

    final Directory tempDir = await Directory.systemTemp.createTemp(
      'bili_audio_cache_tmp_',
    );
    final Directory cacheDir = await Directory.systemTemp.createTemp(
      'bili_audio_cache_',
    );
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
      if (await cacheDir.exists()) await cacheDir.delete(recursive: true);
    });

    final AudioDownloadRepository repo = AudioDownloadRepository(
      RelayClient(dio: dio),
      dio: dio,
      tempDirProvider: () async => tempDir,
      cacheDirProvider: () async => cacheDir,
    );

    final String first = await repo.ensureAudioCached(
      bvid: 'BV1GJ411x7h7',
      cid: 137649199,
    );
    expect(File(first).existsSync(), isTrue);
    expect(await File(first).length(), 2048);
    expect(adapter.audioRequests, <String>[
      'https://cdn.test/forbidden.m4s',
      'https://cdn.test/ok.m4s',
    ]);

    final String second = await repo.ensureAudioCached(
      bvid: 'BV1GJ411x7h7',
      cid: 137649199,
    );
    expect(second, first);
    expect(adapter.audioRequests, hasLength(2));
  });

  test('ensureAudioCached 全部节点 403 时清理半成品缓存', () async {
    final _FakeAudioAdapter adapter = _FakeAudioAdapter(allForbidden: true);
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://relay.test'));
    dio.httpClientAdapter = adapter;

    final Directory tempDir = await Directory.systemTemp.createTemp(
      'bili_audio_cache_err_tmp_',
    );
    final Directory cacheDir = await Directory.systemTemp.createTemp(
      'bili_audio_cache_err_',
    );
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
      if (await cacheDir.exists()) await cacheDir.delete(recursive: true);
    });
    final AudioDownloadRepository repo = AudioDownloadRepository(
      RelayClient(dio: dio),
      dio: dio,
      tempDirProvider: () async => tempDir,
      cacheDirProvider: () async => cacheDir,
    );

    await expectLater(
      repo.ensureAudioCached(bvid: 'BV1GJ411x7h7', cid: 137649199),
      throwsA(
        isA<RelayException>().having(
          (RelayException e) => e.message,
          'message',
          contains('403'),
        ),
      ),
    );
    expect(await cacheDir.list().toList(), isEmpty);
  });

  test('缓存音频会记录标题封面，可在本地资料中列出并删除', () async {
    final _FakeAudioAdapter adapter = _FakeAudioAdapter();
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://relay.test'));
    dio.httpClientAdapter = adapter;

    final Directory tempDir = await Directory.systemTemp.createTemp(
      'bili_audio_lib_tmp_',
    );
    final Directory cacheDir = await Directory.systemTemp.createTemp(
      'bili_audio_lib_cache_',
    );
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
      if (await cacheDir.exists()) await cacheDir.delete(recursive: true);
    });
    final AudioDownloadRepository repo = AudioDownloadRepository(
      RelayClient(dio: dio),
      dio: dio,
      tempDirProvider: () async => tempDir,
      cacheDirProvider: () async => cacheDir,
    );

    await repo.ensureAudioCached(
      bvid: 'BV1GJ411x7h7',
      cid: 137649199,
      title: '测试视频',
      owner: '测试 UP',
      cover: 'https://cdn.test/cover.jpg',
    );
    final List<CachedAudio> items = await repo.listCachedAudio();
    expect(items, hasLength(1));
    expect(items.single.title, '测试视频');
    expect(items.single.owner, '测试 UP');
    expect(items.single.cover, 'https://cdn.test/cover.jpg');
    expect(items.single.sizeBytes, 2048);
    expect(items.single.cachedAt, greaterThan(0));

    await repo.removeCachedAudio(items.single.path);
    expect(await repo.listCachedAudio(), isEmpty);
  });

  test('全部节点 403 时返回明确错误并清理临时文件', () async {
    final _FakeAudioAdapter adapter = _FakeAudioAdapter(allForbidden: true);
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://relay.test'));
    dio.httpClientAdapter = adapter;

    final Directory tempDir = await Directory.systemTemp.createTemp(
      'bili_audio_403_',
    );
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });
    final AudioDownloadRepository repo = AudioDownloadRepository(
      RelayClient(dio: dio),
      dio: dio,
      tempDirProvider: () async => tempDir,
    );

    await expectLater(
      repo.downloadAudio(bvid: 'BV1GJ411x7h7', cid: 137649199, title: '测试'),
      throwsA(
        isA<RelayException>().having(
          (RelayException e) => e.message,
          'message',
          contains('403'),
        ),
      ),
    );
    expect(savedCalls, isEmpty);
    expect(await tempDir.list().toList(), isEmpty);
  });
}
