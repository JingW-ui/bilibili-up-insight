import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/links.dart';
import '../../../../core/widgets/cached_image.dart';
import '../../../../core/widgets/video_card_actions.dart';
import '../../domain/cover_copy_text.dart';
import '../../domain/up_video.dart';

enum _VideoSort { latest, play, comment, duration }

extension on _VideoSort {
  String get label => switch (this) {
    _VideoSort.latest => '最新',
    _VideoSort.play => '播放',
    _VideoSort.comment => '评论',
    _VideoSort.duration => '时长',
  };
}

/// 投稿工作台：支持搜索、按最新/播放/评论/时长排序，卡片叠加相对均值倍数，
/// 底部只保留「字幕」快捷入口，弹幕、加入音乐与复制操作收进「更多」。
class RecentVideosSection extends StatefulWidget {
  const RecentVideosSection({
    super.key,
    required this.videos,
    this.averagePlay = 0,
    this.hitPlay = 0,
  });

  final List<UpVideo> videos;

  /// 创作画像窗口内的平均播放量，用于卡片上的相对表现标记。
  final int averagePlay;

  /// 爆款判定阈值（画像窗口内中位播放的 2 倍）；未提供时退化用 2× 平均播放。
  final int hitPlay;

  @override
  State<RecentVideosSection> createState() => _RecentVideosSectionState();
}

class _RecentVideosSectionState extends State<RecentVideosSection> {
  static const int _pageSize = 10;

  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  _VideoSort _sort = _VideoSort.latest;
  int _limit = _pageSize;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _resetPaging() {
    _limit = _pageSize;
  }

  List<UpVideo> _filteredAndSorted() {
    final String q = _query.trim().toLowerCase();
    final List<UpVideo> list = widget.videos.where((UpVideo v) {
      if (q.isEmpty) return true;
      return v.title.toLowerCase().contains(q) ||
          v.bvid.toLowerCase().contains(q);
    }).toList();
    switch (_sort) {
      case _VideoSort.latest:
        list.sort((UpVideo a, UpVideo b) => b.created.compareTo(a.created));
      case _VideoSort.play:
        list.sort((UpVideo a, UpVideo b) {
          final int c = b.play.compareTo(a.play);
          return c != 0 ? c : b.created.compareTo(a.created);
        });
      case _VideoSort.comment:
        list.sort((UpVideo a, UpVideo b) {
          final int c = b.comment.compareTo(a.comment);
          return c != 0 ? c : b.play.compareTo(a.play);
        });
      case _VideoSort.duration:
        list.sort((UpVideo a, UpVideo b) {
          final int c = b.length.compareTo(a.length);
          return c != 0 ? c : b.created.compareTo(a.created);
        });
    }
    return list;
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() {
      _query = '';
      _resetPaging();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.videos.isEmpty) return const SizedBox.shrink();
    final List<UpVideo> results = _filteredAndSorted();
    final List<UpVideo> visible = results.take(_limit).toList();
    final bool canExpand = results.length > visible.length;
    final bool canCollapse = _limit > _pageSize && results.length > _pageSize;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: <Widget>[
            const Text(
              '最近投稿',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _query.trim().isEmpty
                    ? '已加载 ${widget.videos.length} 条 · 可搜索与排序'
                    : '匹配 ${results.length} 条',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: AppColors.tertiary),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          height: 38,
          decoration: BoxDecoration(
            color: AppColors.surfaceSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: TextField(
            controller: _searchController,
            onChanged: (String value) {
              setState(() {
                _query = value;
                _resetPaging();
              });
            },
            textInputAction: TextInputAction.search,
            style: const TextStyle(
              fontSize: 12.5,
              color: AppColors.ink,
              fontWeight: FontWeight.w500,
            ),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              prefixIcon: const Icon(
                Icons.search_rounded,
                size: 18,
                color: AppColors.tertiary,
              ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 36,
                minHeight: 38,
              ),
              hintText: '搜索标题或 BV 号',
              hintStyle: const TextStyle(
                fontSize: 12.5,
                color: AppColors.tertiary,
                fontWeight: FontWeight.w500,
              ),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清空搜索',
                      padding: EdgeInsets.zero,
                      splashRadius: 16,
                      onPressed: _clearSearch,
                      icon: const Icon(
                        Icons.cancel_rounded,
                        size: 17,
                        color: AppColors.tertiary,
                      ),
                    ),
              suffixIconConstraints: const BoxConstraints(
                minWidth: 34,
                minHeight: 38,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            for (final _VideoSort sort in _VideoSort.values)
              _SortChip(
                key: ValueKey<String>('video_sort_${sort.name}'),
                label: sort.label,
                selected: _sort == sort,
                onTap: () {
                  setState(() {
                    _sort = sort;
                    _resetPaging();
                  });
                },
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (results.isEmpty)
          _EmptySearch(query: _query.trim(), onClear: _clearSearch)
        else
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              const double gap = 10;
              final double cardWidth = (constraints.maxWidth - gap) / 2;
              return Wrap(
                spacing: gap,
                runSpacing: 18,
                children: <Widget>[
                  for (final UpVideo video in visible)
                    SizedBox(
                      width: cardWidth,
                      child: _RecentVideoCard(
                        video: video,
                        averagePlay: widget.averagePlay,
                        hitPlay: widget.hitPlay,
                      ),
                    ),
                ],
              );
            },
          ),
        if (canExpand) ...<Widget>[
          const SizedBox(height: 8),
          Center(
            child: _ExpandButton(
              label: '展开更多（还有 ${results.length - visible.length} 条）',
              icon: Icons.expand_more_rounded,
              onTap: () => setState(() {
                _limit = math.min(_limit + _pageSize, results.length);
              }),
            ),
          ),
        ] else if (canCollapse) ...<Widget>[
          const SizedBox(height: 8),
          Center(
            child: _ExpandButton(
              label: '收起列表',
              icon: Icons.expand_less_rounded,
              onTap: () => setState(_resetPaging),
            ),
          ),
        ],
      ],
    );
  }
}

