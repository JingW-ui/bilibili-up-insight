import 'dart:io';

import 'package:bili_benchmark/features/subtitle/data/decoded_pcm_cache.dart';
import 'package:bili_benchmark/features/subtitle/domain/local_asr_progress.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  late Directory tempDir;
  late File audioFile;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('pcm_cache_test_');
    tempDir = Directory('${root.path}/tmp');
    await tempDir.create(recursive: true);
    audioFile = File('${root.path}/audio.m4a');
    await audioFile.writeAsBytes(List<int>.filled(128, 7));
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  Future<int> writePcm(String path, int sampleCount) async {
    final List<int> bytes = List<int>.filled(sampleCount * 2, 0);
    await File(path).writeAsBytes(bytes, flush: true);
    return sampleCount;
  }

  test('首次解码后写入缓存，再次调用直接复用 PCM', () async {
    int decodeCalls = 0;
    final DecodedPcmCache cache = DecodedPcmCache(
      tempDirProvider: () async => tempDir,
      decoder: (String inputPath, String outputPath, int sampleRate) async {
        decodeCalls++;
        return writePcm(outputPath, 32000);
      },
    );

    final DecodedPcm first = await cache.obtain(
      key: 'BV1_test_1001',
      audioPath: audioFile.path,
    );
    expect(first.fromCache, isFalse);
    expect(first.sampleCount, 32000);
    expect(await File(first.path).exists(), isTrue);
    expect(decodeCalls, 1);

    final DecodedPcm second = await cache.obtain(
      key: 'BV1_test_1001',
      audioPath: audioFile.path,
    );
    expect(second.fromCache, isTrue);
    expect(second.path, first.path);
    expect(second.sampleCount, 32000);
    expect(decodeCalls, 1);
  });

  test('音频更新或采样率变化后重新解码', () async {
    int decodeCalls = 0;
    final DecodedPcmCache cache = DecodedPcmCache(
      tempDirProvider: () async => tempDir,
      decoder: (String inputPath, String outputPath, int sampleRate) async {
        decodeCalls++;
        return writePcm(outputPath, sampleRate == 16000 ? 16000 : 8000);
      },
    );

    final DecodedPcm first = await cache.obtain(
      key: 'BV1_test_1002',
      audioPath: audioFile.path,
    );
    expect(first.fromCache, isFalse);
    expect(decodeCalls, 1);

    final DecodedPcm otherRate = await cache.obtain(
      key: 'BV1_test_1002',
      audioPath: audioFile.path,
      sampleRate: 8000,
    );
    expect(otherRate.fromCache, isFalse);
    expect(otherRate.sampleCount, 8000);
    expect(decodeCalls, 2);

    await audioFile.writeAsBytes(List<int>.filled(256, 9));
    final DecodedPcm afterModify = await cache.obtain(
      key: 'BV1_test_1002',
      audioPath: audioFile.path,
      sampleRate: 8000,
    );
    expect(afterModify.fromCache, isFalse);
    expect(decodeCalls, 3);
  });

  test('缓存损坏或音频缺失时给出明确错误', () async {
    final DecodedPcmCache cache = DecodedPcmCache(
      tempDirProvider: () async => tempDir,
      decoder: (String inputPath, String outputPath, int sampleRate) async {
        return writePcm(outputPath, 1000);
      },
    );

    await expectLater(
      cache.obtain(key: 'missing', audioPath: '${root.path}/none.m4a'),
      throwsA(
        isA<LocalAsrException>().having(
          (LocalAsrException e) => e.message,
          'message',
          contains('音频缓存不存在'),
        ),
      ),
    );

    final DecodedPcm first = await cache.obtain(
      key: 'BV1_test_1003',
      audioPath: audioFile.path,
    );
    await File(first.path).writeAsBytes(List<int>.filled(20, 1));
    int decodeCalls = 0;
    final DecodedPcmCache rebuildCache = DecodedPcmCache(
      tempDirProvider: () async => tempDir,
      decoder: (String inputPath, String outputPath, int sampleRate) async {
        decodeCalls++;
        return writePcm(outputPath, 2000);
      },
    );
    final DecodedPcm repaired = await rebuildCache.obtain(
      key: 'BV1_test_1003',
      audioPath: audioFile.path,
    );
    expect(repaired.fromCache, isFalse);
    expect(repaired.sampleCount, 2000);
    expect(decodeCalls, 1);
  });

  test('只保留最近使用的缓存文件，避免占满存储', () async {
    final DecodedPcmCache cache = DecodedPcmCache(
      tempDirProvider: () async => tempDir,
      maxFiles: 2,
      decoder: (String inputPath, String outputPath, int sampleRate) async {
        return writePcm(outputPath, 4000);
      },
    );

    final DecodedPcm a = await cache.obtain(
      key: 'a',
      audioPath: audioFile.path,
    );
    await File(a.path)
        .setLastModified(DateTime.now().subtract(const Duration(minutes: 30)));
    final DecodedPcm b = await cache.obtain(
      key: 'b',
      audioPath: audioFile.path,
    );
    await File(b.path)
        .setLastModified(DateTime.now().subtract(const Duration(minutes: 20)));
    final DecodedPcm c = await cache.obtain(
      key: 'c',
      audioPath: audioFile.path,
    );

    expect(await File(a.path).exists(), isFalse);
    expect(await File(b.path).exists(), isTrue);
    expect(await File(c.path).exists(), isTrue);
  });
}
