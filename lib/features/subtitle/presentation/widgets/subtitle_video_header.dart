import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/cached_image.dart';
import '../../../../core/widgets/up_analysis_link.dart';
import '../../../benchmark/presentation/widgets/bench_widgets.dart';
import '../../domain/subtitle_document.dart';

/// 字幕页顶部信息卡：视频封面 / 标题 / UP 主、字幕轨选择、音频下载与播放入口。
class SubtitleHeaderCard extends StatelessWidget {
  const SubtitleHeaderCard({
    super.key,
    required this.source,
    required this.title,
    required this.trackName,
    required this.showTrackRow,
    required this.showTrackPicker,
    required this.docMeta,
    required this.audioCached,
    required this.audioBusy,
    required this.audioFraction,
    required this.onTapVideo,
    required this.onPickTrack,
    required this.onAudioTap,
  });

  final SubtitleSource source;
  final String title;
  final String trackName;
  final bool showTrackRow;
  final bool showTrackPicker;

  /// 形如 `12 条 · 00:12`；没有字幕文档时为 null。
  final String? docMeta;
  final bool audioCached;
  final bool audioBusy;
  final double? audioFraction;
  final VoidCallback onTapVideo;
  final VoidCallback? onPickTrack;
  final VoidCallback? onAudioTap;

  @override
  Widget build(BuildContext context) {
    return InfoPanel(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTapVideo,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SubtitleVideoCover(url: source.cover),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                          height: 1.35,
                        ),
                      ),
                      if (source.owner.isNotEmpty ||
                          source.ownerMid.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 3),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                source.owner,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: AppColors.muted,
                                ),
                              ),
                            ),
                            if (source.ownerMid.isNotEmpty) ...<Widget>[
                              const SizedBox(width: 4),
                              UpAnalysisLink(
                                mid: source.ownerMid,
                                name: source.owner,
                              ),
                            ],
                          ],
                        ),
                      ],
                      const SizedBox(height: 3),
                      Row(
                        children: <Widget>[
                          const Icon(
                            Icons.play_arrow_rounded,
                            size: 14,
                            color: AppColors.tertiary,
                          ),
                          Flexible(
                            child: Text(
                              '${source.play > 0 ? fmtCount(source.play) : '—'} 播放'
                              '${source.duration > 0 ? ' · ${fmtSec(source.duration)}' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.tertiary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (source.pubdate > 0) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(
                          '${fmtDate(source.pubdate)} 发布',
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: AppColors.tertiary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (showTrackRow) ...<Widget>[
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: GestureDetector(
                    onTap: showTrackPicker ? onPickTrack : null,
                    behavior: HitTestBehavior.opaque,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(
                          Icons.subtitles_rounded,
                          size: 15,
                          color: AppColors.muted,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            trackName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.muted,
                            ),
                          ),
                        ),
                        if (showTrackPicker) ...<Widget>[
                          const SizedBox(width: 2),
                          const Icon(
                            Icons.expand_more_rounded,
                            size: 16,
                            color: AppColors.tertiary,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (docMeta != null)
                  Text(
                    docMeta!,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppColors.tertiary,
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 9),
          Container(height: 1, color: AppColors.borderSoft),
          const SizedBox(height: 8),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: audioBusy ? null : onAudioTap,
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.graphic_eq_rounded,
                  size: 15,
                  color: AppColors.muted,
                ),
                const SizedBox(width: 5),
                Text(
                  audioCached && !audioBusy ? '已缓存 · 播放' : '下载音频',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.muted,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    audioBusy
                        ? '正在缓存音频，完成后可播放或导出'
                        : (audioCached
                              ? '应用内缓存 · 可重复播放或导出'
                              : 'm4a · 应用内播放，可导出'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppColors.tertiary,
                    ),
                  ),
                ),
                if (audioBusy)
                  Text(
                    audioFraction == null
                        ? '下载中…'
                        : '下载中 ${(audioFraction! * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.muted,
                    ),
                  )
                else if (audioCached)
                  const Icon(
                    Icons.play_arrow_rounded,
                    size: 18,
                    color: AppColors.pink,
                  )
                else
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: AppColors.tertiary,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SubtitleVideoCover extends StatelessWidget {
  const SubtitleVideoCover({super.key, required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 116,
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              const ColoredBox(color: Color(0xFFE7ECF0)),
              if (url.isNotEmpty)
                CachedImage(
                  url,
                  fit: BoxFit.cover,
                  cacheWidth: 348,
                  errorBuilder:
                      (BuildContext context, Object error, StackTrace? stack) =>
                          const Icon(
                            Icons.ondemand_video_rounded,
                            size: 24,
                            color: AppColors.tertiary,
                          ),
                )
              else
                const Icon(
                  Icons.ondemand_video_rounded,
                  size: 24,
                  color: AppColors.tertiary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
