import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/music/data/music_source_repository.dart';
import '../../features/music/domain/music_classifier.dart';
import '../../features/music/domain/music_meta.dart';
import '../../features/music/domain/music_track.dart';
import '../network/relay_client.dart';
import '../theme/app_colors.dart';

/// 收进「更多」菜单里的自定义操作。
class VideoCardMenuAction {
  const VideoCardMenuAction({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
}

/// 视频卡片底部统一的快捷操作：字幕分析、弹幕分析、加入音乐。
///
/// 加入音乐不要求先下载音频：先解析 bvid 对应的 cid 写入音乐库，
/// 真正播放时再由播放器按需缓存音频。
///
/// 传 `collapseSecondary: true` 时只保留「字幕」快捷入口（加 `keepDanmaku: true`
/// 再保留「弹幕」），音乐与 `extraMenuActions` 一起收进右侧「更多」菜单，
/// 适合信息密集的合集列表。
class VideoCardActions extends ConsumerStatefulWidget {
  const VideoCardActions({
    super.key,
    required this.bvid,
    required this.title,
    this.owner = '',
    this.cover = '',
    this.durationSec = 0,
    this.compact = false,
    this.inSheet = false,
    this.onNavigate,
    this.collapseSecondary = false,
    this.keepDanmaku = false,
    this.extraMenuActions = const <VideoCardMenuAction>[],
  });

  final String bvid;
  final String title;
  final String owner;
  final String cover;
  final int durationSec;

  /// 窄卡片（156~164 宽）用两字短标签，宽卡片显示完整文案。
  final bool compact;

  /// 在底部弹层里时，成功反馈依靠按钮状态变化，避免 SnackBar 被弹层遮住。
  final bool inSheet;
  final void Function(BuildContext context, String location)? onNavigate;
  final bool collapseSecondary;
  final bool keepDanmaku;
  final List<VideoCardMenuAction> extraMenuActions;

  @override
  ConsumerState<VideoCardActions> createState() => _VideoCardActionsState();
}

class _VideoCardActionsState extends ConsumerState<VideoCardActions> {
  bool _adding = false;

  bool get _enabled => widget.bvid.trim().isNotEmpty;

  void _go(String location) {
    if (!_enabled) return;
    final void Function(BuildContext, String)? custom = widget.onNavigate;
    if (custom != null) {
      custom(context, location);
      return;
    }
    context.push(location);
  }

  Future<void> _addToMusic() async {
    if (!_enabled || _adding) return;
    final MusicMetaNotifier notifier = ref.read(musicMetaProvider.notifier);
    if (notifier.isBvidInLibrary(widget.bvid)) {
      _showMessage('已在音乐库中');
      return;
    }
    setState(() => _adding = true);
    try {
      final track = await ref
          .read(musicSourceRepositoryProvider)
          .resolveTrack(
            bvid: widget.bvid,
            title: widget.title,
            owner: widget.owner,
            cover: widget.cover,
            durationSec: widget.durationSec,
          );
      if (!mounted) return;
      if (track.mediaKind == MusicMediaKind.nonMusic) {
        // 确认框等待期间停止按钮转圈，避免动画一直运行。
        setState(() => _adding = false);
        final bool confirmed = await _confirmNonMusic(track);
        if (!mounted || !confirmed) return;
      }
      notifier.addToLibrary(track);
      _showMessage('已加入音乐库', openMusic: true);
    } catch (e) {
      if (!mounted) return;
      final String msg = e is RelayException ? e.message : '请检查网络后重试';
      _showMessage('加入音乐失败：$msg');
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<bool> _confirmNonMusic(MusicTrack track) async {
    final String name = track.displayTitle;
    final String reason = track.mediaReason.isEmpty
        ? '知识、教程或解说内容'
        : track.mediaReason;
    final bool? result = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('看起来不是音乐'),
        content: Text('「$name」更像$reason，不太适合当作歌曲播放。\n\n仍然要手动加入音乐库吗？'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('仍要加入'),
          ),
        ],
      ),
    );
    return result == true;
  }

  void _showMessage(String text, {bool openMusic = false}) {
    if (widget.inSheet) {
      if (text.endsWith('重试') || text.contains('失败')) {
        showDialog<void>(
          context: context,
          builder: (BuildContext dialogContext) => AlertDialog(
            title: const Text('加入音乐失败'),
            content: Text(text),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('知道了'),
              ),
            ],
          ),
        );
      }
      return;
    }
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          duration: const Duration(seconds: 3),
          persist: false,
          action: openMusic
              ? SnackBarAction(
                  label: '去播放',
                  onPressed: () => GoRouter.of(context).go('/music'),
                )
              : null,
        ),
      );
  }

  Widget _action({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool active = false,
    bool busy = false,
  }) {
    final double iconSize = widget.compact ? 11.5 : 14;
    final double fontSize = widget.compact ? 9.5 : 11;
    final Color foreground = active ? AppColors.pinkDark : AppColors.muted;
    final Color iconColor = active ? AppColors.pinkDark : AppColors.tertiary;
    return Opacity(
      opacity: onTap == null ? 0.42 : 1,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 1.5 : 3,
            vertical: widget.compact ? 2.5 : 5,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (busy)
                SizedBox(
                  width: iconSize,
                  height: iconSize,
                  child: const CircularProgressIndicator(strokeWidth: 1.6),
                )
              else
                Icon(icon, size: iconSize, color: iconColor),
              SizedBox(width: widget.compact ? 1.5 : 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showMoreMenu(bool added) async {
    final String title = widget.title.trim();
    final String query = Uri(
      queryParameters: <String, String>{if (title.isNotEmpty) 'title': title},
    ).query;
    final String suffix = query.isEmpty ? '' : '?$query';
    final bool enabled = _enabled;
    final List<VideoCardMenuAction> actions = <VideoCardMenuAction>[
      ...widget.extraMenuActions,
      if (!widget.keepDanmaku)
        VideoCardMenuAction(
          label: '弹幕分析',
          icon: Icons.forum_outlined,
          onTap: enabled ? () => _go('/danmaku/${widget.bvid}$suffix') : null,
        ),
      VideoCardMenuAction(
        label: added ? '已在音乐库' : '加入音乐',
        icon: added ? Icons.check_circle_rounded : Icons.library_music_outlined,
        onTap: added || _adding ? null : _addToMusic,
      ),
    ];
    final VideoCardMenuAction? picked =
        await showModalBottomSheet<VideoCardMenuAction>(
          context: context,
          backgroundColor: Colors.transparent,
          builder: (BuildContext sheetContext) => Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.borderSoft,
                        borderRadius: BorderRadius.circular(100),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '单集操作',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    for (final VideoCardMenuAction action in actions)
                      Opacity(
                        opacity: action.onTap == null ? 0.42 : 1,
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: action.onTap == null
                                ? null
                                : () => Navigator.of(sheetContext).pop(action),
                            borderRadius: BorderRadius.circular(10),
                            child: SizedBox(
                              height: 46,
                              child: Row(
                                children: <Widget>[
                                  Icon(
                                    action.icon,
                                    size: 18,
                                    color: AppColors.tertiary,
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    action.label,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.ink,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
    if (!mounted) return;
    picked?.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final bool added = ref.watch(
      musicMetaProvider.select(
        (Map<String, MusicMeta> metas) =>
            widget.bvid.isNotEmpty &&
            metas.values.any(
              (MusicMeta m) => m.bvid == widget.bvid && m.inLibrary,
            ),
      ),
    );
    final String title = widget.title.trim();
    final String query = Uri(
      queryParameters: <String, String>{if (title.isNotEmpty) 'title': title},
    ).query;
    final String suffix = query.isEmpty ? '' : '?$query';
    final bool enabled = _enabled;

    final Widget subtitle = _action(
      icon: Icons.subtitles_rounded,
      label: widget.compact ? '字幕' : '字幕分析',
      onTap: enabled ? () => _go('/subtitle/${widget.bvid}$suffix') : null,
    );
    final Widget danmaku = _action(
      icon: Icons.forum_outlined,
      label: widget.compact ? '弹幕' : '弹幕分析',
      onTap: enabled ? () => _go('/danmaku/${widget.bvid}$suffix') : null,
    );
    final Widget music = _action(
      icon: added
          ? Icons.check_circle_rounded
          : (_adding ? Icons.music_note_rounded : Icons.library_music_outlined),
      label: added
          ? (widget.compact ? '已加' : '已加入')
          : (widget.compact ? '音乐' : '加入音乐'),
      active: added,
      busy: _adding,
      onTap: _adding ? null : _addToMusic,
    );
    final double gap = widget.compact ? 4 : 8;
    if (widget.collapseSecondary) {
      final Widget more = _action(
        icon: Icons.more_horiz_rounded,
        label: '更多',
        onTap: enabled ? () => _showMoreMenu(added) : null,
      );
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          subtitle,
          SizedBox(width: gap),
          if (widget.keepDanmaku) ...<Widget>[danmaku, SizedBox(width: gap)],
          more,
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        subtitle,
        SizedBox(width: gap),
        danmaku,
        SizedBox(width: gap),
        music,
      ],
    );
  }
}
