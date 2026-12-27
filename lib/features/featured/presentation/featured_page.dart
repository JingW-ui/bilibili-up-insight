import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/auth/auth_state.dart';
import '../../../core/network/relay_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../auth/presentation/bilibili_login_page.dart';
import '../data/featured_repository.dart';
import '../data/rising_repository.dart';
import '../data/up_stats_repository.dart';
import '../domain/featured_up.dart';
import '../domain/rising_up.dart';
import 'widgets/featured_card.dart';
import '../../../core/widgets/cached_image.dart';

const String _risingTag = '新晋/涨粉';

const List<String> _tagOrder = <String>[
  '科技数码',
  'AI/编程',
  '知识科普',
  '生活美食',
  '影视解说',
  '游戏',
  '财经商业',
  '动画/音乐',
  '娱乐/综艺',
  '影视短片',
  '电商/品牌',
];

class FeaturedPage extends ConsumerStatefulWidget {
  const FeaturedPage({super.key});

  @override
  ConsumerState<FeaturedPage> createState() => _FeaturedPageState();
}

class _FeaturedPageState extends ConsumerState<FeaturedPage> {
  final TextEditingController _input = TextEditingController();
  PageController? _pageController;
  int? _lastActiveIndex;
  bool _resolving = false;
  int _shuffleSeed = 0;

  @override
  void dispose() {
    _input.dispose();
    _pageController?.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_resolving) return;
    final String text = _input.text.trim();
    if (text.isEmpty) {
      _toast('先粘贴 UP 主主页链接、UID 或 BV 号');
      return;
    }
    final RegExpMatch? spaceMatch = RegExp(r'space\.bilibili\.com/(\d+)')
        .firstMatch(text);
    final String? mid =
        spaceMatch?.group(1) ?? (RegExp(r'^\d+$').hasMatch(text) ? text : null);
    if (mid != null) {
      context.push(Uri(path: '/up/$mid').toString());
      return;
    }
    final RegExpMatch? bvMatch = RegExp(r'BV[0-9A-Za-z]{10}').firstMatch(text);
    if (bvMatch != null) {
      setState(() => _resolving = true);
      try {
        final String bvid = bvMatch.group(0)!;
        final Map<String, dynamic> body = await ref
            .read(relayClientProvider)
            .getRaw(
              'api',
              'x/web-interface/view?bvid=$bvid',
              auth: false,
              timeout: const Duration(seconds: 12),
            );
        final Map<String, dynamic>? data = body['data'] is Map
            ? Map<String, dynamic>.from(body['data'] as Map)
            : null;
        final Map<String, dynamic>? owner = data?['owner'] is Map
            ? Map<String, dynamic>.from(data!['owner'] as Map)
            : null;
        final String upMid = '${owner?['mid'] ?? ''}'.trim();
        final String upName = '${owner?['name'] ?? ''}'.trim();
        if (upMid.isEmpty) throw const FormatException('missing owner');
        if (!mounted) return;
        context.push(
          Uri(
            path: '/up/$upMid',
            queryParameters: <String, String>{
              if (upName.isNotEmpty) 'name': upName,
            },
          ).toString(),
        );
      } catch (_) {
        if (mounted) _toast('没有识别到视频作者，请检查 BV 号或改用 UP 主主页链接');
      } finally {
        if (mounted) setState(() => _resolving = false);
      }
      return;
    }
    _toast('没有识别到 UP 主 UID，请粘贴 space.bilibili.com 主页链接或 UID');
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _login() async {
    await showBilibiliLogin(context);
  }