class _SortChip extends StatelessWidget {
  const _SortChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.ink : AppColors.surfaceSoft,
      borderRadius: BorderRadius.circular(100),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(100),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: selected ? Colors.white : AppColors.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _ExpandButton extends StatelessWidget {
  const _ExpandButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              label,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.muted,
              ),
            ),
            const SizedBox(width: 2),
            Icon(icon, size: 17, color: AppColors.tertiary),
          ],
        ),
      ),
    );
  }
}

class _EmptySearch extends StatelessWidget {
  const _EmptySearch({required this.query, required this.onClear});

  final String query;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: <Widget>[
          const Icon(
            Icons.search_off_rounded,
            size: 28,
            color: AppColors.tertiary,
          ),
          const SizedBox(height: 8),
          Text(
            '没有匹配「$query」的投稿',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 8),
          GestureDetector(
            onTap: onClear,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Text(
                '清空搜索',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.pinkDark,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentVideoCard extends StatelessWidget {
  const _RecentVideoCard({
    required this.video,
    required this.averagePlay,
    required this.hitPlay,
  });

  final UpVideo video;
  final int averagePlay;
  final int hitPlay;

  bool get _isHit {
    final int threshold = hitPlay > 0 ? hitPlay : averagePlay * 2;
    return threshold > 0 && video.play >= threshold;
  }

  void _openVideo() {
    if (video.bvid.isEmpty) return;
    openBilibiliVideo(video.bvid);
  }

  Future<void> _copyText(
    BuildContext context,
    String raw,
    String message,
  ) async {
    final String text = raw.trim();
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _ratioBadge() {
    if (averagePlay <= 0 || video.play <= 0) return '';
    final double ratio = video.play / averagePlay;
    final String multiple = ratio >= 10
        ? '${ratio.toStringAsFixed(0)}×'
        : '${ratio.toStringAsFixed(1)}×';
    if (_isHit) return '爆款 $multiple';
    if (ratio >= 1) return '${ratio.toStringAsFixed(1)}× 均值';
    return '${ratio.toStringAsFixed(2)}× 均值';
  }

  @override
  Widget build(BuildContext context) {
    final String badge = _ratioBadge();
    final bool hit = _isHit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _openVideo,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      const ColoredBox(color: Color(0xFFE7ECF0)),
                      if (video.pic.isNotEmpty)
                        CachedImage(
                          video.pic,
                          fit: BoxFit.cover,
                          cacheWidth: 360,
                          errorBuilder:
                              (
                                BuildContext context,
                                Object error,
                                StackTrace? stack,
                              ) => const Icon(
                                Icons.ondemand_video_rounded,
                                size: 26,
                                color: AppColors.tertiary,
                              ),
                        )
                      else
                        const Icon(
                          Icons.ondemand_video_rounded,
                          size: 26,
                          color: AppColors.tertiary,
                        ),
                      if (badge.isNotEmpty)
                        Positioned(
                          left: 6,
                          top: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: hit
                                  ? AppColors.pink
                                  : const Color(0xB3000000),
                              borderRadius: BorderRadius.circular(100),
                            ),
                            child: Text(
                              badge,
                              style: const TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                height: 1.1,
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(6, 18, 6, 5),
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: <Color>[
                                Color(0x00000000),
                                Color(0xB3000000),
                              ],
                            ),
                          ),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Row(
                                  children: <Widget>[
                                    const Icon(
                                      Icons.play_arrow_rounded,
                                      size: 12,
                                      color: Colors.white,
                                    ),
                                    const SizedBox(width: 1),
                                    Text(
                                      video.play > 0
                                          ? fmtCount(video.play)
                                          : '—',
                                      maxLines: 1,
                                      style: const TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white,
                                        height: 1.1,
                                      ),
                                    ),
                                    const SizedBox(width: 7),
                                    const Icon(
                                      Icons.forum_outlined,
                                      size: 11,
                                      color: Colors.white,
                                    ),
                                    const SizedBox(width: 2),
                                    Flexible(
                                      child: Text(
                                        fmtCount(video.danmaku),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                          height: 1.1,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (video.length > 0) ...<Widget>[
                                const SizedBox(width: 4),
                                Text(
                                  fmtSec(video.length),
                                  maxLines: 1,
                                  style: const TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                    height: 1.1,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 7),
              SizedBox(
                height: 32,
                child: Text(
                  video.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                    height: 1.35,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                fmtDate(video.created),
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.tertiary,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        VideoCardActions(
          compact: true,
          collapseSecondary: true,
          bvid: video.bvid,
          title: video.title,
          cover: video.pic,
          durationSec: video.length,
          extraMenuActions: <VideoCardMenuAction>[
            VideoCardMenuAction(
              label: '复制给 AI（标题 + 封面）',
              icon: Icons.auto_awesome_rounded,
              onTap: () => _copyText(
                context,
                buildCoverTitlePairsText(<({String title, String pic})>[
                  (title: video.title, pic: video.pic),
                ], numbered: false),
                '已复制标题与封面',
              ),
            ),
            VideoCardMenuAction(
              label: '复制封面链接',
              icon: Icons.image_outlined,
              onTap: () => _copyText(
                context,
                buildCoverLinksText(<String>[video.pic]),
                '已复制封面链接',
              ),
            ),
            VideoCardMenuAction(
              label: '复制标题',
              icon: Icons.title_rounded,
              onTap: () => _copyText(
                context,
                buildTitlesText(<String>[video.title]),
                '已复制标题',
              ),
            ),
          ],
        ),
      ],
    );
  }
}
