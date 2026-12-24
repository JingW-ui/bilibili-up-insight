import '../../../core/utils/formatters.dart';

/// 把封面图片地址整理成一行一个的纯链接，适合直接粘贴给 AI 分析。
String buildCoverLinksText(Iterable<String> pics) {
  final Set<String> seen = <String>{};
  final List<String> lines = <String>[];
  for (final String raw in pics) {
    final String url = picUrl(raw).trim();
    if (url.isEmpty || !seen.add(url)) continue;
    lines.add(url);
  }
  return lines.join('\n');
}

/// 把视频标题整理成一行一个的纯文本，去掉首尾空白与多余换行。
String buildTitlesText(Iterable<String> titles) {
  final List<String> lines = <String>[];
  for (final String raw in titles) {
    final String title = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (title.isEmpty) continue;
    lines.add(title);
  }
  return lines.join('\n');
}