  Future<void> _openAccount() async {
    final AuthState auth = ref.read(authProvider);
    if (!auth.isLoggedIn) {
      await _login();
      return;
    }
    final String? action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => _AccountSheet(auth: auth),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'favorites':
        context.push('/favorites');
      case 'self':
        _analyzeSelf(auth);
      case 'settings':
        context.go('/settings');
    }
  }

  void _analyzeSelf(AuthState auth) {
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

  void _showInfo() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) => const _InfoSheet(),
    );
  }

  void _shuffle() {
    setState(() => _shuffleSeed++);
  }

  List<String> _tagsFor(List<FeaturedUp> ups) {
    final List<String> tags = <String>['全部', _risingTag];
    for (final String tag in _tagOrder) {
      if (!tags.contains(tag) && ups.any((FeaturedUp up) => up.tag == tag)) {
        tags.add(tag);
      }
    }
    for (final FeaturedUp up in ups) {
      if (up.tag.isNotEmpty && !tags.contains(up.tag)) tags.add(up.tag);
    }
    return tags;
  }

  List<FeaturedUp> _filtered(FeaturedSnapshot data, String active) {
    final List<FeaturedUp> base = active == '全部'
        ? data.ups
        : data.ups
              .where((FeaturedUp up) => up.tag == active)
              .toList(growable: false);
    if (_shuffleSeed == 0 || base.length < 2) return base;
    final List<FeaturedUp> shuffled = List<FeaturedUp>.of(base);
    shuffled.shuffle(Random(_shuffleSeed * 7919 + active.hashCode));
    return shuffled;
  }

  void _selectTag(String tag, List<String> tags) {
    final int index = tags.indexOf(tag);
    if (index < 0) return;
    _lastActiveIndex = index;
    ref.read(featuredFilterProvider.notifier).select(tag);
    final PageController? controller = _pageController;
    if (controller != null && controller.hasClients) {
      controller.animateToPage(
        index,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<FeaturedSnapshot> snapshot = ref.watch(
      featuredSnapshotProvider,
    );
    final String selected = ref.watch(featuredFilterProvider);
    final AuthState auth = ref.watch(authProvider);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            _Header(
              input: _input,
              onSubmit: _submit,
              resolving: _resolving,
              auth: auth,
              onAccountTap: _openAccount,
            ),
            Expanded(
              child: snapshot.when<Widget>(
                data: (FeaturedSnapshot data) =>
                    _buildData(data, selected, auth.isLoggedIn),
                loading: () => const Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 64),
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                ),
                error: (Object error, StackTrace stack) =>
                    SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 36, 14, 40),
                        child: _ErrorNotice(
                          message: error is RelayException
                              ? error.message
                              : '推荐列表加载失败',
                          onRetry: () =>
                              ref.invalidate(featuredSnapshotProvider),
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

  Widget _buildData(FeaturedSnapshot data, String selected, bool loggedIn) {
    final List<String> tags = _tagsFor(data.ups);
    final String active = tags.contains(selected) ? selected : '全部';
    final int activeIndex = tags.indexOf(active);
    final PageController controller = _pageController ??= PageController(
      initialPage: activeIndex,
    );
    if (_lastActiveIndex != null &&
        _lastActiveIndex != activeIndex &&
        controller.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !controller.hasClients) return;
        controller.animateToPage(
          activeIndex,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      });
    }
    _lastActiveIndex = activeIndex;

    return Column(
      children: <Widget>[
        Container(
          height: 40,
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(
              bottom: BorderSide(color: AppColors.borderSoft, width: 0.7),
            ),
          ),
          child: _CategoryTabs(
            tags: tags,
            active: active,
            onTap: (String tag) => _selectTag(tag, tags),
          ),
        ),
        Expanded(
          child: PageView.builder(
            controller: controller,
            itemCount: tags.length,
            onPageChanged: (int index) {
              _lastActiveIndex = index;
              final String tag = tags[index];
              if (ref.read(featuredFilterProvider) != tag) {
                ref.read(featuredFilterProvider.notifier).select(tag);
              }
            },
            itemBuilder: (BuildContext context, int index) {
              final String tag = tags[index];
              if (tag == _risingTag) {
                return _RisingPage(
                  key: const PageStorageKey<String>('cat_rising'),
                  loggedIn: loggedIn,
                  onInfo: _showInfo,
                );
              }
              final List<FeaturedUp> list = _filtered(data, tag);
              return _CategoryPage(
                key: PageStorageKey<String>('cat_$tag'),
                tag: tag,
                list: list,
                loggedIn: loggedIn,
                onInfo: _showInfo,
                onShuffle: _shuffle,
              );
            },
          ),
        ),
      ],
    );
  }
}

class _CategoryPage extends StatefulWidget {
  const _CategoryPage({
    super.key,
    required this.tag,
    required this.list,
    required this.loggedIn,
    required this.onInfo,
    required this.onShuffle,
  });

