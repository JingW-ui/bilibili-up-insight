import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/relay_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/links.dart';
import '../../../core/widgets/cached_image.dart';
import '../../../core/widgets/video_card_actions.dart';
import '../data/up_data_repository.dart';
import '../domain/collection.dart';
import '../domain/cover_copy_text.dart';
import 'widgets/bench_widgets.dart';
import 'widgets/copy_for_ai_sheet.dart';

/// 从合集详情页带着整组单集返回 UP 主解析页，用于直接开始字幕分析。
class CollectionDetailResult {
  const CollectionDetailResult({required this.collection, required this.items});

  final CollectionInfo collection;
  final List<CollectionItem> items;
}

class CollectionDetailPage extends ConsumerStatefulWidget {
  const CollectionDetailPage({
    super.key,
    required this.mid,
    required this.collection,
  });

  final String mid;
  final CollectionInfo collection;

  @override
  ConsumerState<CollectionDetailPage> createState() =>
      _CollectionDetailPageState();
}

class _CollectionDetailPageState extends ConsumerState<CollectionDetailPage> {
  List<CollectionItem>? _items;
  bool _loading = true;
  String _error = '';
  bool _selectionMode = false;
  final Set<int> _selected = <int>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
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
        _selectionMode = false;
        _selected.clear();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is RelayException ? e.message : '$e';
      });
    }
  }

  List<CollectionItem> get _loadedItems => _items ?? const <CollectionItem>[];

  void _enterSelection([int? index]) {
    if (_loadedItems.isEmpty) return;
    setState(() {
      _selectionMode = true;
      if (index != null) _selected.add(index);
    });
  }

  void _exitSelection() {
    if (!_selectionMode && _selected.isEmpty) return;
    setState(() {
      _selectionMode = false;
      _selected.clear();
    });
  }

  void _toggleSelect(int index) {
    setState(() {
      if (!_selected.add(index)) _selected.remove(index);
    });
  }

  void _toggleSelectAll() {
    final int total = _loadedItems.length;
    setState(() {
      if (_selected.length == total) {
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll(List<int>.generate(total, (int i) => i));
      }
    });
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _copyText(String raw, String message) async {
    final String text = raw.trim();
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _showSnack(message);
  }

  void _analyzeSubtitles() {
    final List<CollectionItem> items = _loadedItems;
    if (items.isEmpty) return;
    Navigator.of(
      context,
    ).pop(CollectionDetailResult(collection: widget.collection, items: items));
  }

  @override
  Widget build(BuildContext context) {
    final CollectionInfo c = widget.collection;
    final List<CollectionItem> items = _loadedItems;
    final int totalPlay = items.fold<int>(
      0,
      (int a, CollectionItem b) => a + b.play,
    );
    final int totalDur = items.fold<int>(
      0,
      (int a, CollectionItem b) => a + b.duration,
    );
    final double avgDur = items.isEmpty ? 0 : totalDur / items.length;
    final bool allSelected =
        items.isNotEmpty && _selected.length == items.length;

    final String meta = _loading
        ? '正在加载单集…'
        : (_error.isNotEmpty
              ? '单集数据暂未加载'
              : '播放 ${fmtCount(totalPlay)} · 均长 ${fmtDuration(avgDur)}');

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        leading: _selectionMode
            ? IconButton(
                tooltip: '退出多选',
                onPressed: _exitSelection,
                icon: const Icon(
                  Icons.close_rounded,
                  size: 22,
                  color: AppColors.ink,
                ),
              )
            : const BackButton(),
        title: Text(
          _selectionMode ? '已选 ${_selected.length} 集' : '${c.typeLabel}详情',
        ),
      ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: _load,
          color: AppColors.pink,
          child: ListView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  _CollectionCover(cover: c.cover),
                  const SizedBox(width: 14),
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
                                borderRadius: BorderRadius.circular(100),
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
                          meta,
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
              _buildActionBar(
                _selectionMode
                    ? <Widget>[
                        _ActionButton(
                          label: allSelected ? '取消全选' : '全选',
                          icon: allSelected
                              ? Icons.deselect_rounded
                              : Icons.select_all_rounded,
                          enabled: items.isNotEmpty,
                          onTap: _toggleSelectAll,
                        ),
                        _CopyDivider(),
                        Expanded(
                          child: CopyForAiActionButton(
                            items: <CollectionItem>[
                              for (int i = 0; i < items.length; i++)
                                if (_selected.contains(i)) items[i],
                            ],
                            label: _selected.isEmpty
                                ? '复制给 AI'
                                : '复制 ${_selected.length} 集',
                            enabled: _selected.isNotEmpty,
                            onCopied: (CopyForAiResult result) =>
                                _showSnack(result.feedback),
                          ),
                        ),
                        _CopyDivider(),
                        _ActionButton(
                          label: '取消',
                          icon: Icons.close_rounded,
                          enabled: true,
                          onTap: _exitSelection,
                        ),
                      ]
                    : <Widget>[
                        Expanded(
                          child: CopyForAiActionButton(
                            items: items,
                            enabled: !_loading && items.isNotEmpty,
                            onCopied: (CopyForAiResult result) =>
                                _showSnack(result.feedback),
                          ),
                        ),
                        _CopyDivider(),
                        _ActionButton(
                          label: '多选',
                          icon: Icons.checklist_rounded,
                          enabled: !_loading && items.isNotEmpty,
                          onTap: () => _enterSelection(),
                        ),
                        _CopyDivider(),
                        _ActionButton(
                          label: '分析字幕',
                          icon: Icons.subtitles_rounded,
                          enabled: !_loading && items.isNotEmpty,
                          accent: true,
                          onTap: _analyzeSubtitles,
                        ),
                      ],
              ),
              const SizedBox(height: 14),
              const Divider(height: 1, color: AppColors.borderSoft),
              if (_loading)
                const _CollectionListSkeleton()
              else if (_error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 18),
                  child: NoticePanel(
                    icon: Icons.error_outline_rounded,
                    text: '合集加载失败：$_error',
                    actionLabel: '重试',
                    onAction: _load,
                    isError: true,
                  ),
                )
              else if (items.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 18),
                  child: NoticePanel(
                    icon: Icons.video_library_outlined,
                    text: '这个合集暂时没有可显示的单集。',
                  ),
                )
              else
                for (int i = 0; i < items.length; i++) ...<Widget>[
                  _buildItem(i, items[i]),
                  const Divider(height: 1, color: AppColors.borderSoft),
                ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionBar(List<Widget> children) {
    return Container(
      height: 42,
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: children),
    );
  }

  Widget _buildItem(int index, CollectionItem item) {
    final bool selected = _selected.contains(index);
    final String title = item.title.trim();
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          if (_selectionMode) {
            _toggleSelect(index);
          } else {
            openBilibiliVideo(item.bvid);
          }
        },
        onLongPress: () {
          if (_selectionMode) {
            _toggleSelect(index);
          } else {
            _enterSelection(index);
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _ItemCover(
                item: item,
                selectionMode: _selectionMode,
                selected: selected,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${index + 1}. ${item.title}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.play_arrow_rounded,
                          size: 13,
                          color: AppColors.tertiary,
                        ),
                        const SizedBox(width: 2),
                        Flexible(
                          child: Text(
                            '${fmtCount(item.play)} · 弹幕 ${fmtCount(item.danmaku)} · ${fmtDate(item.pubdate)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 9.5,
                              color: AppColors.tertiary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (!_selectionMode) ...<Widget>[
                      const SizedBox(height: 4),
                      VideoCardActions(
                        compact: true,
                        collapseSecondary: true,
                        keepDanmaku: true,
                        bvid: item.bvid,
                        title: item.title,
                        cover: item.pic,
                        durationSec: item.duration,
                        extraMenuActions: <VideoCardMenuAction>[
                          VideoCardMenuAction(
                            label: '复制给 AI（标题 + 封面）',
                            icon: Icons.auto_awesome_rounded,
                            onTap: () => _copyText(
                              buildCoverTitlePairsText(
                                <({String title, String pic})>[
                                  (title: title, pic: item.pic),
                                ],
                                numbered: false,
                              ),
                              '已复制标题与封面',
                            ),
                          ),
                          VideoCardMenuAction(
                            label: '复制封面链接',
                            icon: Icons.image_outlined,
                            onTap: () => _copyText(
                              buildCoverLinksText(<String>[item.pic]),
                              '已复制封面链接',
                            ),
                          ),
                          VideoCardMenuAction(
                            label: '复制标题',
                            icon: Icons.title_rounded,
                            onTap: () => _copyText(
                              buildTitlesText(<String>[item.title]),
                              '已复制标题',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CopyDivider extends StatelessWidget {
  const _CopyDivider();

  @override
  Widget build(BuildContext context) {
    return Container(width: 1, height: 16, color: AppColors.borderSoft);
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
        width: 132,
        height: 74,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const ColoredBox(color: Color(0xFFE7ECF0)),
            if (cover.isNotEmpty)
              CachedImage(
                cover,
                fit: BoxFit.cover,
                cacheWidth: 400,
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

class _ItemCover extends StatelessWidget {
  const _ItemCover({
    required this.item,
    required this.selectionMode,
    required this.selected,
  });

  final CollectionItem item;
  final bool selectionMode;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 112,
        height: 63,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const ColoredBox(color: Color(0xFFE7ECF0)),
            if (item.pic.isNotEmpty)
              CachedImage(
                item.pic,
                fit: BoxFit.cover,
                cacheWidth: 320,
                errorBuilder: (BuildContext context, Object e, StackTrace? s) =>
                    const Icon(
                      Icons.videocam_outlined,
                      size: 18,
                      color: AppColors.tertiary,
                    ),
              ),
            Positioned(
              right: 4,
              bottom: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  fmtSec(item.duration),
                  style: const TextStyle(
                    fontSize: 8.5,
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            if (selectionMode)
              Positioned(
                left: 4,
                top: 4,
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: selected ? AppColors.pink : Colors.black26,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: selected
                      ? const Icon(
                          Icons.check_rounded,
                          size: 13,
                          color: Colors.white,
                        )
                      : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CollectionListSkeleton extends StatelessWidget {
  const _CollectionListSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        for (int i = 0; i < 4; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 112,
                  height: 63,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF2F5),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Container(
                        height: 12,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF2F5),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        height: 12,
                        width: 170,
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF2F5),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        height: 10,
                        width: 130,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF4F6F8),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.icon,
    required this.enabled,
    required this.onTap,
    this.accent = false,
  });

  final String label;
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;
  final bool accent;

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
                  Icon(
                    icon,
                    size: 14,
                    color: accent ? AppColors.pink : AppColors.muted,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: accent ? AppColors.pinkDark : AppColors.ink,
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
