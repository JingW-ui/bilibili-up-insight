import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../domain/collection.dart';
import 'bench_widgets.dart';
import '../../../../core/widgets/cached_image.dart';

class CollectionsSection extends StatefulWidget {
  const CollectionsSection({
    super.key,
    required this.collections,
    required this.loading,
    required this.onOpen,
    this.error = '',
  });

  final List<CollectionInfo> collections;
  final bool loading;
  final String error;
  final ValueChanged<CollectionInfo> onOpen;

  @override
  State<CollectionsSection> createState() => _CollectionsSectionState();
}

class _CollectionsSectionState extends State<CollectionsSection> {
  static const int _collapsedCount = 4;
  bool _expanded = false;

  @override
  void didUpdateWidget(covariant CollectionsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.collections.length <= _collapsedCount && _expanded) {
      _expanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<CollectionInfo> collections = widget.collections;
    final bool canCollapse = collections.length > _collapsedCount;
    final List<CollectionInfo> visible = canCollapse && !_expanded
        ? collections.take(_collapsedCount).toList()
        : collections;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SectionHeader(
          title: '合集与系列',
          badge: widget.loading ? '读取中' : '${collections.length} 个',
          description: '按合集查看封面、单集播放与平均时长；点开合集可一键复制全部封面链接或标题给 AI。',
        ),
        const SizedBox(height: 12),
        if (widget.loading && collections.isEmpty)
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
                  '正在获取合集与系列…',
                  style: TextStyle(fontSize: 12.5, color: AppColors.muted),
                ),
              ],
            ),
          )
        else if (collections.isEmpty)
          InfoPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  widget.error.isNotEmpty
                      ? '合集获取失败：${widget.error}'
                      : '这位 UP 主没有公开的合集或系列。',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.muted,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          )
        else ...<Widget>[
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final double width = (constraints.maxWidth - 10) / 2;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: visible.map((CollectionInfo c) {
                  return SizedBox(
                    width: width,
                    child: _CollectionCard(
                      collection: c,
                      onTap: () => widget.onOpen(c),
                    ),
                  );
                }).toList(),
              );
            },
          ),
          if (canCollapse) ...<Widget>[
            const SizedBox(height: 2),
            Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _expanded = !_expanded),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        _expanded ? '收起合集' : '展开全部 ${collections.length} 个',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        _expanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 17,
                        color: AppColors.tertiary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _CollectionCard extends StatelessWidget {
  const _CollectionCard({required this.collection, required this.onTap});

  final CollectionInfo collection;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceSoft,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  const ColoredBox(color: Color(0xFFE7ECF0)),
                  if (collection.cover.isNotEmpty)
                    CachedImage(
                      collection.cover,
                      fit: BoxFit.cover,
                      errorBuilder:
                          (
                            BuildContext context,
                            Object error,
                            StackTrace? stack,
                          ) => const Icon(
                            Icons.video_library_outlined,
                            color: AppColors.tertiary,
                          ),
                    ),
                  Positioned(
                    left: 7,
                    top: 7,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: collection.isSeason
                            ? AppColors.pink
                            : const Color(0xFF57606A),
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: Text(
                        collection.typeLabel,
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    collection.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '共 ${collection.total} 集${collection.updated > 0 ? ' · 更新至 ${fmtDate(collection.updated)}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10,
                      color: AppColors.tertiary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
