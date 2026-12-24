import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/ai_package/presentation/ai_package_page.dart';
import '../features/benchmark/domain/collection.dart';
import '../features/benchmark/presentation/benchmark_page.dart';
import '../features/benchmark/presentation/collection_detail_page.dart';
import '../features/danmaku/presentation/danmaku_analysis_page.dart';
import '../features/favorites/presentation/favorites_folder_page.dart';
import '../features/favorites/presentation/favorites_page.dart';
import '../features/featured/presentation/featured_page.dart';
import '../features/music/presentation/music_library_page.dart';
import '../features/settings/presentation/asr_settings_page.dart';
import '../features/settings/presentation/settings_page.dart';
import '../features/subtitle/presentation/subtitle_viewer_page.dart';
import '../shell/home_shell.dart';

GoRouter createAppRouter() {
  return GoRouter(
    initialLocation: '/',
    routes: <RouteBase>[
      ShellRoute(
        builder: (BuildContext context, GoRouterState state, Widget child) {
          return HomeShell(currentPath: state.uri.path, child: child);
        },
        routes: <RouteBase>[
          GoRoute(
            path: '/',
            builder: (BuildContext context, GoRouterState state) =>
                const FeaturedPage(),
          ),
          GoRoute(
            path: '/packages',
            builder: (BuildContext context, GoRouterState state) =>
                const AiPackagePage(),
          ),
          GoRoute(
            path: '/music',
            builder: (BuildContext context, GoRouterState state) =>
                const MusicLibraryPage(),
          ),
          GoRoute(
            path: '/settings',
            builder: (BuildContext context, GoRouterState state) =>
                const SettingsPage(),
          ),
        ],
      ),
      GoRoute(
        path: '/settings/asr',
        builder: (BuildContext context, GoRouterState state) =>
            const AsrSettingsPage(),
      ),
      GoRoute(
        path: '/favorites',
        builder: (BuildContext context, GoRouterState state) =>
            const FavoritesPage(),
      ),
      GoRoute(
        path: '/favorites/:mediaId',
        builder: (BuildContext context, GoRouterState state) {
          return FavoritesFolderPage(
            mediaId: int.tryParse(state.pathParameters['mediaId'] ?? '') ?? 0,
            initialTitle: state.uri.queryParameters['title'] ?? '',
            initialCount:
                int.tryParse(state.uri.queryParameters['count'] ?? '') ?? 0,
          );
        },
      ),
      GoRoute(
        path: '/subtitle/:bvid',
        builder: (BuildContext context, GoRouterState state) {
          return SubtitleViewerPage(
            bvid: state.pathParameters['bvid'] ?? '',
            initialTitle: state.uri.queryParameters['title'] ?? '',
          );
        },
      ),
      GoRoute(
        path: '/danmaku/:bvid',
        builder: (BuildContext context, GoRouterState state) {
          return DanmakuAnalysisPage(
            bvid: state.pathParameters['bvid'] ?? '',
            initialTitle: state.uri.queryParameters['title'] ?? '',
          );
        },
      ),
      GoRoute(
        path: '/up/:mid/collection',
        builder: (BuildContext context, GoRouterState state) {
          final Object? extra = state.extra;
          if (extra is! CollectionInfo) {
            return Scaffold(
              appBar: AppBar(title: const Text('合集详情')),
              body: const Center(child: Text('合集信息已失效，请返回重试')),
            );
          }
          return CollectionDetailPage(
            mid: state.pathParameters['mid'] ?? '',
            collection: extra,
          );
        },
      ),
      GoRoute(
        path: '/up/:mid',
        builder: (BuildContext context, GoRouterState state) {
          return BenchmarkPage(
            mid: state.pathParameters['mid'] ?? '',
            initialName: state.uri.queryParameters['name'],
          );
        },
      ),
    ],
  );
}

final routerProvider = Provider<GoRouter>((Ref ref) => createAppRouter());
