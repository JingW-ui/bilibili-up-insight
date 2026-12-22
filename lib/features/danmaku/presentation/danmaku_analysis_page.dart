import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/relay_client.dart';
import '../../../core/platform/download_saver.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../benchmark/presentation/widgets/bench_widgets.dart';
import '../../subtitle/domain/subtitle_document.dart' show safeFilePart;
import '../../subtitle/domain/subtitle_word_cloud.dart';
import '../../subtitle/presentation/widgets/word_cloud_view.dart';
import '../data/danmaku_repository.dart';
import '../domain/danmaku_document.dart';
import '../../../core/widgets/cached_image.dart';
import '../../../core/widgets/up_analysis_link.dart';

class DanmakuAnalysisPage extends ConsumerStatefulWidget {
  const DanmakuAnalysisPage({
    super.key,
    required this.bvid,
    this.initialTitle = '',
  });

  final String bvid;
  final String initialTitle;

  @override
  ConsumerState<DanmakuAnalysisPage> createState() =>
      _DanmakuAnalysisPageState();
}

class _DanmakuAnalysisPageState extends ConsumerState<DanmakuAnalysisPage> {
  DanmakuVideoData? _data;
  bool _loading = true;
  String _error = '';
  int _progressDone = 0;
  int _progressTotal = 0;
  int _progressEntries = 0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool force = false}) async {
    if (widget.bvid.isEmpty) {
      setState(() {
        _loading = false;
        _error = '视频 BV 号为空';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = '';
      _progressDone = 0;
      _progressTotal = 0;
      _progressEntries = 0;
    });
    try {
      final DanmakuVideoData data = await ref
          .read(danmakuRepositoryProvider)
          .fetch(
            widget.bvid,
            force: force,
            onProgress: (int done, int total, int entries) {
              if (!mounted) return;
              setState(() {
                _progressDone = done;
                _progressTotal = total;
                _progressEntries = entries;
              });
            },
          );
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is RelayException ? e.message : '$e';
      });
    }
  }

  Future<void> _download(String format) async {
    final DanmakuVideoData? data = _data;
    if (data == null || _saving) return;
    setState(() => _saving = true);
    try {
      final String base = safeFilePart(
        data.title.trim().isEmpty ? widget.bvid : data.title.trim(),
      );
      final String fileName = '${base}_弹幕.$format';
      late final String content;
      late final String mimeType;
      switch (format) {
        case 'xml':
          content = buildDanmakuXml(data);
          mimeType = 'application/xml';
        case 'json':
          content = buildDanmakuJson(data);
          mimeType = 'application/json';
        case 'ass':
          content = buildDanmakuAss(data);
          mimeType = 'text/plain';
        default:
          content = buildDanmakuTxt(data);
          mimeType = 'text/plain';
      }
      final String path = await DownloadSaver.saveText(
        fileName: fileName,
        content: content,
        mimeType: mimeType,
      );
      if (mounted) _toast('已保存到 $path');
    } catch (e) {
      if (mounted) {
        final String message = e is MissingPluginException
            ? '当前设备不支持保存到下载目录'
            : '$e';
        _toast('保存失败：$message');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: const Text('弹幕分析'),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : () => _load(force: true),
            icon: const Icon(
              Icons.refresh_rounded,
              size: 22,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: <Widget>[
            if (_loading && _data != null) _buildRefreshStrip(),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _data == null) {
      return _buildLoadingPanel();
    }
    if (_error.isNotEmpty && _data == null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 40),
        children: <Widget>[
          NoticePanel(
            icon: Icons.error_outline_rounded,
            text: _error,
            actionLabel: '重试',
            onAction: _load,
            isError: true,
          ),
        ],
      );
    }
    final DanmakuVideoData? data = _data;
    if (data == null) return const SizedBox.shrink();

    final DanmakuMetrics metrics = DanmakuMetrics.analyze(
      data.entries,
      data.duration,
      bucketCount: 8,
    );
    final List<SubtitleWordFreq> words = extractTextWordFrequencies(
      data.entries.map((DanmakuEntry e) => e.content),
      limit: 32,
    );
    final int maxBucket = metrics.buckets.fold<int>(
      0,
      (int a, int b) => a > b ? a : b,
    );
    return ListView(
      key: const ValueKey<String>('danmaku-analysis'),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 40),
      children: <Widget>[
        _DanmakuVideoCard(
          data: data,
          fallbackTitle: widget.initialTitle.isNotEmpty
              ? widget.initialTitle
              : widget.bvid,
        ),
        const SizedBox(height: 12),
        InfoPanel(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Text(
                    '弹幕概览',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                  const Spacer(),
                  if (_saving)
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: Text(
                        '保存中…',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: AppColors.tertiary,
                        ),
                      ),
                    )
                  else ...<Widget>[
                    const Icon(
                      Icons.download_rounded,
                      size: 14,
                      color: AppColors.tertiary,
                    ),
                    const SizedBox(width: 1),
                    _DanmakuExportButton(
                      label: 'XML',
                      onTap: () => _download('xml'),
                    ),
                    _DanmakuExportButton(
                      label: 'JSON',
                      onTap: () => _download('json'),
                    ),
                    _DanmakuExportButton(
                      label: 'TXT',
                      onTap: () => _download('txt'),
                    ),
                    _DanmakuExportButton(
                      label: 'ASS',
                      onTap: () => _download('ass'),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 9),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: _CompactMetric(
                      label: '已分析弹幕',
                      value: fmtExact(metrics.count),
                      unit: '条',
                      sub: data.totalDanmaku > 0
                          ? '视频共 ${fmtCount(data.totalDanmaku)} 条'
                          : '共 ${data.segmentsFetched} 个分段',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _CompactMetric(
                      label: '弹幕密度',
                      value: metrics.perMinute.toStringAsFixed(1),
                      unit: '条/分钟',
                      sub:
                          '平均每秒 ${(metrics.perMinute / 60).toStringAsFixed(1)} 条',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _CompactMetric(
                      label: '峰值弹幕',
                      value: fmtCount(metrics.peakCount),
                      unit: '条',
                      sub:
                          '${fmtSec(metrics.peakStartSec)}–${fmtSec(metrics.peakEndSec)}',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (words.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          InfoPanel(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  '弹幕词云',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
                WordCloudCanvas(words: words, height: 230),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        InfoPanel(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                '弹幕时间分布',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                '按视频时长等分 8 段，展示各段弹幕量趋势',
                style: TextStyle(fontSize: 10.5, color: AppColors.tertiary),
              ),
              const SizedBox(height: 8),
              _DanmakuTrendChart(
                buckets: metrics.buckets,
                bucketSec: metrics.bucketSec,
                maxValue: maxBucket,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLoadingPanel() {
    final int total = _progressTotal;
    final int done = total > 0 && _progressDone > total ? total : _progressDone;
    final double? value = total > 0 && done > 0
        ? (done / total).clamp(0.0, 1.0).toDouble()
        : null;
    final String title = total > 0 ? '正在加载弹幕 $done / $total 段' : '正在获取视频信息…';
    final String sub = _progressEntries > 0
        ? '已获取 ${fmtExact(_progressEntries)} 条弹幕'
        : '弹幕分段加载中，请稍候';
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 96, 28, 40),
      child: Column(
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 4,
              backgroundColor: AppColors.borderSoft,
              valueColor: const AlwaysStoppedAnimation<Color>(AppColors.pink),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            sub,
            style: const TextStyle(fontSize: 10.5, color: AppColors.tertiary),
          ),
        ],
      ),
    );
  }

  Widget _buildRefreshStrip() {
    final int total = _progressTotal;
    final int done = total > 0 && _progressDone > total ? total : _progressDone;
    final double? value = total > 0 && done > 0
        ? (done / total).clamp(0.0, 1.0).toDouble()
        : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            total > 0 ? '正在刷新弹幕 $done / $total 段' : '正在刷新弹幕…',
            style: const TextStyle(fontSize: 10.5, color: AppColors.muted),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 3,
              backgroundColor: AppColors.borderSoft,
              valueColor: const AlwaysStoppedAnimation<Color>(AppColors.pink),
            ),
          ),
        ],
      ),
    );
  }
}

