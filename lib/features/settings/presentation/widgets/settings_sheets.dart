import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/storage/app_settings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/brand_logo.dart';
import 'settings_tiles.dart';

/// 设置页通用底部弹层外壳：顶部圆角拖拽条 + 标题 + 可选副标题。
class SettingsBottomSheetShell extends StatelessWidget {
  const SettingsBottomSheetShell({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.borderSoft,
                    borderRadius: BorderRadius.circular(100),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: AppColors.ink,
                ),
              ),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: 5),
                Text(
                  subtitle!,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.muted,
                    height: 1.45,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// 字幕分析默认条数选择弹层，返回选中的条数（取消为 null）。
Future<int?> showSubtitleCountSheet(
  BuildContext context, {
  required int current,
}) {
  return showModalBottomSheet<int>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) => SettingsBottomSheetShell(
      title: '字幕分析默认条数',
      subtitle: '进入 UP 主解析页时默认选中的最近投稿数量',
      child: Column(
        children: <Widget>[
          for (final int n in kSubtitleCountOptions)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: n == current
                    ? AppColors.pinkSoft
                    : AppColors.surfaceSoft,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Navigator.of(sheetContext).pop(n),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 13,
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '最近 $n 条投稿',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: n == current
                                      ? AppColors.pinkDark
                                      : AppColors.ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                switch (n) {
                                  10 => '速度快，适合快速看风格',
                                  20 => '均衡，日常推荐',
                                  30 => '样本更稳，耗时稍长',
                                  _ => '最全面，请求次数最多',
                                },
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: AppColors.tertiary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (n == current)
                          const Icon(
                            Icons.check_circle_rounded,
                            size: 20,
                            color: AppColors.pinkDark,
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
  );
}

/// 中继服务状态弹层：连接状态、中继地址、复制地址与重新检测。
Future<void> showRelayStatusSheet(
  BuildContext context, {
  required bool? relayOk,
  required VoidCallback onRecheck,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) => SettingsBottomSheetShell(
      title: '中继服务',
      subtitle: 'App 通过现有阿里云 FC 中继访问 B 站接口，避免设备指纹与签名差异',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              SettingsStatusDot(ok: relayOk),
              const SizedBox(width: 6),
              Text(
                relayOk == null ? '正在检测连接…' : (relayOk ? '已连接' : '连接异常，请检查网络'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: relayOk == true
                      ? const Color(0xFF1FA971)
                      : (relayOk == false
                            ? const Color(0xFFD14343)
                            : AppColors.tertiary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: SelectableText(
              AppConfig.hasRelay
                  ? AppConfig.relayBaseUrl
                  : '未配置中继地址（构建时通过 --dart-define=RELAY_BASE_URL 指定）',
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.muted,
                height: 1.5,
                fontFamily: 'monospace',
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: AppConfig.hasRelay
                      ? () async {
                          await Clipboard.setData(
                            ClipboardData(text: AppConfig.relayBaseUrl),
                          );
                          if (!sheetContext.mounted) return;
                          Navigator.of(sheetContext).pop();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                const SnackBar(content: Text('已复制中继地址')),
                              );
                          }
                        }
                      : null,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.pinkDark,
                    side: const BorderSide(color: AppColors.pinkBorder),
                    shape: const StadiumBorder(),
                    minimumSize: const Size(0, 42),
                    textStyle: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: const Icon(Icons.copy_rounded, size: 15),
                  label: const Text('复制地址'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    onRecheck();
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.pink,
                    foregroundColor: Colors.white,
                    shape: const StadiumBorder(),
                    minimumSize: const Size(0, 42),
                    elevation: 0,
                    textStyle: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: const Text('重新检测'),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// 格式化版本副标题：`v1.9.32 · 个人自用 Android 版`。
String settingsVersionSubtitle(String versionLabel) =>
    versionLabel.isEmpty ? '个人自用 Android 版' : '$versionLabel · 个人自用 Android 版';

/// 关于弹层：应用信息、版本号与数据说明。
Future<void> showAboutSettingsSheet(
  BuildContext context, {
  required String versionLabel,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) => SettingsBottomSheetShell(
      title: AppConfig.appName,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const BrandLogo(size: 56, style: BrandLogoStyle.appIcon),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      AppConfig.appName,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      settingsVersionSubtitle(versionLabel),
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            '拆解 UP 主的合集、爆款与字幕风格，一键生成可交给 AI 的借鉴数据包。',
            style: TextStyle(
              fontSize: 12.5,
              color: AppColors.muted,
              height: 1.55,
            ),
          ),
          const SizedBox(height: 14),
          const Divider(height: 1, color: AppColors.borderSoft),
          const SizedBox(height: 12),
          const SettingsAboutLine(
            icon: Icons.cloud_outlined,
            text: '数据来自 B 站公开接口与现有阿里云 FC 中继',
          ),
          const SizedBox(height: 8),
          const SettingsAboutLine(
            icon: Icons.lock_outline_rounded,
            text: '登录凭证仅保存在本机，通过中继转发给 B 站官方接口',
          ),
          const SizedBox(height: 8),
          const SettingsAboutLine(
            icon: Icons.storage_rounded,
            text: '字幕缓存最多 400 条，AI 数据包最多保存 30 份',
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 42,
            child: FilledButton(
              onPressed: () => Navigator.of(sheetContext).pop(),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.pink,
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
                elevation: 0,
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: const Text('知道了'),
            ),
          ),
        ],
      ),
    ),
  );
}
