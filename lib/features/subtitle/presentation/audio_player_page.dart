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
  List<SubtitleCue> _lyricCues = const <SubtitleCue>[];
  bool _lyricsLoading = false;
  String _lyricsError = '';
  int _lyricsSeq = 0;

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

  static final RegExp _lyricNoisePattern = RegExp(
    r'^[\s\[\(（【]*(音乐|掌声|笑声|欢呼声|纯音乐|music|applause|laughter|instrumental|bgm)[\s\]\)）】]*$',
    caseSensitive: false,
  );
  static final RegExp _latinPunctPattern = RegExp(r'[,\.!\?;:"\(\)\[\]\{\}]');
  static final RegExp _lyricPunctPattern = RegExp(
    r'[\p{P}\p{S}]',
    unicode: true,
  );
  static final RegExp _apostrophePattern = RegExp(r"(\w)['’](\w)");

  /// 把字幕台词整理成音乐软件里的歌词行：去掉标点、符号和「掌声」等舞台提示。
  static String _cleanLyricText(String raw) {
    String text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty || _lyricNoisePattern.hasMatch(text)) return '';
    // 英文标点换成空格，避免把两个单词直接粘在一起。
    text = text.replaceAll(_latinPunctPattern, ' ');
    // 保护 don't / it's 这类英文缩写里的撇号。
    text = text.replaceAllMapped(
      _apostrophePattern,
      (Match m) => '${m[1]}\u0001${m[2]}',
    );
    text = text.replaceAll(_lyricPunctPattern, '');
    text = text.replaceAll('\u0001', "'");
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static List<SubtitleCue> _lyricsFromCues(List<SubtitleCue> raw) {
    final List<SubtitleCue> out = <SubtitleCue>[];
    for (final SubtitleCue cue in raw) {
      final String text = _cleanLyricText(cue.content);
      if (text.isEmpty) continue;
      if (out.isNotEmpty &&
          out.last.content == text &&
          (cue.from - out.last.to).abs() < 0.8) {
        out[out.length - 1] = SubtitleCue(
          from: out.last.from,
          to: cue.to > out.last.to ? cue.to : out.last.to,
          content: text,
        );
        continue;
      }
      out.add(SubtitleCue(from: cue.from, to: cue.to, content: text));
    }
    return out;
  }

  Future<void> _loadLyrics(String bvid, {bool force = false}) async {
    if (bvid.isEmpty) return;
    if (!force &&
        _lyricsBvid == bvid &&
        (_lyricsLoading || _lyricsDoc != null)) {
      return;
    }
    final int seq = ++_lyricsSeq;
    if (mounted) {
      setState(() {
        _lyricsBvid = bvid;
        _lyricsDoc = null;
        _lyricCues = const <SubtitleCue>[];
        _lyricsLoading = true;
        _lyricsError = '';
        _showFullLyrics = false;
      });
    }
    final SubtitleExtractRepository repo = ref.read(
      subtitleExtractRepositoryProvider,
    );
    SubtitleDocument? doc;
    String error = '';
    try {
      doc = _pickCachedDoc(repo, bvid);
    } catch (_) {
      doc = null;
    }
    if (doc == null) {
      try {
        final SubtitleSource source = await repo.fetchSource(bvid);
        final List<SubtitleTrackOption> tracks =
            List<SubtitleTrackOption>.of(source.tracks)
              ..removeWhere(
                (SubtitleTrackOption t) =>
                    t.lan.startsWith('local-') || t.subtitleUrl.isEmpty,
              )
              ..sort(
                (SubtitleTrackOption a, SubtitleTrackOption b) =>
                    a.preferenceRank.compareTo(b.preferenceRank),
              );
        SubtitleDocument? partial;
        for (final SubtitleTrackOption track in tracks) {
          if (!mounted || seq != _lyricsSeq) return;
          try {
            final SubtitleDocument candidate = await repo.fetchDocument(
              source,
              track,
              force: true,
            );
            if (candidate.cues.isEmpty) continue;
            if (!candidate.isIncomplete) {
              doc = candidate;
              break;
            }
            partial ??= candidate;
          } catch (_) {
            // 单个字幕轨失败时尝试下一条。
          }
        }
        doc ??= partial;
        if (doc == null && tracks.isNotEmpty) {
          error = '字幕下载失败，请稍后重试';
        }
      } catch (_) {
        error = '歌词获取失败，请检查网络后重试';
      }
    }
    if (!mounted || seq != _lyricsSeq) return;
    final List<SubtitleCue> lyricCues = _lyricsFromCues(
      doc?.cues ?? const <SubtitleCue>[],
    );
    setState(() {
      _lyricsDoc = doc;
      _lyricCues = lyricCues;
      _lyricsLoading = false;
      _lyricsError = doc == null ? error : '';
    });
  }

  Future<void> _openSubtitleForLyrics(MusicTrack track) async {
    if (track.bvid.isEmpty) return;
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            SubtitleViewerPage(bvid: track.bvid, initialTitle: track.title),
      ),
    );
    if (mounted) unawaited(_loadLyrics(track.bvid, force: true));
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
    final List<SubtitleCue> cues =
        current != null &&
            current.bvid.isNotEmpty &&
            current.bvid == _lyricsBvid
        ? _lyricCues
        : const <SubtitleCue>[];
    final double seconds =
        (_dragging ? _dragMs : player.position.inMilliseconds.toDouble()) /
        1000.0;
    final int activeCue = _activeCueIndex(cues, seconds);
    final bool lyricsPending =
        _lyricsLoading ||
        (current != null &&
            current.bvid.isNotEmpty &&
            current.bvid != _lyricsBvid);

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
                      cues,
                      seconds,
                      activeCue,
                      favorite,
                      lyricsPending,
                      _lyricsError,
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
    List<SubtitleCue> cues,
    double seconds,
    int activeCue,
    bool favorite,
    bool lyricsPending,
    String lyricsError,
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
    final bool lyricsMode = _showFullLyrics && hasLyrics;
    final Widget controls = _buildTransportControls(
      player: player,
      controller: controller,
      sliderValue: sliderValue,
      sliderMax: sliderMax,
      displayPosition: displayPosition,
    );

    if (lyricsMode) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 18),
        child: Column(
          children: <Widget>[
            const SizedBox(height: 4),
            _buildLyricsHeader(track),
            const SizedBox(height: 4),
            Expanded(
              child: _FullLyricsList(
                cues: cues,
                activeIndex: activeCue,
                onSeek: (double from) {
                  final MusicPlayerController controller = ref.read(
                    musicPlayerProvider.notifier,
                  );
                  unawaited(() async {
                    await controller.seek(
                      Duration(milliseconds: (from * 1000).round()),
                    );
                    if (!mounted) return;
                    if (!ref.read(musicPlayerProvider).playing) {
                      await controller.play();
                    }
                  }());
                },
                onCollapse: () {
                  if (mounted) setState(() => _showFullLyrics = false);
                },
              ),
            ),
            const SizedBox(height: 6),
            controls,
          ],
        ),
      );
    }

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
                    child: GestureDetector(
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
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 168,
                    child: hasLyrics
                        ? GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setState(() => _showFullLyrics = true),
                            child: _CompactLyrics(
                              cues: cues,
                              activeIndex: activeCue,
                            ),
                          )
                        : _buildLyricsPlaceholder(
                            track,
                            lyricsPending,
                            lyricsError,
                          ),
                  ),
                  const Spacer(),
                  const SizedBox(height: 14),
                  controls,
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTransportControls({
    required MusicPlayerState player,
    required MusicPlayerController controller,
    required double sliderValue,
    required double sliderMax,
    required Duration displayPosition,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2.5,
            activeTrackColor: AppColors.ink,
            inactiveTrackColor: const Color(0xFFE8E8EC),
            thumbColor: AppColors.ink,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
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
              unawaited(controller.seek(Duration(milliseconds: value.round())));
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
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
              Text(
                _fmt(player.duration),
                style: const TextStyle(
                  fontSize: 10.5,
                  color: AppColors.tertiary,
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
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
    );
  }

  Widget _buildLyricsHeader(MusicTrack track) {
    return Row(
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 42,
            height: 42,
            child: _Cover(
              url: track.cover,
              placeholderColor: const Color(0xFFF2F2F4),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                track.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                track.owner.trim().isEmpty ? '未知 UP 主' : track.owner.trim(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
              ),
            ],
          ),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _showFullLyrics = false),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  '收起',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.tertiary,
                  ),
                ),
                SizedBox(width: 1),
                Icon(
                  Icons.keyboard_arrow_up_rounded,
                  size: 16,
                  color: AppColors.tertiary,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLyricsPlaceholder(MusicTrack track, bool loading, String error) {
    if (loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.tertiary,
              ),
            ),
            SizedBox(height: 9),
            Text(
              '正在加载歌词…',
              style: TextStyle(fontSize: 12, color: AppColors.tertiary),
            ),
          ],
        ),
      );
    }
    String title = '暂无歌词';
    String subtitle = '该视频没有可用字幕，可在字幕页生成';
    String? actionLabel;
    VoidCallback? action;
    if (error.isNotEmpty) {
      title = '歌词加载失败';
      subtitle = error;
      actionLabel = '重试';
      action = () => unawaited(_loadLyrics(track.bvid, force: true));
    } else if (track.bvid.isEmpty) {
      subtitle = '本地音频暂无关联的视频字幕';
    } else {
      actionLabel = '去字幕页生成';
      action = () => unawaited(_openSubtitleForLyrics(track));
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.tertiary,
              height: 1.35,
            ),
          ),
          if (actionLabel != null && action != null) ...<Widget>[
            const SizedBox(height: 4),
            TextButton(
              onPressed: action,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.pinkDark,
                minimumSize: const Size(0, 28),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: Text(actionLabel),
            ),
          ],
        ],
      ),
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

