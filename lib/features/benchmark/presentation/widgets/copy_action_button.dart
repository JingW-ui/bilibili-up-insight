import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';

/// 一键复制按钮：点击后写入剪贴板，并在 1.6 秒内把文案切换为「已复制」。
class CopyActionButton extends StatefulWidget {
  const CopyActionButton({
    super.key,
    required this.label,
    required this.buildText,
    this.icon = Icons.copy_rounded,
    this.dense = false,
    this.emphasized = false,
    this.enabled = true,
    this.onCopied,
  });

  final String label;
  final String Function() buildText;
  final IconData icon;

  /// 卡片内/列表项内的紧凑样式。
  final bool dense;

  /// 合集顶部操作条的等宽样式：无底色、居中，由外部容器统一提供浅灰背景。
  final bool emphasized;
  final bool enabled;
  final ValueChanged<String>? onCopied;

  @override
  State<CopyActionButton> createState() => _CopyActionButtonState();
}

class _CopyActionButtonState extends State<CopyActionButton> {
  bool _copied = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    if (!widget.enabled) return;
    final String text = widget.buildText().trim();
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copied = true);
    widget.onCopied?.call(text);
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool active = _copied;
    final Color fg = active
        ? AppColors.pinkDark
        : (widget.emphasized ? AppColors.ink : AppColors.muted);
    final Color iconColor = active
        ? AppColors.pinkDark
        : (widget.emphasized ? AppColors.muted : AppColors.tertiary);
    final double iconSize = widget.dense ? 12 : (widget.emphasized ? 14 : 15);
    final double fontSize = widget.dense ? 10 : (widget.emphasized ? 11 : 11.5);
    final Widget content = Row(
      mainAxisSize: widget.emphasized ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Icon(
          active ? Icons.check_rounded : widget.icon,
          size: iconSize,
          color: iconColor,
        ),
        SizedBox(width: widget.dense ? 2 : 5),
        Flexible(
          child: Text(
            active ? '已复制' : widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ),
      ],
    );

    if (widget.emphasized) {
      return Opacity(
        opacity: widget.enabled ? 1 : 0.4,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.enabled ? _copy : null,
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              height: 42,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: content,
              ),
            ),
          ),
        ),
      );
    }

    return Opacity(
      opacity: widget.enabled ? 1 : 0.4,
      child: InkWell(
        onTap: widget.enabled ? _copy : null,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: widget.dense ? 2 : 5,
            vertical: widget.dense ? 2.5 : 6,
          ),
          child: content,
        ),
      ),
    );
  }
}
