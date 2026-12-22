import '../../benchmark/domain/subtitle_analysis.dart' show SubtitleCue;

class SubtitleScript {
  const SubtitleScript({
    required this.paragraphs,
    required this.text,
    required this.originalCueCount,
    required this.removedFillerCount,
  });

  final List<String> paragraphs;
  final String text;
  final int originalCueCount;
  final int removedFillerCount;

  bool get isEmpty => paragraphs.isEmpty;
  int get charCount => text.replaceAll('\n', '').length;
}

/// 把零散的字幕短句整理成可读文稿：
/// 去掉独立语气词、合并重复行、按停顿补标点，并按长度/停顿自动分段。
SubtitleScript buildSubtitleScript(List<SubtitleCue> cues) {
  final List<_ScriptCue> items = <_ScriptCue>[];
  int removed = 0;
  for (final SubtitleCue cue in cues) {
    final String text = _normalizeCue(cue.content);
    if (text.isEmpty) continue;
    if (_fillerRe.hasMatch(text)) {
      removed++;
      continue;
    }
    if (items.isNotEmpty && items.last.text == text) {
      if (cue.to > items.last.to) items.last.to = cue.to;
      continue;
    }
    items.add(_ScriptCue(text: text, from: cue.from, to: cue.to));
  }
  if (items.isEmpty) {
    return SubtitleScript(
      paragraphs: const <String>[],
      text: '',
      originalCueCount: cues.length,
      removedFillerCount: removed,
    );
  }

  final List<String> paragraphs = <String>[];
  final StringBuffer buffer = StringBuffer();
  int sentenceCount = 0;
  int phraseChars = 0;

  void flushParagraph() {
    String paragraph = buffer.toString().trim();
    buffer.clear();
    sentenceCount = 0;
    phraseChars = 0;
    if (paragraph.isEmpty) return;
    paragraph = paragraph.replaceAll(RegExp(r'[，,、；;：:]+$'), '。');
    if (!_endsSentence(paragraph)) paragraph = '$paragraph。';
    paragraphs.add(paragraph);
  }

  for (int i = 0; i < items.length; i++) {
    final _ScriptCue current = items[i];
    final _ScriptCue? next = i + 1 < items.length ? items[i + 1] : null;
    buffer.write(current.text);
    phraseChars += current.text.length;

    if (_endsSentence(current.text)) {
      sentenceCount++;
      phraseChars = 0;
    } else if (_endsPunctuation(current.text)) {
      phraseChars = 0;
    } else if (next != null) {
      final double gap = (next.from - current.to).clamp(0.0, 30.0);
      if (_startsWithDiscourse(next.text) || gap >= 1.25) {
        buffer.write('。');
        sentenceCount++;
        phraseChars = 0;
      } else if (gap >= 0.5 || phraseChars >= 26) {
        buffer.write('，');
        phraseChars = 0;
      }
    }

    if (next == null) {
      flushParagraph();
      continue;
    }
    final double gap = (next.from - current.to).clamp(0.0, 30.0);
    final String pending = buffer.toString().trimRight();
    final bool sentenceEnded = _endsSentence(pending);
    final bool shouldBreak =
        gap >= 2.4 ||
        pending.length >= 210 ||
        (sentenceEnded &&
            (pending.length >= 150 ||
                (sentenceCount >= 4 && pending.length >= 95)));
    if (shouldBreak) flushParagraph();
  }

  final String text = paragraphs.join('\n\n');
  return SubtitleScript(
    paragraphs: paragraphs,
    text: text,
    originalCueCount: cues.length,
    removedFillerCount: removed,
  );
}

final RegExp _fillerRe = RegExp(
  r'^(?:嗯+|啊+|呃+|额+|哦+|哎+|诶+|唉+)[\s，,。.!！?？…、~～]*$',
);

final RegExp _discourseStartRe = RegExp(
  r'^(?:但是|不过|所以|因此|总之|首先|其次|最后|另外|接下来|其实|说白了|换句话说|而且|并且|因为|如果|只要|可是|然而)',
);

bool _startsWithDiscourse(String text) => _discourseStartRe.hasMatch(text);

String _normalizeCue(String raw) {
  return raw
      .replaceAll('\u00A0', ' ')
      .replaceAll(RegExp(r'[ \t\u3000]+'), ' ')
      .replaceAll(RegExp(r'\s*\n\s*'), ' ')
      .trim();
}

bool _endsSentence(String text) {
  final String trimmed = text.trimRight();
  return trimmed.isNotEmpty && RegExp(r'[。！？!?…]$').hasMatch(trimmed);
}

bool _endsPunctuation(String text) {
  final String trimmed = text.trimRight();
  return trimmed.isNotEmpty && RegExp(r'[。！？!?…，,、；;：:]$').hasMatch(trimmed);
}

class _ScriptCue {
  _ScriptCue({required this.text, required this.from, required this.to});

  final String text;
  final double from;
  double to;
}