  final String tag;
  final List<FeaturedUp> list;
  final bool loggedIn;
  final VoidCallback onInfo;
  final VoidCallback onShuffle;

  @override
  State<_CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<_CategoryPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return CustomScrollView(
      key: PageStorageKey<String>('scroll_${widget.tag}'),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: _SectionHeader(
            count: widget.list.length,
            canShuffle: widget.list.length > 4,
            onInfo: widget.onInfo,
            onShuffle: widget.onShuffle,
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 0),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisExtent: 144,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            delegate: SliverChildBuilderDelegate((
              BuildContext context,
              int index,
            ) {
              return _UpGridCard(
                up: widget.list[index],
                loggedIn: widget.loggedIn,
              );
            }, childCount: widget.list.length),
          ),
        ),
      ],
    );
  }
}

class _UpGridCard extends ConsumerWidget {
  const _UpGridCard({required this.up, required this.loggedIn});

  final FeaturedUp up;
  final bool loggedIn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<UpStat?> stat = ref.watch(upStatProvider(up.mid));
    return FeaturedCard(
      up: up,
      loggedIn: loggedIn,
      totalViews: stat.asData?.value?.view,
      totalViewsLoading: stat.isLoading,
      onTap: () => context.push(
        Uri(
          path: '/up/${up.mid}',
          queryParameters: <String, String>{'name': up.name},
        ).toString(),
      ),
    );
  }
}

enum _RisingMetric { all, fans, likes, interactions }

class _RisingPage extends ConsumerStatefulWidget {
  const _RisingPage({super.key, required this.loggedIn, required this.onInfo});

  final bool loggedIn;
  final VoidCallback onInfo;

  @override
  ConsumerState<_RisingPage> createState() => _RisingPageState();
}

class _RisingPageState extends ConsumerState<_RisingPage> {
  String _sector = '全部';
  _RisingMetric _metric = _RisingMetric.all;

  List<FeaturedUp> _seedFallback(List<RisingSeed> seeds) {
    return seeds
        .map(
          (RisingSeed seed) => FeaturedUp(
            mid: seed.mid,
            name: seed.name,
            tag: seed.tag,
            face: seed.face,
            fans: seed.fans,
            reason: seed.reason,
            archiveCount: seed.archiveCount,
            likes: seed.likes,
            badge: seed.badge,
          ),
        )
        .toList(growable: false);
  }

  double _snapshotDays(RisingSeed? seed, int nowSec) {
    if (seed == null || seed.snapshotAt <= 0) return 1;
    final double days = (nowSec - seed.snapshotAt) / 86400.0;
    return days < 1 ? 1 : days;
  }

  double _fanPerDay(FeaturedUp up, RisingSeed? seed, int nowSec) {
    if (seed == null || seed.fans <= 0 || up.fans <= 0) return 0;
    final int delta = max(0, up.fans - seed.fans);
    return delta / _snapshotDays(seed, nowSec);
  }

