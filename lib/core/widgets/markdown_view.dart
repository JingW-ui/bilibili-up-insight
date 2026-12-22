import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../utils/links.dart';

/// 轻量 Markdown 渲染器：覆盖 AI 数据包常用的标题、引用、列表、加粗、
/// 行内代码、链接与分隔线，不依赖第三方包，保持排版贴近 App 的极简样式。
class MarkdownView extends StatelessWidget {
  const MarkdownView({super.key, required this.data});

  final String data;

  @override
  Widget build(BuildContext context) {
    final List<_MdBlock> blocks = _parseBlocks(data);
    if (blocks.isEmpty) return const SizedBox.shrink();
    final List<Widget> children = <Widget>[];
    for (int i = 0; i < blocks.length; i++) {
      final _MdBlock b = blocks[i];
      final bool first = i == 0;
      children.add(_buildBlock(b, first: first));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _buildBlock(_MdBlock b, {required bool first}) {
    switch (b.type) {
      case _MdBlockType.h1:
        return Padding(
          padding: EdgeInsets.only(top: first ? 0 : 16, bottom: 2),
          child: _InlineText(
            text: b.text,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w900,
              color: AppColors.ink,
              height: 1.35,
              letterSpacing: -0.2,
            ),
          ),
        );
      case _MdBlockType.h2:
        return Padding(
          padding: EdgeInsets.only(top: first ? 0 : 18, bottom: 3),
          child: _InlineText(
            text: b.text,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
              height: 1.4,
            ),
          ),
        );
      case _MdBlockType.h3:
        return Padding(
          padding: EdgeInsets.only(top: first ? 0 : 12, bottom: 2),
          child: _InlineText(
            text: b.text,
            style: const TextStyle(
              fontSize: 12.8,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
              height: 1.45,
            ),
          ),
        );
      case _MdBlockType.quote:
        return Padding(
          padding: EdgeInsets.only(top: first ? 0 : 6, bottom: 2),
          child: Container(
            padding: const EdgeInsets.only(left: 9),
            decoration: const BoxDecoration(
              border: Border(
                left: BorderSide(color: AppColors.pinkBorder, width: 2.5),
              ),
            ),
            child: _InlineText(
              text: b.text,
              style: const TextStyle(
                fontSize: 10.5,
                color: AppColors.tertiary,
                height: 1.55,
              ),
            ),
          ),
        );
      case _MdBlockType.bullet:
        return Padding(
          padding: EdgeInsets.only(
            top: first ? 0 : 4,
            left: b.indent > 0 ? 16 : 0,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: 13,
                child: Padding(
                  padding: const EdgeInsets.only(top: 1.5),
                  child: Text(
                    b.indent > 0 ? '◦' : '•',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: AppColors.tertiary,
                      height: 1.5,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: _InlineText(text: b.text, style: _bodyStyle),
              ),
            ],
          ),
        );
      case _MdBlockType.ordered:
        return Padding(
          padding: EdgeInsets.only(
            top: first ? 0 : 4,
            left: b.indent > 0 ? 14 : 0,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: 22,
                child: Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(
                    '${b.marker}.',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.tertiary,
                      height: 1.55,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: _InlineText(text: b.text, style: _bodyStyle),
              ),
            ],
          ),
        );
      case _MdBlockType.divider:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Divider(height: 1, color: AppColors.borderSoft),
        );
      case _MdBlockType.code:
        return Padding(
          padding: EdgeInsets.only(top: first ? 0 : 8, bottom: 2),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              b.text,
              style: const TextStyle(
                fontSize: 11,
                height: 1.55,
                color: AppColors.ink,
                fontFamily: 'monospace',
              ),
            ),
          ),
        );
      case _MdBlockType.paragraph:
        return Padding(
          padding: EdgeInsets.only(top: first ? 0 : 6),
          child: _InlineText(text: b.text, style: _bodyStyle),
        );
    }
  }

  static const TextStyle _bodyStyle = TextStyle(
    fontSize: 12.2,
    height: 1.62,
    color: Color(0xFF30363D),
  );
}

enum _MdBlockType {
  h1,
  h2,
  h3,
  quote,
  bullet,
  ordered,
  paragraph,
  divider,
  code,
}

class _MdBlock {
  const _MdBlock({
    required this.type,
    this.text = '',
    this.marker = '',
    this.indent = 0,
  });

  final _MdBlockType type;
  final String text;
  final String marker;
  final int indent;
}

