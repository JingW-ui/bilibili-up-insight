import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/links.dart';
import '../../domain/collection.dart';
import '../../domain/subtitle_analysis.dart';
import '../../domain/up_video.dart';
import 'bench_widgets.dart';

class SubtitleSection extends StatelessWidget {
  const SubtitleSection({
    super.key,
    required this.loggedIn,
    required this.videos,
    this.collections = const <CollectionInfo>[],
    this.onPickCollection,
    required this.scopeCollection,
    required this.scopeCollectionItems,
    required this.selectedCount,
    required this.onCountChanged,
    required this.onClearCollection,
    required this.onLogin,
    required this.onStart,
    required this.analysis,
    required this.running,
    required this.done,
    required this.total,
    required this.stage,
    required this.message,
    required this.messageIsError,
  });

  final bool loggedIn;
  final List<UpVideo> videos;
  final List<CollectionInfo> collections;
  final VoidCallback? onPickCollection;
  final CollectionInfo? scopeCollection;
  final List<CollectionItem>? scopeCollectionItems;
  final int selectedCount;
  final ValueChanged<int> onCountChanged;
  final VoidCallback onClearCollection;
  final VoidCallback onLogin;
  final VoidCallback onStart;
  final SubtitleAnalysis? analysis;
  final bool running;
  final int done;
  final int total;
  final String stage;
  final String message;
  final bool messageIsError;

