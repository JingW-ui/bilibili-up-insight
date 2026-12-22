import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as so;

const int localAsrSampleRate = 16000;
const int _vadWindow = 512;

/// 独立 isolate 入口：只做 Silero VAD 分段，供本地并行识别 / 系统自带 ASR 使用。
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
        if (seg.samples.isNotEmpty) {
          final int start = seg.start.toInt();
          segments.add(<String, int>{
            'start': start,
            'end': start + seg.samples.length,
          });
        }
      }
    }

    int lastReportedPct = -100;
    int lastReportedSample = -1;
    void sendProgress(int sample) {
      final int clamped = sample.clamp(0, totalSamples);
      if (clamped <= lastReportedSample) return;
      final int pct = (clamped * 100 / totalSamples).floor();
      if (clamped < totalSamples && pct < lastReportedPct + 2) return;
      lastReportedPct = pct;
      lastReportedSample = clamped;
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
    int nextReportAt = localAsrSampleRate * 2;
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
            if (fedSamples >= nextReportAt) {
              sendProgress(fedSamples);
              nextReportAt = fedSamples + localAsrSampleRate * 2;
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

/// 常驻识别 worker isolate：加载一次 SenseVoice 模型，接收多个 VAD 片段并行识别。
///
/// 消息协议（主 isolate → worker）：
/// - `{type: 'task', id: int, start: int, end: int}` 采样点范围
/// - `{type: 'stop'}`
///
/// 消息协议（worker → 主 isolate）：
/// - `{type: 'ready', worker: int, port: SendPort}`
/// - `{type: 'result', worker: int, id: int, start: int, end: int, text, tokens, timestamps}`
/// - `{type: 'taskError', worker: int, id: int, message: String}`
/// - `{type: 'workerError', worker: int, message: String}`
/// - `{type: 'stopped', worker: int}`
Future<void> localAsrRecognizerWorkerEntry(Map<String, Object?> args) async {
  final SendPort mainPort = args['sendPort']! as SendPort;
  final int workerId = (args['workerId'] as int?) ?? 0;
  final String pcmPath = args['pcmPath']! as String;
  final String modelPath = args['modelPath']! as String;
  final String tokensPath = args['tokensPath']! as String;
  final int numThreads = math.max(1, (args['numThreads'] as int?) ?? 2);
  final int declaredTotal = (args['totalSamples'] as int?) ?? 0;

  final ReceivePort commandPort = ReceivePort();
  RandomAccessFile? raf;
  so.OfflineRecognizer? recognizer;
  try {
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

    // 每个 isolate 都需要初始化一次 sherpa-onnx 绑定并加载自己的模型副本。
    so.initBindings();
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
    raf = pcmFile.openSync();
    mainPort.send(<String, Object?>{
      'type': 'ready',
      'worker': workerId,
      'port': commandPort.sendPort,
    });

    await for (final dynamic raw in commandPort) {
      if (raw is! Map) continue;
      final String type = '${raw['type'] ?? ''}';
      if (type == 'stop') break;
      if (type != 'task') continue;
      final int id = (raw['id'] as num?)?.toInt() ?? 0;
      final int start = ((raw['start'] as num?)?.toInt() ?? 0).clamp(
        0,
        totalSamples,
      );
      final int end = ((raw['end'] as num?)?.toInt() ?? 0).clamp(
        start,
        totalSamples,
      );
      try {
        if (end <= start) {
          mainPort.send(<String, Object?>{
            'type': 'result',
            'worker': workerId,
            'id': id,
            'start': start,
            'end': end,
            'text': '',
            'tokens': const <String>[],
            'timestamps': const <double>[],
          });
          continue;
        }
        final Float32List samples = _readPcmSamples(raf, start, end);
        final so.OfflineStream stream = recognizer.createStream();
        String text;
        List<String> tokens;
        List<double> timestamps;
        try {
          stream.acceptWaveform(
            samples: samples,
            sampleRate: localAsrSampleRate,
          );
          recognizer.decode(stream);
          final so.OfflineRecognizerResult result = recognizer.getResult(
            stream,
          );
          text = result.text.trim();
          tokens = List<String>.of(result.tokens);
          timestamps = List<double>.of(result.timestamps);
        } finally {
          stream.free();
        }
        mainPort.send(<String, Object?>{
          'type': 'result',
          'worker': workerId,
          'id': id,
          'start': start,
          'end': end,
          'text': text,
          'tokens': tokens,
          'timestamps': timestamps,
        });
      } catch (e) {
        mainPort.send(<String, Object?>{
          'type': 'taskError',
          'worker': workerId,
          'id': id,
          'message': _friendlyError(e),
        });
      }
    }
  } catch (e) {
    mainPort.send(<String, Object?>{
      'type': 'workerError',
      'worker': workerId,
      'message': _friendlyError(e),
    });
  } finally {
    try {
      raf?.closeSync();
    } catch (_) {}
    try {
      recognizer?.free();
    } catch (_) {}
    commandPort.close();
    try {
      mainPort.send(<String, Object?>{'type': 'stopped', 'worker': workerId});
    } catch (_) {}
  }
}

Float32List _readPcmSamples(RandomAccessFile raf, int start, int end) {
  final int count = end - start;
  raf.setPositionSync(start * 2);
  final List<int> raw = raf.readSync(count * 2);
  final Uint8List bytes = raw is Uint8List ? raw : Uint8List.fromList(raw);
  final int n = bytes.length ~/ 2;
  final Float32List samples = Float32List(n);
  final ByteData bd = ByteData.sublistView(bytes);
  for (int i = 0; i < n; i++) {
    samples[i] = bd.getInt16(i * 2, Endian.little) / 32768.0;
  }
  return samples;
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
