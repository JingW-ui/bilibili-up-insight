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
                        children: <Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: c.isSeason
                                  ? AppColors.pinkSoft
                                  : AppColors.surfaceSoft,
                              borderRadius: BorderRadius.circular(100),
                            ),
                            child: Text(
                              c.typeLabel,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: AppColors.pinkDark,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '共 ${c.total} 集',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.tertiary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        c.name,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: AppColors.ink,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _Summary(
                              label: '已加载',
                              value: '${items.length} 集',
                            ),
                          ),
                          Expanded(
                            child: _Summary(
                              label: '累计播放',
                              value: fmtCount(totalPlay),
                            ),
                          ),
                          Expanded(
                            child: _Summary(
                              label: '单集均长',
                              value: fmtDuration(avgDur),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: CopyActionButton(
                              emphasized: true,
                              label: '复制全部封面链接',
                              icon: Icons.image_outlined,
                              enabled: items.any(
                                (CollectionItem e) => e.pic.trim().isNotEmpty,
                              ),
                              buildText: () => buildCoverLinksText(
                                items.map((CollectionItem e) => e.pic),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: CopyActionButton(
                              emphasized: true,
                              label: '复制全部标题',
                              icon: Icons.title_rounded,
                              enabled: items.any(
                                (CollectionItem e) => e.title.trim().isNotEmpty,
                              ),
                              buildText: () => buildTitlesText(
                                items.map((CollectionItem e) => e.title),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        '复制后可直接粘贴给 AI，让它分析这一组合集的封面与标题特征。',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: AppColors.tertiary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 42,
                        child: FilledButton.icon(
                          onPressed: items.isEmpty
                              ? null
                              : () {
                                  widget.onUseForSubtitles(c, items);
                                  Navigator.of(context).pop();
                                },
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.pink,
                            foregroundColor: Colors.white,
                            shape: const StadiumBorder(),
                            textStyle: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                            elevation: 0,
                          ),
                          icon: const Icon(Icons.subtitles_rounded, size: 17),
                          label: const Text('用这个合集分析字幕'),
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

class _Summary extends StatelessWidget {
  const _Summary({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          value,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w900,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(fontSize: 10.5, color: AppColors.tertiary),
        ),
      ],
    );
  }
}
