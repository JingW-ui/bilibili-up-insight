import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../benchmark/presentation/widgets/bench_widgets.dart';
import '../../application/local_asr_task_manager.dart';
import '../../domain/local_asr_progress.dart';

/// 字幕尚未生成时的占位区：加载字幕、生成失败重试、以及本地转写进度。
class SubtitlePendingView extends StatelessWidget {
  const SubtitlePendingView({
    super.key,
    required this.loadingDoc,
    required this.error,
    required this.onRetry,
    required this.activeAsr,
    required this.bvid,
    required this.autoAsrPending,
  });

  final bool loadingDoc;
  final String error;
  final VoidCallback onRetry;
  final LocalAsrTaskSnapshot? activeAsr;
  final String bvid;
  final bool autoAsrPending;

  @override
  Widget build(BuildContext context) {
    if (loadingDoc) {
      return const SubtitleLoadingCenter(label: '正在加载字幕…');
    }
    if (error.isNotEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        children: <Widget>[
          NoticePanel(
            key: const ValueKey<String>('subtitle-generate-error'),
            icon: Icons.subtitles_rounded,
            text: '字幕生成失败：$error',
            actionLabel: '重试',
            onAction: onRetry,
            isError: true,
          ),
        ],
      );
    }
    final bool mine = activeAsr != null && activeAsr!.bvid == bvid;
    final LocalAsrProgress? p = mine ? activeAsr!.progress : null;
    final String stage = p == null && !autoAsrPending
        ? '正在准备字幕'
        : pendingStageLabel(p);
    final String detail = (p?.detail ?? '').trim();
    final double? fraction = p?.fraction;
    final int? pct = fraction == null
        ? null
        : (fraction * 100).round().clamp(0, 100);
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 20, 32, 40),
        child: Column(
          key: const ValueKey<String>('subtitle-generating'),
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (fraction == null)
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              )
            else
              SizedBox(
                width: 180,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(100),
                  child: LinearProgressIndicator(
                    value: fraction.clamp(0.0, 1.0),
                    minHeight: 5,
                    color: AppColors.pink,
                    backgroundColor: AppColors.borderSoft,
                  ),
                ),
              ),
            const SizedBox(height: 14),
            Text(
              pct == null ? stage : '$stage $pct%',
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
            if (detail.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                detail,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.muted,
                  height: 1.45,
                ),
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              '正在生成字幕，可离开页面或切到后台，完成后会自动显示',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10.5,
                color: AppColors.tertiary,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String pendingStageLabel(LocalAsrProgress? p) {
  switch (p?.stage) {
    case LocalAsrStage.downloadingModel:
      if ((p?.detail ?? '').contains('校验')) return '正在校验字幕模型';
      return '正在准备字幕模型';
    case LocalAsrStage.preparingAudio:
      return '正在准备音频';
    case LocalAsrStage.decoding:
      return '正在解码音频';
    case LocalAsrStage.recognizing:
      return '正在生成字幕';
    case null:
      return '正在生成字幕…';
  }
}

/// 居中的「正在加载字幕…」指示器。
class SubtitleLoadingCenter extends StatelessWidget {
  const SubtitleLoadingCenter({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
          const SizedBox(height: 10),
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}