  @override
  Widget build(BuildContext context) {
    final int maxN = videos.length;
    final List<int> options = <int>[
      10,
      20,
      30,
      50,
    ].where((int n) => n <= maxN || (maxN < 10 && n == 10)).toList();
    final bool hasCollection =
        scopeCollection != null && (scopeCollectionItems?.isNotEmpty ?? false);
    final bool canStart = !running && (hasCollection || videos.isNotEmpty);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SectionHeader(
          title: '字幕风格分析',
          badge: running
              ? '分析中'
              : (!loggedIn ? '需登录' : (analysis != null ? '已分析' : '待分析')),
          description: '串行抓取字幕并统计每条字数、语速、密度、停顿与开场白；命中本地缓存不重复请求。',
        ),
        const SizedBox(height: 12),
        if (!loggedIn)
          NoticePanel(
            icon: Icons.lock_outline_rounded,
            text: 'B 站字幕列表与字幕下载仅在登录后可见。扫码登录后，可按最近投稿或某个合集批量分析字幕节奏。',
            actionLabel: '扫码登录后开始分析',
            onAction: onLogin,
          )
        else ...<Widget>[
          InfoPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Text(
                      '分析范围',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                    const Spacer(),
                    if (collections.isNotEmpty && onPickCollection != null)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onPickCollection,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 2,
                            vertical: 2,
                          ),
                          child: Text(
                            hasCollection ? '切换合集 ›' : '选择合集 ›',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.muted,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: <Widget>[
                    for (final int n in options)
                      _ScopeChip(
                        label: '最近 ${n > maxN ? maxN : n} 条',
                        selected: !hasCollection && selectedCount == n,
                        onTap: () {
                          onClearCollection();
                          onCountChanged(n);
                        },
                      ),
                    if (hasCollection)
                      _ScopeChip(
                        label:
                            '合集《${scopeCollection!.name}》· ${scopeCollectionItems!.length} 集',
                        selected: true,
                        onTap: () {},
                        trailing: GestureDetector(
                          onTap: onClearCollection,
                          child: const Padding(
                            padding: EdgeInsets.only(left: 4),
                            child: Icon(
                              Icons.close_rounded,
                              size: 14,
                              color: AppColors.pinkDark,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                if (hasCollection &&
                    scopeCollectionItems!.length > 50) ...<Widget>[
                  const SizedBox(height: 7),
                  const Text(
                    '合集超过 50 集，最多分析前 50 集。',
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
                        : const Icon(Icons.subtitles_rounded, size: 17),
                    label: Text(
                      running
                          ? '分析中…'
                          : (analysis != null ? '重新分析字幕' : '开始分析字幕'),
                    ),
                  ),
                ),
                if (!canStart && !running) ...<Widget>[
                  const SizedBox(height: 7),
                  Text(
                    maxN == 0 ? '请先等待近 30 天投稿加载完成，或先选择一个合集。' : '',
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppColors.tertiary,
                    ),
                  ),
                ],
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
                  : Icons.warning_amber_rounded,
              text: message,
              isError: messageIsError,
            ),
          ],
          if (analysis != null) ...<Widget>[
            const SizedBox(height: 14),
            _AnalysisView(analysis: analysis!),
          ],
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
    this.trailing,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget? trailing;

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
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? AppColors.pinkDark : AppColors.muted,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class _AnalysisView extends StatelessWidget {
  const _AnalysisView({required this.analysis});

  final SubtitleAnalysis analysis;

  @override
  Widget build(BuildContext context) {
    final SubtitleAgg agg = analysis.agg;
    final bool has = agg.hasSubVideos > 0;
    final int totalBuckets = agg.buckets.fold<int>(0, (int a, int b) => a + b);
    final int maxBucket = agg.buckets.fold<int>(
      0,
      (int a, int b) => a > b ? a : b,
    );
    const List<String> labels = <String>[
      '≤5 字',
      '6–10 字',
      '11–15 字',
      '16–20 字',
      '21–25 字',
      '>25 字',
    ];
    final List<VideoSubtitleRow> opens = analysis.results
        .where((VideoSubtitleRow r) => r.ok && r.hasSub && r.opening.isNotEmpty)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (has) ...<Widget>[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: AppColors.pinkSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              agg.styleFingerprint,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: AppColors.pinkDark,
                height: 1.5,
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        InfoPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '核心指标',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '范围：${analysis.scopeName} · 已分析 ${agg.total} 条视频，其中 ${agg.hasSubVideos} 条有可用字幕（共 ${fmtExact(agg.totalCues)} 条字幕）',
                style: const TextStyle(
                  fontSize: 10.5,
                  color: AppColors.tertiary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 10),
              KpiGrid(
                tiles: <KpiTile>[
                  KpiTile(
                    label: '字幕覆盖率',
                    value: '${agg.coverage}',
                    unit: '%',
                    sub: '${agg.hasSubVideos} / ${agg.total} 条有字幕',
                  ),
                  if (has) ...<KpiTile>[
                    KpiTile(
                      label: '平均每条字数',
                      value: agg.avgChars.toStringAsFixed(1),
                      unit: '字',
                      sub: '越长信息越密、越难跟读',
                    ),
                    KpiTile(
                      label: '字数中位数',
                      value: '${agg.medianChars}',
                      unit: '字',
                      sub: 'P90 为 ${agg.p90Chars} 字',
                    ),
                    KpiTile(
                      label: '语速',
                      value: agg.cps.toStringAsFixed(1),
                      unit: '字/秒',
                      sub: '约 ${(agg.cps * 60).round()} 字/分钟',
                    ),
                    KpiTile(
                      label: '字幕密度',
                      value: agg.cuesPerMin.toStringAsFixed(1),
                      unit: '条/分钟',
                      sub: '每条平均 ${agg.avgCueDur.toStringAsFixed(2)} 秒',
                    ),
                    KpiTile(
                      label: '条间停顿',
                      value: agg.avgGap.toStringAsFixed(2),
                      unit: '秒',
                      sub: '相邻两条字幕平均间隔',
                    ),
                  ],
                ],
              ),
              if (agg.noSubVideos > 0 || agg.failedVideos > 0) ...<Widget>[
                const SizedBox(height: 9),
                Text(
                  '* ${<String>[if (agg.noSubVideos > 0) '${agg.noSubVideos} 条没有可用字幕', if (agg.failedVideos > 0) '${agg.failedVideos} 条获取失败'].join('，')}，未计入统计。',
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
        if (!has) ...<Widget>[
          const SizedBox(height: 12),
          const NoticePanel(
            icon: Icons.subtitles_off_outlined,
            text: '这些视频都没有取到可用字幕（B 站 AI 字幕需要视频有人声且 UP 主未关闭；部分老视频可能没有 AI 字幕）。可以换一个范围再试，例如选择某个合集。',
          ),
        ] else ...<Widget>[
          const SizedBox(height: 12),
          InfoPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  '字幕长短分布',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  '按每条字幕的有效字数（去掉标点与空格）统计',
                  style: TextStyle(fontSize: 10.5, color: AppColors.tertiary),
                ),
                const SizedBox(height: 7),
                for (int i = 0; i < 6; i++)
                  DistBarRow(
                    label: labels[i],
                    fraction: maxBucket > 0 ? agg.buckets[i] / maxBucket : 0,
                    value:
                        '${totalBuckets > 0 ? (agg.buckets[i] / totalBuckets * 100).round() : 0}%（${fmtExact(agg.buckets[i])} 条）',
                  ),
              ],
            ),
          ),
          if (opens.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            InfoPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    '开场白摘录',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    '每条视频字幕的前 3 条（黄金开头怎么说话）',
                    style: TextStyle(fontSize: 10.5, color: AppColors.tertiary),
                  ),
                  const SizedBox(height: 8),
                  for (final VideoSubtitleRow r in opens)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          GestureDetector(
                            onTap: () => openBilibiliVideo(r.bvid),
                            child: Text(
                              '《${r.title}》',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.pinkDark,
                                height: 1.35,
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '播放 ${fmtCount(r.play)} · 平均每条 ${r.avgChars.toStringAsFixed(1)} 字',
                            style: const TextStyle(
                              fontSize: 9.5,
                              color: AppColors.tertiary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 5,
                            runSpacing: 4,
                            children: r.opening.map((SubtitleCue c) {
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Text.rich(
                                  TextSpan(
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      color: AppColors.muted,
                                      height: 1.35,
                                    ),
                                    children: <InlineSpan>[
                                      TextSpan(
                                        text: '${c.from.toStringAsFixed(1)}s ',
                                        style: const TextStyle(
                                          fontSize: 9,
                                          color: AppColors.pinkDark,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      TextSpan(text: c.content),
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 5),
                          _AnalysisSubtitleLink(bvid: r.bvid, title: r.title),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          InfoPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  '逐条字幕数据',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  '方便对比哪一类视频节奏更快',
                  style: TextStyle(fontSize: 10.5, color: AppColors.tertiary),
                ),
                const SizedBox(height: 4),
                for (final VideoSubtitleRow r in analysis.results)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        GestureDetector(
                          onTap: () => openBilibiliVideo(r.bvid),
                          child: Text(
                            r.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                              height: 1.35,
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        if (r.ok && r.hasSub) ...<Widget>[
                          Text(
                            '${r.nCues} 条字幕 · 平均 ${r.avgChars.toStringAsFixed(1)} 字 · 语速 ${r.cps.toStringAsFixed(1)} 字/秒 · ${r.cuesPerMin.toStringAsFixed(1)} 条/分钟',
                            style: const TextStyle(
                              fontSize: 10,
                              color: AppColors.muted,
                              height: 1.4,
                            ),
                          ),
                          if (r.opening.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 2),
                            Text(
                              '首句：${r.opening.first.content}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10,
                                color: AppColors.tertiary,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ] else
                          Text(
                            r.ok
                                ? (r.note.isEmpty ? '没有可用字幕' : r.note)
                                : '获取失败：${r.error.isEmpty ? '未知错误' : r.error}',
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: AppColors.tertiary,
                              height: 1.4,
                            ),
                          ),
                        const SizedBox(height: 4),
                        _AnalysisSubtitleLink(bvid: r.bvid, title: r.title),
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
}

class _AnalysisSubtitleLink extends StatelessWidget {
  const _AnalysisSubtitleLink({required this.bvid, required this.title});

  final String bvid;
  final String title;

  @override
  Widget build(BuildContext context) {
    if (bvid.isEmpty) return const SizedBox.shrink();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => context.push(
        Uri(
          path: '/subtitle/$bvid',
          queryParameters: <String, String>{
            if (title.isNotEmpty) 'title': title,
          },
        ).toString(),
      ),
      child: const Padding(
        padding: EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.subtitles_rounded, size: 12, color: AppColors.tertiary),
            SizedBox(width: 3),
            Text(
              '字幕 ›',
              style: TextStyle(
                fontSize: 10.5,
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
