import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../domain/collection.dart';
import '../../domain/cover_copy_text.dart';

/// 「复制给 AI」的输出格式。
enum CopyForAiFormat {
  paired('标题 + 封面链接', '按集配对，AI 能对应每条标题与封面', '组封面与标题'),
  coverOnly('仅封面链接', '一行一个图片直链', '条封面链接'),
  titlesOnly('仅标题', '一行一个视频标题', '条标题');

  const CopyForAiFormat(this.label, this.description, this.unit);

  final String label;
  final String description;
  final String unit;
}

class CopyForAiResult {
  const CopyForAiResult({required this.count, required this.format});

  final int count;
  final CopyForAiFormat format;

  String get feedback => '已复制 $count ${format.unit}';
}

String buildCopyForAiText(List<CollectionItem> items, CopyForAiFormat format) {
  switch (format) {
    case CopyForAiFormat.paired:
      return buildCoverTitlePairsText(
        items.map((CollectionItem e) => (title: e.title, pic: e.pic)),
      );
    case CopyForAiFormat.coverOnly:
      return buildCoverLinksText(items.map((CollectionItem e) => e.pic));
    case CopyForAiFormat.titlesOnly:
      return buildTitlesText(items.map((CollectionItem e) => e.title));
  }
}

Future<CopyForAiResult?> showCopyForAiSheet(
  BuildContext context, {
  required List<CollectionItem> items,
}) {
  return showModalBottomSheet<CopyForAiResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext context) => CopyForAiSheet(items: items),
  );
}

/// 选择输出格式与范围，确认后把文本写入剪贴板。
class CopyForAiSheet extends StatefulWidget {
  const CopyForAiSheet({super.key, required this.items});

  final List<CollectionItem> items;

  @override
  State<CopyForAiSheet> createState() => _CopyForAiSheetState();
}

class _CopyForAiSheetState extends State<CopyForAiSheet> {
  CopyForAiFormat _format = CopyForAiFormat.paired;
  int? _limit;

  List<int> get _scopeLimits {
    final int total = widget.items.length;
    if (total <= 10) return <int>[total];
    if (total <= 20) return <int>[total, 10];
    return <int>[total, 20, 10];
  }

  List<CollectionItem> get _selectedItems {
    final int? limit = _limit;
    if (limit == null || limit >= widget.items.length) {
      return widget.items;
    }
    return widget.items.take(limit).toList();
  }

  Future<void> _copy() async {
    final List<CollectionItem> selected = _selectedItems;
    final String text = buildCopyForAiText(selected, _format).trim();
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    Navigator.of(context)
        .pop(CopyForAiResult(count: selected.length, format: _format));
  }

  @override
  Widget build(BuildContext context) {
    final int total = widget.items.length;
    final List<int> limits = _scopeLimits;
    final List<CollectionItem> selected = _selectedItems;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              10,
              20,
              16 + MediaQuery.of(context).viewPadding.bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.borderSoft,
                      borderRadius: BorderRadius.circular(100),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    const Expanded(
                      child: Text(
                        '复制给 AI',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 22,
                        color: AppColors.tertiary,
                      ),
                    ),
                  ],
                ),
                const Text(
                  '选好后直接粘贴给 AI，让它分析这一组合集的封面与标题特征。',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.muted,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  '内容',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: AppColors.tertiary,
                  ),
                ),
                const SizedBox(height: 8),
                for (final CopyForAiFormat format in CopyForAiFormat.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _FormatTile(
                      format: format,
                      selected: _format == format,
                      onTap: () => setState(() => _format = format),
                    ),
                  ),
                if (limits.length > 1) ...<Widget>[
                  const SizedBox(height: 4),
                  const Text(
                    '范围',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppColors.tertiary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final int limit in limits)
                        _ScopeChip(
                          label: limit >= total ? '全部 $total 集' : '最近 $limit 集',
                          selected:
                              (_limit == null && limit >= total) ||
                              _limit == limit,
                          onTap: () => setState(() {
                            _limit = limit >= total ? null : limit;
                          }),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton(
                    onPressed: selected.isEmpty ? null : _copy,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.ink,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppColors.borderSoft,
                      disabledForegroundColor: AppColors.tertiary,
                      elevation: 0,
                      shape: const StadiumBorder(),
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    child: Text('复制 ${selected.length} 集'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FormatTile extends StatelessWidget {
  const _FormatTile({
    required this.format,
    required this.selected,
    required this.onTap,
  });

  final CopyForAiFormat format;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool recommended = format == CopyForAiFormat.paired;
    return Material(
      color: selected ? AppColors.pinkSoft : AppColors.surfaceSoft,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? AppColors.pinkBorder : Colors.transparent,
            ),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 18,
                color: selected ? AppColors.pinkDark : AppColors.tertiary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          format.label,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: AppColors.ink,
                          ),
                        ),
                        if (recommended) ...<Widget>[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.pink,
                              borderRadius: BorderRadius.circular(100),
                            ),
                            child: const Text(
                              '推荐',
                              style: TextStyle(
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      format.description,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppColors.muted,
                      ),
                    ),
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

class _ScopeChip extends StatelessWidget {
  const _ScopeChip({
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
      color: selected ? AppColors.pinkSoft : AppColors.surfaceSoft,
      borderRadius: BorderRadius.circular(100),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(100),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(100),
            border: Border.all(
              color: selected ? AppColors.pinkBorder : Colors.transparent,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: selected ? AppColors.pinkDark : AppColors.muted,
            ),
          ),
        ),
      ),
    );
  }
}

/// 合集页操作条上的「复制给 AI」入口：点开选项面板，复制后短暂显示已复制。
class CopyForAiActionButton extends StatefulWidget {
  const CopyForAiActionButton({
    super.key,
    required this.items,
    this.label = '复制给 AI',
    this.icon = Icons.auto_awesome_rounded,
    this.enabled = true,
    this.accent = false,
    this.onCopied,
  });

  final List<CollectionItem> items;
  final String label;
  final IconData icon;
  final bool enabled;
  final bool accent;
  final ValueChanged<CopyForAiResult>? onCopied;

  @override
  State<CopyForAiActionButton> createState() => _CopyForAiActionButtonState();
}

class _CopyForAiActionButtonState extends State<CopyForAiActionButton> {
  bool _copied = false;
  bool _opening = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _open() async {
    if (!widget.enabled || _opening) return;
    setState(() => _opening = true);
    final CopyForAiResult? result = await showCopyForAiSheet(
      context,
      items: widget.items,
    );
    if (!mounted) return;
    setState(() => _opening = false);
    if (result == null) return;
    setState(() => _copied = true);
    widget.onCopied?.call(result);
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool active = _copied;
    final bool accent = widget.accent && !active;
    final Color fg = active
        ? AppColors.pinkDark
        : (accent ? AppColors.pinkDark : AppColors.ink);
    final Color iconColor = active
        ? AppColors.pinkDark
        : (accent ? AppColors.pink : AppColors.muted);
    return Opacity(
      opacity: widget.enabled ? 1 : 0.4,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.enabled ? _open : null,
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            height: 42,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(
                    active ? Icons.check_rounded : widget.icon,
                    size: 14,
                    color: iconColor,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      active ? '已复制' : widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: fg,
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
