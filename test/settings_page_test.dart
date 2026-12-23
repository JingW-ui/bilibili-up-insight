import 'package:bili_benchmark/core/network/relay_client.dart';
import 'package:bili_benchmark/core/storage/preferences.dart';
import 'package:bili_benchmark/features/settings/presentation/settings_page.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRelayClient extends RelayClient {
  _FakeRelayClient({this.code = 0}) : super(dio: Dio());

  final int? code;
  int navCalls = 0;

  @override
  Future<Map<String, dynamic>> getRaw(
    String kind,
    String path, {
    Map<String, dynamic>? query,
    String? rawQuery,
    bool auth = true,
    String? cookieOverride,
    Duration? timeout,
  }) async {
    navCalls++;
    return <String, dynamic>{'code': code, 'message': 'ok'};
  }
}

Future<_FakeRelayClient> _pumpSettings(
  WidgetTester tester, {
  int? relayCode = 0,
}) async {
  tester.view.physicalSize = const Size(1080, 2560);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues(<String, Object>{});
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  PackageInfo.setMockInitialValues(
    appName: 'UP主解析',
    packageName: 'com.jingwui.bili_benchmark',
    version: '9.9.9',
    buildNumber: '1',
    buildSignature: '',
  );
  final _FakeRelayClient relay = _FakeRelayClient(code: relayCode);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        relayClientProvider.overrideWithValue(relay),
      ],
      child: const MaterialApp(home: SettingsPage()),
    ),
  );
  await tester.pumpAndSettle();
  return relay;
}

Future<void> _scrollTo(WidgetTester tester, String text) async {
  final Finder finder = find.text(text);
  await tester.scrollUntilVisible(
    finder,
    220,
    scrollable: find.byType(Scrollable).first,
  );
  // ListView 的预构建缓存可能已包含屏幕外的条目，确保真正滚入视口后再点击。
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('设置页展示未登录卡片、分组与动态版本号', (WidgetTester tester) async {
    final _FakeRelayClient relay = await _pumpSettings(tester);

    expect(relay.navCalls, 1);
    expect(find.text('未登录 B 站账号'), findsOneWidget);
    expect(find.text('B 站登录'), findsOneWidget);
    expect(find.text('缓存与数据'), findsOneWidget);
    expect(find.text('字幕分析默认条数'), findsOneWidget);
    expect(find.text('10 条'), findsOneWidget);

    await _scrollTo(tester, 'v9.9.9 · 个人自用 Android 版');
    expect(find.text('v9.9.9 · 个人自用 Android 版'), findsOneWidget);
    expect(find.text('已连接 · 阿里云 FC'), findsOneWidget);
  });

  testWidgets('选择字幕分析默认条数后持久化并更新页面', (WidgetTester tester) async {
    final _FakeRelayClient relay = await _pumpSettings(tester);
    expect(relay.navCalls, 1);

    await tester.tap(find.text('字幕分析默认条数'));
    await tester.pumpAndSettle();
    expect(find.text('最近 10 条投稿'), findsOneWidget);
    expect(find.text('最近 30 条投稿'), findsOneWidget);
    expect(find.text('最近 50 条投稿'), findsOneWidget);

    await tester.tap(find.text('最近 30 条投稿'));
    await tester.pumpAndSettle();

    expect(find.text('最近 30 条投稿'), findsNothing);
    expect(find.text('进入 UP 主解析页时默认选中最近 30 条'), findsOneWidget);
    expect(find.text('30 条'), findsOneWidget);
    expect(find.text('字幕分析默认条数已设为最近 30 条'), findsOneWidget);

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('bili_sub_default_count_v1'), 30);
  });

  testWidgets('关于弹层展示版本号与数据说明', (WidgetTester tester) async {
    await _pumpSettings(tester);

    await _scrollTo(tester, '关于 UP主解析');
    await tester.tap(find.text('关于 UP主解析'));
    await tester.pumpAndSettle();

    expect(find.text('知道了'), findsOneWidget);
    expect(find.text('数据来自 B 站公开接口与现有阿里云 FC 中继'), findsOneWidget);
    // 设置行与弹层各展示一次版本副标题
    expect(find.text('v9.9.9 · 个人自用 Android 版'), findsNWidgets(2));

    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.text('知道了'), findsNothing);
  });

  testWidgets('中继服务弹层展示连接状态并支持重新检测', (WidgetTester tester) async {
    final _FakeRelayClient relay = await _pumpSettings(tester);
    expect(relay.navCalls, 1);

    await _scrollTo(tester, '中继服务');
    await tester.tap(find.text('中继服务'));
    await tester.pumpAndSettle();

    expect(find.text('已连接'), findsOneWidget);
    expect(find.text('重新检测'), findsOneWidget);
    expect(find.text('复制地址'), findsOneWidget);

    await tester.tap(find.text('重新检测'));
    await tester.pumpAndSettle();

    expect(relay.navCalls, 2);
    expect(find.text('重新检测'), findsNothing);
    expect(find.text('已连接 · 阿里云 FC'), findsOneWidget);
  });
}
