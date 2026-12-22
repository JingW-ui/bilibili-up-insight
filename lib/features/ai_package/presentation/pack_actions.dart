import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/platform/download_saver.dart';
import '../domain/ai_pack.dart';

Future<void> copyPackMarkdown(BuildContext context, AiPack pack) async {
  await Clipboard.setData(ClipboardData(text: pack.markdown));
  if (!context.mounted) return;
  _toast(context, '已复制「${pack.upName}」的数据包（${pack.markdown.length} 字符）');
}

Future<void> exportPackMarkdown(BuildContext context, AiPack pack) async {
  try {
    final DateTime dt = DateTime.fromMillisecondsSinceEpoch(pack.createdAt);
    String two(int v) => v < 10 ? '0$v' : '$v';
    final String stamp = '${dt.year}${two(dt.month)}${two(dt.day)}';
    final String fileName = '${_filePart(pack.upName)}_AI借鉴数据包_$stamp.md';
    final String path = await DownloadSaver.saveText(
      fileName: fileName,
      content: pack.markdown,
      mimeType: 'text/markdown',
    );
    if (!context.mounted) return;
    _toast(context, '已导出到 $path');
  } catch (e) {
    if (!context.mounted) return;
    final String message = e is MissingPluginException
        ? '当前设备不支持保存到下载目录'
        : '$e';
    _toast(context, '导出失败：$message');
  }
}

String _filePart(String text) {
  final String cleaned = text
      .replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (cleaned.isEmpty) return 'UP主';
  return cleaned.length > 40 ? cleaned.substring(0, 40).trim() : cleaned;
}

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
