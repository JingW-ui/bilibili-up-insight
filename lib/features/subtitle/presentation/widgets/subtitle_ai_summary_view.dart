import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../benchmark/presentation/widgets/bench_widgets.dart';
import '../../domain/ai_summary.dart';
import '../../domain/subtitle_document.dart';

/// AI 总结视图：覆盖本地字幕轨提示、加载中、失败重试与总结结果四种状态。
class SubtitleAiSummaryView extends StatelessWidget {
  const SubtitleAiSummaryView({
    super.key,
    required this.doc,
    required this.trackName,
    required this.summary,
    required this.loading,
    required this.error,
    required this.onCopy,
    required this.onRegenerate,
  });

  final SubtitleDocument doc;
  final String trackName;
  final AiSummary? summary;
  final bool loading;
  final String error;
  final VoidCallback onCopy;
  final VoidCallback onRegenerate;

  @override
  Widget build(BuildContext context) {
    final bool isLocalTrack = doc.track.lan.startsWith('local-');
    if (isLocalTrack) {
      return ListView(
        key: const ValueKey<String>('subtitle-ai-summary-local'),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        children: const <Widget>[
          NoticePanel(
            icon: Icons.auto_awesome_outlined,
            text: '当前字幕暂不支持 AI 总结。\n可以使用「文稿模式」查看整理后的全文。',
          ),
        ],
      );
    }
    if (error.isNotEmpty) {
      return ListView(
        key: const ValueKey<String>('subtitle-ai-summary-error'),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        children: <Widget>[
          NoticePanel(
            icon: Icons.auto_awesome_outlined,
            text: error,
            actionLabel: '重试',
            onAction: onRegenerate,
            isError: true,
          ),
        ],
      );
    }
    if (loading || summary == null) {
      return ListView(
        key: const ValueKey<String>('subtitle-ai-summary-loading'),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        children: <Widget>[
          InfoPanel(
            padding: const EdgeInsets.fromLTRB(16, 22, 16, 22),
            child: Column(
              children: const <Widget>[
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
                SizedBox(height: 14),
                Text(
                  '正在阅读字幕并生成总结…',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  '通常需要几秒到十几秒，请保持页面打开',
                  style: TextStyle(fontSize: 10.5, color: AppColors.tertiary),
                ),
              ],
            ),
          ),
        ],
      );
    }
    final AiSummary data = summary!;
    return ListView(
      key: const ValueKey<String>('subtitle-ai-summary-result'),
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 40),
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '当前字幕：$trackName',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  color: AppColors.tertiary,
                ),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onCopy,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.copy_rounded,
                      size: 13,
                      color: AppColors.tertiary,
                    ),
                    SizedBox(width: 3),
                    Text(
                      '复制',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onRegenerate,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.refresh_rounded,
                      size: 13,
                      color: AppColors.tertiary,
                    ),
                    SizedBox(width: 3),
                    Text(
                      '重新生成',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (data.tldr.isNotEmpty) ...<Widget>[
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
            decoration: BoxDecoration(
              color: AppColors.pinkSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  '一句话总结',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.pinkDark,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(height: 5),
                SelectableText(
                  data.tldr,
                  style: const TextStyle(
                    fontSize: 14.5,
                    height: 1.6,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (data.points.isNotEmpty) ...<Widget>[
          const Text(
            '核心要点',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 10),
          for (int i = 0; i < data.points.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 18,
                    height: 18,
                    margin: const EdgeInsets.only(top: 1),
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: AppColors.pinkSoft,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${i + 1}',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: AppColors.pinkDark,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SelectableText(
                      data.points[i],
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.65,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
        ],
        if (data.chapters.isNotEmpty) ...<Widget>[
          const Text(
            '章节时间线',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          for (final AiSummaryChapter chapter in data.chapters)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSoft,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      chapter.time,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      chapter.title,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.5,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
        ],
        if (data.keywords.isNotEmpty) ...<Widget>[
          const Text(
            '关键词',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final String keyword in data.keywords)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSoft,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.borderSoft),
                  ),
                  child: Text(
                    keyword,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.muted,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        const Text(
          '由 AI 根据当前 B 站字幕生成，内容可能有误，请以原视频为准。',
          style: TextStyle(
            fontSize: 10,
            height: 1.5,
            color: AppColors.tertiary,
          ),
        ),
      ],
    );
  }
}
