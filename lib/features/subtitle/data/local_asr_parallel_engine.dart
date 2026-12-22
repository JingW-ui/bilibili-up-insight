import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;

import '../../benchmark/domain/subtitle_analysis.dart';
import '../domain/asr_parallelism.dart';
import '../domain/local_asr_cues.dart';
import '../domain/local_asr_progress.dart';
import 'local_asr_model_repository.dart';
import 'local_asr_worker.dart';

const double _vadShare = 0.10;

/// 多线程本地 SenseVoice 识别：
/// 1. 独立 VAD isolate 快速扫描整段 PCM，切出入声片段；
/// 2. 启动多个常驻识别 isolate（按设备核心数/内存决定数量），各加载一份模型；
/// 3. 动态把 VAD 片段派发给空闲 worker，所有 worker 并行识别并回传 token 时间戳。
class LocalAsrParallelEngine {
  const LocalAsrParallelEngine._();

  static Future<List<SubtitleCue>> transcribe({
    required LocalAsrPaths paths,
    required String pcmPath,
    required int totalSamples,
    required AsrParallelism parallelism,
    required void Function(LocalAsrProgress progress) onProgress,
  }) async {
    final List<_SpeechRange> ranges = await _extractVadRanges(
      pcmPath: pcmPath,
      vadPath: paths.vadPath,
      totalSamples: totalSamples,
      onProgress: onProgress,
    );
    if (ranges.isEmpty) {
      throw const LocalAsrException('没有检测到清晰的人声，可能是纯音乐或无人声视频');
    }
    final int workerCount = math.min(parallelism.workers, ranges.length);
    onProgress(
      LocalAsrProgress(
        stage: LocalAsrStage.recognizing,
        fraction: _vadShare,
        detail: '已切分 ${ranges.length} 个人声段 · 启动 $workerCount 个并行识别线程…',
      ),
    );

    final List<LocalAsrTimedSegment> segments = await _runRecognizerPool(
      paths: paths,
      pcmPath: pcmPath,
      totalSamples: totalSamples,
      ranges: ranges,
      workerCount: workerCount,
      threadsPerWorker: parallelism.threadsPerWorker,
      onProgress: onProgress,
    );
    final List<SubtitleCue> cues = buildLocalAsrCues(segments);
    if (cues.isEmpty) {
      throw const LocalAsrException('没有识别到人声内容');
    }
    return cues;
  }

