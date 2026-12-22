import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai_package/domain/local_library.dart';
import '../../subtitle/data/audio_download_repository.dart';
import '../../subtitle/data/audio_player_bridge.dart';
import '../domain/music_meta.dart';
import '../domain/music_track.dart';

enum PlaybackMode { repeatAll, repeatOne, shuffle }

extension PlaybackModeLabel on PlaybackMode {
  String get label => switch (this) {
    PlaybackMode.repeatAll => '列表循环',
    PlaybackMode.repeatOne => '单曲循环',
    PlaybackMode.shuffle => '随机播放',
  };
}

class MusicPlayerState {
  const MusicPlayerState({
    this.queue = const <MusicTrack>[],
    this.index = 0,
    this.loading = false,
    this.loaded = false,
    this.playing = false,
    this.completed = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.speed = 1.0,
    this.mode = PlaybackMode.repeatAll,
    this.statusMessage = '',
    this.error = '',
  });

  final List<MusicTrack> queue;
  final int index;
  final bool loading;
  final bool loaded;
  final bool playing;
  final bool completed;
  final Duration position;
  final Duration duration;
  final double speed;
  final PlaybackMode mode;
  final String statusMessage;
  final String error;

  MusicTrack? get current =>
      index >= 0 && index < queue.length ? queue[index] : null;

  bool get hasTrack => current != null;

  MusicPlayerState copyWith({
    List<MusicTrack>? queue,
    int? index,
    bool? loading,
    bool? loaded,
    bool? playing,
    bool? completed,
    Duration? position,
    Duration? duration,
    double? speed,
    PlaybackMode? mode,
    String? statusMessage,
    String? error,
  }) {
    return MusicPlayerState(
      queue: queue ?? this.queue,
      index: index ?? this.index,
      loading: loading ?? this.loading,
      loaded: loaded ?? this.loaded,
      playing: playing ?? this.playing,
      completed: completed ?? this.completed,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      speed: speed ?? this.speed,
      mode: mode ?? this.mode,
      statusMessage: statusMessage ?? this.statusMessage,
      error: error ?? this.error,
    );
  }
}

/// 全局音乐播放控制器：队列、上一首/下一首、循环/随机、倍速、断点续播。
/// 原生 MediaPlayer 生命周期独立于页面，退出播放页后继续播放并由迷你播放条承接。
class MusicPlayerController extends Notifier<MusicPlayerState> {
  static const List<double> speeds = <double>[0.75, 1.0, 1.25, 1.5, 2.0];

  Timer? _ticker;
  bool _polling = false;
  int _loadSeq = 0;
  bool _completionHandled = false;
  DateTime _lastProgressSave = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  MusicPlayerState build() {
    ref.onDispose(() {
      _ticker?.cancel();
    });
    return const MusicPlayerState();
  }

