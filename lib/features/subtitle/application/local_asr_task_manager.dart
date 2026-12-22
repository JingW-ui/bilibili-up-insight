import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/asr_background_service.dart';
import '../data/local_asr_model_repository.dart';
import '../data/local_asr_repository.dart';
import '../data/subtitle_extract_repository.dart';
import '../data/system_asr_repository.dart';
import '../domain/local_asr_progress.dart';
import '../domain/subtitle_document.dart';

enum LocalAsrEngine { senseVoice, system }

extension LocalAsrEngineLabel on LocalAsrEngine {
  String get label => this == LocalAsrEngine.system ? '系统语音识别' : '本地语音识别';

  String get shortLabel => this == LocalAsrEngine.system ? '系统识别' : '本地识别';
}

class LocalAsrTaskSnapshot {
  const LocalAsrTaskSnapshot({
    required this.id,
    required this.bvid,
    required this.engine,
    required this.progress,
  });

  final int id;
  final String bvid;
  final LocalAsrEngine engine;
  final LocalAsrProgress progress;

  LocalAsrTaskSnapshot copyWith({LocalAsrProgress? progress}) =>
      LocalAsrTaskSnapshot(
        id: id,
        bvid: bvid,
        engine: engine,
        progress: progress ?? this.progress,
      );
}

class LocalAsrOutcome {
  const LocalAsrOutcome({
    required this.id,
    required this.bvid,
    required this.engine,
    this.doc,
    this.error,
  });

  final int id;
  final String bvid;
  final LocalAsrEngine engine;
  final SubtitleDocument? doc;
  final String? error;

  bool get ok => doc != null && (error == null || error!.isEmpty);
}

/// 应用级字幕转写任务管理器：识别在独立 isolate / 原生线程中运行，
/// 面板关闭或切换页面后任务仍在后台继续；同时通过 Android 前台服务提升进程优先级，
/// 退出界面、锁屏或从最近任务划掉后转写仍继续，完成后自动写入本地字幕缓存。
class LocalAsrTaskManager extends ChangeNotifier {
  LocalAsrTaskManager(this._ref, {AsrBackgroundService? backgroundService})
    : _background = backgroundService ?? const AsrBackgroundService();

  final Ref _ref;
  final AsrBackgroundService _background;
  int _seq = 0;
  DateTime _lastProgressNotify = DateTime.fromMillisecondsSinceEpoch(0);

  LocalAsrTaskSnapshot? _active;
  LocalAsrOutcome? _lastOutcome;

  bool _bgActive = false;
  String _bgTitle = '';
  String _bgStage = '';
  DateTime _lastBgUpdate = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void> _bgQueue = Future<void>.value();

  LocalAsrTaskSnapshot? get active => _active;
  LocalAsrOutcome? get lastOutcome => _lastOutcome;
  bool get isBusy => _active != null;

  /// 启动后台转写；已有任务运行时返回 false（同一时间只跑一个重任务，避免抢占 CPU）。
  bool start({required SubtitleSource source, required LocalAsrEngine engine}) {
    if (_active != null) return false;
    final int id = ++_seq;
    _lastOutcome = null;
    final LocalAsrTaskSnapshot initial = LocalAsrTaskSnapshot(
      id: id,
      bvid: source.bvid,
      engine: engine,
      progress: LocalAsrProgress(
        stage: engine == LocalAsrEngine.senseVoice
            ? LocalAsrStage.downloadingModel
            : LocalAsrStage.preparingAudio,
        detail: engine == LocalAsrEngine.senseVoice ? '检查语音模型…' : '',
      ),
    );
    _active = initial;
    _bgActive = true;
    _bgTitle = source.title.trim().isEmpty ? 'UP主解析' : source.title.trim();
    _bgStage = '';
    _lastBgUpdate = DateTime.fromMillisecondsSinceEpoch(0);
    _pushBackground(initial, start: true);
    notifyListeners();
    unawaited(_run(id, source, engine));
    return true;
  }

