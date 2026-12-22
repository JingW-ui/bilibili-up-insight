import 'package:flutter/services.dart';

/// 原生 MediaPlayer 播放桥：只做本地缓存音频的播放/暂停/进度/倍速，
/// 不引入额外播放器依赖，避免 APK 体积增长。
class AudioPlaybackSnapshot {
  const AudioPlaybackSnapshot({
    required this.loaded,
    required this.position,
    required this.duration,
    required this.playing,
    required this.completed,
    required this.speed,
  });

  final bool loaded;
  final Duration position;
  final Duration duration;
  final bool playing;
  final bool completed;
  final double speed;

  static AudioPlaybackSnapshot fromMap(Map<dynamic, dynamic> map) {
    return AudioPlaybackSnapshot(
      loaded: map['loaded'] == true,
      position: Duration(
        milliseconds: (map['positionMs'] as num?)?.toInt() ?? 0,
      ),
      duration: Duration(
        milliseconds: (map['durationMs'] as num?)?.toInt() ?? 0,
      ),
      playing: map['playing'] == true,
      completed: map['completed'] == true,
      speed: (map['speed'] as num?)?.toDouble() ?? 1.0,
    );
  }
}

class AudioPlayerBridge {
  const AudioPlayerBridge._();

  static const MethodChannel _channel = MethodChannel(
    'com.jingwui.bili_benchmark/audio_player',
  );

  static Future<AudioPlaybackSnapshot> load(String path) async {
    final Map<dynamic, dynamic>? map = await _channel.invokeMapMethod(
      'load',
      <String, dynamic>{'path': path},
    );
    return AudioPlaybackSnapshot.fromMap(map ?? const <String, dynamic>{});
  }

  static Future<AudioPlaybackSnapshot> play() async {
    final Map<dynamic, dynamic>? map = await _channel.invokeMapMethod('play');
    return AudioPlaybackSnapshot.fromMap(map ?? const <String, dynamic>{});
  }

  static Future<AudioPlaybackSnapshot> pause() async {
    final Map<dynamic, dynamic>? map = await _channel.invokeMapMethod('pause');
    return AudioPlaybackSnapshot.fromMap(map ?? const <String, dynamic>{});
  }

  static Future<AudioPlaybackSnapshot> seek(Duration position) async {
    final Map<dynamic, dynamic>? map = await _channel.invokeMapMethod(
      'seek',
      <String, dynamic>{'positionMs': position.inMilliseconds},
    );
    return AudioPlaybackSnapshot.fromMap(map ?? const <String, dynamic>{});
  }

  static Future<AudioPlaybackSnapshot> setSpeed(double speed) async {
    final Map<dynamic, dynamic>? map = await _channel.invokeMapMethod(
      'setSpeed',
      <String, dynamic>{'speed': speed},
    );
    return AudioPlaybackSnapshot.fromMap(map ?? const <String, dynamic>{});
  }

  static Future<AudioPlaybackSnapshot?> state() async {
    final Map<dynamic, dynamic>? map = await _channel.invokeMapMethod('state');
    if (map == null) return null;
    return AudioPlaybackSnapshot.fromMap(map);
  }

  static Future<void> stop() async {
    await _channel.invokeMethod<void>('stop');
  }
}
