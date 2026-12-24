import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import 'subtitle_view_mode.dart';

/// 字幕页顶部两按钮工具栏：复制当前内容 / 下载（SRT 或 TXT）。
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

  Future<void> _showDownloadSheet(BuildContext context) async {
    if (saving) return;
    final bool? asSrt = await showModalBottomSheet<bool>(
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
                    '下载当前字幕',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                _DownloadOption(
                  icon: Icons.subtitles_outlined,
                  label: '下载 SRT 字幕',
                  hint: '带时间轴，可用于剪辑',
                  onTap: () => Navigator.of(sheetContext).pop(true),
                ),
                _DownloadOption(
                  icon: Icons.description_outlined,
                  label: '下载 TXT 文本',
                  hint: '当前视图的纯文字内容',
                  onTap: () => Navigator.of(sheetContext).pop(false),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (asSrt == null || !context.mounted) return;
    if (asSrt) {
      onDownloadSrt();
    } else {
      onDownloadTxt();
    }
  }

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
            label: saving ? '保存中…' : '下载',
            onTap: saving ? null : () => _showDownloadSheet(context),
          ),
        ),
      ],
    );
  }
}

class _DownloadOption extends StatelessWidget {
  const _DownloadOption({
    required this.icon,
    required this.label,
    required this.hint,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          height: 54,
          child: Row(
            children: <Widget>[
              Icon(icon, size: 18, color: AppColors.tertiary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hint,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppColors.tertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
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

/// 五种查看模式的横向切换条。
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