  Future<void> _run(
    int id,
    SubtitleSource source,
    LocalAsrEngine engine,
  ) async {
    try {
      final SubtitleDocument doc;
      if (engine == LocalAsrEngine.senseVoice) {
        final LocalAsrModelRepository modelRepo = _ref.read(
          localAsrModelRepositoryProvider,
        );
        await modelRepo.preparePaths();
        if (!await modelRepo.isModelReady()) {
          await modelRepo.downloadModel(
            onProgress: (int received, int total) {
              _onProgress(
                id,
                LocalAsrProgress(
                  stage: LocalAsrStage.downloadingModel,
                  fraction: total > 0
                      ? (received / total).clamp(0.0, 1.0).toDouble()
                      : null,
                  detail: total > 0
                      ? '${_fmtMb(received)} / ${_fmtMb(total)}'
                      : _fmtMb(received),
                ),
              );
            },
            onVerifying: () {
              _onProgress(
                id,
                const LocalAsrProgress(
                  stage: LocalAsrStage.downloadingModel,
                  fraction: 1,
                  detail: '正在校验模型文件…',
                ),
              );
            },
          );
        }
        doc = await _ref
            .read(localAsrRepositoryProvider)
            .transcribe(
              source: source,
              onProgress: (LocalAsrProgress p) => _onProgress(id, p),
            );
      } else {
        doc = await _ref
            .read(systemAsrRepositoryProvider)
            .transcribe(
              source: source,
              onProgress: (LocalAsrProgress p) => _onProgress(id, p),
            );
      }
      await _ref
          .read(subtitleExtractRepositoryProvider)
          .saveLocalDocument(source, doc);
      _lastOutcome = LocalAsrOutcome(
        id: id,
        bvid: source.bvid,
        engine: engine,
        doc: doc,
      );
    } catch (e) {
      _lastOutcome = LocalAsrOutcome(
        id: id,
        bvid: source.bvid,
        engine: engine,
        error: _friendlyError(e),
      );
    } finally {
      if (_active?.id == id) _active = null;
      _stopBackground();
      notifyListeners();
    }
  }

  /// 进度节流：阶段变化、整数百分比变化或至少间隔 250ms 才通知界面重建。
  void _onProgress(int id, LocalAsrProgress progress) {
    final LocalAsrTaskSnapshot? current = _active;
    if (current == null || current.id != id) return;
    final LocalAsrProgress old = current.progress;
    final LocalAsrTaskSnapshot updated = current.copyWith(progress: progress);
    _active = updated;
    _pushBackground(updated);
    final bool stageChanged = old.stage != progress.stage;
    final int pct = progress.fraction == null
        ? -1
        : (progress.fraction! * 100).round();
    final int oldPct = old.fraction == null
        ? -1
        : (old.fraction! * 100).round();
    final bool verifying = progress.detail.contains('校验');
    final DateTime now = DateTime.now();
    final bool due =
        now.difference(_lastProgressNotify) >=
        const Duration(milliseconds: 250);
    if (stageChanged || verifying || pct != oldPct || due) {
      _lastProgressNotify = now;
      notifyListeners();
    }
  }

  void _pushBackground(LocalAsrTaskSnapshot snapshot, {bool start = false}) {
    if (!_bgActive) return;
    final LocalAsrProgress p = snapshot.progress;
    final DateTime now = DateTime.now();
    final String stage = _backgroundStageLabel(p, snapshot.engine);
    final int? percent = p.fraction == null
        ? null
        : (p.fraction! * 100).round().clamp(0, 100);
    if (!start) {
      final bool stageChanged = stage != _bgStage;
      final bool due =
          now.difference(_lastBgUpdate) >= const Duration(milliseconds: 500);
      if (!stageChanged && !due) return;
    }
    _bgStage = stage;
    _lastBgUpdate = now;
    final String detail = _backgroundDetail(p, stage, percent);
    final String title = _bgTitle;
    _enqueueBackground(() {
      if (start) {
        return _background.start(
          title: title,
          detail: detail,
          percent: percent,
        );
      }
      return _background.update(title: title, detail: detail, percent: percent);
    });
  }

  void _stopBackground() {
    if (!_bgActive) return;
    _bgActive = false;
    _bgStage = '';
    _enqueueBackground(_background.stop);
  }

  void _enqueueBackground(Future<void> Function() action) {
    _bgQueue = _bgQueue.then((_) => action()).catchError((Object _) {});
  }

  String _backgroundStageLabel(LocalAsrProgress p, LocalAsrEngine engine) {
    switch (p.stage) {
      case LocalAsrStage.downloadingModel:
        if (p.detail.contains('校验')) return '正在校验语音模型';
        if (p.detail.contains('检查')) return '正在检查语音模型';
        return '正在下载语音模型';
      case LocalAsrStage.preparingAudio:
        return '正在准备音频';
      case LocalAsrStage.decoding:
        return '正在解码音频';
      case LocalAsrStage.recognizing:
        return engine == LocalAsrEngine.system ? '正在系统识别' : '正在本地识别';
    }
  }

  String _backgroundDetail(LocalAsrProgress p, String stage, int? percent) {
    final StringBuffer buf = StringBuffer(stage);
    if (percent != null) buf.write(' $percent%');
    final String extra = p.detail.trim();
    if (extra.isNotEmpty) {
      buf.write(' · ');
      buf.write(extra);
    }
    return buf.toString();
  }

  String _friendlyError(Object e) {
    if (e is LocalAsrException) return e.message;
    if (e is PlatformException) return (e.message ?? e.code).trim();
    final String raw = '$e';
    return raw.replaceFirst(RegExp(r'^(Exception|StateError|Error):\s*'), '');
  }
}

String _fmtMb(int bytes) => '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

final localAsrTaskManagerProvider = Provider<LocalAsrTaskManager>((Ref ref) {
  final LocalAsrTaskManager manager = LocalAsrTaskManager(ref);
  ref.onDispose(manager.dispose);
  return manager;
});