class _DanmakuExportButton extends StatelessWidget {
  const _DanmakuExportButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.42,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 7),
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: AppColors.muted,
                height: 1.0,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactMetric extends StatelessWidget {
  const _CompactMetric({
    required this.label,
    required this.value,
    required this.unit,
    required this.sub,
  });

  final String label;
  final String value;
  final String unit;
  final String sub;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: AppColors.tertiary,
            height: 1.15,
          ),
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Text(
                value,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                  height: 1.1,
                ),
              ),
              if (unit.isNotEmpty) ...<Widget>[
                const SizedBox(width: 2),
                Text(
                  unit,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 3),
        Text(
          sub,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 9.5,
            color: AppColors.tertiary,
            height: 1.15,
          ),
        ),
      ],
    );
  }
}

class _DanmakuTrendChart extends StatelessWidget {
  const _DanmakuTrendChart({
    required this.buckets,
    required this.bucketSec,
    required this.maxValue,
  });

  final List<int> buckets;
  final double bucketSec;
  final int maxValue;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 146,
      child: CustomPaint(
        painter: _DanmakuTrendPainter(
          buckets: buckets,
          bucketSec: bucketSec,
          maxValue: maxValue,
        ),
      ),
    );
  }
}

class _DanmakuTrendPainter extends CustomPainter {
  _DanmakuTrendPainter({
    required this.buckets,
    required this.bucketSec,
    required this.maxValue,
  });

  final List<int> buckets;
  final double bucketSec;
  final int maxValue;

  static const double _side = 10;
  static const double _top = 22;
  static const double _bottom = 24;

