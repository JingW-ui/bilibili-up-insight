import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as so;

import '../../benchmark/domain/subtitle_analysis.dart';
import '../domain/local_asr_cues.dart';

const int localAsrSampleRate = 16000;
const int _vadWindow = 512;

/// 独立 isolate 入口：只做 Silero VAD 分段，供系统自带 ASR 逐段识别。
///
/// 消息协议：
/// - `{type: 'progress', sample: int, total: int}`
/// - `{type: 'done', segments: [{start: int, end: int}]}`（采样点下标）
/// - `{type: 'error', message: String}`
Future<void> localAsrVadWorkerEntry(Map<String, Object?> args) async {
  final SendPort port = args['sendPort']! as SendPort;
  try {
    final List<Map<String, int>> segments = _runVad(args, port);
    port.send(<String, Object?>{'type': 'done', 'segments': segments});
  } catch (e) {
    port.send(<String, Object?>{'type': 'error', 'message': _friendlyError(e)});
  }
}

List<Map<String, int>> _runVad(Map<String, Object?> args, SendPort port) {
  final String pcmPath = args['pcmPath']! as String;
  final String vadPath = args['vadPath']! as String;
  final int declaredTotal = (args['totalSamples'] as int?) ?? 0;

  final File pcmFile = File(pcmPath);
  if (!pcmFile.existsSync()) {
    throw StateError('解码后的音频文件不存在');
  }
  final int fileSamples = pcmFile.lengthSync() ~/ 2;
  final int totalSamples = declaredTotal > 0
      ? math.min(declaredTotal, fileSamples)
      : fileSamples;
  if (totalSamples <= 0) {
    throw StateError('音频为空，无法分段');
  }

  so.initBindings();
  so.VoiceActivityDetector? vad;
  final List<Map<String, int>> segments = <Map<String, int>>[];
  try {
    vad = so.VoiceActivityDetector(
      config: so.VadModelConfig(
        sileroVad: so.SileroVadModelConfig(
          model: vadPath,
          threshold: 0.5,
          minSilenceDuration: 0.45,
          minSpeechDuration: 0.25,
          windowSize: _vadWindow,
          maxSpeechDuration: 8.0,
        ),
        sampleRate: localAsrSampleRate,
        numThreads: 1,
        debug: false,
      ),
      bufferSizeInSeconds: 120,
    );

    void drainVad() {
      while (!vad!.isEmpty()) {
        final so.SpeechSegment seg = vad.front();
        vad.pop();
        if (seg.samples.length > 0) {
          final int start = seg.start.toInt();
          segments.add(<String, int>{
            'start': start,
            'end': start + seg.samples.length,
          });
        }
      }
    }

    int lastReported = -1;
    void sendProgress(int sample) {
      final int clamped = sample.clamp(0, totalSamples);
      if (clamped <= lastReported) return;
      lastReported = clamped;
      port.send(<String, Object?>{
        'type': 'progress',
        'sample': clamped,
        'total': totalSamples,
      });
    }

    final RandomAccessFile raf = pcmFile.openSync();
    const int bytesPerSecond = localAsrSampleRate * 2;
    final Float32List window = Float32List(_vadWindow);
    int windowFill = 0;
    int fedSamples = 0;
    try {
      while (true) {
        final List<int> raw = raf.readSync(bytesPerSecond);
        if (raw.isEmpty) break;
        final Uint8List bytes = raw is Uint8List
            ? raw
            : Uint8List.fromList(raw);
        final ByteData bd = ByteData.sublistView(bytes);
        final int n = bytes.length ~/ 2;
        for (int i = 0; i < n; i++) {
          window[windowFill++] = bd.getInt16(i * 2, Endian.little) / 32768.0;
          if (windowFill == _vadWindow) {
            vad.acceptWaveform(window);
            windowFill = 0;
            fedSamples += _vadWindow;
            drainVad();
            if (fedSamples - lastReported >= localAsrSampleRate * 2) {
              sendProgress(fedSamples);
            }
            if (fedSamples >= totalSamples) break;
          }
        }
        if (fedSamples >= totalSamples) break;
      }
      if (windowFill > 0 && fedSamples < totalSamples) {
        for (int i = windowFill; i < _vadWindow; i++) {
          window[i] = 0;
        }
        vad.acceptWaveform(window);
        drainVad();
      }
    } finally {
      raf.closeSync();
    }
    vad.flush();
    drainVad();
    sendProgress(totalSamples);
  } finally {
    try {
      vad?.free();
    } catch (_) {}
  }

  segments.sort(
    (Map<String, int> a, Map<String, int> b) =>
        (a['start'] ?? 0).compareTo(b['start'] ?? 0),
  );
  return segments;
}

