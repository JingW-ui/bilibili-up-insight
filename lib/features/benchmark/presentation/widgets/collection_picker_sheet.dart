import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/network/relay_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../data/up_data_repository.dart';
import '../../domain/collection.dart';
import '../../../../core/widgets/cached_image.dart';

/// 字幕分析面板里的合集选择弹层：可按名称搜索，点选后按需拉取该合集的视频列表。
class CollectionPickerSheet extends ConsumerStatefulWidget {
  const CollectionPickerSheet({
    super.key,
    required this.mid,
    required this.collections,
    required this.onSelected,
    this.selectedKey = '',
  });

  final String mid;
  final List<CollectionInfo> collections;
  final String selectedKey;
  final void Function(CollectionInfo collection, List<CollectionItem> items)
  onSelected;

  @override
  ConsumerState<CollectionPickerSheet> createState() =>
      _CollectionPickerSheetState();
}

class _CollectionPickerSheetState extends ConsumerState<CollectionPickerSheet> {
  final TextEditingController _query = TextEditingController();
  String _loadingKey = '';
  String _error = '';

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _pick(CollectionInfo c) async {
    if (_loadingKey.isNotEmpty) return;
    setState(() {
      _loadingKey = c.key;
      _error = '';
    });
    try {
      final List<CollectionItem> items = await ref
          .read(upDataRepositoryProvider)
          .fetchCollectionArchives(widget.mid, c);
      if (!mounted) return;
      if (items.isEmpty) {
        setState(() {
          _loadingKey = '';
          _error = '《${c.name}》里没有可分析的视频';
        });
        return;
      }
      widget.onSelected(c, items);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingKey = '';
        _error = e is RelayException ? e.message : '读取合集失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final String q = _query.text.trim().toLowerCase();
    final List<CollectionInfo> filtered = q.isEmpty
        ? widget.collections
        : widget.collections
              .where(
                (CollectionInfo c) =>
                    c.name.toLowerCase().contains(q) || c.typeLabel.contains(q),
              )
              .toList();
    final bool showSearch = widget.collections.length > 8;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        height: MediaQuery.of(context).size.height * 0.78,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    '选择合集分析字幕',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '共 ${widget.collections.length} 个合集 / 系列 · 点击后设为字幕分析范围',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.tertiary,
                      height: 1.4,
                    ),
                  ),
                  if (showSearch) ...<Widget>[
                    const SizedBox(height: 10),
                    Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSoft,
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: Row(
                        children: <Widget>[
                          const Icon(
                            Icons.search_rounded,
                            size: 17,
                            color: AppColors.tertiary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TextField(
                              controller: _query,
                              onChanged: (_) => setState(() {}),
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppColors.ink,
                              ),
                              decoration: const InputDecoration(
                                hintText: '搜索合集名称',
                                hintStyle: TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.tertiary,
                                ),
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                              ),
                            ),
                          ),
                          if (_query.text.isNotEmpty)
                            GestureDetector(
                              onTap: () {
                                _query.clear();
                                setState(() {});
                              },
                              child: const Icon(
                                Icons.cancel_rounded,
                                size: 16,
                                color: AppColors.tertiary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (_error.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 9),
                    Text(
                      _error,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.pinkDark,
                        fontWeight: FontWeight.w600,
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? const Center(
                      child: Text(
                        '没有匹配的合集',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.tertiary,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 2, 20, 26),
                      physics: const BouncingScrollPhysics(),
                      itemCount: filtered.length,
                      separatorBuilder: (BuildContext context, int index) =>
                          const Divider(height: 1, color: AppColors.borderSoft),
                      itemBuilder: (BuildContext context, int index) {
                        final CollectionInfo c = filtered[index];
                        return _PickerRow(
                          collection: c,
                          selected: c.key == widget.selectedKey,
                          loading: c.key == _loadingKey,
                          onTap: () => _pick(c),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PickerRow extends StatelessWidget {
  const _PickerRow({
    required this.collection,
    required this.selected,
    required this.loading,
    required this.onTap,
  });

  final CollectionInfo collection;
  final bool selected;
  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 64,
                height: 36,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    const ColoredBox(color: Color(0xFFE7ECF0)),
                    if (collection.cover.isNotEmpty)
                      CachedImage(
                        collection.cover,
                        fit: BoxFit.cover,
                        cacheWidth: 160,
                        errorBuilder:
                            (
                              BuildContext context,
                              Object error,
                              StackTrace? stack,
                            ) => const Icon(
                              Icons.video_library_outlined,
                              size: 16,
                              color: AppColors.tertiary,
                            ),
                      )
                    else
                      const Icon(
                        Icons.video_library_outlined,
                        size: 16,
                        color: AppColors.tertiary,
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    collection.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${collection.typeLabel} · 共 ${collection.total} 集${collection.updated > 0 ? ' · 更新至 ${fmtDate(collection.updated)}' : ''}',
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
            const SizedBox(width: 8),
            if (loading)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else if (selected)
              const Icon(
                Icons.check_circle_rounded,
                size: 18,
                color: AppColors.pink,
              )
            else
              const Icon(
                Icons.chevron_right_rounded,
                size: 19,
                color: AppColors.tertiary,
              ),
          ],
        ),
      ),
    );
  }
}