  static Future<List<_SpeechRange>> _extractVadRanges({
    required String pcmPath,
    required String vadPath,
    required int totalSamples,
    required void Function(LocalAsrProgress progress) onProgress,
  }) async {
    final ReceivePort receivePort = ReceivePort();
    final ReceivePort errorPort = ReceivePort();
    final Completer<List<_SpeechRange>> completer =
        Completer<List<_SpeechRange>>();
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
        final int total = (msg['total'] as num?)?.toInt() ?? totalSamples;
        final double f = total > 0
            ? (sample / total).clamp(0.0, 1.0).toDouble()
            : 0;
        onProgress(
          LocalAsrProgress(
            stage: LocalAsrStage.recognizing,
            fraction: _vadShare * f,
            detail:
                '正在切分人声片段 · ${_formatClock(sample / localAsrSampleRate)} / '
                '${_formatClock(total / localAsrSampleRate)}',
          ),
        );
      } else if (type == 'done') {
        final List<dynamic> raw =
            (msg['segments'] as List<dynamic>?) ?? const <dynamic>[];
        final List<_SpeechRange> ranges = <_SpeechRange>[];
        for (final dynamic item in raw) {
          if (item is! Map) continue;
          final int start = ((item['start'] as num?)?.toInt() ?? 0).clamp(
            0,
            totalSamples,
          );
          final int end = ((item['end'] as num?)?.toInt() ?? 0).clamp(
            start,
            totalSamples,
          );
          if (end > start) ranges.add(_SpeechRange(start: start, end: end));
        }
        ranges.sort(
          (_SpeechRange a, _SpeechRange b) => a.start.compareTo(b.start),
        );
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

  static Future<List<LocalAsrTimedSegment>> _runRecognizerPool({
    required LocalAsrPaths paths,
    required String pcmPath,
    required int totalSamples,
    required List<_SpeechRange> ranges,
    required int workerCount,
    required int threadsPerWorker,
    required void Function(LocalAsrProgress progress) onProgress,
  }) async {
    final ReceivePort resultPort = ReceivePort();
    final ReceivePort errorPort = ReceivePort();
    final Completer<List<LocalAsrTimedSegment>> completer =
        Completer<List<LocalAsrTimedSegment>>();
    final List<Isolate> isolates = <Isolate>[];
    final Map<int, SendPort> commandPorts = <int, SendPort>{};
    final List<int?> activeTask = List<int?>.filled(workerCount, null);
    final List<LocalAsrTimedSegment?> results =
        List<LocalAsrTimedSegment?>.filled(ranges.length, null);

    int nextTask = 0;
    int completed = 0;
    int processedSpan = 0;
    int stoppedWorkers = 0;
    bool finishing = false;
    bool failed = false;
    final int totalSpan = ranges.fold<int>(
      0,
      (int sum, _SpeechRange r) => sum + (r.end - r.start),
    );

    late void Function(int worker) dispatch;
    late void Function(String message) fail;
    late void Function() finish;
    late void Function() completeIfReady;

    fail = (String message) {
      if (failed || completer.isCompleted) return;
      failed = true;
      finishing = true;
      completer.completeError(LocalAsrException(message));
    };

    completeIfReady = () {
      if (completer.isCompleted || failed || !finishing) return;
      if (stoppedWorkers < workerCount) return;
      final List<LocalAsrTimedSegment> segments =
          results.whereType<LocalAsrTimedSegment>().toList(growable: false)
            ..sort(
              (LocalAsrTimedSegment a, LocalAsrTimedSegment b) =>
                  a.start.compareTo(b.start),
            );
      completer.complete(segments);
    };

    finish = () {
      if (finishing || completer.isCompleted) return;
      finishing = true;
      for (final SendPort port in commandPorts.values) {
        try {
          port.send(<String, Object?>{'type': 'stop'});
        } catch (_) {}
      }
      completeIfReady();
    };

    dispatch = (int worker) {
      if (finishing || failed || completer.isCompleted) return;
      final SendPort? port = commandPorts[worker];
      if (port == null || nextTask >= ranges.length) return;
      final int id = nextTask++;
      activeTask[worker] = id;
      final _SpeechRange range = ranges[id];
      port.send(<String, Object?>{
        'type': 'task',
        'id': id,
        'start': range.start,
        'end': range.end,
      });
    };

    final StreamSubscription<dynamic> sub = resultPort.listen((dynamic raw) {
      if (raw is! Map) return;
      final String type = '${raw['type'] ?? ''}';
      final int worker = (raw['worker'] as num?)?.toInt() ?? -1;
      switch (type) {
        case 'ready':
          final dynamic port = raw['port'];
          if (port is! SendPort || worker < 0 || worker >= workerCount) return;
          commandPorts[worker] = port;
          if (finishing || failed) {
            try {
              port.send(<String, Object?>{'type': 'stop'});
            } catch (_) {}
          } else {
            dispatch(worker);
          }
        case 'result':
          if (finishing || failed || worker < 0 || worker >= workerCount) {
            return;
          }
          final int id = (raw['id'] as num?)?.toInt() ?? -1;
          if (id < 0 || id >= ranges.length) return;
          if (activeTask[worker] != id) return;
          activeTask[worker] = null;
          final _SpeechRange range = ranges[id];
          final String text = '${raw['text'] ?? ''}'.trim();
          results[id] = LocalAsrTimedSegment(
            start: range.start / localAsrSampleRate,
            end: range.end / localAsrSampleRate,
            text: text,
            tokens: _parseStringList(raw['tokens']),
            timestamps: _parseDoubleList(raw['timestamps']),
          );
          completed++;
          processedSpan += range.end - range.start;
          final double recFrac = totalSpan > 0
              ? processedSpan / totalSpan
              : completed / ranges.length;
          final double overall =
              _vadShare + (1 - _vadShare) * recFrac.clamp(0.0, 1.0);
          onProgress(
            LocalAsrProgress(
              stage: LocalAsrStage.recognizing,
              fraction: overall.clamp(0.0, 1.0),
              detail: '$workerCount 线程并行 · 已完成 $completed / ${ranges.length} 段',
            ),
          );
          if (completed >= ranges.length) {
            finish();
          } else {
            dispatch(worker);
          }
        case 'taskError':
          fail('${raw['message'] ?? '分段识别失败'}');
        case 'workerError':
          fail('${raw['message'] ?? '识别线程初始化失败'}');
        case 'stopped':
          stoppedWorkers++;
          completeIfReady();
      }
    });
    final StreamSubscription<dynamic> errorSub = errorPort.listen((
      dynamic msg,
    ) {
      String detail = '$msg';
      if (msg is List && msg.isNotEmpty) detail = '${msg.first}';
      fail('本地识别异常：$detail');
    });

    try {
      for (int i = 0; i < workerCount; i++) {
        if (failed || completer.isCompleted) break;
        final Isolate isolate = await Isolate.spawn<Map<String, Object?>>(
          localAsrRecognizerWorkerEntry,
          <String, Object?>{
            'sendPort': resultPort.sendPort,
            'workerId': i,
            'pcmPath': pcmPath,
            'modelPath': paths.modelPath,
            'tokensPath': paths.tokensPath,
            'totalSamples': totalSamples,
            'numThreads': threadsPerWorker,
          },
          onError: errorPort.sendPort,
          errorsAreFatal: true,
        );
        isolates.add(isolate);
      }
      return await completer.future.timeout(
        const Duration(minutes: 15),
        onTimeout: () => throw const LocalAsrException('本地识别超时，请稍后重试'),
      );
    } finally {
      await sub.cancel();
      await errorSub.cancel();
      resultPort.close();
      errorPort.close();
      for (final Isolate isolate in isolates) {
        isolate.kill(priority: Isolate.immediate);
      }
    }
  }
}

class _SpeechRange {
  const _SpeechRange({required this.start, required this.end});

  final int start;
  final int end;
}

List<String> _parseStringList(dynamic raw) {
  if (raw is! List) return const <String>[];
  return raw.map((dynamic e) => '$e').toList(growable: false);
}

List<double> _parseDoubleList(dynamic raw) {
  if (raw is! List) return const <double>[];
  final List<double> out = <double>[];
  for (final dynamic e in raw) {
    if (e is num) out.add(e.toDouble());
  }
  return out;
}

String _formatClock(double seconds) {
  final int total = seconds.isFinite ? seconds.round().clamp(0, 864000) : 0;
  final int m = total ~/ 60;
  final int s = total % 60;
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}
