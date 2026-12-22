import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/network/relay_client.dart';
import '../../benchmark/domain/subtitle_analysis.dart';
import '../domain/local_asr_cues.dart';
import '../domain/local_asr_progress.dart';
import '../domain/subtitle_document.dart';
import 'audio_download_repository.dart';
import 'local_asr_model_repository.dart';
import 'local_asr_worker.dart';

/// 本地转字幕：下载音频到缓存 → Android MediaCodec 解码为 16k 单声道 PCM →
/// 独立 isolate 内 VAD 分段 + SenseVoice 识别 → 生成可缓存的字幕文档。
class LocalAsrRepository {
  LocalAsrRepository({
    required AudioDownloadRepository audioRepository,
    required LocalAsrModelRepository modelRepository,
    MethodChannel? channel,
    Future<Directory> Function()? tempDirProvider,
  }) : _audioRepository = audioRepository,
       _modelRepository = modelRepository,
       _channel =
           channel ?? const MethodChannel('com.jingwui.bili_benchmark/files'),
       _tempDirProvider = tempDirProvider ?? getTemporaryDirectory;

  final AudioDownloadRepository _audioRepository;
  final LocalAsrModelRepository _modelRepository;
  final MethodChannel _channel;
  final Future<Directory> Function() _tempDirProvider;

  Future<SubtitleDocument> transcribe({
    required SubtitleSource source,
    required void Function(LocalAsrProgress progress) onProgress,
  }) async {
    final LocalAsrPaths paths = await _modelRepository.preparePaths();
    if (!await _modelRepository.isModelReady()) {
      throw const LocalAsrException('本地语音模型尚未下载');
    }

    String? audioPath;
    String? pcmPath;
    try {
      onProgress(const LocalAsrProgress(stage: LocalAsrStage.preparingAudio));
      try {
        audioPath = await _audioRepository.ensureAudioCached(
          bvid: source.bvid,
          cid: source.cid,
          title: source.title,
          owner: source.owner,
          cover: source.cover,
          onProgress: (int received, int total) {
            onProgress(
              LocalAsrProgress(
                stage: LocalAsrStage.preparingAudio,
                fraction: total > 0
                    ? (received / total).clamp(0.0, 1.0).toDouble()
                    : null,
                detail: total > 0
                    ? '${_formatBytes(received)} / ${_formatBytes(total)}'
                    : _formatBytes(received),
              ),
            );
          },
        );
      } on RelayException catch (e) {
        throw LocalAsrException(e.message);
      }

      onProgress(const LocalAsrProgress(stage: LocalAsrStage.decoding));
      final Directory tempDir = await _tempDirProvider();
      if (!await tempDir.exists()) await tempDir.create(recursive: true);
      pcmPath =
          '${tempDir.path}/bili_local_asr_${DateTime.now().microsecondsSinceEpoch}.pcm';
      int? sampleCount;
      try {
        sampleCount = await _channel.invokeMethod<int>(
          'decodeAudioToPcm',
          <String, dynamic>{
            'inputPath': audioPath,
            'outputPath': pcmPath,
            'sampleRate': localAsrSampleRate,
          },
        );
      } on MissingPluginException {
        throw const LocalAsrException('当前设备不支持本地音频解码，请更新 App');
      } on PlatformException catch (e) {
        throw LocalAsrException('音频解码失败：${e.message ?? e.code}');
      }
      if (sampleCount == null || sampleCount <= 0) {
        throw const LocalAsrException('音频解码结果为空，请重试');
      }

      final int threads = math.min(4, math.max(1, Platform.numberOfProcessors));
      final List<SubtitleCue> cues = await _runAsrIsolate(
        paths: paths,
        pcmPath: pcmPath,
        totalSamples: sampleCount,
        numThreads: threads,
        onProgress: onProgress,
      );
      final SubtitleTrackOption track = const SubtitleTrackOption(
        lan: localAsrTrackLan,
        lanDoc: localAsrTrackName,
        isAi: true,
        subtitleUrl: '',
      );
      final int duration = source.duration > 0
          ? source.duration
          : (sampleCount / localAsrSampleRate).round();
      return SubtitleDocument(
        bvid: source.bvid,
        title: source.title,
        owner: source.owner,
        cover: source.cover,
        duration: duration,
        track: track,
        cues: cues,
      );
    } finally {
      // 音频保留在应用私有缓存中，后续转写/试听可直接复用；这里只清理 PCM。
      if (pcmPath != null) {
        try {
          final File f = File(pcmPath);
          if (await f.exists()) await f.delete();
        } catch (_) {
          // 清理临时 PCM 失败不影响识别结果。
        }
      }
    }
  }