class _CompactLyrics extends StatelessWidget {
  const _CompactLyrics({required this.cues, required this.activeIndex});

  final List<SubtitleCue> cues;
  final int activeIndex;

  @override
  Widget build(BuildContext context) {
    final int center = activeIndex < 0
        ? 0
        : activeIndex.clamp(0, cues.length - 1);
    Widget row(int offset) {
      final int index = center + offset;
      if (index < 0 || index >= cues.length) {
        return SizedBox(height: offset == 0 ? 48 : 30);
      }
      final String text = cues[index].content.trim();
      if (offset == 0) {
        return SizedBox(
          height: 48,
          child: Center(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 17.5,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
                height: 1.25,
              ),
            ),
          ),
        );
      }
      final int distance = offset.abs();
      final Color color = distance == 1
          ? AppColors.muted.withValues(alpha: 0.9)
          : AppColors.tertiary.withValues(alpha: 0.62);
      return SizedBox(
        height: 30,
        child: Center(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: distance == 1 ? 13.5 : 13,
              fontWeight: FontWeight.w500,
              color: color,
              height: 1.3,
            ),
          ),
        ),
      );
    }

    return ClipRect(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (Widget? current, List<Widget> previous) => Stack(
            alignment: Alignment.center,
            children: <Widget>[...previous, ?current],
          ),
          transitionBuilder: (Widget child, Animation<double> animation) {
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.08),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            );
          },
          child: SizedBox(
            key: ValueKey<int>(center),
            height: 168,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[row(-2), row(-1), row(0), row(1), row(2)],
            ),
          ),
        ),
      ),
    );
  }
}

