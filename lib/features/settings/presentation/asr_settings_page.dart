import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/storage/app_settings.dart';
import '../../../core/theme/app_colors.dart';
import '../../subtitle/data/local_asr_repository.dart'
    show localAsrModelRepositoryProvider;
import '../../subtitle/data/system_asr_repository.dart';

/// ASR 设置页：展示 Android 版本、系统语音服务可用性与可选引擎，
/// 并选择「本地转字幕」默认使用的引擎。
class AsrSettingsPage extends ConsumerStatefulWidget {
  const AsrSettingsPage({super.key});

  @override
  ConsumerState<AsrSettingsPage> createState() => _AsrSettingsPageState();
}

class _AsrSettingsPageState extends ConsumerState<AsrSettingsPage> {
  bool _loading = true;
  bool _modelReady = false;
  SystemAsrDiagnostics? _diagnostics;
  String _error = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = '';
      });
    }
    try {
      final SystemAsrDiagnostics diagnostics = await ref
          .read(systemAsrRepositoryProvider)
          .diagnostics();
      final bool modelReady = await ref
          .read(localAsrModelRepositoryProvider)
          .isModelReady();
      if (!mounted) return;
      setState(() {
        _diagnostics = diagnostics;
        _modelReady = modelReady;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '检测设备 ASR 能力失败：$e';
        _loading = false;
      });
    }
  }

  Future<void> _select(PreferredAsrEngine engine, bool enabled) async {
    if (!enabled) return;
    await ref.read(preferredAsrEngineProvider.notifier).set(engine);
  }

  @override
  Widget build(BuildContext context) {
    final PreferredAsrEngine preferred = ref.watch(preferredAsrEngineProvider);
    final SystemAsrDiagnostics? diagnostics = _diagnostics;
    final bool systemAvailable = diagnostics?.available ?? false;
    final PreferredAsrEngine effective =
        preferred == PreferredAsrEngine.system && systemAvailable
        ? PreferredAsrEngine.system
        : PreferredAsrEngine.senseVoice;
    final bool fallback =
        preferred == PreferredAsrEngine.system && !systemAvailable;

    return Scaffold(
      appBar: AppBar(
        title: const Text('语音识别（ASR）'),
        actions: <Widget>[
          IconButton(
            tooltip: '重新检测',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded, size: 21),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        physics: const BouncingScrollPhysics(),
        children: <Widget>[
          const Text(
            '选择「本地转字幕」默认使用的识别引擎。系统 ASR 是否可用取决于手机 Android 版本与系统语音服务；修改后立即生效。',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.muted,
              height: 1.55,
            ),
          ),
          const SizedBox(height: 20),
          const _SectionTitle('设备信息'),
          const SizedBox(height: 8),
          _Card(
            child: Column(
              children: <Widget>[
                _InfoRow(
                  label: 'Android 版本',
                  value: _loading
                      ? '检测中…'
                      : (diagnostics?.androidLabel ?? '未知'),
                ),
                const Divider(height: 1, color: AppColors.borderSoft),
                _InfoRow(
                  label: '系统语音服务',
                  value: _loading
                      ? '检测中…'
                      : (diagnostics?.availabilityLabel ?? '未知'),
                  valueColor: !_loading && systemAvailable
                      ? const Color(0xFF1FA971)
                      : AppColors.muted,
                ),
                if (!_loading && _error.isEmpty && diagnostics != null && !systemAvailable) ...<Widget>[
                  const Divider(height: 1, color: AppColors.borderSoft),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Padding(
                          padding: EdgeInsets.only(top: 1),
                          child: Icon(
                            Icons.info_outline_rounded,
                            size: 16,
                            color: Color(0xFFB45309),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            diagnostics.unavailableReason,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF8A5A08),
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (_error.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              _error,
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.pinkDark,
                height: 1.5,
              ),
            ),
          ],
          const SizedBox(height: 22),
          const _SectionTitle('可选 ASR 引擎'),
          const SizedBox(height: 8),
          _EngineOption(
            icon: Icons.memory_rounded,
            title: 'SenseVoice Small（本地模型）',
            subtitle: _modelReady
                ? '模型已下载，可完全离线识别；支持中文/英文，内置 Silero VAD。'
                : '模型尚未下载，首次使用需下载约 228 MB；下载后完全离线识别，不依赖系统语音服务。',
            badge: '可用',
            badgeOk: true,
            selected: effective == PreferredAsrEngine.senseVoice,
            enabled: true,
            onTap: () => _select(PreferredAsrEngine.senseVoice, true),
          ),
          const SizedBox(height: 10),
          _EngineOption(
            icon: Icons.phone_android_rounded,
            title: '系统语音识别（实验）',
            subtitle: systemAvailable
                ? '使用手机自带 ASR，无需下载 228 MB 模型；逐段调用系统服务，速度和准确率取决于机型与离线语言包。'
                : (diagnostics?.unavailableReason ?? '正在检测系统语音识别服务…'),
            badge: systemAvailable ? '可用' : '不可用',
            badgeOk: systemAvailable,
            selected: effective == PreferredAsrEngine.system,
            enabled: systemAvailable,
            onTap: () => _select(PreferredAsrEngine.system, systemAvailable),
          ),
          if (fallback) ...<Widget>[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7E6),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                '之前选择了系统语音识别，但当前设备不可用，实际转写会自动回退到 SenseVoice。',
                style: TextStyle(
                  fontSize: 11,
                  color: Color(0xFF8A5A08),
                  height: 1.5,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          const Text(
            '说明：系统 ASR 仅支持 Android 13 及以上，且手机需要内置可用的语音识别服务；部分国内 ROM 可能没有该系统服务。',
            style: TextStyle(
              fontSize: 10.5,
              color: AppColors.tertiary,
              height: 1.55,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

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

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.valueColor = AppColors.ink,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.tertiary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: valueColor,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EngineOption extends StatelessWidget {
  const _EngineOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.badgeOk,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String badge;
  final bool badgeOk;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color foreground = enabled ? AppColors.ink : AppColors.tertiary;
    return Opacity(
      opacity: enabled ? 1 : 0.72,
      child: Material(
        color: selected ? AppColors.pinkSoft : AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 13, 12, 13),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? AppColors.pinkBorder : Colors.transparent,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    icon,
                    size: 20,
                    color: enabled ? AppColors.pinkDark : AppColors.tertiary,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              title,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: foreground,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: badgeOk
                                  ? const Color(0xFFE8F6EF)
                                  : const Color(0xFFF1F3F5),
                              borderRadius: BorderRadius.circular(100),
                            ),
                            child: Text(
                              badge,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: badgeOk
                                    ? const Color(0xFF1A8F60)
                                    : AppColors.tertiary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: AppColors.tertiary,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 19,
                    color: selected
                        ? AppColors.pinkDark
                        : AppColors.tertiary,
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