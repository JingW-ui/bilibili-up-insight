import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../domain/month_stats.dart';
import 'bench_widgets.dart';

/// 创作画像：只输出两句话概括更新节奏、时长结构与播放表现，
/// 不再铺开 KPI 方块、饼图、日历与热力表。
class MonthStatsSection extends StatelessWidget {
  const MonthStatsSection({super.key, required this.stats});

  final MonthStats stats;

  @override
  Widget build(BuildContext context) {
    final String wl = stats.windowLabel;
    final _PortraitSummary summary = _PortraitSummary.of(stats);
    const TextStyle style = TextStyle(
      fontSize: 13.5,
      color: AppColors.ink,
      height: 1.65,
      fontWeight: FontWeight.w500,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SectionHeader(title: '$wl创作画像', badge: '$wl ${stats.countWindow} 条'),
        const SizedBox(height: 10),
        Text(summary.tempo, key: const Key('month_stats_tempo'), style: style),
        const SizedBox(height: 6),
        Text(summary.play, key: const Key('month_stats_play'), style: style),
      ],
    );
  }
}

class _PortraitSummary {
  const _PortraitSummary({required this.tempo, required this.play});

  final String tempo;
  final String play;

  factory _PortraitSummary.of(MonthStats s) {
    final String wl = s.windowLabel;
    if (s.countWindow == 0) {
      return _PortraitSummary(
        tempo: '$wl没有投稿，暂无更新节奏与时长数据。',
        play: '$wl暂无播放与互动数据。',
      );
    }
    return _PortraitSummary(tempo: _tempo(s, wl), play: _play(s));
  }

  static String _tempo(MonthStats s, String wl) {
    final StringBuffer b = StringBuffer();
    if (s.expanded) {
      b.write('近 30 天没有新投稿，改按$wl统计 ${s.countWindow} 条');
    } else {
      final String mom = s.momDesc.replaceAll(' · ', '，');
      b.write(
        mom.isEmpty
            ? '$wl更新 ${s.countWindow} 条'
            : '$wl更新 ${s.countWindow} 条（$mom）',
      );
    }
    b.write('，约每周 ${s.avgWeekly.toStringAsFixed(1)} 条');
    if (s.medGap != null) {
      b.write('、中位 ${fmtDays(s.medGap)}一条');
      if (s.maxGap != null) {
        b.write('（最长断更 ${fmtDays(s.maxGap)}）');
      }
    }
    if (s.lastAgeDays != null) {
      final String last = s.lastAgeDays! < 1
          ? '今天'
          : '${s.lastAgeDays!.floor()} 天前';
      b.write('，最近 $last更新');
    }
    if (s.avgDur > 0) {
      b.write('；平均时长 ${fmtDuration(s.avgDur)}');
      final List<DurationBucket> top =
          s.buckets.where((DurationBucket e) => e.count > 0).toList()
            ..sort((DurationBucket a, DurationBucket b) {
              final int c = b.count.compareTo(a.count);
              return c != 0 ? c : b.pct.compareTo(a.pct);
            });
      if (top.length == 1) {
        b.write('，均为 ${top.first.label}');
      } else if (top.length >= 2) {
        b.write(
          '，以 ${top[0].label}（${_pct(top[0].pct)}）和 '
          '${top[1].label}（${_pct(top[1].pct)}）为主',
        );
      }
    }
    b.write('。');
    return b.toString();
  }

  static String _play(MonthStats s) {
    final StringBuffer b = StringBuffer();
    b.write(
      '平均播放 ${fmtCount(s.avgPlay)}'
      '（中位 ${fmtCount(s.medianPlay)}、最高 ${fmtCount(s.maxPlay)}），'
      '爆款 ${s.hitCount} 条、互动率 ${s.interactRate.toStringAsFixed(1)}%',
    );
    final String when = <String>[
      if (s.topWeekday.isNotEmpty) s.topWeekday,
      if (s.topSlot.isNotEmpty) s.topSlot,
    ].join(' ');
    if (when.isNotEmpty) {
      b.write('；最常在$when发布');
    }
    if (s.topWords.isNotEmpty) {
      final String words = s.topWords
          .take(3)
          .map((WordCount w) => w.word)
          .join('、');
      b.write('；标题高频词：$words');
    }
    b.write('。');
    return b.toString();
  }

  static String _pct(double pct) {
    final double rounded = (pct * 10).round() / 10;
    if ((rounded - rounded.roundToDouble()).abs() < 0.001) {
      return '${rounded.round()}%';
    }
    return '${rounded.toStringAsFixed(1)}%';
  }
}
