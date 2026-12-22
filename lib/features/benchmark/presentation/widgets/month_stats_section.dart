import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/links.dart';
import '../../domain/month_stats.dart';
import '../../domain/up_video.dart';
import 'bench_widgets.dart';
import '../../../../core/widgets/cached_image.dart';
import '../../../../core/widgets/video_card_actions.dart';

class MonthStatsSection extends StatelessWidget {
  const MonthStatsSection({super.key, required this.stats});

  final MonthStats stats;

  @override
  Widget build(BuildContext context) {
    final List<int> activeBuckets = <int>[
      for (int i = 0; i < stats.buckets.length; i++)
        if (stats.buckets[i].count > 0) i,
    ];
    final int totalBucketCount = activeBuckets.fold<int>(
      0,
      (int sum, int i) => sum + stats.buckets[i].count,
    );
    final int maxCal = stats.calendar.fold<int>(
      0,
      (int m, CalendarDay d) => d.count > m ? d.count : m,
    );
    int maxSlot = 0;
    for (final List<int> row in stats.slotCounts) {
      for (final int c in row) {
        if (c > maxSlot) maxSlot = c;
      }
    }
    final String wl = stats.windowLabel;
    final String ws = stats.windowShort;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SectionHeader(
          title: '$wl创作画像',
          badge: '$wl ${stats.countWindow} 条',
          description: stats.expanded
              ? '近 30 天没有新投稿，已自动扩展为$wl统计；仍按真实投稿时间计算更新节奏、时长与发布热区。'
              : '更新间隔、时长分布、投稿日历、发布热区与标题高频词。',
        ),
        const SizedBox(height: 12),
        KpiGrid(
          tiles: <KpiTile>[
            KpiTile(
              label: '$wl投稿',
              value: '${stats.countWindow}',
              unit: '条',
              sub: stats.momDesc,
            ),
            KpiTile(
              label: '更新频率',
              value: stats.countWindow > 0
                  ? stats.avgWeekly.toStringAsFixed(1)
                  : '0',
              unit: '条/周',
              sub: stats.countWindow > 0 ? '$wl折算' : '$wl暂无投稿',
            ),
            KpiTile(
              label: '更新间隔',
              value: fmtDays(stats.medGap),
              sub: stats.avgGap != null
                  ? '中位 · 平均 ${fmtDays(stats.avgGap)} · 最长断更 ${fmtDays(stats.maxGap)}'
                  : (stats.countWindow == 1 ? '仅 1 条投稿，无法计算间隔' : '$wl暂无投稿'),
            ),
            KpiTile(
              label: '最近更新',
              value: stats.lastAgeDays != null
                  ? (stats.lastAgeDays! < 1
                        ? '今天'
                        : '${stats.lastAgeDays!.floor()} 天前')
                  : '—',
              sub: stats.lastVideo != null
                  ? fmtDate(stats.lastVideo!.created)
                  : '暂无投稿',
            ),
            KpiTile(
              label: '平均时长',
              value: stats.avgDur > 0 ? fmtDuration(stats.avgDur) : '—',
              sub: stats.durCount > 0
                  ? '中位 ${fmtDuration(stats.medDur)} · ${stats.durCount} 条有效时长'
                  : '暂无有效时长',
            ),
            KpiTile(
              label: 'P90 时长',
              value: stats.p90Dur > 0 ? fmtDuration(stats.p90Dur) : '—',
              sub: '90% 的视频短于此',
            ),
            KpiTile(
              label: '$ws总时长',
              value: stats.totalDur > 0 ? fmtDuration(stats.totalDur) : '—',
              sub: stats.durCount > 0 ? '${stats.durCount} 条合计' : '',
            ),
            KpiTile(
              label: '平均标题字数',
              value: stats.countWindow > 0
                  ? stats.titleAvgLen.toStringAsFixed(1)
                  : '—',
              unit: '字',
              sub: stats.countWindow > 0 ? '$wl ${stats.countWindow} 条标题' : '',
            ),
            KpiTile(
              label: '$wl均播放',
              value: stats.countWindow > 0 ? fmtCount(stats.avgPlay) : '—',
              sub: stats.countWindow > 0
                  ? '基于 ${stats.countWindow} 条投稿'
                  : '$wl暂无投稿',
            ),
            KpiTile(
              label: '中位播放',
              value: stats.countWindow > 0 ? fmtCount(stats.medianPlay) : '—',
              sub: stats.countWindow > 0 ? '最高 ${fmtCount(stats.maxPlay)}' : '',
            ),
            KpiTile(
              label: '$wl爆款',
              value: '${stats.hitCount}',
              unit: '条',
              sub: '播放 ≥ 中位数 2 倍',
            ),
            KpiTile(
              label: '互动率',
              value: stats.interactRate.toStringAsFixed(1),
              unit: '%',
              sub: '（弹幕+评论）/ 播放',
            ),
          ],
        ),
        if (stats.countWindow == 0) ...<Widget>[
          const SizedBox(height: 12),
          NoticePanel(
            icon: Icons.inbox_outlined,
            text: '$wl没有投稿，时长分布和发布热力为空；下方合集与代表作仍可参考历史数据。',
          ),
        ] else ...<Widget>[
          if (activeBuckets.isNotEmpty) ...<Widget>[
            const SizedBox(height: 14),
            InfoPanel(
              padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _BlockTitle(title: '时长分布', hint: '$wl投稿时长分档与播放中位'),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      SizedBox(
                        width: 112,
                        height: 112,
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            CustomPaint(
                              key: const Key('duration_pie_chart'),
                              size: const Size.square(112),
                              painter: _DurationPiePainter(
                                segments: <_PieSegment>[
                                  for (final int i in activeBuckets)
                                    _PieSegment(
                                      count: stats.buckets[i].count,
                                      color: _durationBucketColor(i),
                                    ),
                                ],
                                trackColor: const Color(0xFFE9EDF1),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(26),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      '$totalBucketCount',
                                      style: const TextStyle(
                                        fontSize: 23,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.ink,
                                        height: 1.05,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  const Text(
                                    '条投稿',
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      color: AppColors.muted,
                                      height: 1.1,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            for (final int i in activeBuckets)
                              _DurationLegendItem(
                                bucket: stats.buckets[i],
                                color: _durationBucketColor(i),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (stats.calendar.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            _buildCalendarPanel(wl, maxCal),
          ],
          const SizedBox(height: 12),
          InfoPanel(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const _BlockTitle(title: '发布时间热力', hint: '周几 × 4 小时时段'),
                const SizedBox(height: 7),
                Row(
                  children: <Widget>[
                    const SizedBox(width: 28),
                    for (final String s in MonthStats.slotLabels)
                      Expanded(
                        child: Center(
                          child: Text(
                            s.replaceAll(' 点', ''),
                            style: const TextStyle(
                              fontSize: 8.5,
                              color: AppColors.tertiary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                for (int wi = 0; wi < 7; wi++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 1.5),
                    child: Row(
                      children: <Widget>[
                        SizedBox(
                          width: 28,
                          child: Text(
                            MonthStats.weekdayLabels[wi],
                            style: const TextStyle(
                              fontSize: 9.5,
                              color: AppColors.muted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        for (int ti = 0; ti < 6; ti++)
                          _HeatCell(
                            count: stats.slotCounts[wi][ti],
                            max: maxSlot,
                          ),
                      ],
                    ),
                  ),
                if (stats.topWeekday.isNotEmpty ||
                    stats.topSlot.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    <String>[
                      if (stats.topWeekday.isNotEmpty)
                        '最常在 ${stats.topWeekday} 发布（${stats.topWeekdayN} 条）',
                      if (stats.topSlot.isNotEmpty)
                        '高频时段 ${stats.topSlot}（${stats.topSlotN} 条）',
                    ].join(' · '),
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.muted,
                      height: 1.4,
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
                _BlockTitle(title: '标题高频词', hint: '$wl出现 ≥2 次'),
                const SizedBox(height: 9),
                if (stats.topWords.isEmpty)
                  Text(
                    '$wl标题词较分散，暂无重复出现的高频词。',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.tertiary,
                    ),
                  )
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: stats.topWords.map((WordCount w) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(100),
                          border: Border.all(color: AppColors.borderSoft),
                        ),
                        child: Text.rich(
                          TextSpan(
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.ink,
                              fontWeight: FontWeight.w600,
                            ),
                            children: <InlineSpan>[
                              TextSpan(text: w.word),
                              TextSpan(
                                text: ' ×${w.count}',
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  color: AppColors.pinkDark,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                const SizedBox(height: 9),
                Text(
                  '平均标题字数 ${stats.titleAvgLen.toStringAsFixed(1)} 字',
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          InfoPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _BlockTitle(title: '$wl播放 Top 5', hint: '可复制的爆款'),
                const SizedBox(height: 6),
                _RankList(videos: stats.topVideos),
                if (stats.lowVideos.isNotEmpty) ...<Widget>[
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 9),
                    child: Divider(height: 1, color: AppColors.borderSoft),
                  ),
                  _BlockTitle(title: '$wl播放较低的 3 条', hint: '反向排查选题与标题'),
                  const SizedBox(height: 6),
                  _RankList(videos: stats.lowVideos),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Text(
          _noteText(stats),
          style: const TextStyle(
            fontSize: 10.5,
            color: AppColors.tertiary,
            height: 1.55,
          ),
        ),
      ],
    );
  }

  Widget _buildCalendarPanel(String wl, int maxCal) {
    final bool compact = stats.calendar.length > 30;
    final int activeDays = stats.calendar
        .where((CalendarDay d) => d.count > 0)
        .length;
    return InfoPanel(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _BlockTitle(title: '$wl投稿日历', hint: '$activeDays 天有投稿 · 颜色越深越多'),
          const SizedBox(height: 8),
          if (!compact)
            Row(
              children: stats.calendar.map((CalendarDay d) {
                final double ratio = maxCal > 0 ? d.count / maxCal : 0;
                final double alpha = 0.22 + ratio * 0.68;
                final bool lightText = ratio > 0.58;
                return Expanded(
                  child: Tooltip(
                    message: d.count > 0
                        ? '${d.key}：${d.count} 条 · ${d.titles.take(3).join(' / ')}'
                        : '${d.key}：无投稿',
                    child: Container(
                      height: 23,
                      margin: const EdgeInsets.symmetric(horizontal: 1.2),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: d.count > 0
                            ? AppColors.pink.withValues(alpha: alpha)
                            : const Color(0xFFEDF1F4),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: d.count > 0
                          ? Text(
                              '${d.count}',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: lightText ? Colors.white : AppColors.ink,
                              ),
                            )
                          : null,
                    ),
                  ),
                );
              }).toList(),
            )
          else
            _CalendarHeatGrid(days: stats.calendar, maxCount: maxCal),
          const SizedBox(height: 5),
          if (!compact)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: const <Widget>[
                Text(
                  '30 天前',
                  style: TextStyle(fontSize: 9, color: AppColors.tertiary),
                ),
                Text(
                  '20 天前',
                  style: TextStyle(fontSize: 9, color: AppColors.tertiary),
                ),
                Text(
                  '10 天前',
                  style: TextStyle(fontSize: 9, color: AppColors.tertiary),
                ),
                Text(
                  '今天',
                  style: TextStyle(fontSize: 9, color: AppColors.tertiary),
                ),
              ],
            )
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  '${stats.calendar.first.label} 开始',
                  style: const TextStyle(
                    fontSize: 9,
                    color: AppColors.tertiary,
                  ),
                ),
                const Text(
                  '今天',
                  style: TextStyle(fontSize: 9, color: AppColors.tertiary),
                ),
              ],
            ),
        ],
      ),
    );
  }

  String _noteText(MonthStats ms) {
    final FetchMeta meta = ms.meta;
    final String scope;
    if (ms.historyFallback) {
      scope = '近 30 天及近一年均无投稿，已自动按最近 30 条历史投稿统计';
    } else if (ms.expanded) {
      scope = '近 30 天没有新投稿，已自动扩展为${ms.windowLabel}统计（${ms.windowDays} 天）';
    } else {
      scope = '近 30 天按滚动 30 天统计';
    }
    final StringBuffer b = StringBuffer(
      '* $scope（截至 ${fmtDate(ms.nowSec.round())}），基于已拉取 ${fmtExact(meta.fetched)} 条投稿、${meta.pages} 页',
    );
    if (meta.coveredDays > 0) b.write('，覆盖约 ${meta.coveredDays.round()} 天');
    b.write('；置顶老视频不计入当前统计窗口。');
    if (meta.truncated) {
      b.write('该 UP 主投稿量较大，已达最多 12 页上限，当前统计窗口可能不完整。');
    }
    if (ms.windowDays == 30 && !ms.prevComplete) {
      b.write('前 30 天区间未完整覆盖，环比仅供参考。');
    }
    b.write('点赞/投币/收藏/分享需逐条额外请求，本卡暂未计入。');
    return b.toString();
  }
}

const List<Color> _kDurationBucketColors = <Color>[
  Color(0xFFF5C7D6),
  Color(0xFFEFA5C0),
  Color(0xFFE485AA),
  Color(0xFFFB7299),
  Color(0xFFC9426B),
  Color(0xFF8E3A58),
];

Color _durationBucketColor(int index) =>
    _kDurationBucketColors[index % _kDurationBucketColors.length];

String _formatBucketPct(double pct) {
  final double rounded = (pct * 10).round() / 10;
  if ((rounded - rounded.roundToDouble()).abs() < 0.001) {
    return '${rounded.round()}%';
  }
  return '${rounded.toStringAsFixed(1)}%';
}

class _DurationLegendItem extends StatelessWidget {
  const _DurationLegendItem({required this.bucket, required this.color});

  final DurationBucket bucket;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        bucket.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: AppColors.muted,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _formatBucketPct(bucket.pct),
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.ink,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${bucket.count} 条 · 中位 ${fmtCount(bucket.medPlay)}'
                  '${bucket.count < 3 ? ' · 样本少' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 9.5,
                    color: AppColors.tertiary,
                    height: 1.2,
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

class _PieSegment {
  const _PieSegment({required this.count, required this.color});

  final int count;
  final Color color;
}

class _DurationPiePainter extends CustomPainter {
  const _DurationPiePainter({required this.segments, required this.trackColor});

  final List<_PieSegment> segments;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    const double strokeWidth = 23;
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = (size.shortestSide - strokeWidth) / 2;
    final Rect rect = Rect.fromCircle(center: center, radius: radius);
    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    final int total = segments.fold<int>(
      0,
      (int sum, _PieSegment segment) => sum + segment.count,
    );
    if (total <= 0) {
      paint.color = trackColor;
      canvas.drawOval(rect, paint);
      return;
    }
    if (segments.length == 1) {
      paint.color = segments.first.color;
      canvas.drawOval(rect, paint);
      return;
    }
    double start = -math.pi / 2;
    for (final _PieSegment segment in segments) {
      final double sweep = segment.count / total * 2 * math.pi;
      final double gap = sweep > 0.09 ? 0.028 : 0;
      paint.color = segment.color;
      canvas.drawArc(
        rect,
        start + gap / 2,
        math.max(0, sweep - gap),
        false,
        paint,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DurationPiePainter oldDelegate) {
    if (oldDelegate.trackColor != trackColor ||
        oldDelegate.segments.length != segments.length) {
      return true;
    }
    for (int i = 0; i < segments.length; i++) {
      if (oldDelegate.segments[i].count != segments[i].count ||
          oldDelegate.segments[i].color != segments[i].color) {
        return true;
      }
    }
    return false;
  }
}

class _BlockTitle extends StatelessWidget {
  const _BlockTitle({required this.title, required this.hint});
  final String title;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        Text(
          title,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
        Text(
          hint,
          style: const TextStyle(fontSize: 10, color: AppColors.tertiary),
        ),
      ],
    );
  }
}

class _HeatCell extends StatelessWidget {
  const _HeatCell({required this.count, required this.max});
  final int count;
  final int max;

  @override
  Widget build(BuildContext context) {
    final double ratio = max > 0 ? count / max : 0;
    final double alpha = 0.2 + ratio * 0.7;
    return Expanded(
      child: Tooltip(
        message: '$count 条',
        child: Container(
          height: 18,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: count > 0
                ? AppColors.pink.withValues(alpha: alpha)
                : const Color(0xFFEDF1F4),
            borderRadius: BorderRadius.circular(4),
          ),
          child: count > 0
              ? Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    color: ratio > 0.58 ? Colors.white : AppColors.ink,
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

class _RankList extends StatelessWidget {
  const _RankList({required this.videos});
  final List<UpVideo> videos;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List<Widget>.generate(videos.length, (int i) {
        final UpVideo v = videos[i];
        return InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => openBilibiliVideo(v.bvid),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _RankCover(video: v, rank: i + 1),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        v.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.ink,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${fmtDate(v.created)} · 弹幕 ${fmtCount(v.danmaku)} · 评论 ${fmtCount(v.comment)}',
                        style: const TextStyle(
                          fontSize: 9.5,
                          color: AppColors.tertiary,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: <Widget>[
                          VideoCardActions(
                            compact: true,
                            bvid: v.bvid,
                            title: v.title,
                            cover: v.pic,
                            durationSec: v.length,
                          ),
                          const Spacer(),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const Icon(
                                Icons.play_arrow_rounded,
                                size: 13,
                                color: AppColors.muted,
                              ),
                              const SizedBox(width: 1),
                              Text(
                                fmtCount(v.play),
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.muted,
                                  height: 1.1,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}

class _RankCover extends StatelessWidget {
  const _RankCover({required this.video, required this.rank});

  final UpVideo video;
  final int rank;

  @override
  Widget build(BuildContext context) {
    final String url = picUrl(video.pic);
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 76,
        height: 43,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ColoredBox(
              color: const Color(0xFFE7ECF0),
              child: url.isEmpty
                  ? const Icon(
                      Icons.ondemand_video_rounded,
                      size: 18,
                      color: AppColors.tertiary,
                    )
                  : CachedImage(
                      url,
                      fit: BoxFit.cover,
                      cacheWidth: 240,
                      errorBuilder:
                          (
                            BuildContext context,
                            Object error,
                            StackTrace? stack,
                          ) => const Icon(
                            Icons.ondemand_video_rounded,
                            size: 18,
                            color: AppColors.tertiary,
                          ),
                    ),
            ),
            Positioned(
              left: 0,
              top: 0,
              child: Container(
                width: 17,
                height: 17,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: rank == 1
                      ? AppColors.pink
                      : Colors.white.withValues(alpha: 0.92),
                  borderRadius: const BorderRadius.only(
                    bottomRight: Radius.circular(7),
                  ),
                ),
                child: Text(
                  '$rank',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: rank == 1 ? Colors.white : AppColors.muted,
                  ),
                ),
              ),
            ),
            Positioned(
              right: 3,
              bottom: 3,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  fmtSec(video.length),
                  style: const TextStyle(
                    fontSize: 8,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    height: 1.1,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CalendarHeatGrid extends StatelessWidget {
  const _CalendarHeatGrid({required this.days, required this.maxCount});

  final List<CalendarDay> days;
  final int maxCount;

  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) return const SizedBox.shrink();
    final DateTime? firstDate = DateTime.tryParse(days.first.key);
    final int leading = firstDate == null ? 0 : firstDate.weekday - 1;
    final List<CalendarDay?> slots = <CalendarDay?>[
      ...List<CalendarDay?>.filled(leading, null),
      ...days,
    ];
    while (slots.length % 7 != 0) {
      slots.add(null);
    }
    final int weeks = slots.length ~/ 7;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double gap = weeks > 30 ? 1.2 : 2.0;
        final double cell = ((constraints.maxWidth - (weeks - 1) * gap) / weeks)
            .clamp(3.2, 14.0);
        final bool showNumber = cell >= 13;
        return Align(
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: List<Widget>.generate(weeks, (int w) {
              return Padding(
                padding: EdgeInsets.only(right: w == weeks - 1 ? 0 : gap),
                child: Column(
                  children: List<Widget>.generate(7, (int d) {
                    final CalendarDay? day = slots[w * 7 + d];
                    return Padding(
                      padding: EdgeInsets.only(bottom: d == 6 ? 0 : gap),
                      child: _heatCell(day, cell, showNumber),
                    );
                  }),
                ),
              );
            }),
          ),
        );
      },
    );
  }

  Widget _heatCell(CalendarDay? d, double cell, bool showNumber) {
    if (d == null) return SizedBox(width: cell, height: cell);
    final double ratio = maxCount > 0 ? d.count / maxCount : 0;
    final double alpha = 0.22 + ratio * 0.68;
    final bool lightText = ratio > 0.58;
    final Widget box = Container(
      width: cell,
      height: cell,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: d.count > 0
            ? AppColors.pink.withValues(alpha: alpha)
            : const Color(0xFFEDF1F4),
        borderRadius: BorderRadius.circular(cell >= 12 ? 3 : 2),
      ),
      child: showNumber && d.count > 0
          ? Text(
              '${d.count}',
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w800,
                color: lightText ? Colors.white : AppColors.ink,
              ),
            )
          : null,
    );
    return Tooltip(
      message: d.count > 0
          ? '${d.key}：${d.count} 条 · ${d.titles.take(3).join(' / ')}'
          : '${d.key}：无投稿',
      child: box,
    );
  }
}