class _LyricMetrics {
  const _LyricMetrics({
    required this.heights,
    required this.offsets,
    required this.total,
  });

  final List<double> heights;
  final List<double> offsets;
  final double total;
}

class _FullLyricsList extends StatefulWidget {
  const _FullLyricsList({
    required this.cues,
    required this.activeIndex,
    required this.onSeek,
    this.onCollapse,
  });

  final List<SubtitleCue> cues;
  final int activeIndex;
  final ValueChanged<double> onSeek;
  final VoidCallback? onCollapse;

  @override
  State<_FullLyricsList> createState() => _FullLyricsListState();
}

class _FullLyricsListState extends State<_FullLyricsList> {
  static const double _rowMarginH = 4;
  static const double _rowMarginV = 3;
  static const double _rowPaddingH = 10;
  static const double _rowPaddingV = 10;
  static const double _sideWidth = 44;
  static const double _collapsePull = 52;

  final ScrollController _controller = ScrollController();
  _LyricMetrics? _metrics;
  int _lastScrolled = -99;
  List<SubtitleCue>? _lastCues;
  double _lastWidth = 0;
  double _lastViewport = 0;
  bool _autoFollow = true;
  bool _userScrolling = false;
  bool _pullToCollapse = false;
  bool _browsing = false;
  int? _previewIndex;
  int _lastHapticMs = 0;

