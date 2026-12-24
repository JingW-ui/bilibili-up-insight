import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../benchmark/presentation/widgets/bench_widgets.dart';
import '../../domain/subtitle_document.dart';
import '../../domain/subtitle_word_cloud.dart';
import 'word_cloud_view.dart';

/// 词云区块：仅保留词云画布，嵌入在风格分析末尾展示。
class SubtitleWordCloudSection extends StatelessWidget {
  const SubtitleWordCloudSection({super.key, required this.doc});

  final SubtitleDocument doc;

  @override
  Widget build(BuildContext context) {
    final List<SubtitleWordFreq> words = extractSubtitleWordFrequencies(
      doc.cues,
      limit: 32,
    );
    if (words.isEmpty) {
      return const NoticePanel(
        key: ValueKey<String>('subtitle-word-cloud-empty'),
        icon: Icons.text_fields_rounded,
        text: '当前字幕有效文本太少，暂时无法生成词云。',
      );
    }
    return InfoPanel(
      key: const ValueKey<String>('subtitle-word-cloud'),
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
    );
  }
}