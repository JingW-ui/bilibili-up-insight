import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/links.dart';
import '../../domain/up_video.dart';
import '../../../../core/widgets/cached_image.dart';

/// 最近 10 条投稿的紧凑横向卡片条：封面/标题打开 B 站原视频，底部「字幕 ›」直达 App 内字幕页。
class RecentVideosSection extends StatelessWidget {
  const RecentVideosSection({super.key, required this.videos});

  final List<UpVideo> videos;

  @override
  Widget build(BuildContext context) {
    final List<UpVideo> recent = videos.take(10).toList();
    if (recent.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Text(
              '最近投稿',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '最近 ${recent.length} 条 · 可单条提取字幕',
              style: const TextStyle(fontSize: 11.5, color: AppColors.tertiary),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 150,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.zero,
            itemCount: recent.length,
            separatorBuilder: (BuildContext context, int index) =>
                const SizedBox(width: 10),
            itemBuilder: (BuildContext context, int index) {
              return _RecentVideoCard(video: recent[index]);
            },
          ),
        ),
      ],
    );
  }
}

class _RecentVideoCard extends StatelessWidget {
  const _RecentVideoCard({required this.video});

  final UpVideo video;

  void _openVideo() {
    if (video.bvid.isEmpty) return;
    openBilibiliVideo(video.bvid);
  }

  void _openSubtitle(BuildContext context) {
    if (video.bvid.isEmpty) return;
    context.push(
      Uri(
        path: '/subtitle/${video.bvid}',
        queryParameters: <String, String>{
          if (video.title.isNotEmpty) 'title': video.title,
        },
      ).toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 156,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _openVideo,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        const ColoredBox(color: Color(0xFFE7ECF0)),
                        if (video.pic.isNotEmpty)
                          CachedImage(
                            video.pic,
                            fit: BoxFit.cover,
                            cacheWidth: 360,
                            errorBuilder:
                                (
                                  BuildContext context,
                                  Object error,
                                  StackTrace? stack,
                                ) => const Icon(
                                  Icons.ondemand_video_rounded,
                                  size: 26,
                                  color: AppColors.tertiary,
                                ),
                          )
                        else
                          const Icon(
                            Icons.ondemand_video_rounded,
                            size: 26,
                            color: AppColors.tertiary,
                          ),
                        if (video.length > 0)
                          Positioned(
                            right: 5,
                            bottom: 5,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0x99000000),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                fmtDuration(video.length),
                                style: const TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                  height: 1.15,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 32,
                  child: Text(
                    video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 3),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _openSubtitle(context),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.subtitles_rounded,
                    size: 13,
                    color: AppColors.tertiary,
                  ),
                  SizedBox(width: 3),
                  Text(
                    '字幕 ›',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
