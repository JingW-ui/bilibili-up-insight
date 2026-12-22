import 'package:bili_benchmark/core/storage/preferences.dart';
import 'package:bili_benchmark/features/subtitle/presentation/audio_player_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel playerChannel = MethodChannel(
    'com.jingwui.bili_benchmark/audio_player',
  );
  const MethodChannel filesChannel = MethodChannel(
    'com.jingwui.bili_benchmark/files',
  );
  final List<MethodCall> calls = <MethodCall>[];
  bool playing = false;
  int positionMs = 0;
  double speed = 1.0;
  late SharedPreferences prefs;

  Map<String, dynamic> state() => <String, dynamic>{
    'loaded': true,
    'positionMs': positionMs,
    'durationMs': 60000,
    'playing': playing,
    'completed': false,
    'speed': speed,
  };

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
    calls.clear();
    playing = false;
    positionMs = 0;
    speed = 1.0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(playerChannel, (MethodCall call) async {
          calls.add(call);
          switch (call.method) {
            case 'load':
              return state();
            case 'play':
              playing = true;
              return state();
            case 'pause':
              playing = false;
              return state();
            case 'seek':
              positionMs =
                  ((call.arguments as Map<dynamic, dynamic>)['positionMs']
                          as num)
                      .toInt();
              return state();
            case 'setSpeed':
              speed =
                  ((call.arguments as Map<dynamic, dynamic>)['speed'] as num)
                      .toDouble();
              return state();
            case 'state':
              return state();
            case 'stop':
              return true;
          }
          return null;
        });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(filesChannel, (MethodCall call) async {
          calls.add(call);
          final Map<dynamic, dynamic> args =
              call.arguments as Map<dynamic, dynamic>;
          return '下载/UP主解析/${args['fileName']}';
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(playerChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(filesChannel, null);
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pump(const Duration(milliseconds: 30));
  }

  testWidgets('音频播放页自动播放并支持暂停、倍速、喜欢与菜单导出', (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const MaterialApp(
          home: AudioPlayerPage(
            audioPath: '/tmp/test.m4a',
            title: '测试音频',
            owner: '测试 UP',
            cover: '',
          ),
        ),
      ),
    );
    await settle(tester);

    expect(find.text('正在播放'), findsOneWidget);
    expect(find.text('测试音频'), findsOneWidget);
    expect(find.text('测试 UP'), findsOneWidget);
    expect(find.text('0:00'), findsOneWidget);
    expect(find.text('1:00'), findsOneWidget);
    expect(calls.any((MethodCall c) => c.method == 'load'), isTrue);
    expect(calls.any((MethodCall c) => c.method == 'play'), isTrue);
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);

    // 暂停后主按钮变成播放，再次点击继续播放。
    await tester.tap(find.byIcon(Icons.pause_rounded));
    await settle(tester);
    expect(calls.where((MethodCall c) => c.method == 'pause'), isNotEmpty);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    await settle(tester);
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);

    // 喜欢状态可以切换。
    expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.favorite_border_rounded));
    await settle(tester);
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);

    // 倍速循环。
    await tester.tap(find.text('1.0×'));
    await settle(tester);
    expect(find.text('1.25×'), findsOneWidget);
    expect(calls.any((MethodCall c) => c.method == 'setSpeed'), isTrue);

    // 导出收进右上角更多菜单。
    expect(find.text('保存到本地'), findsNothing);
    await tester.tap(find.byTooltip('更多'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('保存到本地'), findsOneWidget);
    await tester.tap(find.text('保存到本地'));
    await settle(tester);
    final MethodCall saveCall = calls.firstWhere(
      (MethodCall c) => c.method == 'saveFileToDownloads',
    );
    final Map<dynamic, dynamic> args =
        saveCall.arguments as Map<dynamic, dynamic>;
    expect(args['fileName'], '测试音频_音频.m4a');
    expect(args['mimeType'], 'audio/mp4');
    expect(args['sourcePath'], '/tmp/test.m4a');
    expect(find.textContaining('已保存到 下载/UP主解析/测试音频_音频.m4a'), findsOneWidget);

    // 离开播放页不再停止播放，由全局控制器与迷你播放条承接。
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 30));
    expect(calls.any((MethodCall c) => c.method == 'stop'), isFalse);
  });

  testWidgets('更多菜单可以结束播放并停止原生播放器', (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const MaterialApp(
          home: AudioPlayerPage(
            audioPath: '/tmp/test.m4a',
            title: '测试音频',
            owner: '测试 UP',
          ),
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.byTooltip('更多'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('结束播放'));
    await settle(tester);
    expect(calls.any((MethodCall c) => c.method == 'stop'), isTrue);
    expect(find.text('还没有正在播放的内容'), findsOneWidget);
  });
}
