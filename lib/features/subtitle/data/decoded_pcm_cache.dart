import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../domain/local_asr_progress.dart';

typedef PcmDecoderCallback = Future<int?> Function(
  String inputPath,
  String outputPath,
  int sampleRate,
);

class DecodedPcm {
  const DecodedPcm({
    required this.path,
    required this.sampleCount,
    required this.fromCache,
  });

  final String path;
  final int sampleCount;
  final bool fromCache;
}

/// 解码后的 16k 单声道 PCM 缓存。
///
/// 音频下载后可被 SenseVoice、系统 ASR 或失败重试多次复用，避免重复解码；
/// 按音频文件大小/修改时间与采样率校验缓存，最多保留 4 份、总量不超过约 400 MB。
class DecodedPcmCache {
  DecodedPcmCache({
    MethodChannel? channel,
    Future<Directory> Function()? tempDirProvider,
    this.decoder,
    this.maxFiles = 4,
    this.maxTotalBytes = 400 * 1024 * 1024,
  }) : _channel =
           channel ?? const MethodChannel('com.jingwui.bili_benchmark/files'),
       _tempDirProvider = tempDirProvider ?? getTemporaryDirectory;

  final MethodChannel _channel;
  final Future<Directory> Function() _tempDirProvider;
  final PcmDecoderCallback? decoder;
  final int maxFiles;
  final int maxTotalBytes;

  Future<DecodedPcm> obtain({
    required String key,
    required String audioPath,
    int sampleRate = 16000,
  }) async {
    final File audioFile = File(audioPath);
    if (!await audioFile.exists()) {
      throw const LocalAsrException('音频缓存不存在，请重新下载音频');
    }
    final FileStat stat = await audioFile.stat();
    final Directory temp = await _tempDirProvider();
    final Directory dir = Directory('${temp.path}/pcm_cache');
    if (!await dir.exists()) await dir.create(recursive: true);

    final String safeKey = key.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final File pcmFile = File('${dir.path}/$safeKey.pcm');
    final File stampFile = File('${dir.path}/$safeKey.stamp');
    final String prefix =
        '${stat.size}|${stat.modified.millisecondsSinceEpoch}|$sampleRate|';

    if (await pcmFile.exists() && await stampFile.exists()) {
      try {
        final String stamp = (await stampFile.readAsString()).trim();
        final int pcmBytes = await pcmFile.length();
        if (stamp.startsWith(prefix)) {
          final int? expectedBytes = int.tryParse(
            stamp.substring(prefix.length),
          );
          if (expectedBytes != null &&
              expectedBytes > 0 &&
              expectedBytes % 2 == 0 &&
              pcmBytes == expectedBytes) {
            try {
              await pcmFile.setLastModified(DateTime.now());
            } catch (_) {}
            return DecodedPcm(
              path: pcmFile.path,
              sampleCount: pcmBytes ~/ 2,
              fromCache: true,
            );
          }
        }
      } catch (_) {
        // 缓存标记损坏时重新解码。
      }
    }

    try {
      if (await stampFile.exists()) await stampFile.delete();
    } catch (_) {}

    int? decodedSamples;
    try {
      final PcmDecoderCallback? customDecoder = decoder;
      if (customDecoder != null) {
        decodedSamples = await customDecoder(
          audioPath,
          pcmFile.path,
          sampleRate,
        );
      } else {
        decodedSamples = await _channel.invokeMethod<int>(
          'decodeAudioToPcm',
          <String, dynamic>{
            'inputPath': audioPath,
            'outputPath': pcmFile.path,
            'sampleRate': sampleRate,
          },
        );
      }
    } on MissingPluginException {
      throw const LocalAsrException('当前设备不支持本地音频解码，请更新 App');
    } on PlatformException catch (e) {
      throw LocalAsrException('音频解码失败：${e.message ?? e.code}');
    }
    if (decodedSamples == null || decodedSamples <= 0) {
      try {
        if (await pcmFile.exists()) await pcmFile.delete();
      } catch (_) {}
      throw const LocalAsrException('音频解码结果为空，请重试');
    }
    if (!await pcmFile.exists()) {
      throw const LocalAsrException('音频解码结果为空，请重试');
    }
    final int pcmBytes = await pcmFile.length();
    final int actualSamples = pcmBytes ~/ 2;
    if (pcmBytes <= 0 || pcmBytes.isOdd || actualSamples <= 0) {
      throw const LocalAsrException('音频解码结果损坏，请重试');
    }
    await stampFile.writeAsString('$prefix$pcmBytes', flush: true);
    await _trim(dir);
    return DecodedPcm(
      path: pcmFile.path,
      sampleCount: actualSamples,
      fromCache: false,
    );
  }

  Future<void> _trim(Directory dir) async {
    try {
      final List<File> pcmFiles = <File>[];
      await for (final FileSystemEntity entity in dir.list()) {
        if (entity is File && entity.path.endsWith('.pcm')) {
          pcmFiles.add(entity);
        }
      }
      final List<({File file, int modified, int size})> entries =
          <({File file, int modified, int size})>[];
      for (final File file in pcmFiles) {
        try {
          final FileStat stat = await file.stat();
          entries.add((
            file: file,
            modified: stat.modified.millisecondsSinceEpoch,
            size: stat.size,
          ));
        } catch (_) {}
      }
      entries.sort(
        (
          ({int modified, int size, File file}) a,
          ({int modified, int size, File file}) b,
        ) => b.modified.compareTo(a.modified),
      );
      int kept = 0;
      int totalBytes = 0;
      for (final entry in entries) {
        final bool canKeep =
            kept == 0 ||
            (kept < maxFiles && totalBytes + entry.size <= maxTotalBytes);
        if (canKeep) {
          kept++;
          totalBytes += entry.size;
          continue;
        }
        try {
          if (await entry.file.exists()) await entry.file.delete();
          final File stamp = File(
            '${entry.file.path.substring(0, entry.file.path.length - 4)}.stamp',
          );
          if (await stamp.exists()) await stamp.delete();
        } catch (_) {}
      }
    } catch (_) {
      // 清理旧缓存失败不影响本次转写。
    }
  }
}
