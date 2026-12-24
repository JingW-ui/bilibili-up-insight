import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../../core/widgets/cached_image.dart';
import '../../../core/widgets/video_card_actions.dart';
import '../../subtitle/data/audio_download_repository.dart';
import '../../subtitle/data/subtitle_extract_repository.dart';
import '../../subtitle/domain/subtitle_document.dart';
import '../../subtitle/presentation/audio_player_page.dart';
import '../../subtitle/presentation/subtitle_viewer_page.dart';
import '../domain/ai_pack.dart';
import '../domain/local_library.dart';
import 'pack_actions.dart';
import 'pack_preview_sheet.dart';

enum _LibFilter { all, packs, videos, audios }

class AiPackagePage extends ConsumerStatefulWidget {
  const AiPackagePage({super.key});

  @override
  ConsumerState<AiPackagePage> createState() => _AiPackagePageState();
}

class _AiPackagePageState extends ConsumerState<AiPackagePage> {
  final TextEditingController _searchController = TextEditingController();
  final Map<String, SubtitleSource> _liveSources = <String, SubtitleSource>{};
  final Set<String> _refreshingBvids = <String>{};
  String _query = '';
  _LibFilter _filter = _LibFilter.all;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  Future<void> _reload() async {
    _liveSources.clear();
    _refreshingBvids.clear();
    ref.invalidate(localLibraryProvider);
    try {
      await ref.read(localLibraryProvider.future);
    } catch (_) {
      // 错误会在页面内提示，下拉刷新可重试。
    }
  }

  /// 旧缓存缺少播放/互动/发布时间时在后台补拉元数据，逐条回填到卡片。
  void _scheduleStatsRefresh(List<SubtitleSource> videos) {
    if (!AppConfig.hasRelay) return;
    final List<SubtitleSource> stale = videos
        .where(
          (SubtitleSource v) =>
              v.missingStats && !_refreshingBvids.contains(v.bvid),
        )
        .toList();
    if (stale.isEmpty) return;
    for (final SubtitleSource v in stale) {
      _refreshingBvids.add(v.bvid);
    }
    unawaited(_refreshStats(stale));
  }

  Future<void> _refreshStats(List<SubtitleSource> stale) async {
    final SubtitleExtractRepository repo = ref.read(
      subtitleExtractRepositoryProvider,
    );
    int next = 0;
    Future<void> worker() async {
      while (mounted && next < stale.length) {
        final SubtitleSource source = stale[next++];
        final SubtitleSource? updated = await repo.refreshSourceStats(source);
        if (!mounted) return;
        if (updated != null) {
          setState(() => _liveSources[updated.bvid] = updated);
        }
      }
    }

    final int workerCount = stale.length < 3 ? stale.length : 3;
    await Future.wait<void>(
      List<Future<void>>.generate(workerCount, (_) => worker()),
    );
  }