  @override
  void didUpdateWidget(covariant _FullLyricsList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.cues, oldWidget.cues)) {
      _resetToFollow();
      _lastScrolled = -99;
      _lastCues = null;
    }
  }

  void _resetToFollow() {
    _autoFollow = true;
    _userScrolling = false;
    _pullToCollapse = false;
    _browsing = false;
    _previewIndex = null;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  static TextStyle _style(bool active) => active
      ? const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w800,
          color: AppColors.ink,
          height: 1.35,
        )
      : TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: AppColors.tertiary.withValues(alpha: 0.82),
          height: 1.5,
        );

  static String _formatTime(double seconds) {
    final int total = seconds.isFinite && seconds > 0 ? seconds.round() : 0;
    final int minutes = total ~/ 60;
    final int secs = total % 60;
    return '${minutes.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  _LyricMetrics _measure(double width, TextScaler textScaler) {
    final double maxWidth = math.max(
      80.0,
      width - (_rowMarginH * 2 + _rowPaddingH * 2 + _sideWidth * 2),
    );
    final List<double> heights = <double>[];
    final List<double> offsets = <double>[];
    double y = 0;
    for (int i = 0; i < widget.cues.length; i++) {
      final String text = widget.cues[i].content.trim();
      // 统一按高亮样式测量，避免当前句/预览句切换时行高变化造成列表跳动。
      final TextPainter painter = TextPainter(
        text: TextSpan(text: text.isEmpty ? ' ' : text, style: _style(true)),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        maxLines: 3,
        ellipsis: '…',
        textScaler: textScaler,
      )..layout(maxWidth: maxWidth);
      final double h = painter.height + _rowPaddingV * 2 + _rowMarginV * 2;
      heights.add(h);
      offsets.add(y);
      y += h;
    }
    return _LyricMetrics(heights: heights, offsets: offsets, total: y);
  }

  void _centerIndex(int index, {required bool animate}) {
    if (!mounted || !_controller.hasClients) return;
    final _LyricMetrics? metrics = _metrics;
    if (metrics == null || index < 0 || index >= metrics.offsets.length) {
      return;
    }
    final ScrollPosition position = _controller.position;
    // 列表上下各留了半屏 padding，让任意一行都能滚到视口中央。
    final double target = (metrics.offsets[index] + metrics.heights[index] / 2)
        .clamp(0.0, position.maxScrollExtent)
        .toDouble();
    if ((_controller.offset - target).abs() < 0.5) return;
    if (animate) {
      unawaited(
        _controller.animateTo(
          target,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        ),
      );
    } else {
      _controller.jumpTo(target);
    }
  }

  void _scrollToActive({required bool animate}) {
    if (!mounted || !_controller.hasClients || !_autoFollow || _userScrolling) {
      return;
    }
    _centerIndex(widget.activeIndex, animate: animate);
  }

  int _indexAtOffset(double offset) {
    final _LyricMetrics? metrics = _metrics;
    if (metrics == null || metrics.offsets.isEmpty) {
      return widget.activeIndex;
    }
    int best = 0;
    double bestDistance = double.infinity;
    for (int i = 0; i < metrics.offsets.length; i++) {
      final double center = metrics.offsets[i] + metrics.heights[i] / 2;
      final double distance = (center - offset).abs();
      if (distance < bestDistance) {
        bestDistance = distance;
        best = i;
      }
    }
    return best;
  }

  void _tickHaptic() {
    final int now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastHapticMs < 70) return;
    _lastHapticMs = now;
    unawaited(HapticFeedback.selectionClick());
  }

  void _syncPreviewToScroll() {
    if (!_controller.hasClients || widget.cues.isEmpty) return;
    final double offset = _controller.offset;
    if (offset < -_collapsePull) _pullToCollapse = true;
    final int next = _indexAtOffset(offset);
    final int? previous = _previewIndex;
    if (next == previous) return;
    setState(() => _previewIndex = next);
    if (previous != null) _tickHaptic();
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification) {
      if (notification.dragDetails != null) {
        _userScrolling = true;
        _autoFollow = false;
        _pullToCollapse = false;
        final int next = _controller.hasClients
            ? _indexAtOffset(_controller.offset)
            : widget.activeIndex;
        setState(() {
          _browsing = true;
          _previewIndex = next;
        });
      }
    } else if (notification is ScrollUpdateNotification) {
      if (_userScrolling) _syncPreviewToScroll();
    } else if (notification is ScrollEndNotification && _userScrolling) {
      _userScrolling = false;
      _finishUserScroll();
    }
    return false;
  }

  void _finishUserScroll() {
    if (_pullToCollapse) {
      _resetToFollow();
      widget.onCollapse?.call();
      return;
    }
    final int? preview = _previewIndex;
    if (preview == null || widget.cues.isEmpty) {
      setState(() {
        _browsing = false;
        _previewIndex = null;
        _autoFollow = true;
      });
      return;
    }
    final int index = preview.clamp(0, widget.cues.length - 1);
    if (index == widget.activeIndex) {
      // 滑回当前播放句时直接恢复自动跟随，不需要确认。
      setState(() {
        _browsing = false;
        _previewIndex = null;
        _autoFollow = true;
      });
      _centerIndex(index, animate: true);
      return;
    }
    // 停在选中句上等待用户点右侧播放按钮确认，不自动跳转。
    setState(() => _previewIndex = index);
    _centerIndex(index, animate: true);
  }

  void _selectPreview(int index) {
    if (!_browsing || index < 0 || index >= widget.cues.length) return;
    if (_previewIndex == index) return;
    setState(() => _previewIndex = index);
    _centerIndex(index, animate: true);
    unawaited(HapticFeedback.selectionClick());
  }

  void _confirmPreview() {
    final int? preview = _previewIndex;
    if (!_browsing || preview == null || widget.cues.isEmpty) return;
    final int index = preview.clamp(0, widget.cues.length - 1);
    setState(() {
      _browsing = false;
      _previewIndex = null;
      _autoFollow = true;
      _userScrolling = false;
      _pullToCollapse = false;
    });
    unawaited(HapticFeedback.lightImpact());
    widget.onSeek(widget.cues[index].from);
  }

  void _tapCue(int index) {
    if (index < 0 || index >= widget.cues.length) return;
    unawaited(HapticFeedback.selectionClick());
    widget.onSeek(widget.cues[index].from);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        final double viewport = constraints.maxHeight;
        final _LyricMetrics metrics = _measure(
          width,
          MediaQuery.textScalerOf(context),
        );
        _metrics = metrics;
        final bool reset =
            !identical(widget.cues, _lastCues) ||
            width != _lastWidth ||
            viewport != _lastViewport;
        final bool activeChanged = widget.activeIndex != _lastScrolled;
        if (reset || activeChanged) {
          final bool jump = reset || _lastScrolled < 0;
          _lastCues = widget.cues;
          _lastWidth = width;
          _lastViewport = viewport;
          _lastScrolled = widget.activeIndex;
          if (_autoFollow && !_userScrolling) {
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _scrollToActive(animate: !jump),
            );
          }
        }
        final bool browsing = _browsing && _previewIndex != null;
        final int highlight = browsing ? _previewIndex! : widget.activeIndex;
        return NotificationListener<ScrollNotification>(
          onNotification: _onScrollNotification,
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (Rect bounds) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Color(0x00FFFFFF),
                Color(0xFFFFFFFF),
                Color(0xFFFFFFFF),
                Color(0x00FFFFFF),
              ],
              stops: <double>[0.0, 0.18, 0.82, 1.0],
            ).createShader(bounds),
            child: ListView.builder(
              key: const ValueKey<String>('fullLyricsList'),
              controller: _controller,
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.only(top: viewport / 2, bottom: viewport / 2),
              itemCount: widget.cues.length,
              itemBuilder: (BuildContext context, int i) {
                final bool active = i == highlight;
                final bool previewActive = browsing && active;
                final SubtitleCue cue = widget.cues[i];
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: browsing
                      ? (active ? null : () => _selectPreview(i))
                      : () => _tapCue(i),
                  child: SizedBox(
                    height: metrics.heights[i],
                    child: Center(
                      child: Container(
                        margin: const EdgeInsets.symmetric(
                          horizontal: _rowMarginH,
                          vertical: _rowMarginV,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: _rowPaddingH,
                          vertical: _rowPaddingV,
                        ),
                        decoration: BoxDecoration(
                          color: previewActive
                              ? const Color(0x0D111111)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: <Widget>[
                            SizedBox(
                              width: _sideWidth,
                              child: previewActive
                                  ? Align(
                                      alignment: Alignment.centerLeft,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          _formatTime(cue.from),
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.tertiary
                                                .withValues(alpha: 0.9),
                                          ),
                                        ),
                                      ),
                                    )
                                  : null,
                            ),
                            Expanded(
                              child: DefaultTextStyle(
                                style: _style(active),
                                child: Text(
                                  cue.content.trim(),
                                  textAlign: TextAlign.center,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: _sideWidth,
                              child: previewActive
                                  ? Align(
                                      alignment: Alignment.centerRight,
                                      child: GestureDetector(
                                        key: const ValueKey<String>(
                                          'lyricsPreviewPlay',
                                        ),
                                        behavior: HitTestBehavior.opaque,
                                        onTap: _confirmPreview,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 8,
                                          ),
                                          child: Icon(
                                            Icons.play_arrow_rounded,
                                            size: 20,
                                            color: AppColors.ink.withValues(
                                              alpha: 0.55,
                                            ),
                                          ),
                                        ),
                                      ),
                                    )
                                  : null,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
