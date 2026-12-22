import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/platform/download_saver.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/cached_image.dart';
import '../../benchmark/domain/subtitle_analysis.dart' show SubtitleCue;
import '../../music/application/music_player_controller.dart';
import '../../music/domain/music_meta.dart';
import '../../music/domain/music_track.dart';
import '../data/subtitle_extract_repository.dart';
import '../domain/local_asr_cues.dart' show localAsrTrackLan, systemAsrTrackLan;
import '../domain/subtitle_document.dart';
import 'subtitle_viewer_page.dart';

/// 沉浸式音频播放页：纯白极简布局，支持队列、字幕歌词与断点续播。
class AudioPlayerPage extends ConsumerStatefulWidget {
  const AudioPlayerPage({
    super.key,
    this.audioPath = '',
    this.title = '',
    this.owner = '',
    this.cover = '',
    this.bvid = '',
    this.cid = 0,
    this.durationMs = 0,
    this.queue,
    this.initialIndex = 0,
  });

  final String audioPath;
  final String title;
  final String owner;
  final String cover;
  final String bvid;
  final int cid;
  final int durationMs;

  /// 从音乐库进入时传入完整播放队列；为空时按单曲播放 [audioPath]。
  final List<MusicTrack>? queue;
  final int initialIndex;

  @override
  ConsumerState<AudioPlayerPage> createState() => _AudioPlayerPageState();
}

