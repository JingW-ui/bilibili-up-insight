import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/cached_image.dart';
import '../../domain/cover_style_analysis.dart';
import '../../domain/up_video.dart';
import 'bench_widgets.dart';

class CoverStyleSection extends StatelessWidget {
  const CoverStyleSection({
    super.key,
    required this.videos,
    required this.selectedCount,
    required this.onCountChanged,
    required this.onStart,
    required this.analysis,
    required this.running,
    required this.done,
    required this.total,
    required this.stage,
    required this.message,
    required this.messageIsError,
  });

  final List<UpVideo> videos;
  final int selectedCount;
  final ValueChanged<int> onCountChanged;
  final VoidCallback onStart;
  final CoverStyleAnalysis? analysis;
  final bool running;
  final int done;
  final int total;
  final String stage;
  final String message;
  final bool messageIsError;

  @override
  Widget build(BuildContext context) {
    final int maxN = videos.length;
    final List<int> options = <int>[6, 10, 20]
        .where((int n) => n <= maxN || (maxN < 6 && n == 6))
        .toList();
    final int effective = maxN <= 0
        ? selectedCount
        : (selectedCount > maxN ? maxN : selectedCount);
    final bool canStart = !running && maxN > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SectionHeader(
          title: '封面风格分析',
          badge: running
              ? '分析中'
              : (analysis != null ? '已分析' : '待分析'),
          description:
              '本地 YOLO26 分割人物 + ML Kit 识别文字，统计人物 / 文字 / 背景占比与主色，生成可直接复制给 AI 的封面设计规范。',
        ),
        const SizedBox(height: 12),
        InfoPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                '分析范围',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: <Widget>[
                  for (final int n in options)
                    _ScopeChip(
                      label: '最近 ${n > maxN ? maxN : n} 张',
                      selected: effective == n || (n > maxN && effective == maxN),
                      onTap: running ? null : () => onCountChanged(n),
                    ),
                ],
              ),
              if (maxN == 0) ...<Widget>[
                const SizedBox(height: 8),
                const Text(
                  '等待投稿数据加载完成后可分析封面。',
                  style: TextStyle(fontSize: 10.5, color: AppColors.tertiary),
                ),
              ],
              const SizedBox(height: 11),
              SizedBox(
                width: double.infinity,
                height: 42,
                child: FilledButton.icon(
                  onPressed: canStart ? onStart : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.pink,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: const Color(0xFFF3D5DF),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                    elevation: 0,
                  ),
                  icon: running
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.image_search_rounded, size: 17),
                  label: Text(
                    running
                        ? '分析中…'
                        : (analysis != null ? '重新分析封面' : '开始分析封面'),
                  ),
                ),
              ),
              if (running) ...<Widget>[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(100),
                  child: LinearProgressIndicator(
                    value: total > 0 ? done / total : null,
                    minHeight: 6,
                    backgroundColor: const Color(0xFFE9EDF1),
                    color: AppColors.pink,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  '已处理 $done / $total · $stage',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.muted,
                    height: 1.45,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (message.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          NoticePanel(
            icon: messageIsError
                ? Icons.error_outline_rounded
                : Icons.info_outline_rounded,
            text: message,
            isError: messageIsError,
          ),
        ],
        if (analysis != null) ...<Widget>[
          const SizedBox(height: 14),
          _CoverAnalysisView(analysis: analysis!),
        ],
      ],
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
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.pinkSoft : AppColors.surfaceSoft,
      borderRadius: BorderRadius.circular(100),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(100),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(100),
            border: Border.all(
              color: selected ? AppColors.pinkBorder : AppColors.borderSoft,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? AppColors.pinkDark : AppColors.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _CoverAnalysisView extends StatelessWidget {
  const _CoverAnalysisView({required this.analysis});

  final CoverStyleAnalysis analysis;

  @override
  Widget build(BuildContext context) {
    if (analysis.successCount == 0) {
      return const NoticePanel(
        icon: Icons.image_not_supported_outlined,
        text: '这些封面都没有分析成功，请检查网络后重试。',
      );
    }
    final double person = analysis.avgPerson;
    final double text = analysis.avgText;
    final double bg = analysis.avgBackground;
    final String fullGuide =
        '${analysis.designSpec}\n\n【AI 生图提示词】\n${analysis.aiPrompt}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: AppColors.pinkSoft,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                analysis.fingerprint,
                key: const Key('cover_style_fingerprint'),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: AppColors.pinkDark,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${analysis.scopeName} · ${analysis.successCount}/${analysis.results.length} 张有效 · ${analysis.saturationLabel}',
                style: const TextStyle(
                  fontSize: 10.5,
                  color: AppColors.muted,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        InfoPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                '画面元素占比',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                '按全部有效封面的平均面积统计，三段加起来为 100%',
                style: TextStyle(fontSize: 10.5, color: AppColors.tertiary),
              ),
              const SizedBox(height: 11),
              ClipRRect(
                borderRadius: BorderRadius.circular(100),
                child: SizedBox(
                  height: 14,
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        flex: (person * 1000).round().clamp(1, 1000),
                        child: const ColoredBox(color: AppColors.pink),
                      ),
                      Expanded(
                        flex: (text * 1000).round().clamp(1, 1000),
                        child: const ColoredBox(color: Color(0xFF2F6FED)),
                      ),
                      Expanded(
                        flex: (bg * 1000).round().clamp(1, 1000),
                        child: const ColoredBox(color: Color(0xFFD0D7DE)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _Legend(
                      color: AppColors.pink,
                      label: '人物',
                      value: pct(person),
                    ),
                  ),
                  Expanded(
                    child: _Legend(
                      color: const Color(0xFF2F6FED),
                      label: '文字',
                      value: pct(text),
                    ),
                  ),
                  Expanded(
                    child: _Legend(
                      color: const Color(0xFFD0D7DE),
                      label: '背景',
                      value: pct(bg),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              KpiGrid(
                tiles: <KpiTile>[
                  KpiTile(
                    label: '有人物封面',
                    value: '${(analysis.personCoverage * 100).round()}',
                    unit: '%',
                    sub: analysis.personCoverage >= 0.5
                        ? '人物是主要视觉锚点'
                        : '人物并非每张必出',
                  ),
                  KpiTile(
                    label: '平均文字块',
                    value: analysis.avgTextBlocks.toStringAsFixed(1),
                    unit: '块',
                    sub: '文字面积约 ${pct(text)}',
                  ),
                  KpiTile(
                    label: '常见人物站位',
                    value: analysis.dominantPosition,
                    sub: '按人物框中心统计',
                  ),
                ],
              ),
              if (analysis.palette.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                const Text(
                  '封面主色',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 8,
                  runSpacing: 7,
                  children: analysis.palette
                      .map(
                        (CoverPaletteColor c) => _ColorChip(
                          hex: c.hex,
                          ratio: c.ratio,
                        ),
                      )
                      .toList(),
                ),
              ],
              if (analysis.results.any((CoverStyleResult r) => !r.ok)) ...<Widget>[
                const SizedBox(height: 9),
                Text(
                  '* ${analysis.results.where((CoverStyleResult r) => !r.ok).length} 张封面分析失败，未计入统计。',
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: AppColors.tertiary,
                    height: 1.5,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        InfoPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Expanded(
                    child: Text(
                      'AI 封面设计规范',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () async {
                      await Clipboard.setData(ClipboardData(text: fullGuide));
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          const SnackBar(
                            content: Text('已复制设计规范与 AI 提示词，可直接粘贴给 AI'),
                          ),
                        );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.pink,
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: const Text(
                        '复制规范',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              SelectableText(
                analysis.designSpec,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.ink,
                  height: 1.65,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'AI 生图提示词',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.borderSoft),
                ),
                child: SelectableText(
                  analysis.aiPrompt,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.muted,
                    height: 1.6,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        InfoPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                '逐张封面数据',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                '人物占比来自分割掩码，文字占比来自 OCR 文本框',
                style: TextStyle(fontSize: 10.5, color: AppColors.tertiary),
              ),
              const SizedBox(height: 6),
              for (final CoverStyleResult r in analysis.results)
                _CoverRow(result: r),
            ],
          ),
        ),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({
    required this.color,
    required this.label,
    required this.value,
  });

  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(
            fontSize: 10.5,
            color: AppColors.muted,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
        ),
      ],
    );
  }
}

class _ColorChip extends StatelessWidget {
  const _ColorChip({required this.hex, required this.ratio});

  final String hex;
  final double ratio;

  @override
  Widget build(BuildContext context) {
    final int? rgb = int.tryParse(hex.replaceFirst('#', ''), radix: 16);
    final Color color = rgb == null ? AppColors.border : Color(0xFF000000 | rgb);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: AppColors.borderSoft),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.borderSoft),
            ),
          ),
          const SizedBox(width: 5),
          Text(
            '$hex · ${pct(ratio)}',
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: AppColors.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _CoverRow extends StatelessWidget {
  const _CoverRow({required this.result});

  final CoverStyleResult result;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 82,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: result.pic.isEmpty
                    ? const ColoredBox(color: Color(0xFFE7ECF0))
                    : CachedImage(
                        result.pic,
                        fit: BoxFit.cover,
                        cacheWidth: 240,
                        errorBuilder:
                            (
                              BuildContext context,
                              Object error,
                              StackTrace? stack,
                            ) => const ColoredBox(color: Color(0xFFE7ECF0)),
                      ),
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  result.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  result.ok
                      ? '人物 ${pct(result.personRatio)} · 文字 ${pct(result.textRatio)} · 背景 ${pct(result.backgroundRatio)}'
                            '${result.position.isEmpty ? '' : ' · ${result.position}'}'
                      : '分析失败：${result.note.isEmpty ? '未知错误' : result.note}',
                  style: TextStyle(
                    fontSize: 9.5,
                    color: result.ok ? AppColors.muted : AppColors.pinkDark,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}