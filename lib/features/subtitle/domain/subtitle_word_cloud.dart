import 'dart:math' as math;

import '../../benchmark/domain/subtitle_analysis.dart';

class SubtitleWordFreq {
  const SubtitleWordFreq({required this.word, required this.count});

  final String word;
  final int count;
}

/// 中文常见虚词 / 口头禅里的单字：候选词只要包含这些字就丢弃。
const Set<String> _singleStopChars = <String>{
  '的',
  '了',
  '是',
  '我',
  '你',
  '他',
  '她',
  '它',
  '们',
  '这',
  '那',
  '就',
  '都',
  '也',
  '和',
  '与',
  '及',
  '或',
  '在',
  '呢',
  '吗',
  '啊',
  '吧',
  '呀',
  '嘛',
  '哦',
  '哈',
  '把',
  '被',
  '给',
  '而',
  '并',
  '以',
  '里',
  '于',
  '么',
  '咱',
  '俺',
  '您',
  '万',
  '亿',
};

/// 常见多字虚词、代词与口头禅；候选词与其有任何包含关系都会被过滤。
const List<String> _multiStopWords = <String>[
  '为什么',
  '怎么样',
  '怎么办',
  '什么',
  '怎么',
  '这个',
  '那个',
  '这些',
  '那些',
  '这样',
  '那样',
  '这种',
  '那种',
  '这里',
  '那里',
  '我们',
  '你们',
  '他们',
  '她们',
  '它们',
  '咱们',
  '大家',
  '自己',
  '别人',
  '就是',
  '不是',
  '可以',
  '可能',
  '应该',
  '没有',
  '还是',
  '但是',
  '因为',
  '所以',
  '如果',
  '然后',
  '其实',
  '现在',
  '今天',
  '明天',
  '昨天',
  '时候',
  '一个',
  '一下',
  '一点',
  '一些',
  '一样',
  '一起',
  '一直',
  '一定',
  '已经',
  '曾经',
  '非常',
  '特别',
  '真的',
  '觉得',
  '知道',
  '看到',
  '听到',
  '起来',
  '出来',
  '过来',
  '进去',
  '上来',
  '下去',
  '东西',
  '事情',
  '问题',
  '方面',
  '地方',
  '部分',
  '的话',
  '来说',
  '来看',
  '比如',
  '例如',
  '而且',
  '或者',
  '以及',
  '只要',
  '只有',
  '只是',
  '不过',
  '虽然',
  '当然',
  '于是',
  '因此',
  '所谓',
  '关于',
  '对于',
  '通过',
  '进行',
  '使用',
  '需要',
  '能够',
  '不能',
  '不要',
  '不会',
  '不用',
  '好多',
  '很多',
  '所有',
  '每个',
  '每天',
  '每年',
  '第一',
  '第二',
  '第三',
  '了吗',
  '一会儿',
  '一下子',
  '之后',
  '之前',
  '以后',
  '以前',
  '的时候',
  '有没有',
  '是不是',
  '能不能',
  '会不会',
  '要不要',
  '对不对',
  '好不好',
  '对吧',
  '比如说',
  '并不',
  '而是',
  '这片',
  '那片',
  '一片',
  '总之',
  '另外',
  '同时',
  '首先',
  '其次',
  '最后',
];

const Set<String> _englishStopWords = <String>{
  'the',
  'and',
  'you',
  'to',
  'of',
  'in',
  'is',
  'it',
  'that',
  'for',
  'on',
  'with',
  'this',
  'we',
  'are',
  'be',
  'as',
  'at',
  'or',
  'by',
  'from',
  'but',
  'not',
  'have',
  'has',
  'was',
  'were',
  'an',
  'if',
  'so',
  'do',
  'does',
  'did',
  'can',
  'will',
  'just',
  'my',
  'me',
  'he',
  'she',
  'they',
  'them',
  'their',
  'our',
  'your',
  'i',
  'a',
  'am',
  'been',
  'being',
  'there',
  'here',
  'what',
  'when',
  'where',
  'who',
  'how',
  'why',
  'all',
  'any',
  'some',
  'one',
  'two',
  'about',
  'into',
  'over',
};

bool _hasStopWord(String s) {
  for (int i = 0; i < s.length; i++) {
    if (_singleStopChars.contains(s[i])) return true;
  }
  for (final String stop in _multiStopWords) {
    if (s.contains(stop)) return true;
  }
  return false;
}

/// 从整条字幕轨提取高频词：中文按 2–4 字连续片段统计并过滤虚词，
/// 英文 / 缩写单独成词；较长的同频短语会覆盖其子串，避免词云里重复堆叠。
List<SubtitleWordFreq> extractSubtitleWordFrequencies(
  List<SubtitleCue> cues, {
  int limit = 28,
}) => extractTextWordFrequencies(
  cues.map((SubtitleCue c) => c.content),
  limit: limit,
);