  @override
  void paint(Canvas canvas, Size size) {
    if (buckets.isEmpty ||
        size.width <= _side * 2 ||
        size.height <= _top + _bottom) {
      return;
    }
    final double plotBottom = size.height - _bottom;
    final double plotHeight = plotBottom - _top;
    final int peak = maxValue > 0 ? maxValue : 1;
    final int count = buckets.length;
    final double usableWidth = size.width - _side * 2;

    final List<Offset> points = List<Offset>.generate(count, (int i) {
      final double t = count == 1 ? 0.5 : i / (count - 1);
      final double x = _side + usableWidth * t;
      final double ratio = (buckets[i].clamp(0, peak)) / peak;
      return Offset(x, plotBottom - plotHeight * ratio);
    });

    final Paint gridPaint = Paint()
      ..color = AppColors.borderSoft
      ..strokeWidth = 1;
    for (final double y in <double>[
      plotBottom,
      plotBottom - plotHeight / 2,
      _top,
    ]) {
      canvas.drawLine(
        Offset(_side, y),
        Offset(size.width - _side, y),
        gridPaint,
      );
    }

    final Path line = Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 1; i < points.length; i++) {
      final Offset prev = points[i - 1];
      final Offset cur = points[i];
      final double dx = (cur.dx - prev.dx) / 2;
      line.cubicTo(prev.dx + dx, prev.dy, cur.dx - dx, cur.dy, cur.dx, cur.dy);
    }

    final Path fill = Path.from(line)
      ..lineTo(points.last.dx, plotBottom)
      ..lineTo(points.first.dx, plotBottom)
      ..close();
    final Paint fillPaint = Paint()
      ..shader =
          LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              AppColors.pink.withValues(alpha: 0.18),
              AppColors.pink.withValues(alpha: 0.01),
            ],
          ).createShader(
            Rect.fromLTRB(_side, _top, size.width - _side, plotBottom),
          );
    canvas.drawPath(fill, fillPaint);

    final Paint linePaint = Paint()
      ..color = AppColors.pink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(line, linePaint);

    final Paint dotFill = Paint()..color = Colors.white;
    final Paint dotStroke = Paint()
      ..color = AppColors.pink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (int i = 0; i < points.length; i++) {
      final Offset p = points[i];
      canvas.drawCircle(p, 3.8, dotFill);
      canvas.drawCircle(p, 3.8, dotStroke);
      _paintCenteredText(
        canvas,
        fmtCount(buckets[i]),
        p.dx,
        p.dy - 13,
        const TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w600,
          color: AppColors.tertiary,
          height: 1.0,
        ),
      );
      _paintCenteredText(
        canvas,
        fmtSec(i * bucketSec),
        p.dx,
        plotBottom + 13,
        const TextStyle(fontSize: 9.5, color: AppColors.tertiary, height: 1.0),
        minX: 0,
        maxX: size.width,
      );
    }
  }

  void _paintCenteredText(
    Canvas canvas,
    String text,
    double centerX,
    double centerY,
    TextStyle style, {
    double? minX,
    double? maxX,
  }) {
    final TextPainter painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    double left = centerX - painter.width / 2;
    if (minX != null && left < minX) left = minX;
    if (maxX != null && left + painter.width > maxX) {
      left = maxX - painter.width;
    }
    painter.paint(canvas, Offset(left, centerY - painter.height / 2));
  }

  @override
  bool shouldRepaint(covariant _DanmakuTrendPainter oldDelegate) {
    return oldDelegate.buckets != buckets ||
        oldDelegate.bucketSec != bucketSec ||
        oldDelegate.maxValue != maxValue;
  }
}

class _DanmakuVideoCard extends StatelessWidget {
  const _DanmakuVideoCard({required this.data, required this.fallbackTitle});

  final DanmakuVideoData data;
  final String fallbackTitle;

  @override
  Widget build(BuildContext context) {
    final String title = data.title.isNotEmpty ? data.title : fallbackTitle;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _Cover(url: data.cover),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 4),
                if (data.owner.isNotEmpty || data.ownerMid.isNotEmpty)
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          data.owner,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: AppColors.muted,
                          ),
                        ),
                      ),
                      if (data.ownerMid.isNotEmpty) ...<Widget>[
                        const SizedBox(width: 4),
                        UpAnalysisLink(mid: data.ownerMid, name: data.owner),
                      ],
                    ],
                  ),
                const SizedBox(height: 5),
                Row(
                  children: <Widget>[
                    const Icon(
                      Icons.play_arrow_rounded,
                      size: 13,
                      color: AppColors.tertiary,
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      child: Text(
                        '${fmtCount(data.play)} 播放 · ${fmtSec(data.duration)} · 弹幕 ${fmtCount(data.totalDanmaku)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10,
                          color: AppColors.tertiary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: SizedBox(
        width: 112,
        height: 63,
        child: ColoredBox(
          color: const Color(0xFFE7ECF0),
          child: url.isEmpty
              ? const Icon(
                  Icons.ondemand_video_rounded,
                  size: 24,
                  color: AppColors.tertiary,
                )
              : CachedImage(
                  url,
                  fit: BoxFit.cover,
                  cacheWidth: 320,
                  errorBuilder:
                      (BuildContext context, Object error, StackTrace? stack) =>
                          const Icon(
                            Icons.ondemand_video_rounded,
                            size: 24,
                            color: AppColors.tertiary,
                          ),
                ),
        ),
      ),
    );
  }
}
