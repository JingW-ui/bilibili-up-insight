import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../../benchmark/presentation/widgets/bench_widgets.dart';
import '../../domain/subtitle_document.dart';
import '../../domain/subtitle_word_cloud.dart';
import 'word_cloud_view.dart';

/// 词云分析视图：词云画布 + 高频词 Top 10 分布条。
class SubtitleWordCloudView extends StatelessWidget {
  const SubtitleWordCloudView({super.key, required this.doc});

  final SubtitleDocument doc;

  @override
  Widget build(BuildContext context) {
    final List<SubtitleWordFreq> words = extractSubtitleWordFrequencies(
      doc.cues,
      limit: 32,
    );
    if (words.isEmpty) {
      return ListView(
        key: const ValueKey<String>('subtitle-word-cloud-empty'),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        children: const <Widget>[
          NoticePanel(
            icon: Icons.text_fields_rounded,
            text: '当前字幕有效文本太少，暂时无法生成词云。',
          ),
        ],
      );
    }
    final int maxCount = words.first.count;
    final List<SubtitleWordFreq> top = words.take(10).toList();
    return ListView(
      key: const ValueKey<String>('subtitle-word-cloud'),
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 40),
      children: <Widget>[
        InfoPanel(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                '字幕词云',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              WordCloudCanvas(words: words, height: 230),
            ],
          ),
        ),
        const SizedBox(height: 12),
        InfoPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '高频词 Top ${top.length}',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '共 ${fmtExact(doc.cues.length)} 条字幕 · 取前 ${words.length} 个高频词',
                style: const TextStyle(
                  fontSize: 10.5,
                  color: AppColors.tertiary,
                ),
              ),
              const SizedBox(height: 8),
              for (final SubtitleWordFreq w in top)
                DistBarRow(
                  label: _cloudLabel(w.word),
                  fraction: maxCount > 0 ? w.count / maxCount : 0,
                  value: '${fmtExact(w.count)} 次',
                ),
            ],
          ),
        ),
      ],
    );
  }

  String _cloudLabel(String word) =>
      word.length > 6 ? '${word.substring(0, 6)}…' : word;
}
