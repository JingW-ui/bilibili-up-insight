import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/auth/auth_state.dart';
import '../../../core/config/app_config.dart';
import '../../../core/config/app_info.dart';
import '../../../core/network/relay_client.dart';
import '../../../core/storage/app_settings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/links.dart';
import '../../ai_package/domain/ai_pack.dart';
import '../../auth/data/bili_web_login_bridge.dart';
import '../../auth/presentation/bilibili_login_page.dart';
import '../../benchmark/data/subtitle_repository.dart';
import '../../benchmark/data/up_data_repository.dart';
import 'widgets/settings_cards.dart';
import 'widgets/settings_sheets.dart';
import 'widgets/settings_tiles.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  bool? _relayOk;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkRelay());
  }

  Future<void> _checkRelay() async {
    if (mounted) setState(() => _relayOk = null);
    try {
      final Map<String, dynamic> body = await ref
          .read(relayClientProvider)
          .getRaw(
            'api',
            'x/web-interface/nav',
            auth: false,
            timeout: const Duration(seconds: 8),
          );
      final int? code = (body['code'] as num?)?.toInt();
      if (!mounted) return;
      setState(() => _relayOk = code != null);
    } catch (_) {
      if (!mounted) return;
      setState(() => _relayOk = false);
    }
  }

  Future<void> _login() async {
    await showBilibiliLogin(context);
  }

  /// 设置页统一的二次确认弹窗，确认返回 true。
  Future<bool> _confirm({
    required String title,
    required String content,
    required String confirmLabel,
  }) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        content: Text(
          content,
          style: const TextStyle(fontSize: 13, height: 1.5),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              confirmLabel,
              style: const TextStyle(color: AppColors.pinkDark),
            ),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _logout() async {
    final bool ok = await _confirm(
      title: '退出 B 站账号',
      content: '退出后，「我的收藏」「分析我自己」、30 天画像与字幕分析将不可用；本地字幕缓存和 AI 数据包会保留。',
      confirmLabel: '退出登录',
    );
    if (!ok) return;
    await ref.read(authProvider.notifier).logout();
    await BiliWebLoginBridge.clearCookies();
    if (!mounted) return;
    _toast('已退出登录');
  }

  void _openFavorites() => context.push('/favorites');

  void _analyzeSelf() {
    final AuthState auth = ref.read(authProvider);
    final String mid = auth.dedeUserId;
    if (mid.isEmpty) {
      _toast('登录信息里缺少 UID，请重新登录后再试');
      return;
    }
    context.push(
      Uri(
        path: '/up/$mid',
        queryParameters: <String, String>{
          if (auth.uname.isNotEmpty) 'name': auth.uname,
        },
      ).toString(),
    );
  }

  Future<void> _clearSubtitleCache() async {
    final SubtitleRepository repo = ref.read(subtitleRepositoryProvider);
    final int count = repo.cachedSubtitleCount;
    if (count <= 0) return;
    final bool ok = await _confirm(
      title: '清除字幕缓存',
      content: '将删除本机缓存的 $count 条视频原始字幕。已生成的字幕分析结果与 AI 数据包不受影响，下次分析时会重新下载字幕。',
      confirmLabel: '清除',
    );
    if (!ok) return;
    await repo.clearSubtitleCache();
    if (!mounted) return;
    setState(() {});
    _toast('已清除本地字幕缓存');
  }

  Future<void> _clearUpCache() async {
    final UpDataRepository repo = ref.read(upDataRepositoryProvider);
    final int count = repo.cachedAccountCount;
    if (count <= 0) return;
    final bool ok = await _confirm(
      title: '清除投稿与合集缓存',
      content: '将删除本机缓存的 $count 个账号投稿与合集数据。下次进入对应 UP 主页面会重新拉取，不影响字幕缓存和 AI 数据包。',
      confirmLabel: '清除',
    );
    if (!ok) return;
    await repo.clearAllCaches();
    if (!mounted) return;
    setState(() {});
    _toast('已清除投稿与合集缓存');
  }

  Future<void> _toggleIncludeSubtitle(bool value) async {
    await ref.read(includeSubtitleInPackProvider.notifier).set(value);
  }

  Future<void> _pickSubtitleCount() async {
    final int current = ref.read(subtitleDefaultCountProvider);
    final int? picked = await showSubtitleCountSheet(context, current: current);
    if (picked == null) return;
    await ref.read(subtitleDefaultCountProvider.notifier).set(picked);
    if (!mounted) return;
    _toast('字幕分析默认条数已设为最近 $picked 条');
  }

  Future<void> _showRelaySheet() async {
    await showRelayStatusSheet(
      context,
      relayOk: _relayOk,
      onRecheck: _checkRelay,
    );
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final AuthState auth = ref.watch(authProvider);
    final String versionLabel = ref.watch(appVersionLabelProvider);
    final int subCacheCount = ref
        .read(subtitleRepositoryProvider)
        .cachedSubtitleCount;
    final int upCacheCount = ref
        .read(upDataRepositoryProvider)
        .cachedAccountCount;
    final int packCount = ref.watch(aiPacksProvider).length;
    final int defaultSubCount = ref.watch(subtitleDefaultCountProvider);
    final bool includeSubtitle = ref.watch(includeSubtitleInPackProvider);

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 26, 20, 100),
          physics: const BouncingScrollPhysics(),
          children: <Widget>[
            const Text(
              '设置',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w900,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 18),
            if (!auth.isLoggedIn)
              SettingsLoggedOutCard(onLogin: _login)
            else
              SettingsAccountCard(
                auth: auth,
                onSwitchAccount: _login,
                onLogout: _logout,
                onFavorites: _openFavorites,
                onAnalyzeSelf: _analyzeSelf,
              ),
            const SizedBox(height: 22),
            const SettingsGroupLabel('缓存与数据'),
            const SizedBox(height: 8),
            SettingsGroup(
              children: <Widget>[
                SettingsRow(
                  icon: Icons.subtitles_rounded,
                  title: '字幕缓存',
                  subtitle: subCacheCount == 0
                      ? '暂无本地字幕缓存'
                      : '已缓存 $subCacheCount 条原始字幕',
                  trailing: SettingsTrailingPill(
                    label: subCacheCount > 0 ? '清除' : '暂无',
                    active: subCacheCount > 0,
                  ),
                  onTap: subCacheCount > 0 ? _clearSubtitleCache : null,
                ),
                SettingsRow(
                  icon: Icons.cached_rounded,
                  title: '投稿与合集缓存',
                  subtitle: upCacheCount == 0
                      ? '暂无投稿缓存'
                      : '已缓存 $upCacheCount 个账号 · 30 分钟内复用',
                  trailing: SettingsTrailingPill(
                    label: upCacheCount > 0 ? '清除' : '暂无',
                    active: upCacheCount > 0,
                  ),
                  onTap: upCacheCount > 0 ? _clearUpCache : null,
                ),
                SettingsRow(
                  icon: Icons.auto_awesome_rounded,
                  title: 'AI 数据包',
                  subtitle: packCount == 0
                      ? '还没有保存过数据包'
                      : '已保存 $packCount 份 · 仅存本机',
                  trailing: const SettingsTrailingPill(
                    label: '查看 ›',
                    active: true,
                  ),
                  onTap: () => context.go('/packages'),
                ),
              ],
            ),
            const SizedBox(height: 22),
            const SettingsGroupLabel('分析偏好'),
            const SizedBox(height: 8),
            SettingsGroup(
              children: <Widget>[
                SettingsRow(
                  icon: Icons.playlist_add_check_rounded,
                  title: '字幕分析默认条数',
                  subtitle: '进入 UP 主解析页时默认选中最近 $defaultSubCount 条',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '$defaultSubCount 条',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppColors.pinkDark,
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 19,
                        color: AppColors.tertiary,
                      ),
                    ],
                  ),
                  onTap: _pickSubtitleCount,
                ),
                SettingsRow(
                  icon: Icons.auto_awesome_rounded,
                  title: 'AI 数据包自动附带字幕分析',
                  subtitle: '已有字幕分析结果时一并写入 Markdown',
                  trailing: Switch(
                    value: includeSubtitle,
                    onChanged: _toggleIncludeSubtitle,
                  ),
                  onTap: () => _toggleIncludeSubtitle(!includeSubtitle),
                ),
              ],
            ),
            const SizedBox(height: 22),
            const SettingsGroupLabel('语音识别'),
            const SizedBox(height: 8),
            SettingsGroup(
              children: <Widget>[
                SettingsRow(
                  icon: Icons.record_voice_over_outlined,
                  title: 'ASR 设置',
                  subtitle: '默认识别引擎 · 查看 Android 版本与系统 ASR 可用性',
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    size: 19,
                    color: AppColors.tertiary,
                  ),
                  onTap: () => context.push('/settings/asr'),
                ),
              ],
            ),
            const SizedBox(height: 22),
            const SettingsGroupLabel('更多'),
            const SizedBox(height: 8),
            SettingsGroup(
              children: <Widget>[
                SettingsRow(
                  icon: Icons.open_in_new_rounded,
                  title: '网页版',
                  subtitle: '在浏览器中打开完整版工具',
                  trailing: const SettingsTrailingPill(
                    label: '打开 ↗',
                    active: true,
                  ),
                  onTap: () => openExternal(AppConfig.webUrl),
                ),
                SettingsRow(
                  icon: Icons.cloud_outlined,
                  title: '中继服务',
                  subtitle: _relayOk == null
                      ? '正在检测连接…'
                      : (_relayOk! ? '已连接 · 阿里云 FC' : '连接异常 · 点击查看'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      SettingsStatusDot(ok: _relayOk),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 19,
                        color: AppColors.tertiary,
                      ),
                    ],
                  ),
                  onTap: _showRelaySheet,
                ),
                SettingsRow(
                  icon: Icons.info_outline_rounded,
                  title: '关于 ${AppConfig.appName}',
                  subtitle: settingsVersionSubtitle(versionLabel),
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    size: 19,
                    color: AppColors.tertiary,
                  ),
                  onTap: () => showAboutSettingsSheet(
                    context,
                    versionLabel: versionLabel,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
