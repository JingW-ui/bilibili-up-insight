import 'dart:convert';

import 'package:bili_benchmark/core/storage/preferences.dart';
import 'package:bili_benchmark/features/benchmark/domain/subtitle_analysis.dart';
import 'package:bili_benchmark/features/subtitle/data/subtitle_extract_repository.dart';
import 'package:bili_benchmark/features/subtitle/domain/subtitle_document.dart';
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

  void usePhoneViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('音频播放页自动播放并支持暂停、倍速、喜欢与菜单导出', (WidgetTester tester) async {
    usePhoneViewport(tester);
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
    expect(find.text('暂无歌词'), findsOneWidget);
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
    usePhoneViewport(tester);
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

  testWidgets('播放页展示同步歌词，支持展开全屏歌词与点击定位', (WidgetTester tester) async {
    usePhoneViewport(tester);
    const SubtitleTrackOption track = SubtitleTrackOption(
      lan: 'zh-CN',
      lanDoc: '中文（自动生成）',
      isAi: true,
      subtitleUrl: 'https://example.invalid/sub.json',
    );
    const SubtitleDocument doc = SubtitleDocument(
      bvid: 'BV1lyrics',
      title: '测试歌词',
      owner: '测试 UP',
      cover: '',
      duration: 60,
      track: track,
      cues: <SubtitleCue>[
        SubtitleCue(from: 0, to: 3, content: '第一句，歌词！'),
        SubtitleCue(from: 3, to: 6, content: '第二句歌词。'),
        SubtitleCue(from: 6, to: 9, content: '（掌声）'),
        SubtitleCue(from: 9, to: 12, content: '第三句歌词……'),
        SubtitleCue(from: 12, to: 15, content: '第四句歌词'),
        SubtitleCue(from: 15, to: 18, content: '第五句歌词'),
        SubtitleCue(from: 18, to: 21, content: '第六句歌词'),
      ],
    );
    const SubtitleSource source = SubtitleSource(
      bvid: 'BV1lyrics',
      title: '测试歌词',
      owner: '测试 UP',
      cover: '',
      duration: 60,
      cid: 1,
      tracks: <SubtitleTrackOption>[track],
    );
    SharedPreferences.setMockInitialValues(<String, Object>{
      SubtitleExtractRepository.metaCacheKey: jsonEncode(<String, dynamic>{
        'BV1lyrics': <String, dynamic>{...source.toJson(), 'ts': 1},
      }),
      SubtitleExtractRepository.fullCacheKey: jsonEncode(<String, dynamic>{
        'BV1lyrics|zh-CN': <String, dynamic>{...doc.toJson(), 'ts': 1},
      }),
    });
    prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const MaterialApp(
          home: AudioPlayerPage(
            audioPath: '/tmp/test.m4a',
            bvid: 'BV1lyrics',
            title: '测试歌词',
            owner: '测试 UP',
            durationMs: 60000,
          ),
        ),
      ),
    );
    await settle(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 主播放页展示当前句与相邻歌词，自动去掉标点并过滤舞台提示。
    expect(find.text('第一句歌词'), findsOneWidget);
    expect(find.text('第二句歌词'), findsOneWidget);
    expect(find.text('第三句歌词'), findsOneWidget);
    expect(find.text('第一句，歌词！'), findsNothing);
    expect(find.text('（掌声）'), findsNothing);
    expect(find.text('暂无歌词'), findsNothing);

    // 点歌词区域进入大屏歌词页，顶部保留迷你歌曲信息与收起入口。
    await tester.tap(find.text('第一句歌词'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('收起'), findsOneWidget);
    expect(find.text('第一句歌词'), findsOneWidget);
    expect(find.text('第三句歌词'), findsOneWidget);

    // 点击某句歌词可跳到对应时间。
    await tester.tap(find.text('第三句歌词'));
    await settle(tester);
    final MethodCall seekCall = calls.firstWhere(
      (MethodCall c) => c.method == 'seek',
    );
    final Map<dynamic, dynamic> args =
        seekCall.arguments as Map<dynamic, dynamic>;
    expect(args['positionMs'], 9000);

    await tester.tap(find.text('收起'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('收起'), findsNothing);
    expect(find.text('第一句歌词'), findsOneWidget);
  });

  testWidgets('全屏歌词支持滑动到中间句并定位播放', (WidgetTester tester) async {
    usePhoneViewport(tester);
    const SubtitleTrackOption track = SubtitleTrackOption(
      lan: 'zh-CN',
      lanDoc: '中文（自动生成）',
      isAi: true,
      subtitleUrl: 'https://example.invalid/sub.json',
    );
    const SubtitleDocument doc = SubtitleDocument(
      bvid: 'BV1lyricsScroll',
      title: '滑动歌词',
      owner: '测试 UP',
      cover: '',
      duration: 60,
      track: track,
      cues: <SubtitleCue>[
        SubtitleCue(from: 0, to: 3, content: '第一句歌词'),
        SubtitleCue(from: 3, to: 6, content: '第二句歌词'),
        SubtitleCue(from: 6, to: 9, content: '第三句歌词'),
        SubtitleCue(from: 9, to: 12, content: '第四句歌词'),
        SubtitleCue(from: 12, to: 15, content: '第五句歌词'),
        SubtitleCue(from: 15, to: 18, content: '第六句歌词'),
      ],
    );
    const SubtitleSource source = SubtitleSource(
      bvid: 'BV1lyricsScroll',
      title: '滑动歌词',
      owner: '测试 UP',
      cover: '',
      duration: 60,
      cid: 1,
      tracks: <SubtitleTrackOption>[track],
    );
    SharedPreferences.setMockInitialValues(<String, Object>{
      SubtitleExtractRepository.metaCacheKey: jsonEncode(<String, dynamic>{
        'BV1lyricsScroll': <String, dynamic>{...source.toJson(), 'ts': 1},
      }),
      SubtitleExtractRepository.fullCacheKey: jsonEncode(<String, dynamic>{
        'BV1lyricsScroll|zh-CN': <String, dynamic>{...doc.toJson(), 'ts': 1},
      }),
    });
    prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const MaterialApp(
          home: AudioPlayerPage(
            audioPath: '/tmp/test.m4a',
            bvid: 'BV1lyricsScroll',
            title: '滑动歌词',
            owner: '测试 UP',
            durationMs: 60000,
          ),
        ),
      ),
    );
    await settle(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('第一句歌词'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(
      find.byKey(const ValueKey<String>('fullLyricsList')),
      findsOneWidget,
    );
    // 普通播放状态只高亮当前句，不显示灰条和播放确认按钮。
    expect(
      find.byKey(const ValueKey<String>('lyricsPreviewPlay')),
      findsNothing,
    );

    final int beforeSeeks = calls
        .where((MethodCall c) => c.method == 'seek')
        .length;
    await tester.drag(
      find.byKey(const ValueKey<String>('fullLyricsList')),
      const Offset(0, -160),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    // 松手后只停留在预览句并等待确认，不应立刻跳转播放。
    final List<MethodCall> seeksBeforeConfirm = calls
        .where((MethodCall c) => c.method == 'seek')
        .toList();
    expect(seeksBeforeConfirm.length, beforeSeeks);
    final Finder previewPlay = find.byKey(
      const ValueKey<String>('lyricsPreviewPlay'),
    );
    expect(previewPlay, findsOneWidget);

    // 点击预览句右侧播放按钮后才真正跳转并播放。
    await tester.tap(previewPlay);
    await settle(tester);

    final List<MethodCall> seeks = calls
        .where((MethodCall c) => c.method == 'seek')
        .toList();
    expect(seeks.length, beforeSeeks + 1);
    final Map<dynamic, dynamic> args =
        seeks.last.arguments as Map<dynamic, dynamic>;
    expect(args['positionMs'], greaterThan(0));
    expect(previewPlay, findsNothing);
    expect(find.text('收起'), findsOneWidget);
  });
}
