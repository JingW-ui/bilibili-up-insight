import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import 'subtitle_view_mode.dart';

/// 字幕页顶部三按钮工具栏：复制全文 / 下载 SRT / 下载 TXT。
class SubtitleActionBar extends StatelessWidget {
  const SubtitleActionBar({
    super.key,
    required this.copyLabel,
    required this.saving,
    required this.onCopy,
    required this.onDownloadSrt,
    required this.onDownloadTxt,
  });

  final String copyLabel;
  final bool saving;
  final VoidCallback onCopy;
  final VoidCallback onDownloadSrt;
  final VoidCallback onDownloadTxt;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: SubtitleToolButton(
            icon: Icons.copy_rounded,
            label: copyLabel,
            onTap: onCopy,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SubtitleToolButton(
            icon: Icons.download_rounded,
            label: saving ? '保存中…' : '下载 SRT',
            onTap: saving ? null : onDownloadSrt,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SubtitleToolButton(
            icon: Icons.description_outlined,
            label: '下载 TXT',
            onTap: saving ? null : onDownloadTxt,
          ),
        ),
      ],
    );
  }
}

class SubtitleToolButton extends StatelessWidget {
  const SubtitleToolButton({
    super.key,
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
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 34,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(icon, size: 15, color: AppColors.muted),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.muted,
                    ),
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

/// 六种查看模式的横向切换条。
class SubtitleModeTabs extends StatelessWidget {
  const SubtitleModeTabs({
    super.key,
    required this.selected,
    required this.onSelect,
  });

  final SubtitleViewMode selected;
  final ValueChanged<SubtitleViewMode> onSelect;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: <Widget>[
            for (final SubtitleViewMode mode in SubtitleViewMode.values)
              SubtitleModeTab(
                label: mode.label,
                selected: selected == mode,
                onTap: () => onSelect(mode),
              ),
          ],
        ),
      ),
    );
  }
}

class SubtitleModeTab extends StatelessWidget {
  const SubtitleModeTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? AppColors.pinkDark : AppColors.tertiary,
          ),
        ),
      ),
    );
  }
}
