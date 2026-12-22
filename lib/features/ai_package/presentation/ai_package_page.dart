import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/brand_logo.dart';
import '../domain/ai_pack.dart';
import 'pack_actions.dart';
import 'pack_preview_sheet.dart';

class AiPackagePage extends ConsumerStatefulWidget {
  const AiPackagePage({super.key});

  @override
  ConsumerState<AiPackagePage> createState() => _AiPackagePageState();
}

class _AiPackagePageState extends ConsumerState<AiPackagePage> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  @override
  Widget build(BuildContext context) {
    final List<AiPack> all = ref.watch(aiPacksProvider);
    final String q = _query.trim().toLowerCase();
    final List<AiPack> packs = q.isEmpty
        ? all
        : all.where((AiPack p) {
            return p.upName.toLowerCase().contains(q) ||
                p.markdown.toLowerCase().contains(q);
          }).toList();
    final bool showSearch = all.length >= 4;

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 26, 20, 120),
          physics: const BouncingScrollPhysics(),
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                const Text(
                  'AI 借鉴数据包',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${all.length} 份',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.tertiary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            const Text(
              '账号画像、合集结构、爆款样本与字幕节奏，汇总成一份可直接交给 AI 的 Markdown，仅保存在本机。',
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.muted,
                height: 1.55,
              ),
            ),
            if (showSearch) ...<Widget>[
              const SizedBox(height: 14),
              _SearchField(
                controller: _searchController,
                onChanged: (String value) => setState(() => _query = value),
                onClear: _clearSearch,
              ),
            ],
            const SizedBox(height: 18),
            if (all.isEmpty)
              const _EmptyPacks()
            else if (packs.isEmpty)
              _NoSearchResult(onClear: _clearSearch)
            else
              for (final AiPack p in packs) ...<Widget>[
                _PackCard(pack: p, onDelete: () => _deletePack(p)),
                const SizedBox(height: 10),
              ],
          ],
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
          action: SnackBarAction(
            label: '撤销',
            textColor: AppColors.pink,
            onPressed: () {
              ref.read(aiPacksProvider.notifier).restore(pack);
            },
          ),
        ),
      );
  }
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
          hintText: '搜索 UP 主或数据包内容',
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

class _EmptyPacks extends StatelessWidget {
  const _EmptyPacks();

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
              '还没有生成过数据包',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
          ),
          const SizedBox(height: 7),
          const Center(
            child: Text(
              '先去「推荐」挑一位 UP 主，完成解析后在页面底部点击\n「生成 AI 借鉴数据包」即可保存到这里。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.tertiary,
                height: 1.55,
              ),
            ),
          ),
        ],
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
            '没有找到匹配的数据包',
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
