import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../domain/subtitle_word_cloud.dart';

/// 词云画布：按词频映射字号，从中心向外螺旋排布，尽量不重叠。
class WordCloudCanvas extends StatelessWidget {
  const WordCloudCanvas({super.key, required this.words, this.height = 230});

  final List<SubtitleWordFreq> words;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: height,
      child: CustomPaint(painter: _WordCloudPainter(words)),
    );
  }
}

class _PlacedWord {
  const _PlacedWord({required this.painter, required this.rect});

  final TextPainter painter;
  final Rect rect;
}

class _WordCloudPainter extends CustomPainter {
  _WordCloudPainter(this.words);

  final List<SubtitleWordFreq> words;

  static const List<Color> _palette = <Color>[
    AppColors.pinkDark,
    AppColors.ink,
    Color(0xFF30363D),
    Color(0xFF57606A),
    Color(0xFFC94B73),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (words.isEmpty || size.width <= 0 || size.height <= 0) return;
    final int maxCount = words.first.count;
    final int minCount = words.last.count;
    final int countLimit = math.min(words.length, 32);
    final Offset center = Offset(size.width / 2, size.height / 2);
    final List<_PlacedWord> placed = <_PlacedWord>[];

    for (int i = 0; i < countLimit; i++) {
      final SubtitleWordFreq item = words[i];
      final double t = maxCount == minCount
          ? 1.0
          : (item.count - minCount) / (maxCount - minCount);
      final double fontSize = 11.5 + 20.0 * math.pow(t.clamp(0.0, 1.0), 0.72);
      final Color color = i < 2
          ? _palette[0]
          : (i < 6 ? _palette[1] : _palette[2 + (i % 3)]);
      final FontWeight weight = i < 2
          ? FontWeight.w900
          : (i < 8 ? FontWeight.w800 : FontWeight.w700);

      TextPainter makePainter([double scale = 1.0]) {
        final TextPainter tp = TextPainter(
          text: TextSpan(
            text: item.word,
            style: TextStyle(
              fontSize: fontSize * scale,
              fontWeight: weight,
              color: color,
              height: 1.0,
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        return tp;
      }

      TextPainter tp = makePainter();
      double scale = 1.0;
      while (tp.width > size.width - 12 && scale > 0.55) {
        scale -= 0.08;
        tp = makePainter(scale);
      }
      final double w = tp.width;
      final double h = tp.height;
      if (w > size.width - 4 || h > size.height - 4) continue;

      bool done = false;
      for (int attempt = 0; attempt < 2600; attempt++) {
        final double angle = attempt * 0.27 + i * 1.17;
        final double radius = 2.5 * math.sqrt(attempt);
        final double x = center.dx + math.cos(angle) * radius * 1.32;
        final double y = center.dy + math.sin(angle) * radius * 0.88;
        final Rect rect = Rect.fromCenter(
          center: Offset(x, y),
          width: w,
          height: h,
        );
        if (rect.left < 2 ||
            rect.top < 2 ||
            rect.right > size.width - 2 ||
            rect.bottom > size.height - 2) {
          continue;
        }
        bool overlaps = false;
        for (final _PlacedWord p in placed) {
          if (p.rect.inflate(4).overlaps(rect)) {
            overlaps = true;
            break;
          }
        }
        if (overlaps) continue;
        placed.add(_PlacedWord(painter: tp, rect: rect));
        tp.paint(canvas, Offset(rect.left, rect.top));
        done = true;
        break;
      }
      if (done) continue;
    }
  }

  @override
  bool shouldRepaint(covariant _WordCloudPainter oldDelegate) {
    if (oldDelegate.words.length != words.length) return true;
    for (int i = 0; i < words.length; i++) {
      if (oldDelegate.words[i].word != words[i].word ||
          oldDelegate.words[i].count != words[i].count) {
        return true;
      }
    }
    return false;
  }
}
