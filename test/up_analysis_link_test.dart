import 'package:bili_benchmark/core/widgets/up_analysis_link.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('字幕与弹幕页的 UP 主分析入口可跳转到 UP 主解析页', (WidgetTester tester) async {
    final GoRouter router = GoRouter(
      initialLocation: '/subtitle/BV1test',
      routes: <RouteBase>[
        GoRoute(
          path: '/subtitle/:bvid',
          builder: (BuildContext context, GoRouterState state) =>
              const Scaffold(body: UpAnalysisLink(mid: '946974', name: '影视飓风')),
        ),
        GoRoute(
          path: '/up/:mid',
          builder: (BuildContext context, GoRouterState state) => Scaffold(
            body: Text(
              '${state.pathParameters['mid']}|${state.uri.queryParameters['name']}',
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('UP 主分析'));
    await tester.pumpAndSettle();

    expect(find.text('946974|影视飓风'), findsOneWidget);
  });
}