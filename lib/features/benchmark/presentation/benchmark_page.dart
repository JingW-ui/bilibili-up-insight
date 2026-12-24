import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/auth/auth_state.dart';
import '../../../core/network/relay_client.dart';
import '../../../core/storage/app_settings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../ai_package/data/ai_pack_builder.dart';
import '../../ai_package/domain/ai_pack.dart';
import '../../ai_package/presentation/pack_preview_sheet.dart';
import '../../auth/presentation/bilibili_login_page.dart';
import '../data/cover_style_analyzer.dart';
import '../data/subtitle_repository.dart';
import '../data/up_data_repository.dart';
import '../data/up_profile_repository.dart';
import '../domain/collection.dart';
import '../domain/cover_style_analysis.dart';
import '../domain/month_stats.dart';
import '../domain/subtitle_analysis.dart';
import '../domain/up_profile.dart';
import '../domain/up_video.dart';
import 'widgets/bench_widgets.dart';
import 'widgets/collection_detail_sheet.dart';
import 'widgets/collection_picker_sheet.dart';
import 'widgets/collections_section.dart';
import 'widgets/cover_style_section.dart';
import 'widgets/month_stats_section.dart';
import 'widgets/recent_videos_section.dart';
import 'widgets/subtitle_section.dart';
import '../../../core/widgets/cached_image.dart';

class BenchmarkPage extends ConsumerStatefulWidget {
  const BenchmarkPage({super.key, required this.mid, this.initialName});

  final String mid;
  final String? initialName;

  @override
  ConsumerState<BenchmarkPage> createState() => _BenchmarkPageState();
}

class _BenchmarkPageState extends ConsumerState<BenchmarkPage> {
  UpVideosResult? _videos;
  List<CollectionInfo> _collections = const <CollectionInfo>[];
  bool _loadingExtras = false;
  bool _collectionsLoading = false;
  String _loadingStage = '';
  String _extrasError = '';
  String _collectionsError = '';

  SubtitleAnalysis? _analysis;
  bool _subRunning = false;
  int _subDone = 0;
  int _subTotal = 0;
  String _subStage = '';
  String _subMessage = '';
  bool _subMessageIsError = false;
  CollectionInfo? _scopeCollection;
  List<CollectionItem>? _scopeCollectionItems;

  CoverStyleAnalysis? _coverAnalysis;
  bool _coverRunning = false;
  int _coverDone = 0;
  int _coverTotal = 0;
  String _coverStage = '';
  String _coverMessage = '';
  bool _coverMessageIsError = false;
  int _coverCount = 10;