/// 独立 isolate 入口：VAD 分段 + SenseVoice 离线识别 + 字幕句切分。
///
/// 消息协议：
/// - `{type: 'progress', sample: int, total: int, segments: int}`
/// - `{type: 'done', cues: [{from, to, content}], segments: [...]}` 或直接返回 cues？
/// - `{type: 'error', message: String}`
Future<void> localAsrWorkerEntry(Map<String, Object?> args) async {
  final SendPort port = args['sendPort']! as SendPort;
  try {
    final List<SubtitleCue> cues = _runLocalAsr(args, port);
    port.send(<String, Object?>{
      'type': 'done',
      'cues': cues
          .map(
            (SubtitleCue c) => <String, Object?>{
              'from': c.from,
              'to': c.to,
              'content': c.content,
            },
          )
          .toList(growable: false),
    });
  } catch (e) {
    port.send(<String, Object?>{'type': 'error', 'message': _friendlyError(e)});
  }
}

List<SubtitleCue> _runLocalAsr(Map<String, Object?> args, SendPort port) {
  final String pcmPath = args['pcmPath']! as String;
  final String modelPath = args['modelPath']! as String;
  final String tokensPath = args['tokensPath']! as String;
  final String vadPath = args['vadPath']! as String;
  final int numThreads = (args['numThreads'] as int?) ?? 2;
  final int declaredTotal = (args['totalSamples'] as int?) ?? 0;

  final File pcmFile = File(pcmPath);
  if (!pcmFile.existsSync()) {
    throw StateError('解码后的音频文件不存在');
  }
  final int fileSamples = pcmFile.lengthSync() ~/ 2;
  final int totalSamples = declaredTotal > 0
      ? math.min(declaredTotal, fileSamples)
      : fileSamples;
  if (totalSamples <= 0) {
    throw StateError('音频为空，无法识别');
  }

  // 每个 isolate 都要单独初始化 sherpa-onnx 绑定。
  so.initBindings();

  so.OfflineRecognizer? recognizer;
  so.VoiceActivityDetector? vad;
  final List<LocalAsrTimedSegment> segments = <LocalAsrTimedSegment>[];
  try {
    recognizer = so.OfflineRecognizer(
      so.OfflineRecognizerConfig(
        model: so.OfflineModelConfig(
          senseVoice: so.OfflineSenseVoiceModelConfig(
            model: modelPath,
            language: 'zh',
            useInverseTextNormalization: true,
          ),
          tokens: tokensPath,
          numThreads: numThreads,
          debug: false,
          modelType: 'sense_voice',
        ),
        decodingMethod: 'greedy_search',
      ),
    );
    vad = so.VoiceActivityDetector(
      config: so.VadModelConfig(
        sileroVad: so.SileroVadModelConfig(
          model: vadPath,
          threshold: 0.5,
          minSilenceDuration: 0.45,
          minSpeechDuration: 0.25,
          windowSize: _vadWindow,
          maxSpeechDuration: 8.0,
        ),
        sampleRate: localAsrSampleRate,
        numThreads: 1,
        debug: false,
      ),
      bufferSizeInSeconds: 120,
    );

    int reportedSamples = 0;
    void sendProgress(int sample, int segmentCount) {
      final int clamped = sample.clamp(0, totalSamples);
      if (clamped < reportedSamples) return;
      reportedSamples = clamped;
      port.send(<String, Object?>{
        'type': 'progress',
        'sample': clamped,
        'total': totalSamples,
        'segments': segmentCount,
      });
    }

    void decodeSegment(so.SpeechSegment segment) {
      final String text;
      final List<String> tokens;
      final List<double> timestamps;
      final so.OfflineStream stream = recognizer!.createStream();
      try {
        stream.acceptWaveform(
          samples: segment.samples,
          sampleRate: localAsrSampleRate,
        );
        recognizer.decode(stream);
        final so.OfflineRecognizerResult result = recognizer.getResult(stream);
        text = result.text.trim();
        tokens = result.tokens;
        timestamps = result.timestamps;
      } finally {
        stream.free();
      }
      final double startSec = segment.start / localAsrSampleRate;
      final double endSec =
          (segment.start + segment.samples.length) / localAsrSampleRate;
      if (text.isNotEmpty) {
        segments.add(
          LocalAsrTimedSegment(
            start: startSec,
            end: endSec,
            text: text,
            tokens: tokens,
            timestamps: timestamps,
          ),
        );
      }
      sendProgress(segment.start + segment.samples.length, segments.length);
    }

    void drainVad() {
      while (!vad!.isEmpty()) {
        final so.SpeechSegment segment = vad.front();
        vad.pop();
        decodeSegment(segment);
      }
    }

    // 每次读 1 秒（16000 样本），再按 VAD 要求的 512 样本窗口喂入。
    final RandomAccessFile raf = pcmFile.openSync();
    const int bytesPerSecond = localAsrSampleRate * 2;
    final Float32List window = Float32List(_vadWindow);
    int windowFill = 0;
    int fedSamples = 0;
    try {
      while (true) {
        final List<int> raw = raf.readSync(bytesPerSecond);
        if (raw.isEmpty) break;
        final Uint8List bytes = raw is Uint8List
            ? raw
            : Uint8List.fromList(raw);
        final ByteData bd = ByteData.sublistView(bytes);
        final int n = bytes.length ~/ 2;
        for (int i = 0; i < n; i++) {
          window[windowFill++] = bd.getInt16(i * 2, Endian.little) / 32768.0;
          if (windowFill == _vadWindow) {
            vad.acceptWaveform(window);
            windowFill = 0;
            fedSamples += _vadWindow;
            drainVad();
            if (fedSamples - reportedSamples >= localAsrSampleRate * 2 &&
                segments.isEmpty) {
              // 片头持续无人声时也让进度条动起来。
              sendProgress(fedSamples, segments.length);
            }
            if (fedSamples >= totalSamples) break;
          }
        }
        if (fedSamples >= totalSamples) break;
      }
      if (windowFill > 0 && fedSamples < totalSamples) {
        for (int i = windowFill; i < _vadWindow; i++) {
          window[i] = 0;
        }
        vad.acceptWaveform(window);
        drainVad();
      }
    } finally {
      raf.closeSync();
    }
    vad.flush();
    drainVad();
    sendProgress(totalSamples, segments.length);
  } finally {
    try {
      vad?.free();
    } catch (_) {}
    try {
      recognizer?.free();
    } catch (_) {}
  }

  final List<SubtitleCue> cues = buildLocalAsrCues(segments);
  if (cues.isEmpty) {
    throw StateError('没有检测到清晰的人声，可能是纯音乐或无人声视频');
  }
  return cues;
}

String _friendlyError(Object e) {
  final String raw = '$e';
  if (raw.contains('Failed to create') ||
      raw.contains('offline recognizer') ||
      raw.contains('vad')) {
    return '本地语音模型加载失败，请重新下载模型或重启 App 后重试';
  }
  if (raw.contains('StateError: ')) {
    return raw.replaceFirst('StateError: ', '');
  }
  if (raw.contains('out of memory') || raw.contains('OOM')) {
    return '手机内存不足，请关闭其他应用后重试';
  }
  return raw;
}
