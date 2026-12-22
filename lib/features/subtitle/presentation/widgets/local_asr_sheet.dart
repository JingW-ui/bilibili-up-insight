import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/storage/app_settings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../application/local_asr_task_manager.dart';
import '../../data/local_asr_model_repository.dart';
import '../../data/local_asr_repository.dart';
import '../../data/system_asr_repository.dart';
import '../../domain/local_asr_progress.dart';
import '../../domain/subtitle_document.dart';

/// 「本地转字幕」底部弹层：启动后台识别任务并展示进度。
///
/// 弹层可随时下滑/关闭，任务由 [LocalAsrTaskManager] 在后台继续，完成后写入
/// 本地字幕缓存并由字幕页自动切到新字幕轨；识别期间不再锁死页面交互。
class LocalAsrSheet extends ConsumerStatefulWidget {
  const LocalAsrSheet({super.key, required this.source});

  final SubtitleSource source;

  @override
  ConsumerState<LocalAsrSheet> createState() => _LocalAsrSheetState();
}

class _LocalAsrSheetState extends ConsumerState<LocalAsrSheet> {
  late final LocalAsrTaskManager _manager;
  bool _checking = true;
  bool _ready = false;
  bool _systemAvailable = false;
  String _error = '';
  LocalAsrEngine _lastEngine = LocalAsrEngine.senseVoice;
  int _seenOutcomeId = 0;

  @override
  void initState() {
    super.initState();
    _manager = ref.read(localAsrTaskManagerProvider);
    _seenOutcomeId = _manager.lastOutcome?.id ?? 0;
    _manager.addListener(_onTaskChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkEnvironment());
  }

  @override
  void dispose() {
    _manager.removeListener(_onTaskChanged);
    super.dispose();
  }

  Future<bool> _modelReady(LocalAsrModelRepository repo) async {
    try {
      await repo.preparePaths();
      return await repo.isModelReady();
    } catch (_) {
      return false;
    }
  }

