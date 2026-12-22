import 'dart:async';
import 'dart:io';
import 'dart:isolate';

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
import 'local_asr_repository.dart' show localAsrModelRepositoryProvider;
import 'local_asr_worker.dart';

/// 系统 ASR 设备诊断信息，用于设置页展示 Android 版本与不可用原因。
class SystemAsrDiagnostics {
  const SystemAsrDiagnostics({
    required this.isAndroid,
    required this.sdkInt,
    required this.androidVersion,
    required this.android13Plus,
    required this.onDeviceAvailable,
    required this.serviceAvailable,
  });

  const SystemAsrDiagnostics.unsupportedPlatform()
    : isAndroid = false,
      sdkInt = 0,
      androidVersion = '',
      android13Plus = false,
      onDeviceAvailable = false,
      serviceAvailable = false;

  final bool isAndroid;
  final int sdkInt;
  final String androidVersion;
  final bool android13Plus;
  final bool onDeviceAvailable;
  final bool serviceAvailable;

  bool get available =>
      isAndroid && android13Plus && (onDeviceAvailable || serviceAvailable);

  String get androidLabel {
    if (!isAndroid) return '非 Android 设备';
    final String version = androidVersion.trim();
    if (version.isEmpty) {
      return sdkInt > 0 ? 'API $sdkInt' : '未知';
    }
    return sdkInt > 0 ? 'Android $version（API $sdkInt）' : 'Android $version';
  }

  String get availabilityLabel {
    if (!isAndroid) return '仅支持 Android';
    if (!android13Plus) return '不可用：需要 Android 13 及以上';
    if (onDeviceAvailable) return '可用 · 设备端离线识别';
    if (serviceAvailable) return '可用 · 系统语音服务（可能依赖语言包或网络）';
    return '不可用：未检测到系统语音识别服务';
  }

  String get unavailableReason {
    if (!isAndroid) return '系统语音识别仅支持 Android 设备。';
    if (!android13Plus) {
      return '当前为 $androidLabel，系统语音识别需要 Android 13（API 33）及以上。';
    }
    if (!onDeviceAvailable && !serviceAvailable) {
      return '当前为 $androidLabel，但没有检测到可用的系统语音识别服务。部分国内 ROM 未内置或未启用系统语音服务，无法使用实验性的系统 ASR；可尝试在系统设置中启用语音服务/离线语言包后重新检测。';
    }
    return '';
  }
}

/// 系统语音识别（实验轨）：Android 13+ 的 `SpeechRecognizer`。
///
/// 复用本地转字幕的音频下载、MediaCodec 解码与 Silero VAD；区别只是把每个
/// VAD 人声段通过原生管道喂给手机自带的语音识别服务，结果保存为独立字幕轨，
/// 便于和 SenseVoice 同片对比。
class SystemAsrRepository {
  SystemAsrRepository({
    required AudioDownloadRepository audioRepository,
    required LocalAsrModelRepository modelRepository,
    MethodChannel? channel,
    Future<Directory> Function()? tempDirProvider,
  }) : _audioRepository = audioRepository,
       _modelRepository = modelRepository,
       _channel = channel ?? const MethodChannel(channelName),
       _tempDirProvider = tempDirProvider ?? getTemporaryDirectory;

  static const String channelName = 'com.jingwui.bili_benchmark/files';
  static const double _vadShare = 0.15;

  final AudioDownloadRepository _audioRepository;
  final LocalAsrModelRepository _modelRepository;
  final MethodChannel _channel;
  final Future<Directory> Function() _tempDirProvider;