  String _friendlyError(Object e) {
    if (e is PlatformException) {
      final String? msg = e.message;
      if (msg != null && msg.trim().isNotEmpty) return msg.trim();
    }
    return '$e'.replaceFirst('Exception: ', '');
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 400), (_) => _poll());
  }

  Future<void> playQueue(
    List<MusicTrack> tracks, {
    int startIndex = 0,
    bool autoPlay = true,
    bool resume = true,
  }) async {
    final List<MusicTrack> queue = tracks
        .where((MusicTrack t) => t.key.isNotEmpty)
        .toList(growable: false);
    if (queue.isEmpty) return;
    final int index = startIndex.clamp(0, queue.length - 1);
    state = state.copyWith(queue: queue);
    await _playAt(index, autoPlay: autoPlay, resume: resume, queue: queue);
  }

  void _saveCurrentProgress() {
    final MusicTrack? track = state.current;
    if (track == null || !state.loaded) return;
    ref
        .read(musicMetaProvider.notifier)
        .saveProgress(
          track,
          position: state.position,
          duration: state.duration,
        );
    _lastProgressSave = DateTime.now();
  }

  Future<String> _resolveAudioPath(int index, int seq) async {
    final MusicTrack track = state.queue[index];
    if (track.audioPath.isNotEmpty) return track.audioPath;
    if (track.bvid.isEmpty || track.cid <= 0) {
      throw const FormatException('找不到音频文件');
    }
    state = state.copyWith(statusMessage: '正在缓存音频…');
    int lastPct = -1;
    final String path = await ref
        .read(audioDownloadRepositoryProvider)
        .ensureAudioCached(
          bvid: track.bvid,
          cid: track.cid,
          title: track.title,
          owner: track.owner,
          cover: track.cover,
          onProgress: (int received, int total) {
            if (seq != _loadSeq || total <= 0) return;
            final int pct = (received * 100 ~/ total).clamp(0, 100);
            if (pct == lastPct) return;
            lastPct = pct;
            if (state.current?.key == track.key) {
              state = state.copyWith(statusMessage: '正在缓存音频 $pct%');
            }
          },
        );
    if (seq != _loadSeq) return path;
    // 刚缓存完成的音频同步进本地库，返回音乐库时能显示“已缓存”。
    ref.invalidate(localLibraryProvider);
    final List<MusicTrack> queue = List<MusicTrack>.of(state.queue);
    if (index < queue.length && queue[index].key == track.key) {
      queue[index] = track.copyWith(audioPath: path);
      state = state.copyWith(queue: queue);
    }
    return path;
  }

  Future<void> _playAt(
    int index, {
    bool autoPlay = true,
    bool resume = true,
    List<MusicTrack>? queue,
  }) async {
    final List<MusicTrack> list = queue ?? state.queue;
    if (index < 0 || index >= list.length) return;
    final int seq = ++_loadSeq;
    _saveCurrentProgress();

    final MusicTrack track = list[index];
    final MusicMeta? meta = ref.read(musicMetaProvider)[track.key];
    state = state.copyWith(
      queue: list,
      index: index,
      loading: true,
      loaded: false,
      playing: false,
      completed: false,
      position: Duration.zero,
      duration: Duration(milliseconds: meta?.durationMs ?? track.durationMs),
      statusMessage: '正在准备播放…',
      error: '',
    );
    _completionHandled = false;
    try {
      final String path = await _resolveAudioPath(index, seq);
      if (seq != _loadSeq) return;
      state = state.copyWith(statusMessage: '正在加载音频…');
      AudioPlaybackSnapshot snapshot = await AudioPlayerBridge.load(path);
      if (seq != _loadSeq) return;

      final Duration saved = Duration(milliseconds: meta?.positionMs ?? 0);
      if (resume &&
          saved.inMilliseconds > 1000 &&
          snapshot.duration > Duration.zero &&
          saved < snapshot.duration - const Duration(seconds: 3)) {
        snapshot = await AudioPlayerBridge.seek(saved);
        if (seq != _loadSeq) return;
      }
      if (state.speed != 1.0) {
        snapshot = await AudioPlayerBridge.setSpeed(state.speed);
        if (seq != _loadSeq) return;
      }
      if (autoPlay) {
        snapshot = await AudioPlayerBridge.play();
        if (seq != _loadSeq) return;
      }
      final MusicTrack resolved = state.queue[index];
      state = state.copyWith(
        loading: false,
        loaded: snapshot.loaded,
        playing: snapshot.playing,
        completed: snapshot.completed,
        position: snapshot.position,
        duration: snapshot.duration > Duration.zero
            ? snapshot.duration
            : state.duration,
        statusMessage: '',
        error: '',
      );
      ref
          .read(musicMetaProvider.notifier)
          .markStarted(
            resolved,
            duration: state.duration,
            position: state.position,
          );
      _saveCurrentProgress();
      _startTicker();
    } catch (e) {
      if (seq != _loadSeq) return;
      state = state.copyWith(
        loading: false,
        loaded: false,
        playing: false,
        statusMessage: '',
        error: _friendlyError(e),
      );
    }
  }

  Future<void> _poll() async {
    if (_polling) return;
    if (!state.hasTrack || state.loading) return;
    _polling = true;
    try {
      final AudioPlaybackSnapshot? snapshot = await AudioPlayerBridge.state();
      if (snapshot == null || !state.hasTrack || state.loading) return;
      _applySnapshot(snapshot);
    } catch (_) {
      // 原生播放器尚未就绪或已释放时忽略轮询错误。
    } finally {
      _polling = false;
    }
  }

  void _applySnapshot(AudioPlaybackSnapshot snapshot) {
    if (!snapshot.loaded && !state.loading && state.loaded) return;
    final Duration duration = snapshot.duration > Duration.zero
        ? snapshot.duration
        : state.duration;
    if (snapshot.completed && !_completionHandled) {
      _completionHandled = true;
      state = state.copyWith(
        position: duration,
        duration: duration,
        playing: false,
        completed: true,
      );
      unawaited(_handleCompleted());
      return;
    }
    state = state.copyWith(
      loaded: snapshot.loaded,
      playing: snapshot.playing,
      completed: snapshot.completed,
      position: snapshot.position > duration && duration > Duration.zero
          ? duration
          : snapshot.position,
      duration: duration,
    );
    if (snapshot.playing &&
        DateTime.now().difference(_lastProgressSave) >
            const Duration(seconds: 5)) {
      _saveCurrentProgress();
    }
  }

  Future<void> _handleCompleted() async {
    if (!state.hasTrack) return;
    if (state.mode == PlaybackMode.repeatOne) {
      try {
        await AudioPlayerBridge.seek(Duration.zero);
        _completionHandled = false;
        final AudioPlaybackSnapshot snap = await AudioPlayerBridge.play();
        if (!state.hasTrack) return;
        _applySnapshot(snap);
      } catch (_) {
        // 忽略，停留在完成态。
      }
      return;
    }
    await _advance();
  }

  Future<void> _advance() async {
    final int length = state.queue.length;
    if (length == 0) return;
    if (length == 1) {
      await _playAt(0, autoPlay: true, resume: false);
      return;
    }
    int next;
    if (state.mode == PlaybackMode.shuffle) {
      final math.Random random = math.Random();
      next = random.nextInt(length - 1);
      if (next >= state.index) next += 1;
    } else {
      next = (state.index + 1) % length;
    }
    await _playAt(next, autoPlay: true, resume: false);
  }

  Future<void> toggle() async {
    if (state.loading) return;
    if (!state.hasTrack) return;
    if (state.error.isNotEmpty || !state.loaded) {
      await _playAt(state.index, autoPlay: true);
      return;
    }
    try {
      final AudioPlaybackSnapshot snapshot = state.playing
          ? await AudioPlayerBridge.pause()
          : await AudioPlayerBridge.play();
      _applySnapshot(snapshot);
      if (!state.playing) _saveCurrentProgress();
    } catch (e) {
      state = state.copyWith(error: _friendlyError(e));
    }
  }

  Future<void> play() async {
    if (state.loading || !state.hasTrack) return;
    if (!state.loaded || state.error.isNotEmpty) {
      await _playAt(state.index, autoPlay: true);
      return;
    }
    try {
      final AudioPlaybackSnapshot snapshot = await AudioPlayerBridge.play();
      _applySnapshot(snapshot);
    } catch (e) {
      state = state.copyWith(error: _friendlyError(e));
    }
  }

  Future<void> pause() async {
    if (state.loading || !state.hasTrack) return;
    try {
      final AudioPlaybackSnapshot snapshot = await AudioPlayerBridge.pause();
      _applySnapshot(snapshot);
      _saveCurrentProgress();
    } catch (e) {
      state = state.copyWith(error: _friendlyError(e));
    }
  }

  Future<void> next() async {
    if (state.queue.length <= 1) {
      await seek(Duration.zero);
      if (!state.playing) await play();
      return;
    }
    await _advance();
  }

  Future<void> previous() async {
    if (state.queue.length <= 1) {
      await seek(Duration.zero);
      return;
    }
    if (state.position > const Duration(seconds: 3)) {
      await seek(Duration.zero);
      return;
    }
    if (state.mode == PlaybackMode.shuffle) {
      await _advance();
      return;
    }
    final int prev =
        (state.index - 1 + state.queue.length) % state.queue.length;
    await _playAt(prev, autoPlay: true, resume: false);
  }

  Future<void> seek(Duration target) async {
    if (!state.hasTrack || state.loading) return;
    Duration clamped = target;
    if (clamped < Duration.zero) clamped = Duration.zero;
    if (state.duration > Duration.zero && clamped > state.duration) {
      clamped = state.duration;
    }
    state = state.copyWith(position: clamped, completed: false);
    _completionHandled = false;
    try {
      final AudioPlaybackSnapshot snapshot = await AudioPlayerBridge.seek(
        clamped,
      );
      if (!state.hasTrack) return;
      _applySnapshot(snapshot);
      _saveCurrentProgress();
    } catch (e) {
      state = state.copyWith(error: _friendlyError(e));
    }
  }

  Future<void> seekBy(int deltaMs) {
    return seek(state.position + Duration(milliseconds: deltaMs));
  }

  Future<void> cycleSpeed() async {
    final int index = speeds.indexOf(state.speed);
    final double nextSpeed = speeds[(index + 1) % speeds.length];
    state = state.copyWith(speed: nextSpeed);
    if (!state.loaded) return;
    try {
      final AudioPlaybackSnapshot snapshot = await AudioPlayerBridge.setSpeed(
        nextSpeed,
      );
      _applySnapshot(snapshot);
    } catch (_) {
      // 某些设备不支持变速时保留界面上的选择。
    }
  }

  void cycleMode() {
    final PlaybackMode next = switch (state.mode) {
      PlaybackMode.repeatAll => PlaybackMode.repeatOne,
      PlaybackMode.repeatOne => PlaybackMode.shuffle,
      PlaybackMode.shuffle => PlaybackMode.repeatAll,
    };
    state = state.copyWith(mode: next);
  }

  /// 清空当前播放并释放原生播放器（迷你播放条的关闭按钮）。
  Future<void> dismiss() async {
    _saveCurrentProgress();
    _loadSeq++;
    _ticker?.cancel();
    _ticker = null;
    try {
      await AudioPlayerBridge.stop();
    } catch (_) {
      // 忽略释放失败。
    }
    state = MusicPlayerState(mode: state.mode, speed: state.speed);
  }

  Future<void> dismissIf(String key) async {
    if (state.current?.key == key) {
      await dismiss();
    }
  }
}

final musicPlayerProvider =
    NotifierProvider<MusicPlayerController, MusicPlayerState>(
      MusicPlayerController.new,
    );