  Future<List<SubtitleCue>> _runAsrIsolate({
    required LocalAsrPaths paths,
    required String pcmPath,
    required int totalSamples,
    required int numThreads,
    required void Function(LocalAsrProgress progress) onProgress,
  }) async {
    final ReceivePort receivePort = ReceivePort();
    final ReceivePort errorPort = ReceivePort();
    final Completer<List<SubtitleCue>> completer =
        Completer<List<SubtitleCue>>();
    final StreamSubscription<dynamic> errorSub = errorPort.listen((
      dynamic msg,
    ) {
      if (completer.isCompleted) return;
      String detail = '$msg';
      if (msg is List && msg.isNotEmpty) detail = '${msg.first}';
      completer.completeError(LocalAsrException('本地识别异常：$detail'));
    });
    final StreamSubscription<dynamic> sub = receivePort.listen((dynamic msg) {
      if (msg is! Map) return;
      final String type = '${msg['type'] ?? ''}';
      if (type == 'progress') {
        final int sample = (msg['sample'] as num?)?.toInt() ?? 0;
        final int total = (msg['total'] as num?)?.toInt() ?? totalSamples;
        final double fraction = total > 0
            ? (sample / total).clamp(0.0, 1.0).toDouble()
            : 0;
        final int segments = (msg['segments'] as num?)?.toInt() ?? 0;
        onProgress(
          LocalAsrProgress(
            stage: LocalAsrStage.recognizing,
            fraction: fraction,
            detail:
                '${_formatClock(sample / localAsrSampleRate)} / '
                '${_formatClock(total / localAsrSampleRate)}'
                '${segments > 0 ? ' · 已识别 $segments 段' : ''}',
          ),
        );
      } else if (type == 'done') {
        final List<dynamic> rawCues =
            (msg['cues'] as List<dynamic>?) ?? const <dynamic>[];
        final List<SubtitleCue> cues = rawCues
            .whereType<Map>()
            .map(
              (Map e) => SubtitleCue(
                from: (e['from'] as num?)?.toDouble() ?? 0,
                to: (e['to'] as num?)?.toDouble() ?? 0,
                content: '${e['content'] ?? ''}',
              ),
            )
            .where((SubtitleCue c) => c.content.trim().isNotEmpty)
            .toList(growable: false);
        if (!completer.isCompleted) completer.complete(cues);
      } else if (type == 'error') {
        if (!completer.isCompleted) {
          completer.completeError(
            LocalAsrException('${msg['message'] ?? '本地识别失败'}'),
          );
        }
      }
    });

    Isolate? isolate;
    try {
      isolate = await Isolate.spawn<Map<String, Object?>>(
        localAsrWorkerEntry,
        <String, Object?>{
          'sendPort': receivePort.sendPort,
          'pcmPath': pcmPath,
          'modelPath': paths.modelPath,
          'tokensPath': paths.tokensPath,
          'vadPath': paths.vadPath,
          'totalSamples': totalSamples,
          'numThreads': numThreads,
        },
        onError: errorPort.sendPort,
        errorsAreFatal: true,
      );
      final List<SubtitleCue> cues = await completer.future;
      if (cues.isEmpty) {
        throw const LocalAsrException('没有识别到人声内容');
      }
      return cues;
    } finally {
      await sub.cancel();
      await errorSub.cancel();
      receivePort.close();
      errorPort.close();
      isolate?.kill(priority: Isolate.immediate);
    }
  }
}

String _formatBytes(int bytes) {
  final double mb = bytes / (1024 * 1024);
  return '${mb.toStringAsFixed(1)} MB';
}

String _formatClock(double seconds) {
  final int total = seconds.isFinite ? seconds.round().clamp(0, 864000) : 0;
  final int m = total ~/ 60;
  final int s = total % 60;
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

final localAsrModelRepositoryProvider = Provider<LocalAsrModelRepository>(
  (Ref ref) => LocalAsrModelRepository(),
);

final localAsrRepositoryProvider = Provider<LocalAsrRepository>(
  (Ref ref) => LocalAsrRepository(
    audioRepository: ref.watch(audioDownloadRepositoryProvider),
    modelRepository: ref.watch(localAsrModelRepositoryProvider),
  ),
);