class _AudioPlayerPageState extends ConsumerState<AudioPlayerPage> {
  bool _dragging = false;
  double _dragMs = 0;
  bool _exporting = false;
  bool _showFullLyrics = false;
  String? _lyricsBvid;
  SubtitleDocument? _lyricsDoc;
  bool _lyricsLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensurePlayback());
  }

  void _ensurePlayback() {
    if (!mounted) return;
    final MusicPlayerController controller = ref.read(
      musicPlayerProvider.notifier,
    );
    final MusicPlayerState state = ref.read(musicPlayerProvider);
    final List<MusicTrack>? queue = widget.queue;
    if (queue != null && queue.isNotEmpty) {
      final int index = widget.initialIndex.clamp(0, queue.length - 1);
      final MusicTrack target = queue[index];
      if (state.current?.key != target.key ||
          (!state.loading && !state.loaded)) {
        unawaited(controller.playQueue(queue, startIndex: index, resume: true));
      }
      return;
    }
    if (widget.audioPath.isEmpty) return;
    final MusicTrack single = MusicTrack(
      bvid: widget.bvid,
      cid: widget.cid,
      title: widget.title,
      owner: widget.owner,
      cover: widget.cover,
      audioPath: widget.audioPath,
      durationMs: widget.durationMs,
    );
    if (state.current?.key != single.key || (!state.loading && !state.loaded)) {
      unawaited(controller.playQueue(<MusicTrack>[single]));
    }
  }

  SubtitleDocument? _pickCachedDoc(
    SubtitleExtractRepository repo,
    String bvid,
  ) {
    final SubtitleSource? source = repo.loadCachedSource(bvid);
    if (source != null) {
      final List<SubtitleTrackOption> tracks =
          List<SubtitleTrackOption>.of(source.tracks)..sort(
            (SubtitleTrackOption a, SubtitleTrackOption b) =>
                a.preferenceRank.compareTo(b.preferenceRank),
          );
      for (final SubtitleTrackOption track in tracks) {
        final SubtitleDocument? doc = repo.loadCachedDocument(bvid, track.lan);
        if (doc != null && doc.cues.isNotEmpty) return doc;
      }
    }
    for (final String lan in <String>[localAsrTrackLan, systemAsrTrackLan]) {
      final SubtitleDocument? doc = repo.loadCachedDocument(bvid, lan);
      if (doc != null && doc.cues.isNotEmpty) return doc;
    }
    return null;
  }

  Future<void> _loadLyrics(String bvid) async {
    if (_lyricsLoading || _lyricsBvid == bvid) return;
    _lyricsLoading = true;
    SubtitleDocument? doc;
    try {
      doc = _pickCachedDoc(ref.read(subtitleExtractRepositoryProvider), bvid);
    } catch (_) {
      doc = null;
    }
    if (!mounted) return;
    setState(() {
      _lyricsBvid = bvid;
      _lyricsDoc = doc;
      _lyricsLoading = false;
    });
  }

  int _activeCueIndex(List<SubtitleCue> cues, double seconds) {
    int index = -1;
    for (int i = 0; i < cues.length; i++) {
      if (cues[i].from <= seconds + 0.08) {
        index = i;
      } else {
        break;
      }
    }
    return index;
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

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _export() async {
    if (_exporting) return;
    final MusicTrack? track = ref.read(musicPlayerProvider).current;
    if (track == null) return;
    if (track.audioPath.isEmpty) {
      _toast('音频尚未缓存完成');
      return;
    }
    setState(() => _exporting = true);
    try {
      final String base = safeFilePart(track.displayTitle);
      final String path = await DownloadSaver.saveFile(
        sourcePath: track.audioPath,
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

  void _showMoreSheet(MusicTrack track) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 34,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.borderSoft,
                    borderRadius: BorderRadius.circular(100),
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  leading: const Icon(
                    Icons.download_rounded,
                    color: AppColors.ink,
                  ),
                  title: Text(
                    _exporting ? '保存中…' : '保存到本地',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(_export());
                  },
                ),
                if (track.bvid.isNotEmpty)
                  ListTile(
                    leading: const Icon(
                      Icons.subtitles_rounded,
                      color: AppColors.ink,
                    ),
                    title: const Text(
                      '查看字幕文稿',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      Navigator.of(context, rootNavigator: true).push<void>(
                        MaterialPageRoute<void>(
                          builder: (BuildContext context) => SubtitleViewerPage(
                            bvid: track.bvid,
                            initialTitle: track.title,
                          ),
                        ),
                      );
                    },
                  ),
                ListTile(
                  leading: const Icon(
                    Icons.stop_circle_outlined,
                    color: AppColors.muted,
                  ),
                  title: const Text(
                    '结束播放',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.muted,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(_dismissAndClose());
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _dismissAndClose() async {
    await ref.read(musicPlayerProvider.notifier).dismiss();
    if (mounted) Navigator.of(context).maybePop();
  }

  void _showQueueSheet(MusicPlayerState player) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.66,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 10, 6),
                  child: Row(
                    children: <Widget>[
                      const Text(
                        '播放队列',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${player.queue.length} 首 · ${player.mode.label}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.tertiary,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: const Icon(
                          Icons.close_rounded,
                          size: 20,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: AppColors.borderSoft),
                Flexible(
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    itemCount: player.queue.length,
                    itemBuilder: (BuildContext context, int i) {
                      final MusicTrack t = player.queue[i];
                      final bool active = i == player.index;
                      return ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 2,
                        ),
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 40,
                            height: 40,
                            child: _Cover(
                              url: t.cover,
                              placeholderColor: const Color(0xFFF2F2F4),
                            ),
                          ),
                        ),
                        title: Text(
                          t.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: active
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: active ? AppColors.pinkDark : AppColors.ink,
                          ),
                        ),
                        subtitle: Text(
                          t.owner.trim().isEmpty ? '未知 UP 主' : t.owner,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: AppColors.tertiary,
                          ),
                        ),
                        trailing: active
                            ? const Icon(
                                Icons.graphic_eq_rounded,
                                size: 18,
                                color: AppColors.pinkDark,
                              )
                            : null,
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          unawaited(
                            ref
                                .read(musicPlayerProvider.notifier)
                                .playQueue(
                                  player.queue,
                                  startIndex: i,
                                  resume: true,
                                ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final MusicPlayerState player = ref.watch(musicPlayerProvider);
    final MusicPlayerController controller = ref.read(
      musicPlayerProvider.notifier,
    );
    final MusicTrack? current = player.current;
    final Map<String, MusicMeta> metas = ref.watch(musicMetaProvider);
    final bool favorite =
        current != null && (metas[current.key]?.favorite ?? current.favorite);

    if (current != null &&
        current.bvid.isNotEmpty &&
        current.bvid != _lyricsBvid &&
        !_lyricsLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_loadLyrics(current.bvid));
      });
    }
    final SubtitleDocument? doc = current != null && current.bvid == _lyricsBvid
        ? _lyricsDoc
        : null;
    final List<SubtitleCue> cues = doc?.cues ?? const <SubtitleCue>[];
    final double seconds = player.position.inMilliseconds / 1000.0;
    final int activeCue = _activeCueIndex(cues, seconds);

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _TopBar(
              onMore: current == null ? null : () => _showMoreSheet(current),
            ),
            Expanded(
              child: current == null
                  ? _buildNoTrack()
                  : player.loading
                  ? _buildLoading(player, current)
                  : player.error.isNotEmpty
                  ? _buildError(player, current)
                  : _buildPlayer(
                      player,
                      current,
                      controller,
                      doc,
                      cues,
                      seconds,
                      activeCue,
                      favorite,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoTrack() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              Icons.graphic_eq_rounded,
              size: 34,
              color: AppColors.tertiary,
            ),
            const SizedBox(height: 12),
            const Text(
              '还没有正在播放的内容',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              '去音乐库或字幕页选一条视频开始听吧。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppColors.tertiary),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => Navigator.of(context).maybePop(),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.ink,
                side: const BorderSide(color: AppColors.borderSoft),
              ),
              child: const Text('返回'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoading(MusicPlayerState player, MusicTrack current) {
    final String status = player.statusMessage.trim().isEmpty
        ? '正在准备播放…'
        : player.statusMessage.trim();
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                width: 152,
                height: 152,
                child: _Cover(
                  url: current.cover,
                  placeholderColor: const Color(0xFFF2F2F4),
                ),
              ),
            ),
            const SizedBox(height: 22),
            Text(
              current.displayTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 18),
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              status,
              style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildError(MusicPlayerState player, MusicTrack current) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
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
              current.displayTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              player.error,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.muted,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => unawaited(
                ref
                    .read(musicPlayerProvider.notifier)
                    .playQueue(
                      player.queue,
                      startIndex: player.index,
                      resume: false,
                    ),
              ),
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

  Widget _buildPlayer(
    MusicPlayerState player,
    MusicTrack track,
    MusicPlayerController controller,
    SubtitleDocument? doc,
    List<SubtitleCue> cues,
    double seconds,
    int activeCue,
    bool favorite,
  ) {
    final double sliderMax = player.duration.inMilliseconds > 0
        ? player.duration.inMilliseconds.toDouble()
        : 1.0;
    final double sliderValue =
        (_dragging ? _dragMs : player.position.inMilliseconds)
            .clamp(0.0, sliderMax)
            .toDouble();
    final Duration displayPosition = _dragging
        ? Duration(milliseconds: _dragMs.round())
        : player.position;
    final bool hasLyrics = cues.isNotEmpty;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double coverSize = math
            .min(constraints.maxWidth - 72, constraints.maxHeight * 0.38)
            .clamp(190.0, 320.0)
            .toDouble();
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 18),
          physics: const BouncingScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - 22).clamp(0, double.infinity),
            ),
            child: IntrinsicHeight(
              child: Column(
                children: <Widget>[
                  const SizedBox(height: 4),
                  SizedBox(
                    height: coverSize + 18,
                    child: _showFullLyrics && hasLyrics
                        ? _buildFullLyrics(cues, activeCue)
                        : GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: hasLyrics
                                ? () => setState(() => _showFullLyrics = true)
                                : null,
                            child: Center(
                              child: Container(
                                width: coverSize,
                                height: coverSize,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(22),
                                  boxShadow: const <BoxShadow>[
                                    BoxShadow(
                                      color: Color(0x12000000),
                                      blurRadius: 28,
                                      offset: Offset(0, 12),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(22),
                                  child: _Cover(
                                    url: track.cover,
                                    placeholderColor: const Color(0xFFF2F2F4),
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                track.displayTitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.ink,
                                  height: 1.3,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                track.owner.trim().isEmpty
                                    ? '未知 UP 主'
                                    : track.owner.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: favorite ? '取消喜欢' : '喜欢',
                          onPressed: () => ref
                              .read(musicMetaProvider.notifier)
                              .toggleFavorite(track),
                          padding: const EdgeInsets.all(4),
                          constraints: const BoxConstraints(
                            minWidth: 38,
                            minHeight: 38,
                          ),
                          icon: Icon(
                            favorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            size: 22,
                            color: favorite ? AppColors.pink : AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (hasLyrics && !_showFullLyrics) ...<Widget>[
                    const SizedBox(height: 12),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _showFullLyrics = true),
                      child: _buildLyricPreview(cues, activeCue),
                    ),
                  ],
                  const Spacer(),
                  const SizedBox(height: 14),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2.5,
                      activeTrackColor: AppColors.ink,
                      inactiveTrackColor: const Color(0xFFE8E8EC),
                      thumbColor: AppColors.ink,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 5,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 14,
                      ),
                      overlayColor: const Color(0x11000000),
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
                        unawaited(
                          controller.seek(
                            Duration(milliseconds: value.round()),
                          ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Text(
                          _fmt(displayPosition),
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: AppColors.tertiary,
                            fontFeatures: <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                        Text(
                          _fmt(player.duration),
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: AppColors.tertiary,
                            fontFeatures: <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      _ModeButton(
                        mode: player.mode,
                        onTap: () {
                          controller.cycleMode();
                          _toast(ref.read(musicPlayerProvider).mode.label);
                        },
                      ),
                      IconButton(
                        tooltip: '上一首',
                        onPressed: () => unawaited(controller.previous()),
                        padding: const EdgeInsets.all(6),
                        icon: const Icon(
                          Icons.skip_previous_rounded,
                          size: 34,
                          color: AppColors.ink,
                        ),
                      ),
                      GestureDetector(
                        onTap: () => unawaited(controller.toggle()),
                        behavior: HitTestBehavior.opaque,
                        child: Container(
                          width: 60,
                          height: 60,
                          decoration: const BoxDecoration(
                            color: AppColors.ink,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            player.playing
                                ? Icons.pause_rounded
                                : (player.completed
                                      ? Icons.replay_rounded
                                      : Icons.play_arrow_rounded),
                            size: 32,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '下一首',
                        onPressed: () => unawaited(controller.next()),
                        padding: const EdgeInsets.all(6),
                        icon: const Icon(
                          Icons.skip_next_rounded,
                          size: 34,
                          color: AppColors.ink,
                        ),
                      ),
                      IconButton(
                        tooltip: '播放队列',
                        onPressed: () => _showQueueSheet(player),
                        padding: const EdgeInsets.all(6),
                        icon: const Icon(
                          Icons.queue_music_rounded,
                          size: 24,
                          color: AppColors.ink,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      _SmallControl(
                        icon: Icons.rotate_left_rounded,
                        label: '15 秒',
                        onTap: () => unawaited(controller.seekBy(-15000)),
                      ),
                      const SizedBox(width: 26),
                      GestureDetector(
                        onTap: () => unawaited(controller.cycleSpeed()),
                        behavior: HitTestBehavior.opaque,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(100),
                            border: Border.all(color: AppColors.borderSoft),
                          ),
                          child: Text(
                            _speedLabel(player.speed),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 26),
                      _SmallControl(
                        icon: Icons.rotate_right_rounded,
                        label: '15 秒',
                        onTap: () => unawaited(controller.seekBy(15000)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLyricPreview(List<SubtitleCue> cues, int activeCue) {
    final int index = activeCue < 0 ? 0 : activeCue.clamp(0, cues.length - 1);
    final String line = cues[index].content.trim();
    final String? next = index + 1 < cues.length
        ? cues[index + 1].content.trim()
        : null;
    return SizedBox(
      height: 46,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            line,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          if (next != null && next.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              next,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11.5, color: AppColors.tertiary),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFullLyrics(List<SubtitleCue> cues, int activeCue) {
    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            const Text(
              '字幕歌词',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.muted,
              ),
            ),
            const Spacer(),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _showFullLyrics = false),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Text(
                  '收起',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.tertiary,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(
          child: _LyricsList(
            cues: cues,
            activeIndex: activeCue,
            onSeek: (double from) {
              unawaited(
                ref
                    .read(musicPlayerProvider.notifier)
                    .seek(Duration(milliseconds: (from * 1000).round())),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({this.onMore});

  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: '收起',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 28,
              color: AppColors.ink,
            ),
          ),
          const Expanded(
            child: Center(
              child: Text(
                '正在播放',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.muted,
                  letterSpacing: 0.2,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: '更多',
            onPressed: onMore,
            icon: const Icon(
              Icons.more_horiz_rounded,
              size: 24,
              color: AppColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.url, required this.placeholderColor});

  final String url;
  final Color placeholderColor;

  @override
  Widget build(BuildContext context) {
    final Widget placeholder = ColoredBox(
      color: placeholderColor,
      child: const Center(
        child: Icon(
          Icons.music_note_rounded,
          size: 28,
          color: AppColors.tertiary,
        ),
      ),
    );
    if (url.trim().isEmpty) return placeholder;
    return CachedImage(
      url,
      fit: BoxFit.cover,
      errorBuilder: (
        BuildContext context,
        Object error,
        StackTrace? stackTrace,
      ) => placeholder,
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({required this.mode, required this.onTap});

  final PlaybackMode mode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: mode.label,
      onPressed: onTap,
      padding: const EdgeInsets.all(6),
      icon: Icon(
        switch (mode) {
          PlaybackMode.repeatAll => Icons.repeat_rounded,
          PlaybackMode.repeatOne => Icons.repeat_one_rounded,
          PlaybackMode.shuffle => Icons.shuffle_rounded,
        },
        size: 22,
        color: AppColors.ink,
      ),
    );
  }
}

class _SmallControl extends StatelessWidget {
  const _SmallControl({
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
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 18, color: AppColors.muted),
            const SizedBox(width: 3),
            Text(
              label,
              style: const TextStyle(
                fontSize: 11,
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

class _LyricsList extends StatefulWidget {
  const _LyricsList({
    required this.cues,
    required this.activeIndex,
    required this.onSeek,
  });

  final List<SubtitleCue> cues;
  final int activeIndex;
  final ValueChanged<double> onSeek;

  @override
  State<_LyricsList> createState() => _LyricsListState();
}

class _LyricsListState extends State<_LyricsList> {
  late List<GlobalKey> _keys;
  int _lastScrolled = -1;

  @override
  void initState() {
    super.initState();
    _keys = List<GlobalKey>.generate(widget.cues.length, (_) => GlobalKey());
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToActive());
  }

  @override
  void didUpdateWidget(covariant _LyricsList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cues.length != widget.cues.length) {
      _keys = List<GlobalKey>.generate(widget.cues.length, (_) => GlobalKey());
      _lastScrolled = -1;
    }
    if (oldWidget.activeIndex != widget.activeIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToActive());
    }
  }

  void _scrollToActive() {
    if (!mounted) return;
    final int index = widget.activeIndex;
    if (index < 0 || index >= _keys.length || index == _lastScrolled) return;
    _lastScrolled = index;
    final BuildContext? ctx = _keys[index].currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.42,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 70),
      physics: const BouncingScrollPhysics(),
      itemCount: widget.cues.length,
      itemBuilder: (BuildContext context, int i) {
        final SubtitleCue cue = widget.cues[i];
        final bool active = i == widget.activeIndex;
        return GestureDetector(
          key: _keys[i],
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onSeek(cue.from),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              cue.content.trim(),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: active ? 15.5 : 13,
                fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                color: active ? AppColors.ink : AppColors.tertiary,
                height: 1.45,
              ),
            ),
          ),
        );
      },
    );
  }
}
