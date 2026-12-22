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
    final int maxWord = words.isEmpty ? 0 : words.first.count;
    final List<SubtitleWordFreq> top = words.take(10).toList();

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
        const SizedBox(height: 10),
        InfoPanel(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Icon(
                    Icons.download_rounded,
                    size: 15,
                    color: AppColors.muted,
                  ),
                  const SizedBox(width: 5),
                  const Text(
                    '下载弹幕',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.muted,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    _saving
                        ? '保存中…'
                        : '${fmtExact(data.entries.length)} 条',
                    style: const TextStyle(
                      fontSize: 10,
                      color: AppColors.tertiary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _DanmakuExportButton(
                      icon: Icons.code_rounded,
                      label: 'XML',
                      onTap: _saving ? null : () => _download('xml'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _DanmakuExportButton(
                      icon: Icons.data_object_rounded,
                      label: 'JSON',
                      onTap: _saving ? null : () => _download('json'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _DanmakuExportButton(
                      icon: Icons.description_outlined,
                      label: 'TXT',
                      onTap: _saving ? null : () => _download('txt'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _DanmakuExportButton(
                      icon: Icons.subtitles_outlined,
                      label: 'ASS',
                      onTap: _saving ? null : () => _download('ass'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        InfoPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                '弹幕概览',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 12),
              KpiGrid(
                tiles: <KpiTile>[
                  KpiTile(
                    label: '已分析弹幕',
                    value: fmtExact(metrics.count),
                    unit: '条',
                    sub: data.totalDanmaku > 0
                        ? '视频共 ${fmtCount(data.totalDanmaku)} 条'
                        : '共 ${data.segmentsFetched} 个分段',
                  ),
                  KpiTile(
                    label: '弹幕密度',
                    value: metrics.perMinute.toStringAsFixed(1),
                    unit: '条/分钟',
                    sub:
                        '平均每秒 ${(metrics.perMinute / 60).toStringAsFixed(1)} 条',
                  ),
                  KpiTile(
                    label: '峰值弹幕',
                    value: fmtCount(metrics.peakCount),
                    unit: '条',
                    sub:
                        '${fmtSec(metrics.peakStartSec)}–${fmtSec(metrics.peakEndSec)}',
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        InfoPanel(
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
                '按视频时长等分 8 段，左侧为该段起点',
                style: TextStyle(fontSize: 10.5, color: AppColors.tertiary),
              ),
              const SizedBox(height: 7),
              for (int i = 0; i < metrics.buckets.length; i++)
                DistBarRow(
                  label: fmtSec(i * metrics.bucketSec),
                  fraction: maxBucket > 0 ? metrics.buckets[i] / maxBucket : 0,
                  value: '${fmtCount(metrics.buckets[i])} 条',
                ),
            ],
          ),
        ),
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
                const SizedBox(height: 4),
                const Text(
                  '基于已分析弹幕提取高频词 · 字号越大出现次数越多',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: AppColors.tertiary,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 6),
                WordCloudCanvas(words: words, height: 230),
              ],
            ),
          ),
          const SizedBox(height: 12),
          InfoPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '高频词 Top ${top.length}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '基于 ${fmtExact(metrics.count)} 条弹幕 · 取前 ${words.length} 个高频词',
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: AppColors.tertiary,
                  ),
                ),
                const SizedBox(height: 8),
                for (final SubtitleWordFreq w in top)
                  DistBarRow(
                    label: _wordLabel(w.word),
                    fraction: maxWord > 0 ? w.count / maxWord : 0,
                    value: '${fmtCount(w.count)} 次',
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        Text(
          '* 弹幕通过 B 站公开分段接口每段 6 分钟依次获取，最多分析前 24 段（约 2.4 万条）；单段失败会自动重试 3 次${data.truncated ? '，当前视频超出上限或部分分段未取到，已按已获取部分分析' : ''}；词频已过滤常见虚词与口头禅；下载导出基于当前已获取的弹幕。',
          style: const TextStyle(
            fontSize: 10,
            color: AppColors.tertiary,
            height: 1.5,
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

  String _wordLabel(String word) =>
      word.length > 6 ? '${word.substring(0, 6)}…' : word;
}

class _DanmakuExportButton extends StatelessWidget {
  const _DanmakuExportButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.42,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 34,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(icon, size: 14, color: AppColors.muted),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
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
                if (data.owner.isNotEmpty)
                  Text(
                    data.owner,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppColors.muted,
                    ),
                  ),
                const SizedBox(height: 5),
                Text(
                  '▶ ${fmtCount(data.play)} 播放 · ${fmtSec(data.duration)} · 弹幕 ${fmtCount(data.totalDanmaku)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10,
                    color: AppColors.tertiary,
                  ),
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
