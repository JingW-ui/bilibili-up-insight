import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/network/relay_client.dart';
import '../../benchmark/domain/subtitle_analysis.dart';
import '../domain/asr_parallelism.dart';
import '../domain/local_asr_cues.dart';
import '../domain/local_asr_progress.dart';
import '../domain/subtitle_document.dart';
import 'audio_download_repository.dart';
import 'decoded_pcm_cache.dart';
import 'local_asr_model_repository.dart';
import 'local_asr_parallel_engine.dart';
import 'local_asr_worker.dart';

/// 本地转字幕：下载音频到缓存 → 复用解码后的 16k 单声道 PCM →
/// VAD 预分段 + 多线程 SenseVoice 并行识别 → 生成可缓存的字幕文档。
class LocalAsrRepository {
  LocalAsrRepository({
    required AudioDownloadRepository audioRepository,
    required LocalAsrModelRepository modelRepository,
    MethodChannel? channel,
    Future<Directory> Function()? tempDirProvider,
    DecodedPcmCache? pcmCache,
    this.parallelismProvider,
  }) : _audioRepository = audioRepository,
       _modelRepository = modelRepository,
       _channel =
           channel ?? const MethodChannel('com.jingwui.bili_benchmark/files'),
       _pcmCache =
           pcmCache ??
           DecodedPcmCache(
             channel: channel,
             tempDirProvider: tempDirProvider ?? getTemporaryDirectory,
           );

  final AudioDownloadRepository _audioRepository;
  final LocalAsrModelRepository _modelRepository;
  final MethodChannel _channel;
  final DecodedPcmCache _pcmCache;
  final Future<AsrParallelism> Function()? parallelismProvider;

  Future<SubtitleDocument> transcribe({
    required SubtitleSource source,
    required void Function(LocalAsrProgress progress) onProgress,
  }) async {
    final LocalAsrPaths paths = await _modelRepository.preparePaths();
    if (!await _modelRepository.isModelReady()) {
      throw const LocalAsrException('本地语音模型尚未下载');
    }

    onProgress(const LocalAsrProgress(stage: LocalAsrStage.preparingAudio));
    String audioPath;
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

    onProgress(
      const LocalAsrProgress(stage: LocalAsrStage.decoding, detail: '正在解码音频…'),
    );
    final DecodedPcm pcm = await _pcmCache.obtain(
      key: '${source.bvid}_${source.cid}',
      audioPath: audioPath,
      sampleRate: localAsrSampleRate,
    );
    onProgress(
      LocalAsrProgress(
        stage: LocalAsrStage.decoding,
        fraction: 1,
        detail: pcm.fromCache
            ? '已复用解码缓存 · ${_formatClock(pcm.sampleCount / localAsrSampleRate)}'
            : '解码完成 · ${_formatClock(pcm.sampleCount / localAsrSampleRate)}',
      ),
    );

    final AsrParallelism plan =
        await (parallelismProvider ?? _readParallelism)();
    final List<SubtitleCue> cues = await LocalAsrParallelEngine.transcribe(
      paths: paths,
      pcmPath: pcm.path,
      totalSamples: pcm.sampleCount,
      parallelism: plan,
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
        : (pcm.sampleCount / localAsrSampleRate).round();
    return SubtitleDocument(
      bvid: source.bvid,
      title: source.title,
      owner: source.owner,
      cover: source.cover,
      duration: duration,
      track: track,
      cues: cues,
    );
  }

  Future<AsrParallelism> _readParallelism() async {
    int cores = Platform.numberOfProcessors;
    int totalRamMb = 0;
    bool lowRam = false;
    try {
      final Map<dynamic, dynamic>? profile = await _channel
          .invokeMapMethod<dynamic, dynamic>('getAsrProfile');
      if (profile != null) {
        cores = (profile['cores'] as num?)?.toInt() ?? cores;
        totalRamMb = (profile['totalRamMb'] as num?)?.toInt() ?? 0;
        lowRam = profile['lowRam'] == true;
      }
    } on MissingPluginException {
      // 旧版本原生端没有该接口时按 CPU 核心数保守选择。
    } on PlatformException {
      // 读取设备规格失败不影响识别。
    } catch (_) {}
    return chooseAsrParallelism(
      cores: cores,
      totalRamMb: totalRamMb,
      lowRam: lowRam,
    );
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