  Future<void> _checkEnvironment() async {
    final LocalAsrModelRepository modelRepo = ref.read(
      localAsrModelRepositoryProvider,
    );
    final SystemAsrRepository systemRepo = ref.read(
      systemAsrRepositoryProvider,
    );
    final bool ready = await _modelReady(modelRepo);
    bool systemOk = false;
    try {
      systemOk = await systemRepo.isAvailable();
    } catch (_) {
      systemOk = false;
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _ready = ready;
      _systemAvailable = systemOk;
    });
  }

  Future<void> _refreshReady() async {
    final LocalAsrModelRepository repo = ref.read(
      localAsrModelRepositoryProvider,
    );
    final bool ready = await _modelReady(repo);
    if (!mounted) return;
    setState(() => _ready = ready);
  }

  void _onTaskChanged() {
    final LocalAsrOutcome? outcome = _manager.lastOutcome;
    if (outcome == null || outcome.id <= _seenOutcomeId) return;
    _seenOutcomeId = outcome.id;
    if (!mounted || outcome.bvid != widget.source.bvid) return;
    if (outcome.ok) {
      // 字幕页会监听同一个 outcome 并切到新字幕轨；这里只负责收起弹层。
      Navigator.of(context).maybePop();
      return;
    }
    setState(() {
      _error = outcome.error ?? '转写失败';
      _lastEngine = outcome.engine;
    });
    unawaited(_refreshReady());
  }

  void _start(LocalAsrEngine engine) {
    if (_manager.isBusy) {
      final LocalAsrTaskSnapshot? active = _manager.active;
      if (active != null && active.bvid != widget.source.bvid) {
        setState(() {
          _error = '另一个视频正在后台转写，请等它完成后再开始';
          _lastEngine = engine;
        });
      }
      return;
    }
    setState(() {
      _error = '';
      _lastEngine = engine;
      _seenOutcomeId = _manager.lastOutcome?.id ?? _seenOutcomeId;
    });
    final bool started = _manager.start(source: widget.source, engine: engine);
    if (!started && mounted) {
      setState(() {
        _error = '已有转写任务正在运行，请稍后再试';
        _lastEngine = engine;
      });
    }
  }

  String _stageTitle(LocalAsrProgress? p, LocalAsrEngine engine) {
    switch (p?.stage) {
      case LocalAsrStage.downloadingModel:
        if ((p?.detail ?? '').contains('校验')) return '正在校验模型';
        if ((p?.detail ?? '').contains('检查')) return '正在检查语音模型';
        return '正在下载语音模型';
      case LocalAsrStage.preparingAudio:
        return '正在准备音频';
      case LocalAsrStage.decoding:
        return '正在解码音频';
      case LocalAsrStage.recognizing:
        return engine == LocalAsrEngine.system ? '正在系统识别' : '正在本地识别';
      case null:
        return '准备中';
    }
  }

  String _stageSubtitle(LocalAsrProgress? p, LocalAsrEngine engine) {
    switch (p?.stage) {
      case LocalAsrStage.downloadingModel:
        return '首次使用需下载约 228 MB，之后可完全离线转写；下载在本机进行，不会上传服务器';
      case LocalAsrStage.preparingAudio:
        return '从 B 站音频流下载到本机缓存，不会上传服务器';
      case LocalAsrStage.decoding:
        return '提取 16 kHz 单声道音轨';
      case LocalAsrStage.recognizing:
        return engine == LocalAsrEngine.system
            ? 'Silero VAD 自动分段后交给手机自带语音服务逐段识别'
            : 'VAD 自动跳过静音，SenseVoice 多线程逐段识别';
      case null:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final double bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: AnimatedBuilder(
        animation: _manager,
        builder: (BuildContext context, Widget? _) {
          final LocalAsrTaskSnapshot? active = _manager.active;
          final Widget body;
          if (active != null && active.bvid == widget.source.bvid) {
            body = _buildRunning(active);
          } else if (active != null) {
            body = _buildBusyElsewhere(active);
          } else if (_checking) {
            body = const Padding(
              padding: EdgeInsets.symmetric(vertical: 26),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
              ),
            );
          } else if (_error.isNotEmpty) {
            body = _buildError();
          } else {
            final PreferredAsrEngine preferred = ref.watch(
              preferredAsrEngineProvider,
            );
            body = _buildIntro(
              preferSystem:
                  preferred == PreferredAsrEngine.system && _systemAvailable,
            );
          }
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 10, 20, 18 + bottomInset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 34,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: AppColors.borderSoft,
                      borderRadius: BorderRadius.circular(100),
                    ),
                  ),
                ),
                Row(
                  children: <Widget>[
                    const Expanded(
                      child: Text(
                        '本地转字幕',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => Navigator.of(context).maybePop(),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(
                          Icons.close_rounded,
                          size: 20,
                          color: AppColors.tertiary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                body,
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildIntro({required bool preferSystem}) {
    final Widget primaryInfo = preferSystem
        ? _engineInfoCard(
            icon: Icons.phone_android_rounded,
            title: '系统语音识别（实验）',
            subtitle: '手机自带 ASR · 无需下载模型 · 逐段识别',
          )
        : _engineInfoCard(
            icon: Icons.memory_rounded,
            title: 'SenseVoice Small 语音模型',
            subtitle: '约 228 MB · 内置 Silero VAD · 首次下载后离线使用',
          );
    final String primaryNote = preferSystem
        ? '系统识别由手机自带语音服务逐段处理，是否可用取决于机型与离线语言包；结果单独保存为「系统字幕」轨。'
        : '模型来自 FunASR SenseVoice，遵循 FunASR Model License 1.1；音频只在本机解码与识别，不上传服务器。';
    final String primaryButtonLabel = preferSystem
        ? '开始系统识别'
        : (_ready ? '开始本地转写' : '下载模型并本地转写（228 MB）');

    return Column(
      key: const ValueKey<String>('local-asr-intro'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Text(
          '从视频音频重新识别字幕',
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          '不走 B 站字幕接口。下载音频后在本机识别，适合没有字幕、字幕不全或串台的视频；结果会单独保存为本地字幕轨，不覆盖 B 站字幕。',
          style: TextStyle(fontSize: 11.5, color: AppColors.muted, height: 1.6),
        ),
        const SizedBox(height: 12),
        primaryInfo,
        const SizedBox(height: 8),
        Text(
          primaryNote,
          style: const TextStyle(
            fontSize: 10,
            color: AppColors.tertiary,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 44,
          child: FilledButton(
            onPressed: () => _start(
              preferSystem
                  ? LocalAsrEngine.system
                  : LocalAsrEngine.senseVoice,
            ),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.pink,
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
              elevation: 0,
              textStyle: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text(primaryButtonLabel),
          ),
        ),
        if (preferSystem)
          _secondaryEngineCard(
            key: const ValueKey<String>('local-asr-sensevoice-entry'),
            icon: Icons.memory_rounded,
            title: 'SenseVoice Small 语音模型',
            subtitle: _ready
                ? '模型已下载 · 点击改用内置模型离线识别'
                : '约 228 MB · 点击下载模型并改用内置模型',
            onTap: () => _start(LocalAsrEngine.senseVoice),
          )
        else if (_systemAvailable)
          _secondaryEngineCard(
            key: const ValueKey<String>('local-asr-system-entry'),
            icon: Icons.phone_android_rounded,
            title: '系统语音识别（实验）',
            subtitle:
                '用手机自带 ASR 再识别一遍，单独保存为「系统字幕」轨，方便和 SenseVoice 对比；无需下载 228 MB 模型。',
            onTap: () => _start(LocalAsrEngine.system),
          ),
        if (_systemAvailable && !preferSystem) ...<Widget>[
          const SizedBox(height: 6),
          const Text(
            '系统轨仅支持 Android 13+ 且手机装有系统语音识别服务；缺离线语言包的机型会提示不可用。同一时间只运行一个转写任务。',
            style: TextStyle(
              fontSize: 10,
              color: AppColors.tertiary,
              height: 1.5,
            ),
          ),
        ],
        const SizedBox(height: 4),
        Center(
          child: TextButton(
            onPressed: () => Navigator.of(context).maybePop(),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.muted,
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: const Text('暂不'),
          ),
        ),
      ],
    );
  }

  Widget _engineInfoCard({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 18, color: AppColors.muted),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: AppColors.tertiary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _secondaryEngineCard({
    Key? key,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          decoration: BoxDecoration(
            color: AppColors.surfaceSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 18, color: AppColors.muted),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppColors.tertiary,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: AppColors.tertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRunning(LocalAsrTaskSnapshot task) {
    final LocalAsrProgress p = task.progress;
    final double? fraction = p.fraction;
    final int pct = fraction == null
        ? -1
        : (fraction * 100).round().clamp(0, 100);
    return Column(
      key: const ValueKey<String>('local-asr-running'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                _stageTitle(p, task.engine),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
            ),
            Text(
              task.engine.label,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: AppColors.tertiary,
              ),
            ),
            if (pct >= 0) ...<Widget>[
              const SizedBox(width: 8),
              Text(
                '$pct%',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.muted,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(100),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 5,
            backgroundColor: AppColors.borderSoft,
            color: AppColors.pinkDark,
          ),
        ),
        if (p.detail.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            p.detail,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.muted,
            ),
          ),
        ],
        const SizedBox(height: 12),
        Text(
          _stageSubtitle(p, task.engine),
          style: const TextStyle(
            fontSize: 11,
            color: AppColors.tertiary,
            height: 1.55,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          '可以关闭此面板或返回浏览其他内容，转写会在后台继续；请保持 App 在前台。',
          style: TextStyle(
            fontSize: 10.5,
            color: AppColors.tertiary,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _buildBusyElsewhere(LocalAsrTaskSnapshot task) {
    final LocalAsrProgress p = task.progress;
    final double? fraction = p.fraction;
    final int pct = fraction == null
        ? -1
        : (fraction * 100).round().clamp(0, 100);
    return Column(
      key: const ValueKey<String>('local-asr-busy-elsewhere'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Expanded(
              child: Text(
                '另一个视频正在后台转写',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
            ),
            Text(
              task.engine.shortLabel,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: AppColors.tertiary,
              ),
            ),
            if (pct >= 0) ...<Widget>[
              const SizedBox(width: 8),
              Text(
                '$pct%',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.muted,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(100),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 5,
            backgroundColor: AppColors.borderSoft,
            color: AppColors.pinkDark,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          '同一时间只运行一个转写任务，避免抢占 CPU；可以关闭面板，等它完成后再来转写当前视频。',
          style: TextStyle(
            fontSize: 10.5,
            color: AppColors.tertiary,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _buildError() {
    final String retryLabel;
    if (_lastEngine == LocalAsrEngine.system) {
      retryLabel = '重试系统识别';
    } else {
      retryLabel = _ready ? '重试本地转写' : '重试下载并转写';
    }
    return Column(
      key: const ValueKey<String>('local-asr-error'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.only(top: 1),
              child: Icon(
                Icons.error_outline_rounded,
                size: 18,
                color: AppColors.pinkDark,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _error,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.pinkDark,
                  height: 1.55,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 42,
          child: FilledButton(
            onPressed: () => _start(_lastEngine),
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
            child: Text(retryLabel),
          ),
        ),
        const SizedBox(height: 4),
        Center(
          child: TextButton(
            onPressed: () => setState(() => _error = ''),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.muted,
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: const Text('换一种识别方式'),
          ),
        ),
      ],
    );
  }
}
