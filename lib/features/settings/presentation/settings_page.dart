import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/auth/auth_state.dart';
import '../../../core/config/app_config.dart';
import '../../../core/network/relay_client.dart';
import '../../../core/storage/app_settings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/links.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../ai_package/domain/ai_pack.dart';
import '../../auth/data/bili_web_login_bridge.dart';
import '../../auth/presentation/bilibili_login_page.dart';
import '../../benchmark/data/subtitle_repository.dart';
import '../../benchmark/data/up_data_repository.dart';
import '../../../core/widgets/cached_image.dart';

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

  Future<void> _logout() async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text(
          '退出 B 站账号',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        content: const Text(
          '退出后，「我的收藏」「分析我自己」、30 天画像与字幕分析将不可用；本地字幕缓存和 AI 数据包会保留。',
          style: TextStyle(fontSize: 13, height: 1.5),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              '退出登录',
              style: TextStyle(color: AppColors.pinkDark),
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;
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
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text(
          '清除字幕缓存',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        content: Text(
          '将删除本机缓存的 $count 条视频原始字幕。已生成的字幕分析结果与 AI 数据包不受影响，下次分析时会重新下载字幕。',
          style: const TextStyle(fontSize: 13, height: 1.5),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              '清除',
              style: TextStyle(color: AppColors.pinkDark),
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await repo.clearSubtitleCache();
    if (!mounted) return;
    setState(() {});
    _toast('已清除本地字幕缓存');
  }

  Future<void> _clearUpCache() async {
    final UpDataRepository repo = ref.read(upDataRepositoryProvider);
    final int count = repo.cachedAccountCount;
    if (count <= 0) return;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text(
          '清除投稿与合集缓存',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        content: Text(
          '将删除本机缓存的 $count 个账号投稿与合集数据。下次进入对应 UP 主页面会重新拉取，不影响字幕缓存和 AI 数据包。',
          style: const TextStyle(fontSize: 13, height: 1.5),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              '清除',
              style: TextStyle(color: AppColors.pinkDark),
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;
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
    final int? picked = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) => _BottomSheetShell(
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
                    onTap: () => Navigator.of(context).pop(n),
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
    if (picked == null) return;
    await ref.read(subtitleDefaultCountProvider.notifier).set(picked);
    if (!mounted) return;
    _toast('字幕分析默认条数已设为最近 $picked 条');
  }

  Future<void> _showRelaySheet() async {
    final BuildContext pageContext = context;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) => _BottomSheetShell(
        title: '中继服务',
        subtitle: 'App 通过现有阿里云 FC 中继访问 B 站接口，避免设备指纹与签名差异',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                _StatusDot(ok: _relayOk),
                const SizedBox(width: 6),
                Text(
                  _relayOk == null
                      ? '正在检测连接…'
                      : (_relayOk! ? '已连接' : '连接异常，请检查网络'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _relayOk == true
                        ? const Color(0xFF1FA971)
                        : (_relayOk == false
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
                            if (!context.mounted) return;
                            Navigator.of(context).pop();
                            if (pageContext.mounted) {
                              ScaffoldMessenger.of(pageContext)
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
                      Navigator.of(context).pop();
                      _checkRelay();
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

  Future<void> _showAboutSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) => _BottomSheetShell(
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
                        'v${AppConfig.version} · 个人自用 Android 版',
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
            const _AboutLine(
              icon: Icons.cloud_outlined,
              text: '数据来自 B 站公开接口与现有阿里云 FC 中继',
            ),
            const SizedBox(height: 8),
            const _AboutLine(
              icon: Icons.lock_outline_rounded,
              text: '登录凭证仅保存在本机，通过中继转发给 B 站官方接口',
            ),
            const SizedBox(height: 8),
            const _AboutLine(
              icon: Icons.storage_rounded,
              text: '字幕缓存最多 400 条，AI 数据包最多保存 30 份',
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 42,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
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

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final AuthState auth = ref.watch(authProvider);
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
              _LoggedOutCard(onLogin: _login)
            else
              _AccountCard(
                auth: auth,
                onSwitchAccount: _login,
                onLogout: _logout,
                onFavorites: _openFavorites,
                onAnalyzeSelf: _analyzeSelf,
              ),
            const SizedBox(height: 22),
            const _GroupLabel('缓存与数据'),
            const SizedBox(height: 8),
            _SettingsGroup(
              children: <Widget>[
                _SettingRow(
                  icon: Icons.subtitles_rounded,
                  title: '字幕缓存',
                  subtitle: subCacheCount == 0
                      ? '暂无本地字幕缓存'
                      : '已缓存 $subCacheCount 条原始字幕',
                  trailing: _TrailingPill(
                    label: subCacheCount > 0 ? '清除' : '暂无',
                    active: subCacheCount > 0,
                  ),
                  onTap: subCacheCount > 0 ? _clearSubtitleCache : null,
                ),
                _SettingRow(
                  icon: Icons.cached_rounded,
                  title: '投稿与合集缓存',
                  subtitle: upCacheCount == 0
                      ? '暂无投稿缓存'
                      : '已缓存 $upCacheCount 个账号 · 30 分钟内复用',
                  trailing: _TrailingPill(
                    label: upCacheCount > 0 ? '清除' : '暂无',
                    active: upCacheCount > 0,
                  ),
                  onTap: upCacheCount > 0 ? _clearUpCache : null,
                ),
                _SettingRow(
                  icon: Icons.auto_awesome_rounded,
                  title: 'AI 数据包',
                  subtitle: packCount == 0
                      ? '还没有保存过数据包'
                      : '已保存 $packCount 份 · 仅存本机',
                  trailing: const _TrailingPill(label: '查看 ›', active: true),
                  onTap: () => context.go('/packages'),
                ),
              ],
            ),
            const SizedBox(height: 22),
            const _GroupLabel('分析偏好'),
            const SizedBox(height: 8),
            _SettingsGroup(
              children: <Widget>[
                _SettingRow(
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
                _SettingRow(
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
            const _GroupLabel('语音识别'),
            const SizedBox(height: 8),
            _SettingsGroup(
              children: <Widget>[
                _SettingRow(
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
            const _GroupLabel('更多'),
            const SizedBox(height: 8),
            _SettingsGroup(
              children: <Widget>[
                _SettingRow(
                  icon: Icons.open_in_new_rounded,
                  title: '网页版',
                  subtitle: '在浏览器中打开完整版工具',
                  trailing: const _TrailingPill(label: '打开 ↗', active: true),
                  onTap: () => openExternal(AppConfig.webUrl),
                ),
                _SettingRow(
                  icon: Icons.cloud_outlined,
                  title: '中继服务',
                  subtitle: _relayOk == null
                      ? '正在检测连接…'
                      : (_relayOk! ? '已连接 · 阿里云 FC' : '连接异常 · 点击查看'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      _StatusDot(ok: _relayOk),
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
                _SettingRow(
                  icon: Icons.info_outline_rounded,
                  title: '关于 ${AppConfig.appName}',
                  subtitle: 'v${AppConfig.version} · 个人自用 Android 版',
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    size: 19,
                    color: AppColors.tertiary,
                  ),
                  onTap: _showAboutSheet,
                ),
              ],
            ),
            const SizedBox(height: 22),
            const Center(
              child: Text(
                '登录凭证仅保存在本机，通过中继转发给 B 站官方接口',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 10.5, color: AppColors.tertiary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: AppColors.muted,
        ),
      ),
    );
  }
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceSoft,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: <Widget>[
          for (int i = 0; i < children.length; i++) ...<Widget>[
            children[i],
            if (i != children.length - 1)
              const Divider(
                height: 1,
                thickness: 1,
                indent: 46,
                endIndent: 12,
                color: Color(0xFFECEFF3),
              ),
          ],
        ],
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 20, color: AppColors.muted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.tertiary,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            trailing,
          ],
        ),
      ),
    );
  }
}

class _TrailingPill extends StatelessWidget {
  const _TrailingPill({required this.label, required this.active});

  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: active ? AppColors.pinkSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(100),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: active ? AppColors.pinkDark : AppColors.tertiary,
        ),
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.ok});

  final bool? ok;

  @override
  Widget build(BuildContext context) {
    final Color c = ok == true
        ? const Color(0xFF1FA971)
        : (ok == false ? const Color(0xFFD14343) : AppColors.tertiary);
    return Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
    );
  }
}

class _LoggedOutCard extends StatelessWidget {
  const _LoggedOutCard({required this.onLogin});

  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                decoration: const BoxDecoration(
                  color: Color(0xFFEAEEF2),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.person_outline_rounded,
                  size: 22,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '未登录 B 站账号',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      '登录后可查看我的收藏、分析我自己与字幕风格',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.muted,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          SizedBox(
            width: double.infinity,
            height: 42,
            child: FilledButton.icon(
              onPressed: onLogin,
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
              icon: const Icon(Icons.login_rounded, size: 17),
              label: const Text('B 站登录'),
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.auth,
    required this.onSwitchAccount,
    required this.onLogout,
    required this.onFavorites,
    required this.onAnalyzeSelf,
  });

  final AuthState auth;
  final VoidCallback onSwitchAccount;
  final VoidCallback onLogout;
  final VoidCallback onFavorites;
  final VoidCallback onAnalyzeSelf;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  color: Color(0xFFEAEEF2),
                  shape: BoxShape.circle,
                ),
                clipBehavior: Clip.antiAlias,
                alignment: Alignment.center,
                child: auth.face.isNotEmpty
                    ? CachedImage(
                        auth.face,
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                        placeholderBuilder: (BuildContext context) =>
                            const Icon(
                              Icons.person_rounded,
                              size: 23,
                              color: AppColors.muted,
                            ),
                        errorBuilder:
                            (BuildContext c, Object e, StackTrace? s) =>
                                const Icon(
                                  Icons.person_rounded,
                                  size: 23,
                                  color: AppColors.muted,
                                ),
                      )
                    : const Icon(
                        Icons.person_rounded,
                        size: 23,
                        color: AppColors.muted,
                      ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      auth.uname.isEmpty ? 'B 站用户' : auth.uname,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'UID ${auth.dedeUserId.isEmpty ? '—' : auth.dedeUserId}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: onSwitchAccount,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.pinkDark,
                  minimumSize: Size.zero,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: const Text('切换账号'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: _QuickAction(
                  icon: Icons.bookmarks_rounded,
                  title: '我的收藏',
                  subtitle: '收藏夹 · 分析其中 UP 主',
                  onTap: onFavorites,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _QuickAction(
                  icon: Icons.person_search_rounded,
                  title: '分析我自己',
                  subtitle: '我的账号画像与数据包',
                  onTap: onAnalyzeSelf,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: onLogout,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.logout_rounded,
                      size: 13,
                      color: AppColors.tertiary,
                    ),
                    SizedBox(width: 4),
                    Text(
                      '退出登录',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.tertiary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(11, 10, 10, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 27,
                height: 27,
                decoration: BoxDecoration(
                  color: AppColors.pinkSoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 15, color: AppColors.pinkDark),
              ),
              const SizedBox(height: 7),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10, color: AppColors.tertiary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomSheetShell extends StatelessWidget {
  const _BottomSheetShell({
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

class _AboutLine extends StatelessWidget {
  const _AboutLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 15, color: AppColors.tertiary),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.muted,
              height: 1.45,
            ),
          ),
        ),
      ],
    );
  }
}
