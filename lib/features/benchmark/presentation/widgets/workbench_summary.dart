import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../domain/month_stats.dart';

/// 工作台顶部快照：用一张深色卡片把近 30 天最重要的四个指标前置，
/// 点击可切到「画像」Tab 查看完整分布。
class WorkbenchSummary extends StatelessWidget {
  const WorkbenchSummary({super.key, required this.stats, required this.onTap});

  final MonthStats stats;
  final VoidCallback onTap;

  String _trendText() {
    if (stats.expanded) return '已扩展';
    if (!stats.prevComplete) return '数据未完整';
    if (stats.countPrev == 0) return '本期新增';
    if (stats.momPct == null) return '前 30 天 ${stats.countPrev} 条';
    final double value = stats.momPct!;
    return '${value > 0 ? '+' : ''}${value.toStringAsFixed(0)}%';
  }

  bool get _trendPositive =>
      !stats.expanded &&
      stats.prevComplete &&
      stats.countPrev > 0 &&
      (stats.momPct ?? 0) > 0;

  @override
  Widget build(BuildContext context) {
    final String trend = _trendText();
    return Material(
      color: AppColors.ink,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('workbench_summary'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: _SummaryMetric(
                  label: '近 30 天更新',
                  value: '${stats.countWindow}',
                  unit: '条',
                  sub: trend,
                  highlightSub: _trendPositive,
                ),
              ),
              const _MetricDivider(),
              Expanded(
                child: _SummaryMetric(
                  label: '平均播放',
                  value: fmtCount(stats.avgPlay),
                  sub: '中位 ${fmtCount(stats.medianPlay)}',
                ),
              ),
              const _MetricDivider(),
              Expanded(
                child: _SummaryMetric(
                  label: '爆款',
                  value: '${stats.hitCount}',
                  unit: '条',
                  sub: '≥2× 中位',
                ),
              ),
              const _MetricDivider(),
              Expanded(
                child: _SummaryMetric(
                  label: '互动率',
                  value: stats.interactRate.toStringAsFixed(1),
                  unit: '%',
                  sub: '弹幕+评论',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetricDivider extends StatelessWidget {
  const _MetricDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 34,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      color: Colors.white12,
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.label,
    required this.value,
    this.unit = '',
    required this.sub,
    this.highlightSub = false,
  });

  final String label;
  final String value;
  final String unit;
  final String sub;
  final bool highlightSub;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.w600,
            color: Color(0xB3FFFFFF),
            height: 1.2,
          ),
        ),
        const SizedBox(height: 5),
        SizedBox(
          width: double.infinity,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                Text(
                  value,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    height: 1.1,
                  ),
                ),
                if (unit.isNotEmpty) ...<Widget>[
                  const SizedBox(width: 2),
                  Text(
                    unit,
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0x99FFFFFF),
                      height: 1.1,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 5),
        Container(
          padding: highlightSub
              ? const EdgeInsets.symmetric(horizontal: 4, vertical: 1)
              : EdgeInsets.zero,
          decoration: highlightSub
              ? BoxDecoration(
                  color: AppColors.pink.withValues(alpha: 0.24),
                  borderRadius: BorderRadius.circular(4),
                )
              : null,
          child: Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 8.5,
              fontWeight: highlightSub ? FontWeight.w700 : FontWeight.w500,
              color: highlightSub
                  ? const Color(0xFFFFB4C9)
                  : const Color(0x99FFFFFF),
              height: 1.2,
            ),
          ),
        ),
      ],
    );
  }
}