  String _fanMetricText(FeaturedUp up, RisingSeed? seed, int nowSec) {
    if (seed == null || seed.fans <= 0 || up.fans <= 0) {
      return '粉丝增量暂缺';
    }
    final int delta = max(0, up.fans - seed.fans);
    if (delta <= 0) return '暂无新增 · 追踪中';
    final int days = _snapshotDays(seed, nowSec).round();
    final String period = days <= 1 ? '较快照' : '近 $days 天';
    return '$period +${fmtCount(delta)}粉';
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<FeaturedUp>> upsAsync = ref.watch(risingUpsProvider);
    final AsyncValue<List<RisingSeed>> seedsAsync = ref.watch(
      risingSeedsProvider,
    );
    final List<RisingSeed> seeds =
        seedsAsync.asData?.value ?? const <RisingSeed>[];
    final List<FeaturedUp> ups = upsAsync.asData?.value ?? _seedFallback(seeds);
    final Map<String, RisingSeed> seedByMid = <String, RisingSeed>{
      for (final RisingSeed seed in seeds) seed.mid: seed,
    };

    final bool trackingInsights =
        _metric == _RisingMetric.likes || _metric == _RisingMetric.interactions;
    final AsyncValue<Map<String, RisingInsight>>? insightsAsync =
        trackingInsights ? ref.watch(risingInsightsProvider) : null;
    final Map<String, RisingInsight> insights =
        insightsAsync?.asData?.value ?? const <String, RisingInsight>{};

    final List<String> sectors = <String>['全部'];
    for (final RisingSeed seed in seeds) {
      if (seed.sector.isNotEmpty && !sectors.contains(seed.sector)) {
        sectors.add(seed.sector);
      }
    }
    final String sector = sectors.contains(_sector) ? _sector : '全部';
    final int nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    final List<FeaturedUp> filtered = ups
        .where(
          (FeaturedUp up) =>
              sector == '全部' || (seedByMid[up.mid]?.sector ?? '其他') == sector,
        )
        .toList();
    if (_metric == _RisingMetric.fans) {
      filtered.sort((FeaturedUp a, FeaturedUp b) {
        final int bySpeed = _fanPerDay(
          b,
          seedByMid[b.mid],
          nowSec,
        ).compareTo(_fanPerDay(a, seedByMid[a.mid], nowSec));
        return bySpeed != 0 ? bySpeed : b.fans.compareTo(a.fans);
      });
    } else if (_metric == _RisingMetric.likes) {
      filtered.sort(
        (FeaturedUp a, FeaturedUp b) => (insights[b.mid]?.likePerDay ?? -1)
            .compareTo(insights[a.mid]?.likePerDay ?? -1),
      );
    } else if (_metric == _RisingMetric.interactions) {
      filtered.sort(
        (FeaturedUp a, FeaturedUp b) => (insights[b.mid]?.interactPerDay ?? -1)
            .compareTo(insights[a.mid]?.interactPerDay ?? -1),
      );
    }

    String metricTextFor(FeaturedUp up) {
      switch (_metric) {
        case _RisingMetric.all:
          return '';
        case _RisingMetric.fans:
          return _fanMetricText(up, seedByMid[up.mid], nowSec);
        case _RisingMetric.likes:
          final RisingInsight? ins = insights[up.mid];
          if (ins == null || !ins.hasData) {
            return (insightsAsync?.isLoading ?? false) ? '正在统计近期点赞…' : '近作数据暂缺';
          }
          return '日均赞 ${fmtCount(ins.likePerDay.round())} · 赞播比 ${(ins.likeRate * 100).toStringAsFixed(0)}%';
        case _RisingMetric.interactions:
          final RisingInsight? ins = insights[up.mid];
          if (ins == null || !ins.hasData) {
            return (insightsAsync?.isLoading ?? false) ? '正在统计近期互动…' : '近作数据暂缺';
          }
          return '日均互动 ${fmtCount(ins.interactPerDay.round())} · 互动率 ${(ins.interactRate * 100).toStringAsFixed(0)}%';
      }
    }

    final bool busy = upsAsync.isLoading || (insightsAsync?.isLoading ?? false);

    return CustomScrollView(
      key: const PageStorageKey<String>('scroll_rising'),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: _SectionHeader(
            title: '新晋 / 涨粉 UP 主',
            count: ups.isNotEmpty ? ups.length : seeds.length,
            canShuffle: false,
            onInfo: widget.onInfo,
            onShuffle: () {},
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: _RisingToolbar(
              sectors: sectors,
              sector: sector,
              metric: _metric,
              busy: busy,
              onSector: (String value) => setState(() => _sector = value),
              onMetric: (_RisingMetric value) =>
                  setState(() => _metric = value),
            ),
          ),
        ),
        if (filtered.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: Text(
                  '这个分区暂时没有新晋 UP 主',
                  style: TextStyle(fontSize: 12, color: AppColors.tertiary),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 0),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisExtent: 86,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              delegate: SliverChildBuilderDelegate((
                BuildContext context,
                int index,
              ) {
                final FeaturedUp up = filtered[index];
                return RisingCard(
                  up: up,
                  note: metricTextFor(up),
                  onTap: () => context.push(
                    Uri(
                      path: '/up/${up.mid}',
                      queryParameters: <String, String>{'name': up.name},
                    ).toString(),
                  ),
                );
              }, childCount: filtered.length),
            ),
          ),
        if (upsAsync.hasError && !upsAsync.hasValue)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Center(
                child: TextButton(
                  onPressed: () => ref.invalidate(risingUpsProvider),
                  child: const Text(
                    '实时资料刷新失败，点击重试',
                    style: TextStyle(fontSize: 11.5),
                  ),
                ),
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

class _RisingToolbar extends StatelessWidget {
  const _RisingToolbar({
    required this.sectors,
    required this.sector,
    required this.metric,
    required this.busy,
    required this.onSector,
    required this.onMetric,
  });

  final List<String> sectors;
  final String sector;
  final _RisingMetric metric;
  final bool busy;
  final ValueChanged<String> onSector;
  final ValueChanged<_RisingMetric> onMetric;

  static const Map<_RisingMetric, String> _labels = <_RisingMetric, String>{
    _RisingMetric.all: '综合',
    _RisingMetric.fans: '涨粉快',
    _RisingMetric.likes: '点赞快',
    _RisingMetric.interactions: '互动快',
  };

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 30,
      child: Row(
        children: <Widget>[
          _SectorPicker(sectors: sectors, sector: sector, onSelected: onSector),
          const SizedBox(width: 12),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: <Widget>[
                  for (final MapEntry<_RisingMetric, String> entry
                      in _labels.entries)
                    _RisingMetricTab(
                      label: entry.value,
                      selected: metric == entry.key,
                      onTap: () => onMetric(entry.key),
                    ),
                ],
              ),
            ),
          ),
          if (busy)
            const Padding(
              padding: EdgeInsets.only(left: 4),
              child: SizedBox(
                width: 11,
                height: 11,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  color: AppColors.tertiary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SectorPicker extends StatelessWidget {
  const _SectorPicker({
    required this.sectors,
    required this.sector,
    required this.onSelected,
  });

  final List<String> sectors;
  final String sector;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      initialValue: sector,
      onSelected: onSelected,
      tooltip: '按分区筛选',
      position: PopupMenuPosition.under,
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 4,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.borderSoft, width: 0.8),
      ),
      padding: EdgeInsets.zero,
      itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
        for (final String item in sectors)
          PopupMenuItem<String>(
            value: item,
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 16,
                  child: item == sector
                      ? const Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: AppColors.pinkDark,
                        )
                      : null,
                ),
                const SizedBox(width: 4),
                Text(
                  item == '全部' ? '全部分区' : item,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: item == sector
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: item == sector ? AppColors.pinkDark : AppColors.ink,
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        height: 28,
        padding: const EdgeInsets.only(left: 10, right: 4),
        decoration: BoxDecoration(
          color: AppColors.surfaceSoft,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              sector == '全部' ? '全部分区' : sector,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.ink,
                height: 1.15,
              ),
            ),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: AppColors.muted,
            ),
          ],
        ),
      ),
    );
  }
}