List<_MdBlock> _parseBlocks(String raw) {
  final List<String> lines = raw
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n');
  final List<_MdBlock> out = <_MdBlock>[];
  bool inCode = false;
  final List<String> codeLines = <String>[];

  void flushCode() {
    if (codeLines.isEmpty) return;
    out.add(_MdBlock(type: _MdBlockType.code, text: codeLines.join('\n')));
    codeLines.clear();
  }

  for (final String line in lines) {
    final String trimmed = line.trim();
    if (inCode) {
      if (trimmed.startsWith('```')) {
        inCode = false;
        flushCode();
      } else {
        codeLines.add(line);
      }
      continue;
    }
    if (trimmed.startsWith('```')) {
      inCode = true;
      continue;
    }
    if (trimmed.isEmpty) continue;

    final int indent = line.length - line.trimLeft().length;
    if (RegExp(r'^#{1,6}\s+').hasMatch(trimmed)) {
      final int level = trimmed.indexOf(' ');
      final String text = trimmed.substring(level + 1).trim();
      out.add(
        _MdBlock(
          type: level <= 1
              ? _MdBlockType.h1
              : (level == 2 ? _MdBlockType.h2 : _MdBlockType.h3),
          text: text,
        ),
      );
      continue;
    }
    if (RegExp(r'^(?:---+|\*\*\*+|___+)$').hasMatch(trimmed)) {
      out.add(const _MdBlock(type: _MdBlockType.divider));
      continue;
    }
    if (trimmed.startsWith('>')) {
      out.add(
        _MdBlock(
          type: _MdBlockType.quote,
          text: trimmed.replaceFirst(RegExp(r'^>\s?'), ''),
        ),
      );
      continue;
    }
    final RegExpMatch? bullet = RegExp(r'^[-*+]\s+(.*)$').firstMatch(trimmed);
    if (bullet != null) {
      out.add(
        _MdBlock(
          type: _MdBlockType.bullet,
          text: bullet.group(1) ?? '',
          indent: indent >= 2 ? 1 : 0,
        ),
      );
      continue;
    }
    final RegExpMatch? ordered = RegExp(r'^(\d+)[.)]\s+(.*)$')
        .firstMatch(trimmed);
    if (ordered != null) {
      out.add(
        _MdBlock(
          type: _MdBlockType.ordered,
          marker: ordered.group(1) ?? '',
          text: ordered.group(2) ?? '',
          indent: indent >= 2 ? 1 : 0,
        ),
      );
      continue;
    }
    out.add(_MdBlock(type: _MdBlockType.paragraph, text: trimmed));
  }
  if (inCode) flushCode();
  return out;
}

class _InlineText extends StatefulWidget {
  const _InlineText({required this.text, required this.style});

  final String text;
  final TextStyle style;

  @override
  State<_InlineText> createState() => _InlineTextState();
}

class _InlineTextState extends State<_InlineText> {
  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];

  void _clearRecognizers() {
    for (final TapGestureRecognizer r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void didUpdateWidget(covariant _InlineText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _clearRecognizers();
  }

  @override
  void dispose() {
    _clearRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        style: widget.style,
        children: _inlineSpans(widget.text, widget.style, _recognizers),
      ),
    );
  }
}

const TextStyle _linkStyle = TextStyle(
  color: Color(0xFF0969DA),
  fontWeight: FontWeight.w600,
);

List<InlineSpan> _inlineSpans(
  String text,
  TextStyle base,
  List<TapGestureRecognizer> recognizers,
) {
  final List<InlineSpan> spans = <InlineSpan>[];
  final RegExp re = RegExp(
    r'(\[[^\]]+\]\([^)]+\))|(\*\*[^*]+\*\*)|(`[^`]+`)|(https?://[^\s]+)|(\*[^*\n]+\*)',
  );

  void addLink(String label, String url) {
    final TapGestureRecognizer rec = TapGestureRecognizer()
      ..onTap = () => openExternal(url);
    recognizers.add(rec);
    spans.add(
      TextSpan(
        text: label,
        style: base.copyWith(
          color: _linkStyle.color,
          fontWeight: _linkStyle.fontWeight,
        ),
        recognizer: rec,
      ),
    );
  }

  int cursor = 0;
  for (final RegExpMatch m in re.allMatches(text)) {
    if (m.start > cursor) {
      spans.add(TextSpan(text: text.substring(cursor, m.start)));
    }
    final String token = m.group(0) ?? '';
    if (m.group(1) != null) {
      final RegExpMatch? link = RegExp(r'^\[([^\]]+)\]\(([^)]+)\)$')
          .firstMatch(token);
      if (link != null) {
        addLink(link.group(1) ?? '', link.group(2) ?? '');
      } else {
        spans.add(TextSpan(text: token));
      }
    } else if (m.group(2) != null) {
      spans.add(
        TextSpan(
          text: token.substring(2, token.length - 2),
          style: base.copyWith(
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
      );
    } else if (m.group(3) != null) {
      spans.add(
        TextSpan(
          text: token.substring(1, token.length - 1),
          style: base.copyWith(
            fontFamily: 'monospace',
            fontSize: (base.fontSize ?? 12) - 0.8,
            backgroundColor: const Color(0xFFE8ECEF),
          ),
        ),
      );
    } else if (m.group(4) != null) {
      String url = token;
      String tail = '';
      final RegExp punctuation = RegExp(r'[),.;:!?，。；：！？）》】]+$');
      final Match? pm = punctuation.firstMatch(url);
      if (pm != null) {
        tail = url.substring(pm.start);
        url = url.substring(0, pm.start);
      }
      if (url.isNotEmpty) addLink(url, url);
      if (tail.isNotEmpty) spans.add(TextSpan(text: tail));
    } else if (m.group(5) != null) {
      spans.add(
        TextSpan(
          text: token.substring(1, token.length - 1),
          style: base.copyWith(fontStyle: FontStyle.italic),
        ),
      );
    }
    cursor = m.end;
  }
  if (cursor < text.length) {
    spans.add(TextSpan(text: text.substring(cursor)));
  }
  return spans;
}
