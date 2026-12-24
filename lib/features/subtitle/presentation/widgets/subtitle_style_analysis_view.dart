import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../../benchmark/domain/subtitle_analysis.dart';
import '../../../benchmark/presentation/widgets/bench_widgets.dart';
import '../../domain/subtitle_document.dart';
import '../../domain/subtitle_style_copy.dart';
import 'subtitle_word_cloud_view.dart';

/// 风格分析视图：字幕条数、字数分布、语速、字幕密度与条间停顿，末尾附字幕词云。
class SubtitleStyleAnalysisView extends StatelessWidget {
  const SubtitleStyleAnalysisView({
    super.key,
    required this.doc,
    required this.play,
    required this.onCopyMetrics,
  });

  final SubtitleDocument doc;

  /// 视频播放量，用于构造单条字幕行。
  final int play;

  /// 点击「复制」时回传聚合指标，由页面负责写剪贴板与提示。
  final void Function(SubtitleAgg agg) onCopyMetrics;

  @override
  Widget build(BuildContext context) {
    final SubtitleMetrics metrics = SubtitleMetrics.analyzeCues(doc.cues);
    final VideoSubtitleRow row = VideoSubtitleRow(
      bvid: doc.bvid,
      title: doc.title,
      pic: doc.cover,
      play: play,
      ok: true,
      hasSub: true,
      lan: doc.track.lan,
    )..applyMetrics(metrics);
    final SubtitleAgg agg = SubtitleAgg.aggregate(<VideoSubtitleRow>[row]);
    if (agg.totalCues == 0) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        children: const <Widget>[
          NoticePanel(
            icon: Icons.subtitles_off_outlined,
            text: '当前字幕轨没有可分析的有效文本。',
          ),
        ],
      );
    }
    final String p90 = formatSubtitleP90(agg.p90Chars);
    return ListView(
      key: const ValueKey<String>('subtitle-style'),
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 40),
      children: <Widget>[
        InfoPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Text(
                    '核心指标',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                  const Spacer(),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onCopyMetrics(agg),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.copy_rounded,
                            size: 13,
                            color: AppColors.tertiary,
                          ),
                          SizedBox(width: 4),
                          Text(
                            '复制指标',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.tertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              KpiGrid(
                tiles: <KpiTile>[
                  KpiTile(
                    label: '字幕条数',
                    value: '${agg.totalCues}',
                    unit: '条',
                    sub: '有效字幕时长 ${fmtSec(agg.totalDur)}',
                  ),
                  KpiTile(
                    label: '平均每条字数',
                    value: agg.avgChars.toStringAsFixed(1),
                    unit: '字',
                    sub: '中位数 ${agg.medianChars} 字',
                  ),
                  KpiTile(
                    label: '字数 P90',
                    value: p90,
                    unit: '字',
                    sub: '90% 字幕不超过此长度',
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
                    sub: '相邻两条平均间隔',
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SubtitleWordCloudSection(doc: doc),
      ],
    );
  }
}
