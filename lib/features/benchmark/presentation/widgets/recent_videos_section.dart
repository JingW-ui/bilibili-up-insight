import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/links.dart';
import '../../../../core/widgets/video_card_actions.dart';
import '../../domain/cover_copy_text.dart';
import '../../domain/up_video.dart';
import '../../../../core/widgets/cached_image.dart';

/// 最近 10 条投稿的紧凑横向卡片条：封面/标题打开 B 站原视频，底部可直达字幕、弹幕分析，
/// 复制封面/标题与加入音乐收在「更多」菜单。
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
              '最近 ${recent.length} 条 · 可一键复制封面链接与标题',
              style: const TextStyle(fontSize: 11.5, color: AppColors.tertiary),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 164,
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

  Future<void> _copyText(
    BuildContext context,
    String raw,
    String message,
  ) async {
    final String text = raw.trim();
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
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
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(6, 18, 6, 5),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: <Color>[
                                  Color(0x00000000),
                                  Color(0xB3000000),
                                ],
                              ),
                            ),
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: Row(
                                    children: <Widget>[
                                      const Icon(
                                        Icons.play_arrow_rounded,
                                        size: 12,
                                        color: Colors.white,
                                      ),
                                      const SizedBox(width: 1),
                                      Text(
                                        video.play > 0
                                            ? fmtCount(video.play)
                                            : '—',
                                        maxLines: 1,
                                        style: const TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                          height: 1.1,
                                        ),
                                      ),
                                      const SizedBox(width: 7),
                                      const Icon(
                                        Icons.forum_outlined,
                                        size: 11,
                                        color: Colors.white,
                                      ),
                                      const SizedBox(width: 2),
                                      Flexible(
                                        child: Text(
                                          fmtCount(video.danmaku),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white,
                                            height: 1.1,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (video.length > 0) ...<Widget>[
                                  const SizedBox(width: 4),
                                  Text(
                                    fmtSec(video.length),
                                    maxLines: 1,
                                    style: const TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                      height: 1.1,
                                    ),
                                  ),
                                ],
                              ],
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
                const SizedBox(height: 2),
                Text(
                  fmtDate(video.created),
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.tertiary,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          VideoCardActions(
            compact: true,
            collapseSecondary: true,
            keepDanmaku: true,
            bvid: video.bvid,
            title: video.title,
            cover: video.pic,
            durationSec: video.length,
            extraMenuActions: <VideoCardMenuAction>[
              VideoCardMenuAction(
                label: '复制给 AI（标题 + 封面）',
                icon: Icons.auto_awesome_rounded,
                onTap: () => _copyText(
                  context,
                  buildCoverTitlePairsText(<({String title, String pic})>[
                    (title: video.title, pic: video.pic),
                  ], numbered: false),
                  '已复制标题与封面',
                ),
              ),
              VideoCardMenuAction(
                label: '复制封面链接',
                icon: Icons.image_outlined,
                onTap: () => _copyText(
                  context,
                  buildCoverLinksText(<String>[video.pic]),
                  '已复制封面链接',
                ),
              ),
              VideoCardMenuAction(
                label: '复制标题',
                icon: Icons.title_rounded,
                onTap: () => _copyText(
                  context,
                  buildTitlesText(<String>[video.title]),
                  '已复制标题',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