  @override
  void initState() {
    super.initState();
    _analysis = ref.read(subtitleRepositoryProvider).loadAnalysis(widget.mid);
    _coverAnalysis = ref
        .read(coverStyleAnalyzerProvider)
        .loadAnalysis(widget.mid);
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  void _bootstrap() {
    if (!mounted) return;
    final UpLocalSnapshot? cache = ref
        .read(upDataRepositoryProvider)
        .loadCache(widget.mid);
    if (cache != null) {
      setState(() {
        _videos = UpVideosResult(
          videos: cache.videos,
          total: cache.videoTotal,
          meta: cache.meta,
        );
        _collections = cache.collections;
        _collectionsError = '';
      });
    }
    _loadExtras(force: false);
  }

  Future<bool> _handleLogin() async {
    final bool ok = await showBilibiliLogin(context);
    if (!mounted) return ok;
    if (ok) {
      await _loadExtras(force: true);
    }
    return ok;
  }

  void _onAuthChanged(AuthState next) {
    if (!mounted) return;
    setState(() {
      _videos = null;
      _collections = const <CollectionInfo>[];
      _collectionsError = '';
      _extrasError = '';
      _scopeCollection = null;
      _scopeCollectionItems = null;
      _subMessage = '';
      _analysis = ref.read(subtitleRepositoryProvider).loadAnalysis(widget.mid);
    });
    if (next.isLoggedIn) {
      _loadExtras(force: true);
    } else {
      _loadCollectionsOnly();
    }
  }

  Future<void> _loadCollectionsOnly() async {
    if (_collectionsLoading) return;
    setState(() {
      _collectionsLoading = true;
      _collectionsError = '';
    });
    try {
      final List<CollectionInfo> cols = await ref
          .read(upDataRepositoryProvider)
          .fetchCollections(widget.mid);
      if (!mounted) return;
      setState(() {
        _collections = cols;
        _collectionsLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _collectionsLoading = false;
        _collectionsError = e is RelayException ? e.message : '$e';
      });
    }
  }

  Future<void> _loadExtras({required bool force}) async {
    if (_loadingExtras) return;
    final AuthState auth = ref.read(authProvider);
    if (!auth.isLoggedIn) {
      await _loadCollectionsOnly();
      return;
    }
    if (!force && _videos != null) return;
    setState(() {
      _loadingExtras = true;
      _extrasError = '';
      _collectionsError = '';
      _loadingStage = '正在获取投稿（第 1 页）…';
    });
    final UpDataRepository repo = ref.read(upDataRepositoryProvider);
    UpVideosResult result;
    try {
      result = await repo.fetchVideos(
        widget.mid,
        onProgress: (int page, int loaded) {
          if (!mounted) return;
          setState(() {
            _loadingStage =
                '正在获取投稿（第 $page 页${loaded > 0 ? '，已 $loaded 条' : ''}）…';
          });
        },
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingExtras = false;
        _extrasError = e is RelayException ? e.message : '$e';
      });
      _loadCollectionsOnly();
      return;
    }

    setState(() => _loadingStage = '正在获取合集与系列…');
    List<CollectionInfo> cols = _collections;
    String colError = '';
    try {
      cols = await repo.fetchCollections(widget.mid);
    } catch (e) {
      colError = e is RelayException ? e.message : '$e';
    }
    if (!mounted) return;
    setState(() {
      _videos = result;
      _collections = cols;
      _collectionsError = colError;
      _loadingExtras = false;
    });
    await repo.saveCache(
      widget.mid,
      UpLocalSnapshot(
        savedAt: DateTime.now().millisecondsSinceEpoch,
        videos: result.videos,
        videoTotal: result.total,
        meta: result.meta,
        collections: cols,
      ),
    );
  }

  Future<void> _onRefresh() async {
    ref.invalidate(upProfileProvider(widget.mid));
    if (ref.read(authProvider).isLoggedIn) {
      setState(() {
        _videos = null;
        _extrasError = '';
      });
      await _loadExtras(force: true);
    } else {
      await _loadCollectionsOnly();
    }
  }

  void _applyCollectionScope(
    CollectionInfo collection,
    List<CollectionItem> items,
  ) {
    if (!mounted) return;
    setState(() {
      _scopeCollection = collection;
      _scopeCollectionItems = items;
      _subMessage = '';
    });
    _toast('已选择合集《${collection.name}》，共 ${items.length} 集，点击「开始分析字幕」');
  }

