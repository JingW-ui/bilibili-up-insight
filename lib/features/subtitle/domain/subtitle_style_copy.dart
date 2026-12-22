import '../../../core/utils/formatters.dart';
import '../../benchmark/domain/subtitle_analysis.dart';

String formatSubtitleP90(double value) => value == value.roundToDouble()
    ? '${value.round()}'
    : value.toStringAsFixed(1);

/// 把当前字幕轨的核心指标整理成可直接粘贴给 AI 的字幕风格要求。
String buildSubtitleStyleCopyText({
  required SubtitleAgg agg,
  required String trackName,
}) {
  final String track = trackName.trim().isEmpty ? '当前字幕轨' : trackName.trim();
  return <String>[
    '请按以下字幕风格要求制作字幕（参考字幕轨「$track」）：',
    '- 字幕条数：${fmtExact(agg.totalCues)} 条',
    '- 有效字幕时长：${fmtSec(agg.totalDur)}',
    '- 有效字数：${fmtExact(agg.totalChars)} 字',
    '- 平均每条字数：${agg.avgChars.toStringAsFixed(1)} 字（中位数 ${agg.medianChars} 字）',
    '- 字数 P90：${formatSubtitleP90(agg.p90Chars)} 字（90% 的字幕不超过此长度）',
    '- 语速：${agg.cps.toStringAsFixed(1)} 字/秒（约 ${(agg.cps * 60).round()} 字/分钟）',
    '- 字幕密度：${agg.cuesPerMin.toStringAsFixed(1)} 条/分钟（每条平均 ${agg.avgCueDur.toStringAsFixed(2)} 秒）',
    '- 条间停顿：${agg.avgGap.toStringAsFixed(2)} 秒（相邻两条平均间隔）',
  ].join('\n');
}