class _RisingMetricTab extends StatelessWidget {
  const _RisingMetricTab({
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
        padding: const EdgeInsets.only(right: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? AppColors.pinkDark : AppColors.muted,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 4),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: selected ? 16 : 0,
              height: 2,
              decoration: BoxDecoration(
                color: AppColors.pink,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.input,
    required this.onSubmit,
    required this.resolving,
    required this.auth,
    required this.onAccountTap,
  });

  final TextEditingController input;
  final VoidCallback onSubmit;
  final bool resolving;
  final AuthState auth;
  final VoidCallback onAccountTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        children: <Widget>[
          SizedBox(
            height: 36,
            child: Row(
              children: <Widget>[
                const BrandLogo(size: 28, style: BrandLogoStyle.markOnLight),
                const SizedBox(width: 8),
                RichText(
                  text: const TextSpan(
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.7,
                      color: AppColors.ink,
                      height: 1.1,
                    ),
                    children: <InlineSpan>[
                      TextSpan(text: 'UP主'),
                      TextSpan(
                        text: '解析',
                        style: TextStyle(color: AppColors.pink),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                _AccountButton(auth: auth, onTap: onAccountTap),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 46,
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
            decoration: BoxDecoration(
              color: AppColors.surfaceSoft,
              borderRadius: BorderRadius.circular(100),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: input,
                    textInputAction: TextInputAction.search,
                    textAlignVertical: TextAlignVertical.center,
                    onSubmitted: (_) => onSubmit(),
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.2,
                      color: AppColors.ink,
                    ),
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: '粘贴主页链接 / UID / BV 号',
                      hintStyle: TextStyle(
                        fontSize: 12.5,
                        height: 1.2,
                        color: AppColors.tertiary,
                      ),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 11,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                FilledButton(
                  onPressed: resolving ? null : onSubmit,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.pink,
                    disabledBackgroundColor: const Color(0xFFF8B6CB),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(60, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                    elevation: 0,
                  ),
                  child: resolving
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('解析'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountButton extends StatelessWidget {
  const _AccountButton({required this.auth, required this.onTap});

  final AuthState auth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (!auth.isLoggedIn) {
      return Material(
        color: AppColors.pinkSoft,
        borderRadius: BorderRadius.circular(100),
        child: InkWell(
          borderRadius: BorderRadius.circular(100),
          onTap: onTap,
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.login_rounded, size: 15, color: AppColors.pinkDark),
                SizedBox(width: 3),
                Text(
                  '登录',
                  style: TextStyle(
                    fontSize: 11.8,
                    fontWeight: FontWeight.w700,
                    color: AppColors.pinkDark,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Tooltip(
      message: auth.uname.isEmpty ? '我的账号' : auth.uname,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: _UserAvatar(face: auth.face, name: auth.uname, size: 32),
        ),
      ),
    );
  }
}

class _UserAvatar extends StatelessWidget {
  const _UserAvatar({
    required this.face,
    required this.name,
    required this.size,
  });

  final String face;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final String initial = name.isEmpty ? 'U' : name.substring(0, 1);
    return ClipOval(
      child: Container(
        width: size,
        height: size,
        color: const Color(0xFFEAEEF2),
        alignment: Alignment.center,
        child: face.isEmpty
            ? _fallback(initial)
            : CachedImage(
                face,
                width: size,
                height: size,
                fit: BoxFit.cover,
                cacheWidth: (size * 3).round(),
                placeholderBuilder: (BuildContext context) =>
                    _fallback(initial),
                errorBuilder:
                    (BuildContext context, Object error, StackTrace? stack) {
                      return _fallback(initial);
                    },
              ),
      ),
    );
  }

  Widget _fallback(String initial) {
    return Text(
      initial,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w800,
        color: AppColors.muted,
      ),
    );
  }
}

class _CategoryTabs extends StatefulWidget {
  const _CategoryTabs({
    required this.tags,
    required this.active,
    required this.onTap,
  });

  final List<String> tags;
  final String active;
  final ValueChanged<String> onTap;

  @override
  State<_CategoryTabs> createState() => _CategoryTabsState();
}

class _CategoryTabsState extends State<_CategoryTabs> {
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _tagKeys = <String, GlobalKey>{};

  @override
  void didUpdateWidget(covariant _CategoryTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active ||
        oldWidget.tags.length != widget.tags.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _revealTag(widget.active);
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _revealTag(String tag) {
    if (!mounted) return;
    final BuildContext? tagContext = _tagKeys[tag]?.currentContext;
    if (tagContext == null) return;
    Scrollable.ensureVisible(
      tagContext,
      alignment: 0.5,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  void _handleTap(String tag) {
    widget.onTap(tag);
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealTag(tag));
  }

  @override
  Widget build(BuildContext context) {
    _tagKeys.removeWhere(
      (String tag, GlobalKey key) => !widget.tags.contains(tag),
    );
    return SingleChildScrollView(
      key: const ValueKey<String>('featured-category-tabs'),
      controller: _scrollController,
      physics: const BouncingScrollPhysics(),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: <Widget>[
          for (final String tag in widget.tags)
            Material(
              key: _tagKeys.putIfAbsent(tag, () => GlobalKey()),
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _handleTap(tag),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Text(
                        tag,
                        style: TextStyle(
                          fontSize: 13.2,
                          fontWeight: tag == widget.active
                              ? FontWeight.w800
                              : FontWeight.w500,
                          color: tag == widget.active
                              ? AppColors.pinkDark
                              : AppColors.muted,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 4),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        width: tag == widget.active ? 18 : 0,
                        height: 3,
                        decoration: BoxDecoration(
                          color: AppColors.pink,
                          borderRadius: BorderRadius.circular(100),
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

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.count,
    required this.canShuffle,
    required this.onInfo,
    required this.onShuffle,
    this.title = '头部 UP 主',
  });

  final String title;
  final int count;
  final bool canShuffle;
  final VoidCallback onInfo;
  final VoidCallback onShuffle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
      child: Row(
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
              height: 1.2,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '$count 位',
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppColors.tertiary,
              height: 1.2,
            ),
          ),
          const SizedBox(width: 2),
          Material(
            color: Colors.transparent,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onInfo,
              child: const Padding(
                padding: EdgeInsets.all(5),
                child: Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: AppColors.tertiary,
                ),
              ),
            ),
          ),
          const Spacer(),
          if (canShuffle)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onShuffle,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 5, vertical: 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.shuffle_rounded,
                      size: 14,
                      color: AppColors.muted,
                    ),
                    SizedBox(width: 3),
                    Text(
                      '换一批',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.muted,
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _AccountSheet extends StatelessWidget {
  const _AccountSheet({required this.auth});

  final AuthState auth;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(100),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                _UserAvatar(face: auth.face, name: auth.uname, size: 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        auth.uname.isEmpty ? '已登录账号' : auth.uname,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'UID ${auth.dedeUserId} · 登录状态已保存在本机',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.tertiary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _SheetAction(
              icon: Icons.bookmark_rounded,
              title: '我的收藏',
              subtitle: '查看收藏夹，发现里面的 UP 主',
              onTap: () => Navigator.of(context).pop('favorites'),
            ),
            const SizedBox(height: 8),
            _SheetAction(
              icon: Icons.troubleshoot_rounded,
              title: '分析我自己',
              subtitle: '直接拆解当前账号的创作画像',
              onTap: () => Navigator.of(context).pop('self'),
            ),
            const SizedBox(height: 8),
            _SheetAction(
              icon: Icons.tune_rounded,
              title: '设置',
              subtitle: '缓存、字幕偏好与关于',
              onTap: () => Navigator.of(context).pop('settings'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetAction extends StatelessWidget {
  const _SheetAction({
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
      color: AppColors.surfaceSoft,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.pinkSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 19, color: AppColors.pinkDark),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppColors.tertiary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppColors.tertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoSheet extends StatelessWidget {
  const _InfoSheet();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(100),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              '头部 UP 主与新晋榜怎么选？',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              '头部名单从 8 个分区各挑选 10 位有代表性的头部账号，共 80 位（影视飓风只保留主账号，不再混入矩阵子账号）；左右滑动页面即可切换分类。「新晋/涨粉」分类收录 40 位创作者：2025 百大新面孔、年度新人，以及 2026-12 B 站热门榜中近期表现突出的成长型 UP 主，游戏 / 知识 / 科技 / 动画 / 生活五个分区各 8 位；可用分区下拉和「综合 / 涨粉快 / 点赞快 / 互动快」看榜，头像、粉丝与获赞会实时刷新。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.65,
                color: AppColors.muted,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              '头部名单的头像、粉丝与获赞为 2026-12 离线快照；新晋榜与进入 UP 主页后会读取实时公开数据，加载前先展示离线快照。涨粉快按当前粉丝较快照的增量排序，新加入的成长型 UP 从首次记录（2026-12-22）起开始追踪；点赞快 / 互动快在切换到对应榜单时读取最近 2 条投稿的公开互动统计（点赞、投币、收藏、评论、弹幕、分享），按发布时间折算成日均值排序。',
              style: TextStyle(
                fontSize: 11,
                height: 1.55,
                color: AppColors.tertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorNotice extends StatelessWidget {
  const _ErrorNotice({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: <Widget>[
          Text(
            message,
            style: const TextStyle(fontSize: 13, color: AppColors.muted),
          ),
          const SizedBox(height: 10),
          TextButton(onPressed: onRetry, child: const Text('重新加载')),
        ],
      ),
    );
  }
}
