import 'package:bili_benchmark/features/subtitle/presentation/audio_player_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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

  Map<String, dynamic> state() => <String, dynamic>{
    'loaded': true,
    'positionMs': positionMs,
    'durationMs': 60000,
    'playing': playing,
    'completed': false,
    'speed': speed,
  };

  setUp(() {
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

  testWidgets('音频播放页支持播放、倍速、跳转与导出副本', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: AudioPlayerPage(
          audioPath: '/tmp/test.m4a',
          title: '测试音频',
          owner: '测试 UP',
          cover: '',
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.text('音频播放'), findsOneWidget);
    expect(find.text('测试音频'), findsOneWidget);
    expect(find.text('0:00'), findsOneWidget);
    expect(find.text('1:00'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    await tester.pump(const Duration(milliseconds: 20));
    expect(calls.any((MethodCall c) => c.method == 'play'), isTrue);
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);

    await tester.tap(find.text('1.0×'));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('1.25×'), findsOneWidget);
    expect(calls.any((MethodCall c) => c.method == 'setSpeed'), isTrue);

    await tester.tap(find.text('保存到本地'));
    await tester.pump(const Duration(milliseconds: 20));
    final MethodCall saveCall = calls.firstWhere(
      (MethodCall c) => c.method == 'saveFileToDownloads',
    );
    final Map<dynamic, dynamic> args =
        saveCall.arguments as Map<dynamic, dynamic>;
    expect(args['fileName'], '测试音频_音频.m4a');
    expect(args['mimeType'], 'audio/mp4');
    expect(args['sourcePath'], '/tmp/test.m4a');
    expect(find.textContaining('已保存到 下载/UP主解析/测试音频_音频.m4a'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 20));
    expect(calls.any((MethodCall c) => c.method == 'stop'), isTrue);
  });
}
