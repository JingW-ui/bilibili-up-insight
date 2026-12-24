import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../domain/month_stats.dart';
import 'bench_widgets.dart';

/// 创作画像工作台：把更新节奏、播放表现、时长结构、发布时间与标题高频词
/// 拆成可快速扫读的 KPI 和分布面板。
class MonthStatsSection extends StatelessWidget {
  const MonthStatsSection({super.key, required this.stats});

  final MonthStats stats;

  String _lastUpdatedText() {
    final double? age = stats.lastAgeDays;
    if (age == null) return '—';
    if (age < 1) return '今天';
    return '${age.floor()} 天前';
  }

  String _momText() {
    if (stats.expanded) return stats.momDesc;
    return stats.momDesc.replaceAll(' · ', '，');
  }

  @override
  Widget build(BuildContext context) {
    final String wl = stats.windowLabel;
    if (stats.countWindow == 0) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SectionHeader(title: '$wl创作画像', badge: '$wl 0 条'),
          const SizedBox(height: 12),
          InfoPanel(
            child: Text(
              '$wl没有投稿，暂无更新节奏、播放表现与时长结构数据。',
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.muted,
                height: 1.55,
              ),
            ),
          ),
        ],
      );
    }

    final List<DurationBucket> activeBuckets = stats.buckets
        .where((DurationBucket b) => b.count > 0)
        .toList();
    final int maxBucket = activeBuckets.fold<int>(
      0,
      (int a, DurationBucket b) => b.count > a ? b.count : a,
    );
    final List<int> slots = List<int>.filled(6, 0);
    for (final List<int> row in stats.slotCounts) {
      for (int i = 0; i < 6; i++) {
        slots[i] += row[i];
      }
    }
    final int maxSlot = slots.fold<int>(0, (int a, int b) => a > b ? a : b);
    final String topSlotText = <String>[
      if (stats.topWeekday.isNotEmpty) stats.topWeekday,
      if (stats.topSlot.isNotEmpty) stats.topSlot,
    ].join(' ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SectionHeader(title: '$wl创作画像', badge: '$wl ${stats.countWindow} 条'),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            const double gap = 10;
            final double tileWidth = (constraints.maxWidth - gap) / 2;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: <Widget>[
                SizedBox(
                  width: tileWidth,
                  child: _MetricCard(
                    label: '更新',
                    value: '${stats.countWindow}',
                    unit: '条',
                    sub: _momText(),
                    subHighlight:
                        stats.momPct != null &&
                        stats.momPct! > 0 &&
                        !stats.expanded,
                  ),
                ),
                SizedBox(
                  width: tileWidth,
                  child: _MetricCard(
                    label: '平均播放',
                    value: fmtCount(stats.avgPlay),
                    sub:
                        '中位 ${fmtCount(stats.medianPlay)} · 最高 ${fmtCount(stats.maxPlay)}',
                  ),
                ),
                SizedBox(
                  width: tileWidth,
                  child: _MetricCard(
                    label: '爆款',
                    value: '${stats.hitCount}',
                    unit: '条',
                    sub: '播放 ≥ 2× 中位',
                  ),
                ),
                SizedBox(
                  width: tileWidth,
                  child: _MetricCard(
                    label: '互动率',
                    value: stats.interactRate.toStringAsFixed(1),
                    unit: '%',
                    sub: '(弹幕 + 评论) / 播放',
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        _Panel(
          title: '更新节奏',
          trailing: '约每周 ${stats.avgWeekly.toStringAsFixed(1)} 条',
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: _MiniStat(label: '中位间隔', value: fmtDays(stats.medGap)),
              ),
              Expanded(
                child: _MiniStat(label: '最长断更', value: fmtDays(stats.maxGap)),
              ),
              Expanded(
                child: _MiniStat(label: '最近更新', value: _lastUpdatedText()),
              ),
              Expanded(
                child: _MiniStat(
                  label: '平均时长',
                  value: stats.avgDur > 0 ? fmtDuration(stats.avgDur) : '—',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _Panel(
          title: '时长结构',
          trailing: stats.durCount > 0 ? '平均 ${fmtDuration(stats.avgDur)}' : '',
          child: activeBuckets.isEmpty
              ? const _EmptyHint('暂无时长数据')
              : Column(
                  children: <Widget>[
                    for (final DurationBucket bucket in activeBuckets)
                      DistBarRow(
                        label: bucket.label,
                        fraction: maxBucket > 0 ? bucket.count / maxBucket : 0,
                        value: '${_pct(bucket.pct)} · ${bucket.count} 条',
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 10),
        _Panel(
          title: '发布时间',
          trailing: topSlotText.isEmpty ? '' : '最常 $topSlotText',
          child: maxSlot == 0
              ? const _EmptyHint('暂无发布时间数据')
              : Column(
                  children: <Widget>[
                    for (int i = 0; i < 6; i++)
                      if (slots[i] > 0)
                        DistBarRow(
                          label: MonthStats.slotLabels[i],
                          fraction: maxSlot > 0 ? slots[i] / maxSlot : 0,
                          value: '${slots[i]} 条',
                        ),
                  ],
                ),
        ),
        if (stats.topWords.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          _Panel(
            title: '标题高频词',
            trailing: 'Top ${stats.topWords.length}',
            child: Wrap(
              spacing: 7,
              runSpacing: 7,
              children: <Widget>[
                for (final WordCount word in stats.topWords)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.pinkSoft,
                      borderRadius: BorderRadius.circular(100),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          word.word,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '×${word.count}',
                          style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.pinkDark,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  static String _pct(double pct) {
    final double rounded = (pct * 10).round() / 10;
    if ((rounded - rounded.roundToDouble()).abs() < 0.001) {
      return '${rounded.round()}%';
    }
    return '${rounded.toStringAsFixed(1)}%';
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    this.unit = '',
    required this.sub,
    this.subHighlight = false,
  });

  final String label;
  final String value;
  final String unit;
  final String sub;
  final bool subHighlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: AppColors.tertiary,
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
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                      color: AppColors.ink,
                      height: 1.1,
                    ),
                  ),
                  if (unit.isNotEmpty) ...<Widget>[
                    const SizedBox(width: 2),
                    Text(
                      unit,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            sub,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: subHighlight ? FontWeight.w700 : FontWeight.w500,
              color: subHighlight ? AppColors.pinkDark : AppColors.tertiary,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.child, this.trailing = ''});

  final String title;
  final String trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                title,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const Spacer(),
              if (trailing.isNotEmpty)
                Flexible(
                  child: Text(
                    trailing,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.muted,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});

  final String label;
  final String value;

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
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
            color: AppColors.tertiary,
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
              height: 1.2,
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(fontSize: 11.5, color: AppColors.tertiary),
    );
  }
}
