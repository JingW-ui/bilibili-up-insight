import 'dart:math' as math;

import '../../benchmark/domain/subtitle_analysis.dart';

/// 本地 SenseVoice 字幕轨标识；与 B 站字幕轨分开缓存，不会覆盖官方字幕。
const String localAsrTrackLan = 'local-sensevoice';
const String localAsrTrackName = '本地语音识别';

/// 手机系统自带 ASR（实验轨）；同样以 `local-` 开头，复用本地字幕缓存与切轨逻辑。
const String systemAsrTrackLan = 'local-system-asr';
const String systemAsrTrackName = '系统语音识别（实验）';

class LocalAsrTimedSegment {
  const LocalAsrTimedSegment({
    required this.start,
    required this.end,
    required this.text,
    this.tokens = const <String>[],
    this.timestamps = const <double>[],
  });

  /// 段落在整段音频中的起止秒数。
  final double start;
  final double end;

  /// SenseVoice 返回的完整文本（作为无 token 时间戳时的兜底）。
  final String text;

  /// SenseVoice 返回的 token 及其在**当前段落内**的相对时间（秒）。
  final List<String> tokens;
  final List<double> timestamps;
}

const String _strongPunct = '。！？!?；;…';
const String _weakPunct = '，,、：:';
final RegExp _visibleChar = RegExp(r'[0-9A-Za-z\u3400-\u9fff]');

int _visibleLen(String text) => _visibleChar.allMatches(text).length;

String _normalizeText(String text) =>
    text.replaceAll('\u3000', ' ').replaceAll(RegExp(r'[ \t]+'), ' ').trim();

String _lastVisibleChar(String text) {
  final String t = text.trim();
  return t.isEmpty ? '' : t[t.length - 1];
}

/// 把 SenseVoice 的分段识别结果整理成不重叠的字幕条。
///
/// 优先使用 token 级时间戳，按句号 / 问号 / 感叹号断句，逗号在 16 字以上时断句，
/// 超长句在 30 字处强制切分；没有 token 时间戳时按文本长度在当前段落内等比分配。
List<SubtitleCue> buildLocalAsrCues(List<LocalAsrTimedSegment> segments) {
  final List<SubtitleCue> cues = <SubtitleCue>[];
  for (final LocalAsrTimedSegment seg in segments) {
    final double segStart = math.max(0.0, seg.start);
    final double segEnd = math.max(segStart, seg.end);
    cues.addAll(_buildSegmentCues(seg, segStart, segEnd));
  }
  if (cues.isEmpty) return cues;

  cues.sort((SubtitleCue a, SubtitleCue b) => a.from.compareTo(b.from));
  final List<SubtitleCue> out = <SubtitleCue>[];
  for (final SubtitleCue c in cues) {
    final String content = _normalizeText(c.content);
    if (content.isEmpty || _visibleLen(content) == 0) continue;
    double from = math.max(0.0, c.from);
    double to = math.max(from + 0.12, c.to);
    if (out.isNotEmpty && from < out.last.to) {
      // 段落边界偶尔会有几毫秒重叠，以前一条的结束时间之后为起点。
      from = out.last.to;
      if (to <= from + 0.08) to = from + 0.25;
    }
    out.add(SubtitleCue(from: from, to: to, content: content));
  }
  for (int i = 0; i < out.length - 1; i++) {
    final SubtitleCue cur = out[i];
    final SubtitleCue next = out[i + 1];
    if (cur.to > next.from) {
      final double clamped = math.max(cur.from + 0.08, next.from);
      out[i] = SubtitleCue(from: cur.from, to: clamped, content: cur.content);
    }
  }
  return out;
}

