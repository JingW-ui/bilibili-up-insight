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

/// 把标题和封面链接按集配对，适合直接粘贴给 AI 分析合集封面风格。
///
/// 默认带序号；单条复制时可传 `numbered: false`。相邻两条之间空一行，
/// 避免 AI 把上一条的链接和下一条的标题错配。
String buildCoverTitlePairsText(
  Iterable<({String title, String pic})> items, {
  bool numbered = true,
}) {
  final List<String> blocks = <String>[];
  int index = 0;
  for (final ({String title, String pic}) item in items) {
    final String title = item.title.trim().replaceAll(RegExp(r'\s+'), ' ');
    final String url = picUrl(item.pic).trim();
    if (title.isEmpty && url.isEmpty) continue;
    index++;
    final StringBuffer buffer = StringBuffer();
    if (numbered) buffer.writeln('$index. $title');
    if (!numbered && title.isNotEmpty) buffer.writeln(title);
    if (url.isNotEmpty) buffer.write(url);
    blocks.add(buffer.toString().trim());
  }
  return blocks.join('\n\n');
}
