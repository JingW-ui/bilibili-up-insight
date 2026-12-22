import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/platform/download_saver.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/cached_image.dart';
import '../data/audio_player_bridge.dart';
import '../domain/subtitle_document.dart';

/// 应用内音频播放页：播放应用私有缓存里的 m4a，导出到系统下载作为次要操作。
class AudioPlayerPage extends StatefulWidget {
  const AudioPlayerPage({
    super.key,
    required this.audioPath,
    required this.title,
    required this.owner,
    required this.cover,
  });

  final String audioPath;
  final String title;
  final String owner;
  final String cover;

  @override
  State<AudioPlayerPage> createState() => _AudioPlayerPageState();
}

class _AudioPlayerPageState extends State<AudioPlayerPage> {
  static const List<double> _speeds = <double>[0.75, 1.0, 1.25, 1.5, 2.0];

  bool _loading = true;
  String _error = '';
  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;
  bool _playing = false;
  bool _completed = false;
  bool _dragging = false;
  bool _polling = false;
  bool _exporting = false;
  double _speed = 1.0;
  double _dragMs = 0;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    unawaited(AudioPlayerBridge.stop().catchError((Object _) {}));
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final AudioPlaybackSnapshot snapshot = await AudioPlayerBridge.load(
        widget.audioPath,
      );
      if (!mounted) return;
      setState(() {
        _loading = false;
        _applyState(snapshot);
      });
      _startTicker();
    } catch (e) {
      if (!mounted) return;
      final String message = e is PlatformException
          ? (e.message ?? '音频加载失败')
          : '音频加载失败';
      setState(() {
        _loading = false;
        _error = message;
      });
    }
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) => _poll());
  }

  Future<void> _poll() async {
    if (_polling || !mounted) return;
    _polling = true;
    try {
      final AudioPlaybackSnapshot? snapshot = await AudioPlayerBridge.state();
      if (!mounted || snapshot == null) return;
      setState(() => _applyState(snapshot));
    } catch (_) {
      // 页面销毁或原生播放器已释放时忽略轮询错误。
    } finally {
      _polling = false;
    }
  }

  void _applyState(AudioPlaybackSnapshot snapshot) {
    if (snapshot.duration > Duration.zero) {
      _duration = snapshot.duration;
    }
    if (!_dragging) {
      _position = snapshot.position;
      if (_position > _duration && _duration > Duration.zero) {
        _position = _duration;
      }
    }
    _playing = snapshot.playing;
    _completed = snapshot.completed;
    if (snapshot.speed > 0) _speed = snapshot.speed;
  }

  Future<void> _togglePlay() async {
    try {
      final AudioPlaybackSnapshot snapshot = _playing
          ? await AudioPlayerBridge.pause()
          : await AudioPlayerBridge.play();
      if (!mounted) return;
      setState(() => _applyState(snapshot));
    } catch (e) {
      _toast(e is PlatformException ? (e.message ?? '播放失败') : '播放失败');
    }
  }

  Future<void> _seekTo(Duration target) async {
    final Duration clamped = target < Duration.zero
        ? Duration.zero
        : (target > _duration ? _duration : target);
    setState(() {
      _position = clamped;
      _completed = false;
    });
    try {
      final AudioPlaybackSnapshot snapshot = await AudioPlayerBridge.seek(
        clamped,
      );
      if (!mounted) return;
      setState(() => _applyState(snapshot));
    } catch (e) {
      _toast(e is PlatformException ? (e.message ?? '跳转失败') : '跳转失败');
    }
  }

  void _seekBy(int deltaMs) {
    _seekTo(_position + Duration(milliseconds: deltaMs));
  }

  Future<void> _cycleSpeed() async {
    final int index = _speeds.indexOf(_speed);
    final double next = _speeds[(index + 1) % _speeds.length];
    setState(() => _speed = next);
    try {
      final AudioPlaybackSnapshot snapshot = await AudioPlayerBridge.setSpeed(
        next,
      );
      if (!mounted) return;
      setState(() => _applyState(snapshot));
    } catch (_) {
      // 某些设备不支持变速时保留原速。
    }
  }

  Future<void> _export() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final String base = safeFilePart(
        widget.title.trim().isEmpty ? '音频' : widget.title.trim(),
      );
      final String path = await DownloadSaver.saveFile(
        sourcePath: widget.audioPath,
        fileName: '${base}_音频.m4a',
        mimeType: 'audio/mp4',
      );
      if (mounted) _toast('已保存到 $path');
    } catch (e) {
      if (!mounted) return;
      final String message = e is MissingPluginException
          ? '当前设备不支持保存到下载目录'
          : '$e';
      _toast('保存失败：$message');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _fmt(Duration d) {
    final int totalSeconds = d.inSeconds.clamp(0, 359999);
    final int minutes = totalSeconds ~/ 60;
    final int seconds = totalSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  String _speedLabel(double speed) {
    if (speed == 1.25) return '1.25×';
    return '${speed.toStringAsFixed(1)}×';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(leading: const BackButton(), title: const Text('音频播放')),
      body: SafeArea(top: false, child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      );
    }
    if (_error.isNotEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.graphic_eq_rounded,
                size: 34,
                color: AppColors.tertiary,
              ),
              const SizedBox(height: 12),
              Text(
                _error,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.muted,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: _load,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.ink,
                  side: const BorderSide(color: AppColors.borderSoft),
                ),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }

    final double sliderMax = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds.toDouble()
        : 1.0;
    final double sliderValue = (_dragging ? _dragMs : _position.inMilliseconds)
        .clamp(0.0, sliderMax)
        .toDouble();
    final Duration displayPosition = _dragging
        ? Duration(milliseconds: _dragMs.round())
        : _position;

    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 32),
      children: <Widget>[
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: widget.cover.isEmpty
                    ? Container(color: const Color(0xFFF2F2F4))
                    : CachedImage(
                        widget.cover,
                        fit: BoxFit.cover,
                        errorBuilder: (
                          BuildContext context,
                          Object error,
                          StackTrace? stackTrace,
                        ) => Container(color: const Color(0xFFF2F2F4)),
                      ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          widget.title.trim().isEmpty ? '未命名视频' : widget.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          widget.owner.trim().isEmpty ? '应用内缓存 · m4a' : widget.owner,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, color: AppColors.tertiary),
        ),
        const SizedBox(height: 24),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3,
            activeTrackColor: AppColors.pink,
            inactiveTrackColor: const Color(0xFFE9E9EE),
            thumbColor: AppColors.pink,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
          ),
          child: Slider(
            value: sliderValue,
            max: sliderMax,
            onChanged: (double value) {
              setState(() {
                _dragging = true;
                _dragMs = value;
              });
            },
            onChangeEnd: (double value) {
              setState(() => _dragging = false);
              _seekTo(Duration(milliseconds: value.round()));
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                _fmt(displayPosition),
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.tertiary,
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
              Text(
                _fmt(_duration),
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.tertiary,
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            _SkipButton(
              icon: Icons.rotate_left_rounded,
              label: '15 秒',
              onTap: () => _seekBy(-15000),
            ),
            const SizedBox(width: 34),
            GestureDetector(
              onTap: _togglePlay,
              behavior: HitTestBehavior.opaque,
              child: Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(
                  color: AppColors.pink,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _playing
                      ? Icons.pause_rounded
                      : (_completed
                            ? Icons.replay_rounded
                            : Icons.play_arrow_rounded),
                  size: 34,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 34),
            _SkipButton(
              icon: Icons.rotate_right_rounded,
              label: '15 秒',
              onTap: () => _seekBy(15000),
            ),
          ],
        ),
        const SizedBox(height: 26),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            OutlinedButton(
              onPressed: _cycleSpeed,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.ink,
                side: const BorderSide(color: AppColors.borderSoft),
                minimumSize: const Size(78, 38),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(100),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              child: Text(
                _speedLabel(_speed),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.icon(
              onPressed: _exporting ? null : _export,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFF5F5F7),
                foregroundColor: AppColors.ink,
                disabledBackgroundColor: const Color(0xFFF5F5F7),
                disabledForegroundColor: AppColors.tertiary,
                elevation: 0,
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(100),
                ),
              ),
              icon: _exporting
                  ? const SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(strokeWidth: 1.8),
                    )
                  : const Icon(Icons.download_rounded, size: 16),
              label: Text(
                _exporting ? '保存中…' : '保存到本地',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const Center(
          child: Text(
            '播放读取应用内缓存；保存到本地会导出副本',
            style: TextStyle(fontSize: 10.5, color: AppColors.tertiary),
          ),
        ),
      ],
    );
  }
}

class _SkipButton extends StatelessWidget {
  const _SkipButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 26, color: AppColors.ink),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: AppColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