List<SubtitleCue> _buildSegmentCues(
  LocalAsrTimedSegment seg,
  double segStart,
  double segEnd,
) {
  final double dur = segEnd - segStart;
  final bool hasTokenTimes =
      seg.tokens.isNotEmpty && seg.tokens.length == seg.timestamps.length;
  if (!hasTokenTimes) {
    return _fallbackCues(seg.text, segStart, segEnd);
  }

  final List<_TimedToken> units = <_TimedToken>[];
  double lastTime = 0;
  for (int i = 0; i < seg.tokens.length; i++) {
    final String raw = seg.tokens[i].replaceAll('▁', ' ');
    final String token = raw.trim();
    if (token.isEmpty || token.startsWith('<|')) continue;
    double t = seg.timestamps[i];
    if (!t.isFinite) t = lastTime;
    t = t.clamp(0.0, dur > 0 ? dur : double.infinity).toDouble();
    if (t < lastTime) t = lastTime;
    lastTime = t;
    units.add(_TimedToken(token: raw, seconds: t));
  }
  if (units.isEmpty) return const <SubtitleCue>[];

  final List<SubtitleCue> out = <SubtitleCue>[];
  List<_TimedToken> cur = <_TimedToken>[];
  String curText() =>
      _normalizeText(cur.map((_TimedToken e) => e.token).join());

  void emit(int nextIndex) {
    if (cur.isEmpty) return;
    final String content = curText();
    if (content.isEmpty || _visibleLen(content) == 0) {
      cur = <_TimedToken>[];
      return;
    }
    final double start = segStart + cur.first.seconds;
    final double lastRel = cur.last.seconds;
    final int chars = _visibleLen(content);
    final double estimatedEnd =
        segStart + lastRel + (chars * 0.28).clamp(0.45, 2.8);
    double end;
    if (nextIndex < units.length) {
      end = math.min(segStart + units[nextIndex].seconds, estimatedEnd);
    } else {
      end = estimatedEnd;
    }
    final double limit = math.max(segEnd, start + 0.25);
    end = math.min(end, limit);
    if (end <= start + 0.08) end = math.min(limit, start + 0.3);
    out.add(SubtitleCue(from: start, to: end, content: content));
    cur = <_TimedToken>[];
  }

  for (int i = 0; i < units.length; i++) {
    final _TimedToken u = units[i];
    if (cur.isNotEmpty) {
      final double gap = u.seconds - cur.last.seconds;
      final double span = u.seconds - cur.first.seconds;
      final String uTail = _lastVisibleChar(u.token);
      final bool uIsPunct =
          _strongPunct.contains(uTail) || _weakPunct.contains(uTail);
      // 标点即使时间戳离前一个字较远，也归到前一句，不能把句号切丢。
      if (!uIsPunct && (gap > 1.6 || span > 12.0)) emit(i);
    }
    cur.add(u);
    final String text = curText();
    final int chars = _visibleLen(text);
    final String tail = _lastVisibleChar(u.token);
    if (_strongPunct.contains(tail) ||
        (_weakPunct.contains(tail) && chars >= 16) ||
        chars >= 30) {
      emit(i + 1);
    }
  }
  emit(units.length);
  return out;
}

class _TimedToken {
  const _TimedToken({required this.token, required this.seconds});
  final String token;
  final double seconds;
}

List<SubtitleCue> _fallbackCues(String text, double segStart, double segEnd) {
  final String normalized = _normalizeText(
    text.replaceAll(RegExp(r'<\|[^|]*\|>'), '').replaceAll(RegExp(r'\s+'), ' '),
  );
  if (normalized.isEmpty) return const <SubtitleCue>[];
  final double dur = math.max(0.2, segEnd - segStart);
  final List<String> parts = <String>[];
  final StringBuffer buf = StringBuffer();
  int bufVisible = 0;
  for (int i = 0; i < normalized.length; i++) {
    final String ch = normalized[i];
    buf.write(ch);
    if (_visibleChar.hasMatch(ch)) bufVisible++;
    final bool hitStrong = _strongPunct.contains(ch);
    final bool hitWeak = _weakPunct.contains(ch) && bufVisible >= 16;
    final bool hitCap = bufVisible >= 30;
    if (hitStrong || hitWeak || hitCap) {
      final String part = buf.toString().trim();
      if (part.isNotEmpty) parts.add(part);
      buf.clear();
      bufVisible = 0;
    }
  }
  final String tail = buf.toString().trim();
  if (tail.isNotEmpty) parts.add(tail);
  if (parts.isEmpty) return const <SubtitleCue>[];
  final int totalChars = parts.fold<int>(
    0,
    (int sum, String p) => sum + math.max(1, _visibleLen(p)),
  );
  final List<SubtitleCue> cues = <SubtitleCue>[];
  double cursor = 0;
  for (int i = 0; i < parts.length; i++) {
    final double weight = math.max(1, _visibleLen(parts[i])) / totalChars;
    final double from = segStart + dur * cursor;
    cursor += weight;
    double to = i == parts.length - 1 ? segEnd : segStart + dur * cursor;
    if (to <= from + 0.08) to = math.min(segEnd, from + 0.25);
    cues.add(SubtitleCue(from: from, to: to, content: parts[i]));
  }
  return cues;
}
