import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/markdown_view.dart';
import '../domain/ai_pack.dart';
import 'pack_actions.dart';

Future<void> showPackPreviewSheet(
  BuildContext context,
  AiPack pack, {
  bool justSaved = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext context) =>
        PackPreviewSheet(pack: pack, justSaved: justSaved),
  );
}

class PackPreviewSheet extends StatelessWidget {
  const PackPreviewSheet({
    super.key,
    required this.pack,
    this.justSaved = false,
  });

  final AiPack pack;
  final bool justSaved;

  @override
  Widget build(BuildContext context) {
    final DateTime dt = DateTime.fromMillisecondsSinceEpoch(pack.createdAt);
    return Container(
      height: MediaQuery.of(context).size.height * 0.9,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: <Widget>[
            SizedBox(
              width: double.infinity,
              height: 42,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.borderSoft,
                      borderRadius: BorderRadius.circular(100),
                    ),
                  ),
                  Positioned(
                    right: 6,
                    top: 2,
                    child: IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 22,
                        color: AppColors.tertiary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                physics: const BouncingScrollPhysics(),
                children: <Widget>[
                  Text(
                    pack.title,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                      color: AppColors.ink,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${fmtDateTime(dt)} · ${fmtExact(pack.markdown.length)} 字符 · ${pack.hasSubtitle ? '含字幕分析' : '不含字幕分析'}${justSaved ? ' · 已保存到数据包' : ''}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.tertiary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: SizedBox(
                          height: 44,
                          child: FilledButton.icon(
                            onPressed: () => copyPackMarkdown(context, pack),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.pink,
                              foregroundColor: Colors.white,
                              shape: const StadiumBorder(),
                              textStyle: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                              elevation: 0,
                            ),
                            icon: const Icon(Icons.copy_rounded, size: 16),
                            label: const Text('复制 Markdown 给 AI'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        height: 44,
                        child: OutlinedButton.icon(
                          onPressed: () => exportPackMarkdown(context, pack),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.muted,
                            side: const BorderSide(color: AppColors.borderSoft),
                            shape: const StadiumBorder(),
                            textStyle: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          icon: const Icon(
                            Icons.file_download_outlined,
                            size: 16,
                          ),
                          label: const Text('导出 MD'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSoft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: MarkdownView(data: pack.markdown),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