  void _openCollection(CollectionInfo c) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) => CollectionDetailSheet(
        mid: widget.mid,
        collection: c,
        onUseForSubtitles: _applyCollectionScope,
      ),
    );
  }

  void _openCollectionPicker() {
    if (_collections.isEmpty) {
      _toast('合集还在加载中，请稍候');
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) => CollectionPickerSheet(
        mid: widget.mid,
        collections: _collections,
        selectedKey: _scopeCollection?.key ?? '',
        onSelected: _applyCollectionScope,
      ),
    );
  }

  Future<void> _startSubtitleAnalysis() async {
    if (_subRunning) return;
    if (!ref.read(authProvider).isLoggedIn) {
      final bool ok = await _handleLogin();
      if (!ok || !mounted) return;
    }
    final List<SubtitleScopeItem> items;
    final String scopeName;
    final bool truncated;
    if (_scopeCollection != null &&
        (_scopeCollectionItems?.isNotEmpty ?? false)) {
      final List<CollectionItem> all = _scopeCollectionItems!;
      items = all
          .take(SubtitleRepository.maxSubVideos)
          .map(
            (CollectionItem a) => SubtitleScopeItem(
              bvid: a.bvid,
              title: a.title,
              pic: a.pic,
              play: a.play,
            ),
          )
          .toList();
      scopeName = '合集《${_scopeCollection!.name}》';
      truncated = all.length > SubtitleRepository.maxSubVideos;
    } else {
      final List<UpVideo> vids = _videos?.videos ?? const <UpVideo>[];
      if (vids.isEmpty) {
        _toast('还没有可分析的投稿，请先等待投稿数据加载完成');
        return;
      }
      final int wanted = _effectiveSubCount(
        ref.read(subtitleDefaultCountProvider),
        vids.length,
      );
      final int n = math.min(wanted, vids.length);
      items = vids
          .take(n)
          .map(
            (UpVideo v) => SubtitleScopeItem(
              bvid: v.bvid,
              title: v.title,
              pic: v.pic,
              play: v.play,
            ),
          )
          .toList();
      scopeName = '最近 $n 条投稿';
      truncated = false;
    }
    if (items.isEmpty) {
      _toast('没有可分析的视频');
      return;
    }

    setState(() {
      _subRunning = true;
      _subDone = 0;
      _subTotal = items.length;
      _subStage = '准备开始…';
      _subMessage = '';
      _subMessageIsError = false;
    });
    final SubtitleRunOutcome outcome;
    try {
      outcome = await ref
          .read(subtitleRepositoryProvider)
          .analyze(
            mid: widget.mid,
            scopeName: scopeName,
            items: items,
            truncated: truncated,
            onProgress: (int done, int total, String stage) {
              if (!mounted) return;
              setState(() {
                _subDone = done;
                _subTotal = total;
                _subStage = stage;
              });
            },
          );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _subRunning = false;
        _subMessage = e is RelayException ? e.message : '$e';
        _subMessageIsError = true;
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _subRunning = false;
      if (outcome.analysis != null) {
        _analysis = outcome.analysis;
        _subMessage = outcome.warning;
        _subMessageIsError = false;
      } else {
        _subMessage = outcome.error.isNotEmpty ? outcome.error : '分析失败';
        _subMessageIsError = true;
      }
    });
    if (outcome.analysis != null) {
      final SubtitleAgg agg = outcome.analysis!.agg;
      _toast('字幕分析完成：${agg.hasSubVideos}/${agg.total} 条有字幕');
    }
  }

  Future<void> _startCoverAnalysis() async {
    if (_coverRunning) return;
    final List<UpVideo> vids = _videos?.videos ?? const <UpVideo>[];
    if (vids.isEmpty) {
      _toast('还没有可分析的投稿封面，请先等待投稿数据加载完成');
      return;
    }
    final int n = math.min(math.max(_coverCount, 1), vids.length);
    final List<UpVideo> items = vids.take(n).toList();
    setState(() {
      _coverRunning = true;
      _coverDone = 0;
      _coverTotal = items.length;
      _coverStage = '准备开始…';
      _coverMessage = '';
      _coverMessageIsError = false;
    });
    try {
      final CoverStyleAnalysis analysis = await ref
          .read(coverStyleAnalyzerProvider)
          .analyze(
            mid: widget.mid,
            scopeName: '最近 $n 张封面',
            videos: items,
            onProgress: (int done, int total, String stage) {
              if (!mounted) return;
              setState(() {
                _coverDone = done;
                _coverTotal = total;
                _coverStage = stage;
              });
            },
          );
      if (!mounted) return;
      setState(() {
        _coverRunning = false;
        _coverAnalysis = analysis;
        final int failed = analysis.results
            .where((CoverStyleResult r) => !r.ok)
            .length;
        _coverMessage = failed == 0 ? '' : '$failed 张封面分析失败，已跳过。';
        _coverMessageIsError = false;
      });
      _toast('封面风格分析完成：${analysis.successCount}/${analysis.results.length} 张有效');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _coverRunning = false;
        _coverMessage = e is CoverStyleException ? e.message : '$e';
        _coverMessageIsError = true;
      });
    }
  }

  Future<void> _generatePack() async {
    final UpProfile? profile = ref
        .read(upProfileProvider(widget.mid))
        .asData
        ?.value;
    if (profile == null) {
      _toast('UP 主资料尚未加载完成，请稍候');
      return;
    }
    if (!ref.read(authProvider).isLoggedIn) {
      final bool ok = await _handleLogin();
      if (!ok || !mounted) return;
    }
    final UpVideosResult? result = _videos;
    if (result == null) {
      if (_loadingExtras) {
        _toast('正在加载投稿数据，请稍候再试');
      } else if (_extrasError.isNotEmpty) {
        _toast('投稿数据加载失败，请先重试获取数据');
      } else {
        _toast('投稿数据尚未就绪，请稍候');
      }
      return;
    }
    final AiPack pack = AiPackBuilder.build(
      profile: profile,
      videos: result.videos,
      videoTotal: result.total,
      meta: result.meta,
      collections: _collections,
      analysis: ref.read(includeSubtitleInPackProvider) ? _analysis : null,
    );
    final AiPack saved = await ref
        .read(aiPacksProvider.notifier)
        .add(
          mid: widget.mid,
          upName: profile.name,
          markdown: pack.markdown,
          hasSubtitle: pack.hasSubtitle,
        );
    if (!mounted) return;
    await showPackPreviewSheet(context, saved, justSaved: true);
  }

  int _effectiveSubCount(int preferred, int maxN) {
    if (maxN <= 0) return preferred;
    if (maxN < 10) return 10;
    final List<int> opts = kSubtitleCountOptions
        .where((int n) => n <= maxN)
        .toList();
    if (opts.contains(preferred)) return preferred;
    return opts.isEmpty ? 10 : opts.last;
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<UpProfile> profile = ref.watch(
      upProfileProvider(widget.mid),
    );
    final AuthState auth = ref.watch(authProvider);
    ref.listen<AuthState>(authProvider, (AuthState? previous, AuthState next) {
      if ((previous?.cookieHeader ?? '') != next.cookieHeader) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _onAuthChanged(next),
        );
      }
    });

    final MonthStats? stats = _videos == null
        ? null
        : MonthStats.compute(_videos!.videos, _videos!.meta);
    final int subSelected = _effectiveSubCount(
      ref.watch(subtitleDefaultCountProvider),
      _videos?.videos.length ?? 0,
    );
    final bool includeSubtitleInPack = ref.watch(includeSubtitleInPackProvider);

    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: const Text('UP 主解析'),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新',
            onPressed: _onRefresh,
            icon: const Icon(
              Icons.refresh_rounded,
              size: 22,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    profile.when(
                      loading: () => _ProfileLoading(name: widget.initialName),
                      error: (Object error, StackTrace stack) => _ProfileError(
                        message: error is RelayException
                            ? error.message
                            : '读取 UP 主资料失败',
                        onRetry: () =>
                            ref.invalidate(upProfileProvider(widget.mid)),
                      ),
                      data: (UpProfile data) => _ProfileHeader(profile: data),
                    ),
                    const SizedBox(height: 14),
                    _AccountStrip(auth: auth, onLogin: _handleLogin),
                    if (_videos?.videos.isNotEmpty ?? false) ...<Widget>[
                      const SizedBox(height: 18),
                      RecentVideosSection(videos: _videos!.videos),
                      const SizedBox(height: 22),
                      CoverStyleSection(
                        videos: _videos!.videos,
                        selectedCount: _coverCount,
                        onCountChanged: (int n) {
                          if (!mounted) return;
                          setState(() => _coverCount = n);
                        },
                        onStart: _startCoverAnalysis,
                        analysis: _coverAnalysis,
                        running: _coverRunning,
                        done: _coverDone,
                        total: _coverTotal,
                        stage: _coverStage,
                        message: _coverMessage,
                        messageIsError: _coverMessageIsError,
                      ),
                    ],
                    const SizedBox(height: 24),
                    const Divider(height: 1, color: AppColors.borderSoft),
                    const SizedBox(height: 22),

                    // 近 30 天创作画像
                    if (!auth.isLoggedIn) ...<Widget>[
                      const SectionHeader(
                        title: '近 30 天创作画像',
                        badge: '需登录',
                        description: '登录后自动汇总近 30 天更新节奏、时长与播放表现。',
                      ),
                      const SizedBox(height: 12),
                      NoticePanel(
                        icon: Icons.lock_outline_rounded,
                        text: 'B 站投稿列表接口需要登录态。登录后会自动拉取近 60 天投稿（最多 12 页 / 360 条），计算近 30 天画像与前 30 天环比；若近 30 天没有新投稿，会自动扩展统计窗口到 60 天、半年或一年。',
                        actionLabel: '登录 B 站',
                        onAction: _handleLogin,
                      ),
                    ] else if (_videos == null && _loadingExtras) ...<Widget>[
                      const SectionHeader(
                        title: '近 30 天创作画像',
                        badge: '加载中',
                        description: '正在翻页拉取投稿数据，汇总更新节奏与播放表现，请稍候…',
                      ),
                      const SizedBox(height: 12),
                      InfoPanel(
                        child: Row(
                          children: <Widget>[
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _loadingStage.isEmpty
                                    ? '正在加载投稿数据…'
                                    : _loadingStage,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.muted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else if (_videos == null &&
                        _extrasError.isNotEmpty) ...<Widget>[
                      const SectionHeader(
                        title: '近 30 天创作画像',
                        badge: '获取失败',
                        description: '登录后自动汇总近 30 天更新节奏、时长与播放表现。',
                      ),
                      const SizedBox(height: 12),
                      NoticePanel(
                        icon: Icons.error_outline_rounded,
                        text: _extrasError,
                        actionLabel: _extrasError.contains('登录')
                            ? '重新登录'
                            : '重试',
                        onAction: _extrasError.contains('登录')
                            ? () async {
                                await _handleLogin();
                              }
                            : () => _loadExtras(force: true),
                        isError: true,
                      ),
                    ] else if (stats != null) ...<Widget>[
                      MonthStatsSection(stats: stats),
                      if (_loadingExtras) ...<Widget>[
                        const SizedBox(height: 8),
                        Text(
                          '正在刷新：$_loadingStage',
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: AppColors.tertiary,
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 26),

                    // 合集与系列
                    CollectionsSection(
                      key: ValueKey<String>('collections-${widget.mid}'),
                      collections: _collections,
                      loading: _loadingExtras || _collectionsLoading,
                      error: _collectionsError,
                      onOpen: _openCollection,
                    ),
                    const SizedBox(height: 26),

                    // 字幕风格分析
                    SubtitleSection(
                      loggedIn: auth.isLoggedIn,
                      videos: _videos?.videos ?? const <UpVideo>[],
                      collections: _collections,
                      onPickCollection: _openCollectionPicker,
                      scopeCollection: _scopeCollection,
                      scopeCollectionItems: _scopeCollectionItems,
                      selectedCount: subSelected,
                      onCountChanged: (int n) {
                        ref.read(subtitleDefaultCountProvider.notifier).set(n);
                        if (!mounted) return;
                        setState(() {
                          _scopeCollection = null;
                          _scopeCollectionItems = null;
                        });
                      },
                      onClearCollection: () {
                        if (!mounted) return;
                        setState(() {
                          _scopeCollection = null;
                          _scopeCollectionItems = null;
                        });
                      },
                      onLogin: _handleLogin,
                      onStart: _startSubtitleAnalysis,
                      analysis: _analysis,
                      running: _subRunning,
                      done: _subDone,
                      total: _subTotal,
                      stage: _subStage,
                      message: _subMessage,
                      messageIsError: _subMessageIsError,
                    ),
                    const SizedBox(height: 26),

                    _AiPackageCallout(
                      hasSubtitle:
                          includeSubtitleInPack &&
                          _analysis != null &&
                          _analysis!.agg.hasSubVideos > 0,
                      onTap: _generatePack,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountStrip extends StatelessWidget {
  const _AccountStrip({required this.auth, required this.onLogin});

  final AuthState auth;
  final Future<bool> Function() onLogin;

  @override
  Widget build(BuildContext context) {
    if (auth.isLoggedIn) {
      return Row(
        children: <Widget>[
          Container(
            width: 22,
            height: 22,
            decoration: const BoxDecoration(
              color: Color(0xFFEAEEF2),
              shape: BoxShape.circle,
            ),
            clipBehavior: Clip.antiAlias,
            alignment: Alignment.center,
            child: auth.face.isNotEmpty
                ? CachedImage(
                    auth.face,
                    width: 22,
                    height: 22,
                    fit: BoxFit.cover,
                    placeholderBuilder: (BuildContext context) => const Icon(
                      Icons.person_rounded,
                      size: 14,
                      color: AppColors.muted,
                    ),
                    errorBuilder:
                        (BuildContext context, Object e, StackTrace? s) =>
                            const Icon(
                              Icons.person_rounded,
                              size: 14,
                              color: AppColors.muted,
                            ),
                  )
                : const Icon(
                    Icons.person_rounded,
                    size: 14,
                    color: AppColors.muted,
                  ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              '已登录：${auth.uname.isEmpty ? 'B 站用户' : auth.uname} · 解锁投稿列表与字幕分析',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: AppColors.muted),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: AppColors.pinkSoft,
              borderRadius: BorderRadius.circular(100),
            ),
            child: const Text(
              '已连接',
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                color: AppColors.pinkDark,
              ),
            ),
          ),
        ],
      );
    }
    return Row(
      children: <Widget>[
        const Icon(
          Icons.account_circle_outlined,
          size: 19,
          color: AppColors.tertiary,
        ),
        const SizedBox(width: 6),
        const Expanded(
          child: Text(
            '未登录 · 仅展示公开资料',
            style: TextStyle(fontSize: 11, color: AppColors.tertiary),
          ),
        ),
        GestureDetector(
          onTap: () => onLogin(),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: AppColors.pinkSoft,
              borderRadius: BorderRadius.circular(100),
              border: Border.all(color: AppColors.pinkBorder),
            ),
            child: const Text(
              '登录 B 站',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: AppColors.pinkDark,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ProfileLoading extends StatelessWidget {
  const _ProfileLoading({this.name});

  final String? name;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Row(
        children: <Widget>[
          Container(
            width: 68,
            height: 68,
            decoration: const BoxDecoration(
              color: AppColors.surfaceSoft,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  (name == null || name!.isEmpty) ? '正在读取 UP 主资料…' : name!,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 7),
                const Text(
                  '正在通过中继读取公开资料',
                  style: TextStyle(fontSize: 12, color: AppColors.tertiary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
        ],
      ),
    );
  }
}

class _ProfileError extends StatelessWidget {
  const _ProfileError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return NoticePanel(
      icon: Icons.wifi_off_rounded,
      text: message,
      actionLabel: '重试',
      onAction: onRetry,
      isError: true,
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.profile});

  final UpProfile profile;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _ProfileAvatar(name: profile.name, face: profile.face),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          profile.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: AppColors.ink,
                            height: 1.2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.pinkSoft,
                          borderRadius: BorderRadius.circular(100),
                        ),
                        child: Text(
                          'LV${profile.level}',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: AppColors.pinkDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'UID ${profile.mid} · 实时公开数据',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.tertiary,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    profile.sign.isEmpty ? '这个人很神秘，什么都没有写。' : profile.sign,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.muted,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (profile.officialTitle.isNotEmpty) ...<Widget>[
          const SizedBox(height: 11),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.pinkSoft,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.verified_rounded,
                  size: 14,
                  color: AppColors.pinkDark,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    profile.officialTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.pinkDark,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 20),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: _Stat(label: '粉丝', value: fmtCount(profile.fans)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _Stat(label: '投稿', value: fmtCount(profile.archiveCount)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _Stat(label: '获赞', value: fmtCount(profile.likes)),
            ),
          ],
        ),
      ],
    );
  }
}

class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({required this.name, required this.face});

  final String name;
  final String face;

  @override
  Widget build(BuildContext context) {
    final String initial = name.isEmpty ? 'U' : name.substring(0, 1);
    return Container(
      width: 68,
      height: 68,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: Color(0xFFEAEEF2),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: face.isEmpty
          ? _fallback(initial)
          : CachedImage(
              face,
              width: 68,
              height: 68,
              fit: BoxFit.cover,
              placeholderBuilder: (BuildContext context) => _fallback(initial),
              errorBuilder: (
                BuildContext context,
                Object error,
                StackTrace? stack,
              ) => _fallback(initial),
            ),
    );
  }

  Widget _fallback(String initial) {
    return Text(
      initial,
      style: const TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w800,
        color: AppColors.muted,
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: double.infinity,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: AppColors.ink,
                height: 1.1,
              ),
            ),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, color: AppColors.tertiary),
        ),
      ],
    );
  }
}

class _AiPackageCallout extends StatelessWidget {
  const _AiPackageCallout({required this.onTap, required this.hasSubtitle});

  final VoidCallback onTap;
  final bool hasSubtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.pinkSoft,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Row(
            children: <Widget>[
              Icon(
                Icons.auto_awesome_rounded,
                size: 18,
                color: AppColors.pinkDark,
              ),
              SizedBox(width: 7),
              Text(
                'AI 借鉴数据包',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              Spacer(),
              Text(
                '保存至「数据包」',
                style: TextStyle(
                  fontSize: 10,
                  color: AppColors.pinkDark,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          if (hasSubtitle) ...<Widget>[
            const SizedBox(height: 6),
            const Text(
              '✓ 将包含当前字幕分析数据',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.pinkDark,
              ),
            ),
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: FilledButton.icon(
              onPressed: onTap,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.pink,
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
                textStyle: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
                elevation: 0,
              ),
              icon: const Icon(Icons.auto_awesome_rounded, size: 17),
              label: const Text('生成 AI 借鉴数据包'),
            ),
          ),
        ],
      ),
    );
  }
}
