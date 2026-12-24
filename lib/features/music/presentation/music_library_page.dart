import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/platform/download_saver.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/cached_image.dart';
import '../../ai_package/domain/local_library.dart';
import '../../subtitle/data/audio_download_repository.dart';
import '../../subtitle/domain/subtitle_document.dart' show safeFilePart;
import '../../subtitle/presentation/audio_player_page.dart';
import '../../subtitle/presentation/subtitle_viewer_page.dart';
import '../application/music_player_controller.dart';
import '../domain/music_library.dart';
import '../domain/music_meta.dart';
import '../domain/music_track.dart';

enum _LibraryTab { all, favorites, recent }

extension on _LibraryTab {
  String get label => switch (this) {
    _LibraryTab.all => '单曲',
    _LibraryTab.favorites => '喜欢',
    _LibraryTab.recent => '最近',
  };
}

/// 音乐库：只展示用户主动加入的曲目，并叠加喜欢、最近播放与本地缓存状态。
class MusicLibraryPage extends ConsumerStatefulWidget {
  const MusicLibraryPage({super.key});

  @override
  ConsumerState<MusicLibraryPage> createState() => _MusicLibraryPageState();
}

class _MusicLibraryPageState extends ConsumerState<MusicLibraryPage> {
  _LibraryTab _tab = _LibraryTab.all;
  String _query = '';
  final TextEditingController _searchController = TextEditingController();
  bool _selectionMode = false;
  bool _batchBusy = false;
  final Set<String> _selectedKeys = <String>{};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<MusicTrack> _filter(List<MusicTrack> source) {
    final String q = _query.trim().toLowerCase();
    if (q.isEmpty) return source;
    return source
        .where(
          (MusicTrack t) =>
              t.displayTitle.toLowerCase().contains(q) ||
              t.owner.toLowerCase().contains(q) ||
              t.bvid.toLowerCase().contains(q),
        )
        .toList(growable: false);
  }

