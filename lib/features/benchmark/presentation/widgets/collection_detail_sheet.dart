import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/network/relay_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/links.dart';
import '../../data/up_data_repository.dart';
import '../../domain/collection.dart';
import '../../domain/cover_copy_text.dart';
import '../../../../core/widgets/cached_image.dart';
import '../../../../core/widgets/video_card_actions.dart';
import 'copy_action_button.dart';

class CollectionDetailSheet extends ConsumerStatefulWidget {
  const CollectionDetailSheet({
    super.key,
    required this.mid,
    required this.collection,
    required this.onUseForSubtitles,
  });

  final String mid;
  final CollectionInfo collection;
  final void Function(CollectionInfo collection, List<CollectionItem> items)
  onUseForSubtitles;

  @override
  ConsumerState<CollectionDetailSheet> createState() =>
      _CollectionDetailSheetState();
}

class _CollectionDetailSheetState extends ConsumerState<CollectionDetailSheet> {
  List<CollectionItem>? _items;
  bool _loading = true;
  String _error = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final List<CollectionItem> items = await ref
          .read(upDataRepositoryProvider)
          .fetchCollectionArchives(widget.mid, widget.collection);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is RelayException ? e.message : '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final CollectionInfo c = widget.collection;
    final List<CollectionItem> items = _items ?? const <CollectionItem>[];
    final int totalPlay = items.fold<int>(
      0,
      (int a, CollectionItem b) => a + b.play,
    );
    final int totalDur = items.fold<int>(
      0,
      (int a, CollectionItem b) => a + b.duration,
    );
    final double avgDur = items.isEmpty ? 0 : totalDur / items.length;

    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
            child: Row(
              children: <Widget>[
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.borderSoft,
                    borderRadius: BorderRadius.circular(100),
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 22,
                    color: AppColors.tertiary,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : _error.isNotEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(
                            Icons.error_outline_rounded,
                            size: 34,
                            color: AppColors.tertiary,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '加载失败：$_error',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.muted,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextButton(onPressed: _load, child: const Text('重试')),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
                    physics: const BouncingScrollPhysics(),
                    children: <Widget>[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: <Widget>[
                          _CollectionCover(cover: c.cover),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: c.isSeason
                                            ? AppColors.pinkSoft
                                            : AppColors.surfaceSoft,
                                        borderRadius: BorderRadius.circular(
                                          100,
                                        ),
                                      ),
                                      child: Text(
                                        c.typeLabel,
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w800,
                                          color: c.isSeason
                                              ? AppColors.pinkDark
                                              : AppColors.muted,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '共 ${c.total} 集',
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: AppColors.tertiary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  c.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                    color: AppColors.ink,
                                    height: 1.3,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '播放 ${fmtCount(totalPlay)} · 均长 ${fmtDuration(avgDur)}',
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
                        ],
                      ),
                      const SizedBox(height: 14),
                      Container(
                        height: 42,
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: CopyActionButton(
                                emphasized: true,
                                label: '复制封面链接',
                                icon: Icons.image_outlined,
                                enabled: items.any(
                                  (CollectionItem e) => e.pic.trim().isNotEmpty,
                                ),
                                buildText: () => buildCoverLinksText(
                                  items.map((CollectionItem e) => e.pic),
                                ),
                              ),
                            ),
                            Container(
                              width: 1,
                              height: 16,
                              color: AppColors.borderSoft,
                            ),
                            Expanded(
                              child: CopyActionButton(
                                emphasized: true,
                                label: '复制全部标题',
                                icon: Icons.title_rounded,
                                enabled: items.any(
                                  (CollectionItem e) =>
                                      e.title.trim().isNotEmpty,
                                ),
                                buildText: () => buildTitlesText(
                                  items.map((CollectionItem e) => e.title),
                                ),
                              ),
                            ),
                            Container(
                              width: 1,
                              height: 16,
                              color: AppColors.borderSoft,
                            ),
                            Expanded(
                              child: _SheetActionButton(
                                label: '分析字幕',
                                icon: Icons.subtitles_rounded,
                                enabled: items.isNotEmpty,
                                onTap: () {
                                  widget.onUseForSubtitles(c, items);
                                  Navigator.of(context).pop();
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Divider(height: 1, color: AppColors.borderSoft),
                      for (int i = 0; i < items.length; i++) ...<Widget>[
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              GestureDetector(
                                onTap: () => openBilibiliVideo(items[i].bvid),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: SizedBox(
                                    width: 92,
                                    height: 56,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: <Widget>[
                                        const ColoredBox(
                                          color: Color(0xFFE7ECF0),
                                        ),
                                        if (items[i].pic.isNotEmpty)
                                          CachedImage(
                                            items[i].pic,
                                            fit: BoxFit.cover,
                                            errorBuilder:
                                                (
                                                  BuildContext context,
                                                  Object e,
                                                  StackTrace? s,
                                                ) => const Icon(
                                                  Icons.videocam_outlined,
                                                  size: 18,
                                                  color: AppColors.tertiary,
                                                ),
                                          ),
                                        Positioned(
                                          right: 4,
                                          bottom: 4,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 4,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Colors.black54,
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              fmtSec(items[i].duration),
                                              style: const TextStyle(
                                                fontSize: 8.5,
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
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    GestureDetector(
                                      onTap: () =>
                                          openBilibiliVideo(items[i].bvid),
                                      child: Text(
                                        '${i + 1}. ${items[i].title}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.ink,
                                          height: 1.35,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '▶ ${fmtCount(items[i].play)} · 弹幕 ${fmtCount(items[i].danmaku)} · ${fmtDate(items[i].pubdate)}',
                                      style: const TextStyle(
                                        fontSize: 9.5,
                                        color: AppColors.tertiary,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Row(
                                      children: <Widget>[
                                        CopyActionButton(
                                          dense: true,
                                          label: '复制封面',
                                          icon: Icons.image_outlined,
                                          enabled: items[i].pic
                                              .trim()
                                              .isNotEmpty,
                                          buildText: () => buildCoverLinksText(
                                            <String>[items[i].pic],
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        CopyActionButton(
                                          dense: true,
                                          label: '复制标题',
                                          icon: Icons.title_rounded,
                                          enabled: items[i].title
                                              .trim()
                                              .isNotEmpty,
                                          buildText: () => buildTitlesText(
                                            <String>[items[i].title],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 1),
                                    VideoCardActions(
                                      compact: true,
                                      inSheet: true,
                                      bvid: items[i].bvid,
                                      title: items[i].title,
                                      cover: items[i].pic,
                                      durationSec: items[i].duration,
                                      onNavigate:
                                          (
                                            BuildContext navContext,
                                            String location,
                                          ) {
                                            final GoRouter router = GoRouter.of(
                                              navContext,
                                            );
                                            Navigator.of(navContext).pop();
                                            WidgetsBinding.instance
                                                .addPostFrameCallback((_) {
                                                  router.push(location);
                                                });
                                          },
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1, color: AppColors.borderSoft),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _CollectionCover extends StatelessWidget {
  const _CollectionCover({required this.cover});

  final String cover;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 118,
        height: 66,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const ColoredBox(color: Color(0xFFE7ECF0)),
            if (cover.isNotEmpty)
              CachedImage(
                cover,
                fit: BoxFit.cover,
                cacheWidth: 360,
                errorBuilder: (BuildContext context, Object e, StackTrace? s) =>
                    const Icon(
                      Icons.video_library_outlined,
                      size: 22,
                      color: AppColors.tertiary,
                    ),
              )
            else
              const Icon(
                Icons.video_library_outlined,
                size: 22,
                color: AppColors.tertiary,
              ),
          ],
        ),
      ),
    );
  }
}

class _SheetActionButton extends StatelessWidget {
  const _SheetActionButton({
    required this.label,
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            height: 42,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(icon, size: 14, color: AppColors.muted),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