/// 对任意多行文本（字幕、弹幕等）提取高频词。
List<SubtitleWordFreq> extractTextWordFrequencies(
  Iterable<String> texts, {
  int limit = 28,
}) {
  final List<String> lines = texts.toList(growable: false);
  if (limit <= 0 || lines.isEmpty) return const <SubtitleWordFreq>[];
  final Map<String, int> counts = <String, int>{};
  final Map<String, String> display = <String, String>{};
  final Map<String, Set<String>> leftContexts = <String, Set<String>>{};
  final Map<String, Set<String>> rightContexts = <String, Set<String>>{};

  void add(String key, String word, {String? left, String? right}) {
    counts[key] = (counts[key] ?? 0) + 1;
    display.putIfAbsent(key, () => word);
    if (left != null && right != null) {
      leftContexts.putIfAbsent(key, () => <String>{}).add(left);
      rightContexts.putIfAbsent(key, () => <String>{}).add(right);
    }
  }

  final RegExp hanRe = RegExp(r'[\u4e00-\u9fff]+');
  final RegExp latinRe = RegExp(r'[A-Za-z0-9][A-Za-z0-9+#&._-]*');

  for (final String raw in lines) {
    final String text = raw.trim();
    if (text.isEmpty) continue;

    for (final RegExpMatch m in hanRe.allMatches(text)) {
      final String chunk = m.group(0) ?? '';
      if (chunk.length < 2) continue;
      for (int len = 2; len <= math.min(4, chunk.length); len++) {
        for (int i = 0; i + len <= chunk.length; i++) {
          final String cand = chunk.substring(i, i + len);
          if (_hasStopWord(cand)) continue;
          if (cand.startsWith('片') &&
              !const <String>{'片段', '片头', '片尾', '片场', '片花'}.contains(cand)) {
            continue;
          }
          add(
            cand,
            cand,
            left: i == 0 ? '^' : chunk[i - 1],
            right: i + len == chunk.length ? r'$' : chunk[i + len],
          );
        }
      }
    }

    for (final RegExpMatch m in latinRe.allMatches(text)) {
      final String token = (m.group(0) ?? '').replaceAll(
        RegExp(r'[._-]+$'),
        '',
      );
      if (token.length < 2 || RegExp(r'^\d+$').hasMatch(token)) continue;
      final String lower = token.toLowerCase();
      if (_englishStopWords.contains(lower)) continue;
      add('en:$lower', token);
    }
  }

  if (counts.isEmpty) return const <SubtitleWordFreq>[];

  final bool hasRepeated = counts.values.any((int c) => c >= 2);
  final List<MapEntry<String, int>> pool = counts.entries.where((
    MapEntry<String, int> e,
  ) {
    if (hasRepeated && e.value < 2) return false;
    if (e.key.startsWith('en:')) return true;
    final Set<String>? left = leftContexts[e.key];
    final Set<String>? right = rightContexts[e.key];
    // 整行重复的短弹幕（如「泪目」「好喜欢」）本身就是独立词，直接保留。
    if (left != null &&
        right != null &&
        left.length == 1 &&
        right.length == 1 &&
        left.contains('^') &&
        right.contains(r'$')) {
      return true;
    }
    // 左右永远绑定同一邻字的片段，多半是从长句中截出的半截词。
    final int leftCount = left?.length ?? 0;
    final int rightCount = right?.length ?? 0;
    return leftCount + rightCount >= 3;
  }).toList();

  double scoreOf(MapEntry<String, int> e) {
    final int len = display[e.key]?.length ?? 2;
    return (e.value * math.pow(len, 0.9)).toDouble();
  }

  pool.sort((MapEntry<String, int> a, MapEntry<String, int> b) {
    final double sa = scoreOf(a);
    final double sb = scoreOf(b);
    if (sa != sb) return sb.compareTo(sa);
    if (a.value != b.value) return b.value.compareTo(a.value);
    final int la = display[a.key]?.length ?? 0;
    final int lb = display[b.key]?.length ?? 0;
    if (la != lb) return lb.compareTo(la);
    return a.key.compareTo(b.key);
  });

  final List<SubtitleWordFreq> out = <SubtitleWordFreq>[];
  for (final MapEntry<String, int> e in pool) {
    final String word = display[e.key] ?? e.key;
    final String lower = word.toLowerCase();
    // 同频或更高频的更长候选包含该词时，说明它只是长词被截断后的碎片。
    bool fragment = false;
    for (final MapEntry<String, int> other in pool) {
      if (other.key == e.key || other.value < e.value) continue;
      final String ow = display[other.key] ?? other.key;
      if (ow.length > word.length && ow.toLowerCase().contains(lower)) {
        fragment = true;
        break;
      }
    }
    if (fragment) continue;
    bool conflict = false;
    for (final SubtitleWordFreq picked in out) {
      final String pw = picked.word.toLowerCase();
      if (pw.contains(lower) || lower.contains(pw)) {
        conflict = true;
        break;
      }
    }
    if (conflict) continue;
    out.add(SubtitleWordFreq(word: word, count: e.value));
    if (out.length >= limit) break;
  }
  return out;
}