  /// 当前设备是否有可能可用的系统语音识别服务（Android 13+ 且存在服务）。
  Future<bool> isAvailable() async {
    if (!Platform.isAndroid) return false;
    try {
      final bool? ok = await _channel.invokeMethod<bool>('systemAsrAvailable');
      return ok == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// 读取 Android 版本与系统语音识别服务状态，供设置页展示。
  Future<SystemAsrDiagnostics> diagnostics() async {
    if (!Platform.isAndroid) {
      return const SystemAsrDiagnostics.unsupportedPlatform();
    }
    try {
      final dynamic raw = await _channel.invokeMethod<dynamic>(
        'asrDiagnostics',
      );
      if (raw is Map) {
        return SystemAsrDiagnostics(
          isAndroid: true,
          sdkInt: (raw['sdkInt'] as num?)?.toInt() ?? 0,
          androidVersion: '${raw['androidVersion'] ?? ''}',
          android13Plus: raw['android13Plus'] == true,
          onDeviceAvailable: raw['onDeviceAvailable'] == true,
          serviceAvailable: raw['serviceAvailable'] == true,
        );
      }
    } on MissingPluginException {
      // 回退到旧的布尔接口。
    } on PlatformException {
      // 回退到旧的布尔接口。
    }
    final bool ok = await isAvailable();
    return SystemAsrDiagnostics(
      isAndroid: true,
      sdkInt: 0,
      androidVersion: '',
      android13Plus: ok,
      onDeviceAvailable: ok,
      serviceAvailable: false,
    );
  }

  Future<SubtitleDocument> transcribe({
    required SubtitleSource source,
    required void Function(LocalAsrProgress progress) onProgress,
  }) async {
    if (!Platform.isAndroid) {
      throw const LocalAsrException('系统语音识别实验轨仅支持 Android 13 及以上');
    }
    if (!await isAvailable()) {
      throw const LocalAsrException('当前手机没有可用的系统语音识别服务（需 Android 13+）');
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
          '${tempDir.path}/bili_system_asr_${DateTime.now().microsecondsSinceEpoch}.pcm';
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
        throw const LocalAsrException('当前设备不支持音频解码，请更新 App');
      } on PlatformException catch (e) {
        throw LocalAsrException('音频解码失败：${e.message ?? e.code}');
      }
      if (sampleCount == null || sampleCount <= 0) {
        throw const LocalAsrException('音频解码结果为空，请重试');
      }
      final int totalSamples = sampleCount;

      final String vadPath = await _modelRepository.prepareVadPath();
      onProgress(
        const LocalAsrProgress(
          stage: LocalAsrStage.recognizing,
          fraction: 0,
          detail: '正在切分人声片段…',
        ),
      );
      final List<_VadRange> segments = await _runVadIsolate(
        pcmPath: pcmPath,
        vadPath: vadPath,
        totalSamples: totalSamples,
        onProgress: (int sample) {
          final double f = (sample / totalSamples).clamp(0.0, 1.0).toDouble();
          onProgress(
            LocalAsrProgress(
              stage: LocalAsrStage.recognizing,
              fraction: f * _vadShare,
              detail:
                  '正在切分人声片段 · ${_formatClock(sample / localAsrSampleRate)} / '
                  '${_formatClock(totalSamples / localAsrSampleRate)}',
            ),
          );
        },
      );
      if (segments.isEmpty) {
        throw const LocalAsrException('没有检测到清晰的人声，可能是纯音乐或无人声视频');
      }

      final String language = _guessLanguage(source);
      final List<SubtitleCue> cues = <SubtitleCue>[];
      for (int i = 0; i < segments.length; i++) {
        final _VadRange seg = segments[i];
        String text = '';
        try {
          text =
              (await _channel.invokeMethod<String>(
                'systemAsrSegment',
                <String, dynamic>{
                  'pcmPath': pcmPath,
                  'startSample': seg.start,
                  'endSample': seg.end,
                  'language': language,
                },
              ))?.trim() ??
              '';
        } on MissingPluginException {
          throw const LocalAsrException('当前设备不支持系统语音识别，请更新 App');
        } on PlatformException catch (e) {
          throw LocalAsrException(_describePlatformError(e));
        }
        final double startSec = seg.start / localAsrSampleRate;
        final double endSec = seg.end / localAsrSampleRate;
        if (text.isNotEmpty) {
          cues.addAll(
            buildLocalAsrCues(<LocalAsrTimedSegment>[
              LocalAsrTimedSegment(
                start: startSec,
                end: endSec < startSec + 0.2 ? startSec + 0.2 : endSec,
                text: text,
              ),
            ]),
          );
        }
        final double progress = seg.end / totalSamples;
        onProgress(
          LocalAsrProgress(
            stage: LocalAsrStage.recognizing,
            fraction: (_vadShare + (1 - _vadShare) * progress)
                .clamp(0.0, 1.0)
                .toDouble(),
            detail:
                '第 ${i + 1} / ${segments.length} 段 · '
                '${_formatClock(endSec)} / ${_formatClock(totalSamples / localAsrSampleRate)}',
          ),
        );
      }
      if (cues.isEmpty) {
        throw const LocalAsrException('系统语音识别没有识别到内容，可能缺少离线语言包或该机型识别服务不可用');
      }

      final int duration = source.duration > 0
          ? source.duration
          : (totalSamples / localAsrSampleRate).round();
      return SubtitleDocument(
        bvid: source.bvid,
        title: source.title,
        owner: source.owner,
        cover: source.cover,
        duration: duration,
        track: const SubtitleTrackOption(
          lan: systemAsrTrackLan,
          lanDoc: systemAsrTrackName,
          isAi: true,
          subtitleUrl: '',
        ),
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

  String _guessLanguage(SubtitleSource source) {
    final String lan = source.preferredTrack?.lan ?? '';
    if (lan.startsWith('ai-en') || lan.startsWith('en')) return 'en-US';
    return 'zh-CN';
  }

  String _describePlatformError(PlatformException e) {
    final String message = (e.message ?? '').trim();
    if (message.isNotEmpty) return message;
    switch (e.code) {
      case 'SYSTEM_ASR_UNAVAILABLE':
        return '当前手机没有可用的系统语音识别服务';
      case 'SYSTEM_ASR_LANGUAGE':
        return '手机缺少系统语音识别离线语言包，系统语音识别不可用';
      case 'SYSTEM_ASR_NETWORK':
        return '系统语音识别网络不可用，该机型可能未安装离线语言包';
      case 'SYSTEM_ASR_TIMEOUT':
        return '系统语音识别超时，请重试';
      default:
        return '系统语音识别失败（${e.code}）';
    }
  }

  Future<List<_VadRange>> _runVadIsolate({
    required String pcmPath,
    required String vadPath,
    required int totalSamples,
    required void Function(int sample) onProgress,
  }) async {
    final ReceivePort receivePort = ReceivePort();
    final ReceivePort errorPort = ReceivePort();
    final Completer<List<_VadRange>> completer = Completer<List<_VadRange>>();
    final StreamSubscription<dynamic> errorSub = errorPort.listen((
      dynamic msg,
    ) {
      if (completer.isCompleted) return;
      String detail = '$msg';
      if (msg is List && msg.isNotEmpty) detail = '${msg.first}';
      completer.completeError(LocalAsrException('人声分段异常：$detail'));
    });
    final StreamSubscription<dynamic> sub = receivePort.listen((dynamic msg) {
      if (msg is! Map) return;
      final String type = '${msg['type'] ?? ''}';
      if (type == 'progress') {
        final int sample = (msg['sample'] as num?)?.toInt() ?? 0;
        onProgress(sample);
      } else if (type == 'done') {
        final List<dynamic> raw =
            (msg['segments'] as List<dynamic>?) ?? const <dynamic>[];
        final List<_VadRange> ranges = raw
            .whereType<Map>()
            .map(
              (Map e) => _VadRange(
                (e['start'] as num?)?.toInt() ?? 0,
                (e['end'] as num?)?.toInt() ?? 0,
              ),
            )
            .where((_VadRange r) => r.end > r.start)
            .toList(growable: false);
        if (!completer.isCompleted) completer.complete(ranges);
      } else if (type == 'error') {
        if (!completer.isCompleted) {
          completer.completeError(
            LocalAsrException('${msg['message'] ?? '人声分段失败'}'),
          );
        }
      }
    });

    Isolate? isolate;
    try {
      isolate = await Isolate.spawn<Map<String, Object?>>(
        localAsrVadWorkerEntry,
        <String, Object?>{
          'sendPort': receivePort.sendPort,
          'pcmPath': pcmPath,
          'vadPath': vadPath,
          'totalSamples': totalSamples,
        },
        onError: errorPort.sendPort,
        errorsAreFatal: true,
      );
      return await completer.future;
    } finally {
      await sub.cancel();
      await errorSub.cancel();
      receivePort.close();
      errorPort.close();
      isolate?.kill(priority: Isolate.immediate);
    }
  }
}

class _VadRange {
  const _VadRange(this.start, this.end);
  final int start;
  final int end;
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

final systemAsrRepositoryProvider = Provider<SystemAsrRepository>(
  (Ref ref) => SystemAsrRepository(
    audioRepository: ref.watch(audioDownloadRepositoryProvider),
    modelRepository: ref.watch(localAsrModelRepositoryProvider),
  ),
);
