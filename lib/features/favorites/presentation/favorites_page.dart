import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/auth/auth_state.dart';
import '../../../core/network/relay_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/presentation/bilibili_login_page.dart';
import '../../benchmark/presentation/widgets/bench_widgets.dart';
import '../data/favorites_repository.dart';
import '../domain/fav_models.dart';
import '../../../core/widgets/cached_image.dart';

class FavoritesPage extends ConsumerStatefulWidget {
  const FavoritesPage({super.key});

  @override
  ConsumerState<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends ConsumerState<FavoritesPage> {
  List<FavFolder> _folders = const <FavFolder>[];
  bool _loading = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (_loading) return;
    final AuthState auth = ref.read(authProvider);
    if (!auth.isLoggedIn) {
      setState(() {
        _folders = const <FavFolder>[];
        _error = '';
      });
      return;
    }
    final String mid = auth.dedeUserId;
    if (mid.isEmpty) {
      setState(() {
        _loading = false;
        _error = '登录信息里缺少 UID，请在设置页重新登录后再试';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final List<FavFolder> list = await ref
          .read(favoritesRepositoryProvider)
          .fetchFolders(mid);
      if (!mounted) return;
      setState(() {
        _folders = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is RelayException ? e.message : '$e';
      });
    }
  }

  Future<void> _login() async {
    final bool ok = await showBilibiliLogin(context);
    if (!mounted) return;
    if (ok) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final AuthState auth = ref.watch(authProvider);
    ref.listen<AuthState>(authProvider, (AuthState? prev, AuthState next) {
      if ((prev?.cookieHeader ?? '') != next.cookieHeader) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _load());
      }
    });

    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: const Text('我的收藏'),
        actions: <Widget>[
          if (auth.isLoggedIn)
            IconButton(
              tooltip: '刷新',
              onPressed: _loading ? null : _load,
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
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 60),
          children: <Widget>[
            if (!auth.isLoggedIn) ...<Widget>[
              const SizedBox(height: 12),
              NoticePanel(
                icon: Icons.lock_outline_rounded,
                text: 'B 站个人收藏夹需要登录后才能查看。登录后会列出你创建的全部收藏夹，进入后可查看收藏视频并分析其中的 UP 主。',
                actionLabel: '登录 B 站',
                onAction: _login,
              ),
            ] else ...<Widget>[
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: AppColors.pinkSoft,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: <Widget>[
                    const Icon(
                      Icons.bookmarks_rounded,
                      size: 22,
                      color: AppColors.pinkDark,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '${auth.uname.isEmpty ? 'B 站用户' : auth.uname} 的收藏夹',
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.ink,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _loading
                                ? '正在读取收藏夹列表…'
                                : '共 ${_folders.length} 个收藏夹 · 进入收藏夹可查看视频并分析 UP 主',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.muted,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              if (_loading && _folders.isEmpty)
                const InfoPanel(
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      ),
                      SizedBox(width: 10),
                      Text(
                        '正在读取收藏夹列表…',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                )
              else if (_error.isNotEmpty)
                NoticePanel(
                  icon: Icons.error_outline_rounded,
                  text: _error,
                  actionLabel: _error.contains('登录') ? '重新登录' : '重试',
                  onAction: _error.contains('登录')
                      ? () async {
                          await _login();
                        }
                      : _load,
                  isError: true,
                )
              else if (_folders.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 30),
                  child: Column(
                    children: <Widget>[
                      Icon(
                        Icons.folder_open_rounded,
                        size: 42,
                        color: AppColors.border,
                      ),
                      SizedBox(height: 10),
                      Text(
                        '还没有创建收藏夹',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      SizedBox(height: 5),
                      Text(
                        '在 B 站收藏几个视频后，回到这里刷新即可看到。',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.tertiary,
                        ),
                      ),
                    ],
                  ),
                )
              else
                for (final FavFolder f in _folders) ...<Widget>[
                  _FolderCard(
                    folder: f,
                    onTap: () => context.push(
                      Uri(
                        path: '/favorites/${f.id}',
                        queryParameters: <String, String>{
                          if (f.title.isNotEmpty) 'title': f.title,
                          'count': '${f.mediaCount}',
                        },
                      ).toString(),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
            ],
          ],
        ),
      ),
    );
  }
}

class _FolderCard extends StatelessWidget {
  const _FolderCard({required this.folder, required this.onTap});

  final FavFolder folder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceSoft,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
          child: Row(
            children: <Widget>[
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: AppColors.pinkSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                clipBehavior: Clip.antiAlias,
                alignment: Alignment.center,
                child: folder.cover.isNotEmpty
                    ? CachedImage(
                        folder.cover,
                        width: 54,
                        height: 54,
                        fit: BoxFit.cover,
                        errorBuilder:
                            (BuildContext c, Object e, StackTrace? s) =>
                                const Icon(
                                  Icons.bookmark_rounded,
                                  size: 25,
                                  color: AppColors.pinkDark,
                                ),
                      )
                    : const Icon(
                        Icons.bookmark_rounded,
                        size: 25,
                        color: AppColors.pinkDark,
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      folder.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${fmtCount(folder.mediaCount)} 条视频 · 点击查看并分析其中的 UP 主',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.chevron_right_rounded,
                size: 22,
                color: AppColors.tertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