  void _enterSelection([String? key]) {
    if (_batchBusy) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() {
      _selectionMode = true;
      _selectedKeys.clear();
      if (key != null) _selectedKeys.add(key);
    });
  }

  void _exitSelection() {
    if (!_selectionMode && _selectedKeys.isEmpty) return;
    setState(() {
      _selectionMode = false;
      _selectedKeys.clear();
    });
  }

  void _toggleSelected(String key) {
    if (_batchBusy) return;
    setState(() {
      if (!_selectedKeys.add(key)) _selectedKeys.remove(key);
    });
  }

  void _toggleSelectAll(List<MusicTrack> visible) {
    if (_batchBusy || visible.isEmpty) return;
    final Set<String> visibleKeys = visible
        .map((MusicTrack t) => t.key)
        .toSet();
    final bool allSelected = visibleKeys.every(_selectedKeys.contains);
    setState(() {
      if (allSelected) {
        _selectedKeys.removeAll(visibleKeys);
      } else {
        _selectedKeys.addAll(visibleKeys);
      }
    });
  }

  void _switchTab(_LibraryTab tab) {
    if (_tab == tab) return;
    setState(() {
      _tab = tab;
      _selectionMode = false;
      _selectedKeys.clear();
    });
  }

  void _onQueryChanged(String value) {
    setState(() {
      _query = value;
      _selectionMode = false;
      _selectedKeys.clear();
    });
  }

  Future<void> _batchFavorite(List<MusicTrack> tracks) async {
    if (_batchBusy || tracks.isEmpty) return;
    final bool allFavorite = tracks.every((MusicTrack t) => t.favorite);
    final MusicMetaNotifier notifier = ref.read(musicMetaProvider.notifier);
    for (final MusicTrack t in tracks) {
      notifier.setFavorite(t, !allFavorite);
    }
    _exitSelection();
    _toast(allFavorite ? '已取消喜欢 ${tracks.length} 首' : '已喜欢 ${tracks.length} 首');
  }

  Future<void> _batchExport(List<MusicTrack> tracks) async {
    if (_batchBusy) return;
    final List<MusicTrack> cached = tracks
        .where((MusicTrack t) => t.isCached)
        .toList(growable: false);
    if (cached.isEmpty) {
      _toast('所选歌曲尚未缓存');
      return;
    }
    setState(() => _batchBusy = true);
    int ok = 0;
    int fail = 0;
    for (final MusicTrack t in cached) {
      try {
        await DownloadSaver.saveFile(
          sourcePath: t.audioPath,
          fileName: '${safeFilePart(t.displayTitle)}_音频.m4a',
          mimeType: 'audio/mp4',
        );
        ok++;
      } catch (_) {
        fail++;
      }
    }
    if (!mounted) return;
    setState(() => _batchBusy = false);
    _exitSelection();
    _toast(fail == 0 ? '已保存 $ok 首到下载目录' : '已保存 $ok 首，$fail 首失败');
  }

  Future<void> _batchRemoveFromLibrary(List<MusicTrack> tracks) async {
    if (_batchBusy || tracks.isEmpty) return;
    final int count = tracks.length;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(
          '从音乐库删除 $count 首？',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        content: Text(
          '将所选 $count 首歌曲从音乐库移除，不会删除原视频和本地缓存。',
          style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              '删除',
              style: TextStyle(color: AppColors.pinkDark),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final MusicMetaNotifier notifier = ref.read(musicMetaProvider.notifier);
      for (final MusicTrack t in tracks) {
        notifier.removeFromLibrary(t);
      }
      final String? currentKey = ref.read(musicPlayerProvider).current?.key;
      if (currentKey != null &&
          tracks.any((MusicTrack t) => t.key == currentKey)) {
        await ref.read(musicPlayerProvider.notifier).dismissIf(currentKey);
      }
      ref.invalidate(musicLibraryProvider);
      _exitSelection();
      if (mounted) _toast('已从音乐库删除 $count 首');
    } catch (e) {
      if (mounted) _toast('删除失败：$e');
    }
  }

  Future<void> _batchRemoveCached(List<MusicTrack> tracks) async {
    if (_batchBusy) return;
    final List<MusicTrack> cached = tracks
        .where((MusicTrack t) => t.isCached)
        .toList(growable: false);
    if (cached.isEmpty) {
      _toast('所选歌曲均未缓存');
      return;
    }
    final int count = cached.length;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(
          '删除 $count 首缓存？',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        content: const Text(
          '将删除所选歌曲的本地音频缓存，喜欢和最近播放记录会保留。',
          style: TextStyle(fontSize: 12.5, color: AppColors.muted),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              '删除',
              style: TextStyle(color: AppColors.pinkDark),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _batchBusy = true);
    try {
      final AudioDownloadRepository repository = ref.read(
        audioDownloadRepositoryProvider,
      );
      for (final MusicTrack t in cached) {
        await repository.removeCachedAudio(t.audioPath);
      }
      final String? currentKey = ref.read(musicPlayerProvider).current?.key;
      if (currentKey != null &&
          cached.any((MusicTrack t) => t.key == currentKey)) {
        await ref.read(musicPlayerProvider.notifier).dismissIf(currentKey);
      }
      ref.invalidate(localLibraryProvider);
      ref.invalidate(musicLibraryProvider);
      if (!mounted) return;
      setState(() => _batchBusy = false);
      _exitSelection();
      _toast('已删除 $count 首缓存');
    } catch (e) {
      if (!mounted) return;
      setState(() => _batchBusy = false);
      _toast('删除失败：$e');
    }
  }

  Future<void> _play(
    MusicTrack track,
    List<MusicTrack> queue,
    int index,
  ) async {
    final MusicPlayerController controller = ref.read(
      musicPlayerProvider.notifier,
    );
    final MusicPlayerState current = ref.read(musicPlayerProvider);
    if (current.current?.key == track.key && current.loaded) {
      if (!current.playing) {
        unawaited(controller.play());
      }
    } else {
      unawaited(controller.playQueue(queue, startIndex: index, resume: true));
    }
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const AudioPlayerPage(),
      ),
    );
  }

  Future<void> _playAll(List<MusicTrack> queue) async {
    if (queue.isEmpty) return;
    final MusicPlayerState current = ref.read(musicPlayerProvider);
    if (current.queue.length == queue.length &&
        current.current?.key == queue.first.key &&
        current.loaded) {
      if (!current.playing) {
        unawaited(ref.read(musicPlayerProvider.notifier).play());
      }
      await Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute<void>(
          builder: (BuildContext context) => const AudioPlayerPage(),
        ),
      );
      return;
    }
    unawaited(
      ref
          .read(musicPlayerProvider.notifier)
          .playQueue(queue, startIndex: 0, resume: true),
    );
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const AudioPlayerPage(),
      ),
    );
  }

  Future<void> _toggleFavorite(MusicTrack track) async {
    ref.read(musicMetaProvider.notifier).toggleFavorite(track);
  }

  Future<void> _exportTrack(MusicTrack track) async {
    if (!track.isCached) {
      _toast('音频尚未缓存');
      return;
    }
    try {
      final String path = await DownloadSaver.saveFile(
        sourcePath: track.audioPath,
        fileName: '${safeFilePart(track.displayTitle)}_音频.m4a',
        mimeType: 'audio/mp4',
      );
      if (mounted) _toast('已保存到 $path');
    } catch (e) {
      if (mounted) _toast('保存失败：$e');
    }
  }

  Future<void> _removeCached(MusicTrack track) async {
    if (!track.isCached) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text(
          '删除缓存音频？',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        content: Text(
          '将删除「${track.displayTitle}」的本地音频缓存，喜欢和最近播放记录会保留。',
          style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              '删除',
              style: TextStyle(color: AppColors.pinkDark),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref
          .read(audioDownloadRepositoryProvider)
          .removeCachedAudio(track.audioPath);
      await ref.read(musicPlayerProvider.notifier).dismissIf(track.key);
      ref.invalidate(localLibraryProvider);
      ref.invalidate(musicLibraryProvider);
      if (mounted) _toast('已删除缓存音频');
    } catch (e) {
      if (mounted) _toast('删除失败：$e');
    }
  }

  Future<void> _removeFromLibrary(MusicTrack track) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text(
          '从音乐库删除？',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        content: Text(
          '将「${track.displayTitle}」从音乐库移除，不会删除原视频和本地缓存。',
          style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              '删除',
              style: TextStyle(color: AppColors.pinkDark),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      ref.read(musicMetaProvider.notifier).removeFromLibrary(track);
      await ref.read(musicPlayerProvider.notifier).dismissIf(track.key);
      ref.invalidate(musicLibraryProvider);
      if (mounted) _toast('已从音乐库删除');
    } catch (e) {
      if (mounted) _toast('删除失败：$e');
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<MusicLibraryData> async = ref.watch(musicLibraryProvider);
    final MusicPlayerState player = ref.watch(musicPlayerProvider);

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        bottom: false,
        child: async.when(
          loading: () => const Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: AppColors.ink,
              ),
            ),
          ),
          error: (Object e, StackTrace? st) => _buildMessage(
            icon: Icons.library_music_outlined,
            title: '音乐库加载失败',
            detail: '$e',
            actionLabel: '重试',
            onAction: () {
              ref.invalidate(localLibraryProvider);
              ref.invalidate(musicLibraryProvider);
            },
          ),
          data: (MusicLibraryData library) {
            final List<MusicTrack> base = switch (_tab) {
              _LibraryTab.all => library.tracks,
              _LibraryTab.favorites => library.favorites,
              _LibraryTab.recent => library.recent,
            };
            final List<MusicTrack> visible = _filter(base);
            final List<MusicTrack> allFiltered = _filter(library.tracks);
            final List<MusicTrack> selectedTracks = _selectionMode
                ? library.tracks
                      .where((MusicTrack t) => _selectedKeys.contains(t.key))
                      .toList(growable: false)
                : const <MusicTrack>[];
            final MusicTrack? resumeTrack = library.recent.isEmpty
                ? null
                : library.recent.first;
            return Stack(
              children: <Widget>[
                RefreshIndicator(
              color: AppColors.ink,
              onRefresh: () async {
                    if (_selectionMode) _exitSelection();
                ref.invalidate(localLibraryProvider);
                ref.invalidate(musicLibraryProvider);
                await ref.read(musicLibraryProvider.future);
              },
              child: ListView(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      22,
                      20,
                      _selectionMode ? 156 : 132,
                    ),
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                children: <Widget>[
                      _buildHeader(library, visible, selectedTracks.length),
                  const SizedBox(height: 14),
                  if (library.tracks.isNotEmpty) ...<Widget>[
                    _buildSearchField(),
                    const SizedBox(height: 14),
                  ],
                  if (library.tracks.isEmpty)
                    _buildEmptyLibrary()
                  else ...<Widget>[
                    if (_tab == _LibraryTab.all &&
                            !_selectionMode &&
                        _query.trim().isEmpty &&
                        resumeTrack != null) ...<Widget>[
                      _ContinueCard(
                        track: resumeTrack,
                        onTap: () {
                          final int index = library.tracks.indexWhere(
                            (MusicTrack t) => t.key == resumeTrack.key,
                          );
                          _play(
                            resumeTrack,
                            library.tracks,
                            index < 0 ? 0 : index,
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                    ],
                    _buildTabs(library),
                    const SizedBox(height: 8),
                    Row(
                      children: <Widget>[
                        Text(
                          '${visible.length} 首',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.tertiary,
                          ),
                        ),
                        const Spacer(),
                            if (!_selectionMode && visible.isNotEmpty)
                          TextButton.icon(
                            onPressed: () => _playAll(visible),
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.ink,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              minimumSize: const Size(0, 32),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: const Icon(
                              Icons.play_arrow_rounded,
                              size: 18,
                            ),
                            label: const Text(
                              '播放全部',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (visible.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 42),
                        child: Column(
                          children: <Widget>[
                            Icon(
                              _query.trim().isEmpty
                                  ? Icons.favorite_border_rounded
                                  : Icons.search_off_rounded,
                              size: 28,
                              color: AppColors.tertiary,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              _query.trim().isEmpty
                                  ? (_tab == _LibraryTab.favorites
                                        ? '还没有喜欢的音频'
                                        : '还没有最近播放')
                                  : '没有找到匹配的音频',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.muted,
                              ),
                            ),
                            ],
                        ),
                      )
                    else
                      ...List<Widget>.generate(visible.length, (int i) {
                        final MusicTrack t = visible[i];
                        return _TrackTile(
                          track: t,
                          isCurrent: player.current?.key == t.key,
                          isPlaying:
                                  player.current?.key == t.key &&
                                  player.playing,
                          isRecentTab: _tab == _LibraryTab.recent,
                              selectionMode: _selectionMode,
                              selected: _selectedKeys.contains(t.key),
                              onLongPress: _selectionMode
                                  ? null
                                  : () => _enterSelection(t.key),
                              onTap: () {
                                if (_selectionMode) {
                                  _toggleSelected(t.key);
                                } else {
                                  _play(t, visible, i);
                                }
                              },
                          onToggleFavorite: () => _toggleFavorite(t),
                          onOpenSubtitle: t.bvid.isEmpty
                              ? null
                              : () {
                                  Navigator.of(
                                    context,
                                    rootNavigator: true,
                                  ).push<void>(
                                    MaterialPageRoute<void>(
                                      builder: (BuildContext context) =>
                                          SubtitleViewerPage(
                                            bvid: t.bvid,
                                            initialTitle: t.title,
                                          ),
                                    ),
                                  );
                                },
                              onExport: t.isCached
                                  ? () => _exportTrack(t)
                                  : null,
                          onRemoveFromLibrary: () => _removeFromLibrary(t),
                          onRemoveCache: t.isCached
                              ? () => _removeCached(t)
                              : null,
                        );
                      }),
                    if (allFiltered.isEmpty && visible.isEmpty)
                      const SizedBox.shrink(),
                  ],
                ],
              ),
                ),
                if (_selectionMode)
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 10,
                    child: _buildSelectionBar(selectedTracks),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(
    MusicLibraryData library,
    List<MusicTrack> visible,
    int selectedCount,
  ) {
    final bool allSelected =
        visible.isNotEmpty &&
        visible.every((MusicTrack t) => _selectedKeys.contains(t.key));
    return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
        Text(
          _selectionMode ? '已选 $selectedCount 首' : '音乐库',
              style: TextStyle(
            fontSize: _selectionMode ? 22 : 26,
                fontWeight: FontWeight.w900,
                color: AppColors.ink,
                letterSpacing: -0.3,
                height: 1.1,
              ),
            ),
            const Spacer(),
        if (_selectionMode) ...<Widget>[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: visible.isEmpty || _batchBusy
                ? null
                : () => _toggleSelectAll(visible),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Text(
                allSelected ? '取消全选' : '全选',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: visible.isEmpty || _batchBusy
                      ? AppColors.tertiary
                      : AppColors.muted,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _batchBusy ? null : _exitSelection,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Text(
                '完成',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: _batchBusy ? AppColors.tertiary : AppColors.ink,
                ),
              ),
            ),
          ),
        ] else if (library.tracks.isNotEmpty) ...<Widget>[
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '${library.tracks.length} 首 · ${library.cachedCount} 首已缓存',
              style: const TextStyle(fontSize: 11, color: AppColors.tertiary),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _enterSelection(),
            child: const Padding(
              padding: EdgeInsets.only(left: 8, top: 4, bottom: 2),
              child: Text(
                '多选',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                  ),
                ),
              ),
        ),
        ],
      ],
    );
  }

  Widget _buildSearchField() {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          const Icon(Icons.search_rounded, size: 18, color: AppColors.tertiary),
          const SizedBox(width: 7),
          Expanded(
            child: TextField(
              controller: _searchController,
              onChanged: _onQueryChanged,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.ink,
                height: 1.2,
              ),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: '搜索标题、UP 主或 BV 号',
                hintStyle: TextStyle(fontSize: 12.5, color: AppColors.tertiary),
              ),
            ),
          ),
          if (_query.isNotEmpty)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                _searchController.clear();
                _onQueryChanged('');
              },
              child: const Padding(
                padding: EdgeInsets.all(2),
                child: Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: AppColors.tertiary,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTabs(MusicLibraryData library) {
    final List<(_LibraryTab, int)> tabs = <(_LibraryTab, int)>[
      (_LibraryTab.all, library.tracks.length),
      (_LibraryTab.favorites, library.favorites.length),
      (_LibraryTab.recent, library.recent.length),
    ];
    return Row(
      children: <Widget>[
        for (final (_LibraryTab tab, int count) in tabs)
          Padding(
            padding: const EdgeInsets.only(right: 22),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _switchTab(tab),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      '${tab.label} $count',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: _tab == tab
                            ? FontWeight.w800
                            : FontWeight.w500,
                        color: _tab == tab ? AppColors.ink : AppColors.tertiary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: _tab == tab ? 18 : 0,
                      height: 2,
                      decoration: BoxDecoration(
                        color: AppColors.ink,
                        borderRadius: BorderRadius.circular(100),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSelectionBar(List<MusicTrack> selected) {
    final bool hasSelected = selected.isNotEmpty && !_batchBusy;
    final bool hasCached =
        hasSelected && selected.any((MusicTrack t) => t.isCached);
    final bool allFavorite =
        hasSelected && selected.every((MusicTrack t) => t.favorite);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderSoft),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (_batchBusy)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: LinearProgressIndicator(
                minHeight: 2,
                color: AppColors.ink,
                backgroundColor: Color(0xFFE3E6EA),
              ),
            ),
          Row(
            children: <Widget>[
              Expanded(
                child: _BatchAction(
                  icon: allFavorite
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  label: allFavorite ? '取消喜欢' : '喜欢',
                  onTap: hasSelected ? () => _batchFavorite(selected) : null,
                ),
              ),
              Expanded(
                child: _BatchAction(
                  icon: Icons.download_rounded,
                  label: '保存本地',
                  onTap: hasCached ? () => _batchExport(selected) : null,
                ),
              ),
              Expanded(
                child: _BatchAction(
                  icon: Icons.remove_circle_outline_rounded,
                  label: '移出音乐库',
                  onTap: hasSelected
                      ? () => _batchRemoveFromLibrary(selected)
                      : null,
                ),
              ),
              Expanded(
                child: _BatchAction(
                  icon: Icons.delete_outline_rounded,
                  label: '删除缓存',
                  onTap: hasCached ? () => _batchRemoveCached(selected) : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyLibrary() {
    return Padding(
      padding: const EdgeInsets.only(top: 76),
      child: Column(
        children: <Widget>[
          const Icon(
            Icons.library_music_outlined,
            size: 34,
            color: AppColors.tertiary,
          ),
          const SizedBox(height: 12),
          const Text(
            '音乐库还是空的',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessage({
    required IconData icon,
    required String title,
    required String detail,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 32, color: AppColors.tertiary),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.muted,
                height: 1.5,
              ),
            ),
            if (actionLabel != null && onAction != null) ...<Widget>[
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: onAction,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.ink,
                  side: const BorderSide(color: AppColors.borderSoft),
                ),
                child: Text(actionLabel),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CoverTile extends StatelessWidget {
  const _CoverTile({required this.url, required this.size});

  final String url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final Widget placeholder = const ColoredBox(
      color: Color(0xFFF2F2F4),
      child: Center(
        child: Icon(
          Icons.music_note_rounded,
          size: 20,
          color: AppColors.tertiary,
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: size,
        height: size,
        child: url.trim().isEmpty
            ? placeholder
            : CachedImage(
                url,
                fit: BoxFit.cover,
                errorBuilder: (
                  BuildContext context,
                  Object error,
                  StackTrace? stackTrace,
                ) => placeholder,
              ),
      ),
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.track, required this.onTap});

  final MusicTrack track;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final double ratio = track.durationMs > 0
        ? (track.positionMs / track.durationMs).clamp(0.0, 1.0).toDouble()
        : 0.0;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surfaceSoft,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          children: <Widget>[
            _CoverTile(url: track.cover, size: 58),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    '继续收听',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: AppColors.tertiary,
                      letterSpacing: 0.4,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    track.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    track.owner.trim().isEmpty ? '未知 UP 主' : track.owner,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppColors.muted,
                    ),
                  ),
                  const SizedBox(height: 7),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(100),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 2.5,
                      color: AppColors.ink,
                      backgroundColor: const Color(0xFFE3E6EA),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: 40,
              height: 40,
              decoration: const BoxDecoration(
                color: AppColors.ink,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.play_arrow_rounded,
                size: 24,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrackTile extends StatelessWidget {
  const _TrackTile({
    required this.track,
    required this.isCurrent,
    required this.isPlaying,
    required this.isRecentTab,
    required this.selectionMode,
    required this.selected,
    required this.onTap,
    this.onLongPress,
    required this.onToggleFavorite,
    this.onOpenSubtitle,
    this.onExport,
    this.onRemoveFromLibrary,
    this.onRemoveCache,
  });

  final MusicTrack track;
  final bool isCurrent;
  final bool isPlaying;
  final bool isRecentTab;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback onToggleFavorite;
  final VoidCallback? onOpenSubtitle;
  final VoidCallback? onExport;
  final VoidCallback? onRemoveFromLibrary;
  final VoidCallback? onRemoveCache;

  String _metaLine() {
    final List<String> parts = <String>[];
    if (track.owner.trim().isNotEmpty) parts.add(track.owner.trim());
    if (track.durationMs > 0) {
      parts.add(fmtSec((track.durationMs / 1000).round()));
    }
    if (isRecentTab && track.positionMs > 1000) {
      parts.add('上次听到 ${fmtSec((track.positionMs / 1000).round())}');
    }
    if (!track.isCached) parts.add('未缓存');
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selectionMode && selected
          ? AppColors.surfaceSoft
          : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: selectionMode ? 6 : 0,
            vertical: 7,
          ),
          child: Row(
            children: <Widget>[
              Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  _CoverTile(url: track.cover, size: 50),
                  if (isCurrent)
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: const Color(0x66000000),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        isPlaying
                            ? Icons.graphic_eq_rounded
                            : Icons.pause_rounded,
                        size: 20,
                        color: Colors.white,
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      track.displayTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: isCurrent
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: isCurrent ? AppColors.pinkDark : AppColors.ink,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _metaLine(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppColors.tertiary,
                      ),
                    ),
                  ],
                ),
              ),
              if (selectionMode)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 22,
                    color: selected ? AppColors.ink : AppColors.tertiary,
                  ),
                )
              else ...<Widget>[
              if (track.favorite)
                const Padding(
                  padding: EdgeInsets.only(left: 4, right: 2),
                  child: Icon(
                    Icons.favorite_rounded,
                    size: 13,
                    color: AppColors.pink,
                  ),
                ),
              PopupMenuButton<String>(
                tooltip: '更多操作',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                icon: const Icon(
                  Icons.more_horiz_rounded,
                  size: 20,
                  color: AppColors.tertiary,
                ),
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                onSelected: (String action) {
                  switch (action) {
                    case 'favorite':
                      onToggleFavorite();
                    case 'subtitle':
                      onOpenSubtitle?.call();
                    case 'export':
                      onExport?.call();
                    case 'removeLibrary':
                      onRemoveFromLibrary?.call();
                    case 'remove':
                      onRemoveCache?.call();
                  }
                },
                  itemBuilder: (BuildContext context) =>
                      <PopupMenuEntry<String>>[
                  PopupMenuItem<String>(
                    value: 'favorite',
                    height: 42,
                    child: Row(
                      children: <Widget>[
                        Icon(
                          track.favorite
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: 17,
                          color: track.favorite
                              ? AppColors.pink
                              : AppColors.muted,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          track.favorite ? '取消喜欢' : '喜欢',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (onOpenSubtitle != null)
                    const PopupMenuItem<String>(
                      value: 'subtitle',
                      height: 42,
                      child: Row(
                        children: <Widget>[
                          Icon(
                            Icons.subtitles_rounded,
                            size: 17,
                            color: AppColors.muted,
                          ),
                          SizedBox(width: 8),
                          Text(
                            '查看字幕文稿',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppColors.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (onExport != null)
                    const PopupMenuItem<String>(
                      value: 'export',
                      height: 42,
                      child: Row(
                        children: <Widget>[
                          Icon(
                            Icons.download_rounded,
                            size: 17,
                            color: AppColors.muted,
                          ),
                          SizedBox(width: 8),
                          Text(
                            '保存到本地',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppColors.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (onRemoveFromLibrary != null)
                    const PopupMenuItem<String>(
                      value: 'removeLibrary',
                      height: 42,
                      child: Row(
                        children: <Widget>[
                          Icon(
                            Icons.remove_circle_outline_rounded,
                            size: 17,
                            color: AppColors.muted,
                          ),
                          SizedBox(width: 8),
                          Text(
                            '从音乐库删除',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppColors.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (onRemoveCache != null)
                    const PopupMenuItem<String>(
                      value: 'remove',
                      height: 42,
                      child: Row(
                        children: <Widget>[
                          Icon(
                            Icons.delete_outline_rounded,
                            size: 17,
                            color: AppColors.muted,
                          ),
                          SizedBox(width: 8),
                          Text(
                            '删除缓存',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppColors.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BatchAction extends StatelessWidget {
  const _BatchAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onTap != null;
    final Color color = enabled ? AppColors.ink : AppColors.tertiary;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Opacity(
        opacity: enabled ? 1 : 0.42,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 20, color: color),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
