import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../../benchmark/domain/subtitle_analysis.dart';
import '../../../benchmark/presentation/widgets/bench_widgets.dart';
import '../../domain/subtitle_document.dart';
import '../../domain/subtitle_script.dart';

/// 时间轴视图：按时间顺序逐条展示字幕。
class SubtitleTimelineView extends StatelessWidget {
  const SubtitleTimelineView({super.key, required this.doc});

  final SubtitleDocument doc;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      key: const ValueKey<String>('subtitle-timeline'),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
      itemCount: doc.cues.length,
      separatorBuilder: (BuildContext context, int index) =>
          const Divider(height: 1, color: AppColors.borderSoft),
      itemBuilder: (BuildContext context, int index) {
        final SubtitleCue cue = doc.cues[index];
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: 46,
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    fmtSec(cue.from),
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.tertiary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  cue.content.trim(),
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.55,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 纯文本视图：连续可复制的整段字幕。
class SubtitlePlainView extends StatelessWidget {
  const SubtitlePlainView({super.key, required this.doc});

  final SubtitleDocument doc;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: const ValueKey<String>('subtitle-plain'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
      child: SelectableText(
        doc.plainText,
        style: const TextStyle(
          fontSize: 13,
          height: 1.75,
          color: AppColors.ink,
        ),
      ),
    );
  }
}

/// 文稿模式视图：已去语气词、补标点并按停顿分段的整理稿。
class SubtitleScriptView extends StatelessWidget {
  const SubtitleScriptView({super.key, required this.script});

  final SubtitleScript script;

  @override
  Widget build(BuildContext context) {
    if (script.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        children: const <Widget>[
          NoticePanel(icon: Icons.article_outlined, text: '当前字幕没有可整理成文稿的有效文本。'),
        ],
      );
    }
    return ListView(
      key: const ValueKey<String>('subtitle-script'),
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 40),
      children: <Widget>[
        Text(
          '已把 ${script.originalCueCount} 条字幕整理为 ${script.paragraphs.length} 段 · 自动去语气词、补标点、按停顿分段',
          style: const TextStyle(
            fontSize: 10.5,
            color: AppColors.tertiary,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 14),
        SelectionArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (final String paragraph in script.paragraphs)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Text(
                    paragraph,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.85,
                      color: AppColors.ink,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