  Future<void> _openVideo(SubtitleSource source) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            SubtitleViewerPage(bvid: source.bvid, initialTitle: source.title),
      ),
    );
    await _reload();
  }

  Future<void> _openAudio(CachedAudio audio) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => AudioPlayerPage(
          audioPath: audio.path,
          bvid: audio.bvid,
          cid: audio.cid,
          title: audio.title.trim().isEmpty ? audio.bvid : audio.title,
          owner: audio.owner,
          cover: audio.cover,
        ),
      ),
    );
    await _reload();
  }

  Future<void> _deleteAudio(CachedAudio audio) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text(
          '删除缓存音频？',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        content: Text(
          '只会删除应用内缓存，下次播放或转写需要重新下载。',
          style: const TextStyle(
            fontSize: 13,
            color: AppColors.muted,
            height: 1.5,
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            style: TextButton.styleFrom(foregroundColor: AppColors.muted),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.pinkDark),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref
        .read(audioDownloadRepositoryProvider)
        .removeCachedAudio(audio.path);
    if (!mounted) return;
    ref.invalidate(localLibraryProvider);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('已删除缓存音频')));
  }

  @override
  Widget build(BuildContext context) {
    final List<AiPack> all = ref.watch(aiPacksProvider);
    final AsyncValue<LocalLibrary> libraryAsync = ref.watch(
      localLibraryProvider,
    );
    final LocalLibrary library =
        libraryAsync.asData?.value ??
        const LocalLibrary(videos: <SubtitleSource>[], audios: <CachedAudio>[]);
    if (libraryAsync.hasValue && library.videos.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scheduleStatsRefresh(library.videos);
      });
    }
    final String q = _query.trim().toLowerCase();
    final List<AiPack> packs = q.isEmpty
        ? all
        : all.where((AiPack p) {
            return p.upName.toLowerCase().contains(q) ||
                p.markdown.toLowerCase().contains(q);
          }).toList();
    final List<SubtitleSource> allVideos = library.videos
        .map((SubtitleSource v) => _liveSources[v.bvid] ?? v)
        .toList();
    final List<SubtitleSource> videos = q.isEmpty
        ? allVideos
        : allVideos.where((SubtitleSource v) {
            return v.title.toLowerCase().contains(q) ||
                v.owner.toLowerCase().contains(q) ||
                v.bvid.toLowerCase().contains(q);
          }).toList();
    final List<CachedAudio> audios = q.isEmpty
        ? library.audios
        : library.audios.where((CachedAudio a) {
            return a.title.toLowerCase().contains(q) ||
                a.owner.toLowerCase().contains(q) ||
                a.bvid.toLowerCase().contains(q);
          }).toList();
    final bool showSearch =
        all.length + library.videos.length + library.audios.length >= 4;
    final bool showPacks =
        (_filter == _LibFilter.all || _filter == _LibFilter.packs) &&
        packs.isNotEmpty;
    final bool showVideos =
        (_filter == _LibFilter.all || _filter == _LibFilter.videos) &&
        videos.isNotEmpty;
    final bool showAudios =
        (_filter == _LibFilter.all || _filter == _LibFilter.audios) &&
        audios.isNotEmpty;
    final bool anyRaw =
        all.isNotEmpty ||
        library.videos.isNotEmpty ||
        library.audios.isNotEmpty;
    final bool anyVisible = showPacks || showVideos || showAudios;

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.pink,
          onRefresh: _reload,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 26, 20, 120),
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: <Widget>[
                  const Text(
                    'AI 借鉴数据包',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      color: AppColors.ink,
                    ),
                  ),
                  Text(
                    '${all.length} 份数据包 · ${library.videos.length} 条视频 · ${library.audios.length} 段音频',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.tertiary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _FilterBar(
                filter: _filter,
                packCount: all.length,
                videoCount: library.videos.length,
                audioCount: library.audios.length,
                onChanged: (_LibFilter next) => setState(() => _filter = next),
              ),
              if (showSearch) ...<Widget>[
                const SizedBox(height: 12),
                _SearchField(
                  controller: _searchController,
                  onChanged: (String value) => setState(() => _query = value),
                  onClear: _clearSearch,
                ),
              ],
              if (libraryAsync.hasError) ...<Widget>[
                const SizedBox(height: 12),
                const Text(
                  '本地资料读取失败，下拉刷新重试',
                  style: TextStyle(fontSize: 11.5, color: AppColors.pinkDark),
                ),
              ],
              const SizedBox(height: 18),
              if (!anyRaw)
                const _EmptyLibrary()
              else if (!anyVisible)
                _NoSearchResult(onClear: _clearSearch)
              else ...<Widget>[
                if (showPacks) ...<Widget>[
                  _SectionTitle(label: 'AI 借鉴数据包', count: '${packs.length} 份'),
                  for (final AiPack p in packs) ...<Widget>[
                    _PackCard(pack: p, onDelete: () => _deletePack(p)),
                    const SizedBox(height: 10),
                  ],
                  const SizedBox(height: 6),
                ],
                if (showVideos) ...<Widget>[
                  _SectionTitle(label: '分析过的视频', count: '${videos.length} 条'),
                  for (final SubtitleSource v in videos) ...<Widget>[
                    _VideoCard(source: v, onTap: () => _openVideo(v)),
                    const SizedBox(height: 10),
                  ],
                  const SizedBox(height: 6),
                ],
                if (showAudios) ...<Widget>[
                  _SectionTitle(label: '已缓存音频', count: '${audios.length} 段'),
                  for (final CachedAudio a in audios) ...<Widget>[
                    _AudioCard(
                      audio: a,
                      onTap: () => _openAudio(a),
                      onDelete: () => _deleteAudio(a),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _deletePack(AiPack pack) async {
    await ref.read(aiPacksProvider.notifier).remove(pack.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已删除「${pack.upName}」的数据包'),
          duration: const Duration(seconds: 3),
          persist: false,
          action: SnackBarAction(
            label: '撤销',
            onPressed: () {
              ref.read(aiPacksProvider.notifier).restore(pack);
            },
          ),
        ),
      );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.filter,
    required this.packCount,
    required this.videoCount,
    required this.audioCount,
    required this.onChanged,
  });

  final _LibFilter filter;
  final int packCount;
  final int videoCount;
  final int audioCount;
  final ValueChanged<_LibFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: <Widget>[
          _FilterPill(
            label: '全部',
            count: packCount + videoCount + audioCount,
            selected: filter == _LibFilter.all,
            onTap: () => onChanged(_LibFilter.all),
          ),
          const SizedBox(width: 8),
          _FilterPill(
            label: '数据包',
            count: packCount,
            selected: filter == _LibFilter.packs,
            onTap: () => onChanged(_LibFilter.packs),
          ),
          const SizedBox(width: 8),
          _FilterPill(
            label: '视频',
            count: videoCount,
            selected: filter == _LibFilter.videos,
            onTap: () => onChanged(_LibFilter.videos),
          ),
          const SizedBox(width: 8),
          _FilterPill(
            label: '音频',
            count: audioCount,
            selected: filter == _LibFilter.audios,
            onTap: () => onChanged(_LibFilter.audios),
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppColors.pinkSoft : AppColors.surfaceSoft,
          borderRadius: BorderRadius.circular(100),
          border: Border.all(
            color: selected ? AppColors.pinkBorder : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected ? AppColors.pinkDark : AppColors.muted,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              '$count',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: selected ? AppColors.pinkDark : AppColors.tertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.label, required this.count});

  final String label;
  final String count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: <Widget>[
          Text(
            label,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            count,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: AppColors.tertiary,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Column(
        children: <Widget>[
          const Center(
            child: BrandLogo(size: 82, style: BrandLogoStyle.markOnLight),
          ),
          const SizedBox(height: 16),
          const Center(
            child: Text(
              '还没有本地资料',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VideoCard extends StatelessWidget {
  const _VideoCard({required this.source, required this.onTap});

  final SubtitleSource source;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String title = source.title.trim().isEmpty
        ? source.bvid
        : source.title.trim();
    final String meta = <String>[
      if (source.owner.trim().isNotEmpty) source.owner.trim(),
      if (source.tracks.isNotEmpty) '${source.tracks.length} 条字幕轨',
      if (source.duration > 0) fmtSec(source.duration),
    ].join(' · ');

    return Material(
      color: AppColors.surfaceSoft,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 92,
                      height: 58,
                      child: source.cover.isEmpty
                          ? const _CoverPlaceholder()
                          : CachedImage(
                              source.cover,
                              fit: BoxFit.cover,
                              errorBuilder: (
                                BuildContext context,
                                Object error,
                                StackTrace? stackTrace,
                              ) => const _CoverPlaceholder(),
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          meta.isEmpty ? source.bvid : meta,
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
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: AppColors.tertiary,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _VideoStats(source: source),
              const SizedBox(height: 4),
              VideoCardActions(
                bvid: source.bvid,
                title: title,
                owner: source.owner,
                cover: source.cover,
                durationSec: source.duration,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CoverPlaceholder extends StatelessWidget {
  const _CoverPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFE9EDF2),
      alignment: Alignment.center,
      child: const Icon(
        Icons.movie_outlined,
        size: 22,
        color: AppColors.tertiary,
      ),
    );
  }
}

/// 视频卡片数据行：播放、互动（弹幕/点赞/投币/收藏/评论）与发布日期。
class _VideoStats extends StatelessWidget {
  const _VideoStats({required this.source});

  final SubtitleSource source;

  @override
  Widget build(BuildContext context) {
    final List<Widget> items = <Widget>[
      if (source.play > 0)
        _stat(Icons.play_arrow_rounded, '${fmtCount(source.play)} 播放'),
      if (source.danmaku > 0) _text('弹幕 ${fmtCount(source.danmaku)}'),
      if (source.like > 0) _text('点赞 ${fmtCount(source.like)}'),
      if (source.coin > 0) _text('投币 ${fmtCount(source.coin)}'),
      if (source.favorite > 0) _text('收藏 ${fmtCount(source.favorite)}'),
      if (source.comment > 0) _text('评论 ${fmtCount(source.comment)}'),
      if (source.pubdate > 0) _text('${fmtDate(source.pubdate)} 发布'),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 10,
      runSpacing: 3,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: items,
    );
  }

  Widget _stat(IconData icon, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Icon(icon, size: 12, color: AppColors.tertiary),
      const SizedBox(width: 2),
      _text(label),
    ],
  );

  Widget _text(String label) => Text(
    label,
    style: const TextStyle(
      fontSize: 10.5,
      fontWeight: FontWeight.w600,
      color: AppColors.tertiary,
    ),
  );
}

class _AudioCard extends StatelessWidget {
  const _AudioCard({
    required this.audio,
    required this.onTap,
    required this.onDelete,
  });

  final CachedAudio audio;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final String title = audio.title.trim().isEmpty
        ? audio.bvid
        : audio.title.trim();
    final String meta = <String>[
      if (audio.owner.trim().isNotEmpty) audio.owner.trim(),
      _fmtBytes(audio.sizeBytes),
    ].join(' · ');
    final String subtitle = audio.cachedAt > 0
        ? '$meta · ${fmtDateTime(DateTime.fromMillisecondsSinceEpoch(audio.cachedAt))}'
        : meta;

    return Material(
      color: AppColors.surfaceSoft,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(11, 11, 6, 11),
          child: Row(
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 54,
                  height: 54,
                  child: audio.cover.isEmpty
                      ? const _AudioCoverPlaceholder()
                      : CachedImage(
                          audio.cover,
                          fit: BoxFit.cover,
                          errorBuilder: (
                            BuildContext context,
                            Object error,
                            StackTrace? stackTrace,
                          ) => const _AudioCoverPlaceholder(),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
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
              const Icon(
                Icons.play_circle_outline_rounded,
                size: 26,
                color: AppColors.pink,
              ),
              IconButton(
                tooltip: '删除缓存',
                onPressed: onDelete,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 18,
                  color: AppColors.tertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AudioCoverPlaceholder extends StatelessWidget {
  const _AudioCoverPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.pinkSoft,
      alignment: Alignment.center,
      child: const Icon(
        Icons.graphic_eq_rounded,
        size: 24,
        color: AppColors.pink,
      ),
    );
  }
}

String _fmtBytes(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) return '${(bytes / 1024).round()} KB';
  return '$bytes B';
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        style: const TextStyle(fontSize: 12.5, color: AppColors.ink),
        decoration: InputDecoration(
          hintText: '搜索 UP 主、视频或音频',
          hintStyle: const TextStyle(fontSize: 12.5, color: AppColors.tertiary),
          prefixIcon: const Icon(
            Icons.search_rounded,
            size: 18,
            color: AppColors.tertiary,
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 38,
            minHeight: 38,
          ),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: '清除搜索',
                  onPressed: onClear,
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: AppColors.tertiary,
                  ),
                ),
          border: InputBorder.none,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
        ),
      ),
    );
  }
}

class _NoSearchResult extends StatelessWidget {
  const _NoSearchResult({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 48),
      child: Column(
        children: <Widget>[
          const Icon(
            Icons.search_off_rounded,
            size: 34,
            color: AppColors.tertiary,
          ),
          const SizedBox(height: 10),
          const Text(
            '没有找到匹配的本地资料',
            style: TextStyle(fontSize: 13, color: AppColors.muted),
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: onClear,
            style: TextButton.styleFrom(foregroundColor: AppColors.pinkDark),
            child: const Text('清除搜索'),
          ),
        ],
      ),
    );
  }
}

class _PackCard extends StatelessWidget {
  const _PackCard({required this.pack, required this.onDelete});

  final AiPack pack;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final DateTime dt = DateTime.fromMillisecondsSinceEpoch(pack.createdAt);
    final String preview = _plainPreview(pack.markdown);

    return Material(
      color: AppColors.surfaceSoft,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => showPackPreviewSheet(context, pack),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(15, 14, 15, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      pack.upName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    pack.hasSubtitle ? '含字幕分析' : '不含字幕分析',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: pack.hasSubtitle
                          ? AppColors.pinkDark
                          : AppColors.tertiary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                '${fmtDateTime(dt)} · ${fmtExact(pack.markdown.length)} 字符',
                style: const TextStyle(
                  fontSize: 10.5,
                  color: AppColors.tertiary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                preview,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.muted,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 9),
              const Divider(height: 1, color: AppColors.borderSoft),
              const SizedBox(height: 4),
              Row(
                children: <Widget>[
                  _PackAction(
                    icon: Icons.visibility_outlined,
                    label: '查看',
                    onTap: () => showPackPreviewSheet(context, pack),
                  ),
                  const SizedBox(width: 16),
                  _PackAction(
                    icon: Icons.copy_rounded,
                    label: '复制',
                    onTap: () => copyPackMarkdown(context, pack),
                  ),
                  const SizedBox(width: 16),
                  _PackAction(
                    icon: Icons.file_download_outlined,
                    label: '导出',
                    onTap: () => exportPackMarkdown(context, pack),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: '删除',
                    onPressed: onDelete,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: AppColors.tertiary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PackAction extends StatelessWidget {
  const _PackAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 14, color: AppColors.muted),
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

/// 列表卡片里的摘录不直接露出 `#`、`-` 等 Markdown 标记。
String _plainPreview(String markdown, {int maxLines = 3}) {
  final List<String> out = <String>[];
  for (final String line in markdown.split('\n')) {
    final String trimmed = line.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith('>') ||
        trimmed.startsWith('```') ||
        RegExp(r'^#\s+').hasMatch(trimmed)) {
      continue;
    }
    String text = trimmed;
    final RegExpMatch? heading = RegExp(r'^#{1,6}\s+(.*)$').firstMatch(text);
    if (heading != null) {
      text = heading.group(1) ?? '';
    } else {
      final RegExpMatch? bullet = RegExp(r'^[-*+]\s+(.*)$').firstMatch(text);
      final RegExpMatch? ordered = RegExp(r'^\d+[.)]\s+(.*)$').firstMatch(text);
      if (bullet != null) {
        text = '· ${bullet.group(1) ?? ''}';
      } else if (ordered != null) {
        text = '· ${ordered.group(1) ?? ''}';
      }
    }
    text = text
        .replaceAll('**', '')
        .replaceAll('`', '')
        .replaceAllMapped(
          RegExp(r'\[([^\]]+)\]\([^)]+\)'),
          (Match m) => m.group(1) ?? '',
        )
        .trim();
    if (text.isNotEmpty) out.add(text);
    if (out.length >= maxLines) break;
  }
  return out.join('\n');
}
