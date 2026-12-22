import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/cached_image.dart';
import '../../../subtitle/presentation/audio_player_page.dart';
import '../../application/music_player_controller.dart';
import '../../domain/music_track.dart';

/// 主界面底部的迷你播放条：播放不随页面退出而停止。
class MiniPlayerBar extends ConsumerWidget {
  const MiniPlayerBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final MusicPlayerState player = ref.watch(musicPlayerProvider);
    final MusicTrack? track = player.current;
    if (track == null) return const SizedBox.shrink();
    final MusicPlayerController controller = ref.read(
      musicPlayerProvider.notifier,
    );
    final double maxMs = player.duration.inMilliseconds > 0
        ? player.duration.inMilliseconds.toDouble()
        : 1.0;
    final double progress = (player.position.inMilliseconds / maxMs)
        .clamp(0.0, 1.0)
        .toDouble();

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Material(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            Navigator.of(context, rootNavigator: true).push<void>(
              MaterialPageRoute<void>(
                builder: (BuildContext context) => const AudioPlayerPage(),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 7, 6, 7),
            child: Row(
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: track.cover.trim().isEmpty
                        ? const ColoredBox(
                            color: Color(0xFFECEEF2),
                            child: Icon(
                              Icons.music_note_rounded,
                              size: 20,
                              color: AppColors.tertiary,
                            ),
                          )
                        : CachedImage(
                            track.cover,
                            fit: BoxFit.cover,
                            errorBuilder:
                                (
                                  BuildContext context,
                                  Object error,
                                  StackTrace? stackTrace,
                                ) => const ColoredBox(
                                  color: Color(0xFFECEEF2),
                                  child: Icon(
                                    Icons.music_note_rounded,
                                    size: 20,
                                    color: AppColors.tertiary,
                                  ),
                                ),
                          ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        track.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        player.error.isNotEmpty
                            ? '播放失败，点击查看'
                            : (player.loading
                                  ? (player.statusMessage.trim().isEmpty
                                        ? '正在准备播放…'
                                        : player.statusMessage.trim())
                                  : (track.owner.trim().isEmpty
                                        ? '未知 UP 主'
                                        : track.owner.trim())),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: AppColors.tertiary,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(100),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 2,
                          color: AppColors.ink,
                          backgroundColor: const Color(0xFFE3E6EA),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: player.playing ? '暂停' : '播放',
                  onPressed: player.loading
                      ? null
                      : () => unawaited(controller.toggle()),
                  padding: const EdgeInsets.all(6),
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  icon: player.loading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.ink,
                          ),
                        )
                      : Icon(
                          player.playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 26,
                          color: AppColors.ink,
                        ),
                ),
                IconButton(
                  tooltip: '关闭迷你播放条',
                  onPressed: () => unawaited(controller.dismiss()),
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(
                    minWidth: 30,
                    minHeight: 30,
                  ),
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: AppColors.tertiary,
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
