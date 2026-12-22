import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/relay_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/links.dart';
import '../../benchmark/presentation/widgets/bench_widgets.dart';
import '../data/favorites_repository.dart';
import '../domain/fav_models.dart';
import '../../../core/widgets/cached_image.dart';

class FavoritesFolderPage extends ConsumerStatefulWidget {
  const FavoritesFolderPage({
    super.key,
    required this.mediaId,
    this.initialTitle = '',
    this.initialCount = 0,
  });

  final int mediaId;
  final String initialTitle;
  final int initialCount;

  @override
  ConsumerState<FavoritesFolderPage> createState() =>
      _FavoritesFolderPageState();
}

class _FavoritesFolderPageState extends ConsumerState<FavoritesFolderPage> {
  final List<FavVideo> _videos = <FavVideo>[];
  String _title = '';
  int _total = 0;
  bool _hasMore = false;
  int _pn = 0;
  bool _loading = false;
  bool _loadingMore = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _title = widget.initialTitle;
    _total = widget.initialCount;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadFirst());
  }

  Future<void> _loadFirst() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = '';
      _videos.clear();
      _pn = 0;
      _hasMore = false;
    });
    try {
      final FavPageData page = await ref
          .read(favoritesRepositoryProvider)
          .fetchFolderVideos(widget.mediaId, pn: 1);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _pn = 1;
        _videos.addAll(page.videos);
        if (page.folderTitle.isNotEmpty) _title = page.folderTitle;
        _total = page.mediaCount > 0 ? page.mediaCount : widget.initialCount;
        _hasMore = page.hasMore;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is RelayException ? e.message : '$e';
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final FavPageData page = await ref
          .read(favoritesRepositoryProvider)
          .fetchFolderVideos(widget.mediaId, pn: _pn + 1);
      if (!mounted) return;
      final Set<String> seen = _videos
          .map((FavVideo v) => v.bvid.isNotEmpty ? v.bvid : 'a${v.aid}')
          .toSet();
      setState(() {
        _loadingMore = false;
        _pn += 1;
        for (final FavVideo v in page.videos) {
          final String key = v.bvid.isNotEmpty ? v.bvid : 'a${v.aid}';
          if (seen.add(key)) _videos.add(v);
        }
        if (page.mediaCount > 0) _total = page.mediaCount;
        _hasMore = page.hasMore;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(e is RelayException ? e.message : '加载更多失败')),
        );
    }
  }

  void _openUp(String mid, String name) {
    if (mid.isEmpty) return;
    context.push(
      Uri(
        path: '/up/$mid',
        queryParameters: <String, String>{if (name.isNotEmpty) 'name': name},
      ).toString(),
    );
  }

  void _openSubtitle(FavVideo video) {
    if (video.bvid.isEmpty) return;
    context.push(
      Uri(
        path: '/subtitle/${video.bvid}',
        queryParameters: <String, String>{
          if (video.title.isNotEmpty) 'title': video.title,
        },
      ).toString(),
    );
  }

  List<_UpperAgg> _aggregateUps() {
    final Map<String, _UpperAgg> map = <String, _UpperAgg>{};
    for (final FavVideo v in _videos) {
      if (v.upperMid.isEmpty) continue;
      final _UpperAgg agg = map.putIfAbsent(
        v.upperMid,
        () => _UpperAgg(mid: v.upperMid, name: v.upperName, face: v.upperFace),
      );
      agg.count += 1;
      agg.play += v.play;
    }
    final List<_UpperAgg> list = map.values.toList();
    list.sort((_UpperAgg a, _UpperAgg b) {
      final int c = b.count.compareTo(a.count);
      return c != 0 ? c : b.play.compareTo(a.play);
    });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final List<_UpperAgg> uppers = _aggregateUps();
    final String title = _title.isEmpty ? '收藏夹' : _title;

    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : _loadFirst,
            icon: const Icon(
              Icons.refresh_rounded,
              size: 22,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          color: AppColors.pink,
          onRefresh: _loadFirst,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 60),
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: AppColors.pinkSoft,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: <Widget>[
                    const Icon(
                      Icons.bookmark_rounded,
                      size: 22,
                      color: AppColors.pinkDark,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              color: AppColors.ink,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '共 ${_total > 0 ? _total : _videos.length} 条收藏 · 已加载 ${_videos.length} 条${uppers.isNotEmpty ? ' · ${uppers.length} 位 UP 主' : ''}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              if (_loading)
                const InfoPanel(
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      ),
                      SizedBox(width: 10),
                      Text(
                        '正在读取收藏夹里的视频…',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                )
              else if (_error.isNotEmpty)
                NoticePanel(
                  icon: Icons.error_outline_rounded,
                  text: _error,
                  actionLabel: '重试',
                  onAction: _loadFirst,
                  isError: true,
                )
              else if (_videos.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 30),
                  child: Column(
                    children: <Widget>[
                      Icon(
                        Icons.video_library_outlined,
                        size: 42,
                        color: AppColors.border,
                      ),
                      SizedBox(height: 10),
                      Text(
                        '这个收藏夹里还没有视频',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      SizedBox(height: 5),
                      Text(
                        '去 B 站收藏一些视频后再回来刷新吧。',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.tertiary,
                        ),
                      ),
                    ],
                  ),
                )
              else ...<Widget>[
                SectionHeader(
                  title: '收藏里的 UP 主',
                  badge: '${uppers.length} 位',
                  description: '按已加载视频数排序；点击任意一位进入完整解析页。',
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSoft,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: <Widget>[
                      for (int i = 0; i < uppers.length && i < 30; i++)
                        _UpperRow(
                          agg: uppers[i],
                          onTap: () => _openUp(uppers[i].mid, uppers[i].name),
                        ),
                    ],
                  ),
                ),
                if (uppers.length > 30) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    '仅展示前 30 位，加载更多收藏视频后榜单会同步更新',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppColors.tertiary,
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                SectionHeader(
                  title: '收藏视频',
                  badge: '已加载 ${_videos.length}',
                  description:
                      '点击封面打开原视频；「字幕提取」在 App 内查看并下载字幕，「分析 UP 主」进入该 UP 的解析页。',
                ),
                const SizedBox(height: 10),
                for (final FavVideo v in _videos) ...<Widget>[
                  _VideoCard(
                    video: v,
                    onOpenVideo: v.bvid.isEmpty
                        ? null
                        : () => openBilibiliVideo(v.bvid),
                    onExtractSubtitle: v.bvid.isEmpty
                        ? null
                        : () => _openSubtitle(v),
                    onAnalyzeUp: v.upperMid.isEmpty
                        ? null
                        : () => _openUp(v.upperMid, v.upperName),
                  ),
                  const SizedBox(height: 10),
                ],
                if (_hasMore) ...<Widget>[
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 44,
                    child: OutlinedButton(
                      onPressed: _loadingMore ? null : _loadMore,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.pinkDark,
                        side: const BorderSide(color: AppColors.pinkBorder),
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: _loadingMore
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('加载更多视频'),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _UpperAgg {
  _UpperAgg({required this.mid, required this.name, required this.face});

  final String mid;
  final String name;
  final String face;
  int count = 0;
  int play = 0;
}

class _UpperRow extends StatelessWidget {
  const _UpperRow({required this.agg, required this.onTap});

  final _UpperAgg agg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: <Widget>[
            _Avatar(url: agg.face, size: 36),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    agg.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${agg.count} 条收藏视频 · 累计播放 ${fmtCount(agg.play)}',
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppColors.tertiary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  '分析',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.tertiary,
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: AppColors.tertiary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoCard extends StatelessWidget {
  const _VideoCard({
    required this.video,
    required this.onOpenVideo,
    required this.onExtractSubtitle,
    required this.onAnalyzeUp,
  });

  final FavVideo video;
  final VoidCallback? onOpenVideo;
  final VoidCallback? onExtractSubtitle;
  final VoidCallback? onAnalyzeUp;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              GestureDetector(
                onTap: onOpenVideo,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: SizedBox(
                    width: 112,
                    height: 68,
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        if (video.cover.isNotEmpty)
                          CachedImage(
                            video.cover,
                            fit: BoxFit.cover,
                            errorBuilder:
                                (BuildContext c, Object e, StackTrace? s) =>
                                    const ColoredBox(
                                      color: Color(0xFFEAEEF2),
                                      child: Icon(
                                        Icons.play_circle_outline_rounded,
                                        color: AppColors.tertiary,
                                      ),
                                    ),
                          )
                        else
                          const ColoredBox(
                            color: Color(0xFFEAEEF2),
                            child: Icon(
                              Icons.play_circle_outline_rounded,
                              color: AppColors.tertiary,
                            ),
                          ),
                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xB3000000),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              fmtSec(video.duration),
                              style: const TextStyle(
                                fontSize: 9.5,
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  onTap: onOpenVideo,
                  child: Text(
                    video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                      height: 1.4,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              _Avatar(url: video.upperFace, size: 22),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  video.upperName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.muted,
                  ),
                ),
              ),
              if (video.play > 0) ...<Widget>[
                const Icon(
                  Icons.play_arrow_rounded,
                  size: 14,
                  color: AppColors.tertiary,
                ),
                Text(
                  fmtCount(video.play),
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: AppColors.tertiary,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 9),
          Row(
            children: <Widget>[
              _QuietAction(
                icon: Icons.subtitles_rounded,
                label: '字幕提取',
                onTap: onExtractSubtitle,
              ),
              const Spacer(),
              _QuietAction(
                icon: Icons.person_search_rounded,
                label: '分析 UP 主',
                onTap: onAnalyzeUp,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 低调的文字入口：透明背景，与卡片底色一致，只保留图标和文字。
class _QuietAction extends StatelessWidget {
  const _QuietAction({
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
    return Opacity(
      opacity: enabled ? 1 : 0.42,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 14, color: AppColors.tertiary),
              const SizedBox(width: 4),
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
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.url, required this.size});

  final String url;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        color: Color(0xFFEAEEF2),
        shape: BoxShape.circle,
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: url.isEmpty
          ? Icon(
              Icons.person_rounded,
              size: size * 0.62,
              color: AppColors.muted,
            )
          : CachedImage(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              placeholderBuilder: (BuildContext context) => Icon(
                Icons.person_rounded,
                size: size * 0.62,
                color: AppColors.muted,
              ),
              errorBuilder: (BuildContext c, Object e, StackTrace? s) => Icon(
                Icons.person_rounded,
                size: size * 0.62,
                color: AppColors.muted,
              ),
            ),
    );
  }
}
