import 'dart:convert';

import 'package:bili_benchmark/core/storage/preferences.dart';
import 'package:bili_benchmark/features/ai_package/domain/ai_pack.dart';
import 'package:bili_benchmark/features/ai_package/domain/local_library.dart';
import 'package:bili_benchmark/features/ai_package/presentation/ai_package_page.dart';
import 'package:bili_benchmark/features/subtitle/data/audio_download_repository.dart';
import 'package:bili_benchmark/features/subtitle/domain/subtitle_document.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

AiPack _pack(
  String id,
  String name, {
  bool hasSubtitle = true,
  int createdAt = 1766320000000,
}) {
  return AiPack(
    id: id,
    mid: id,
    upName: name,
    markdown: '# $name\n\n## 一、账号概况\n\n· 昵称：$name\n· 简介：这是一份用于测试的 AI 借鉴数据包内容。',
    createdAt: createdAt,
    hasSubtitle: hasSubtitle,
  );
}

Future<SharedPreferences> _prefsWith(List<AiPack> packs) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'bili_ai_packs_v1': jsonEncode(
      packs.map((AiPack p) => p.toJson()).toList(),
    ),
  });
  return SharedPreferences.getInstance();
}

Widget _app(
  SharedPreferences prefs, {
  LocalLibrary library = const LocalLibrary(
    videos: <SubtitleSource>[],
    audios: <CachedAudio>[],
  ),
}) {
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      localLibraryProvider.overrideWith((Ref ref) async => library),
    ],
    child: const MaterialApp(home: AiPackagePage()),
  );
}

void main() {
  test('数据包删除后可以撤销并恢复原有顺序', () async {
    final SharedPreferences prefs = await _prefsWith(<AiPack>[
      _pack('a', '影视飓风', createdAt: 300),
      _pack('b', '老师好我叫何同学', createdAt: 200),
    ]);
    final ProviderContainer container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    final AiPack removed = container.read(aiPacksProvider)[0];
    await container.read(aiPacksProvider.notifier).remove(removed.id);
    expect(container.read(aiPacksProvider).length, 1);
    await container.read(aiPacksProvider.notifier).restore(removed);
    final List<AiPack> restored = container.read(aiPacksProvider);
    expect(restored.map((AiPack p) => p.id), <String>['a', 'b']);
  });

  testWidgets('数据包页面展示精简卡片并支持查看预览', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final SharedPreferences prefs = await _prefsWith(<AiPack>[
      _pack('a', '影视飓风'),
      _pack('b', '亿点点不一样', hasSubtitle: false),
    ]);
    await tester.pumpWidget(_app(prefs));
    await tester.pumpAndSettle();

    expect(find.textContaining('2 份数据包'), findsOneWidget);
    expect(find.text('影视飓风'), findsOneWidget);
    expect(find.text('含字幕分析'), findsOneWidget);
    expect(find.text('不含字幕分析'), findsOneWidget);
    expect(find.textContaining('影视飓风 · AI 借鉴数据包'), findsNothing);
    expect(find.textContaining('一、账号概况'), findsNWidgets(2));
    expect(find.text('查看'), findsNWidgets(2));
    expect(find.text('复制'), findsNWidgets(2));
    expect(find.text('导出'), findsNWidgets(2));
    expect(find.text('搜索 UP 主、视频或音频'), findsNothing);

    await tester.tap(find.text('查看').first);
    await tester.pumpAndSettle();
    expect(find.text('影视飓风 · AI 借鉴数据包'), findsOneWidget);
    expect(find.text('复制 Markdown 给 AI'), findsOneWidget);
    expect(find.text('导出 MD'), findsOneWidget);
  });

  testWidgets('数据包较多时可按名称或内容搜索并清除', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final SharedPreferences prefs = await _prefsWith(<AiPack>[
      _pack('a', '影视飓风', createdAt: 400),
      _pack('b', '老师好我叫何同学', createdAt: 300),
      _pack('c', '极客湾', createdAt: 200),
      _pack('d', '硬件茶谈', createdAt: 100),
    ]);
    await tester.pumpWidget(_app(prefs));
    await tester.pumpAndSettle();
    expect(find.text('搜索 UP 主、视频或音频'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '何同学');
    await tester.pumpAndSettle();
    expect(find.text('老师好我叫何同学'), findsOneWidget);
    expect(find.text('影视飓风'), findsNothing);

    await tester.enterText(find.byType(TextField), '不存在的关键词');
    await tester.pumpAndSettle();
    expect(find.text('没有找到匹配的本地资料'), findsOneWidget);

    await tester.tap(find.text('清除搜索'));
    await tester.pumpAndSettle();
    expect(find.text('影视飓风'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -420));
    await tester.pumpAndSettle();
    expect(find.text('硬件茶谈'), findsOneWidget);
  });

  testWidgets('数据包页面可查看分析过的视频与缓存音频', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final SharedPreferences prefs = await _prefsWith(<AiPack>[
      _pack('a', '影视飓风'),
    ]);
    final LocalLibrary library = LocalLibrary(
      videos: <SubtitleSource>[
        SubtitleSource(
          bvid: 'BV1test',
          title: '测试视频标题',
          owner: '测试 UP',
          cover: '',
          play: 2632000,
          pubdate: DateTime(2026, 12, 20).millisecondsSinceEpoch ~/ 1000,
          danmaku: 20000,
          like: 123000,
          coin: 31000,
          favorite: 45000,
          comment: 5382,
          duration: 125,
          cid: 1,
          tracks: <SubtitleTrackOption>[
            SubtitleTrackOption(
              lan: 'zh-CN',
              lanDoc: '中文',
              isAi: false,
              subtitleUrl: 'https://cdn.test/sub.json',
            ),
          ],
        ),
      ],
      audios: <CachedAudio>[
        CachedAudio(
          path: '/tmp/test.m4a',
          bvid: 'BV1test',
          cid: 1,
          title: '测试视频标题',
          owner: '测试 UP',
          cover: '',
          sizeBytes: 2097152,
          cachedAt: 1766320000000,
        ),
      ],
    );
    await tester.pumpWidget(_app(prefs, library: library));
    await tester.pumpAndSettle();

    expect(find.text('分析过的视频'), findsOneWidget);
    expect(find.text('已缓存音频'), findsOneWidget);
    expect(find.text('测试视频标题'), findsNWidgets(2));
    expect(find.textContaining('1 条字幕轨'), findsOneWidget);
    expect(find.text('263.2万 播放'), findsOneWidget);
    expect(find.text('弹幕 2万'), findsOneWidget);
    expect(find.text('点赞 12.3万'), findsOneWidget);
    expect(find.text('投币 3.1万'), findsOneWidget);
    expect(find.text('收藏 4.5万'), findsOneWidget);
    expect(find.text('评论 5382'), findsOneWidget);
    expect(find.text('2026-12-20 发布'), findsOneWidget);
    expect(find.textContaining('2.0 MB'), findsOneWidget);

    await tester.tap(find.text('音频'));
    await tester.pumpAndSettle();
    expect(find.text('分析过的视频'), findsNothing);
    expect(find.text('已缓存音频'), findsOneWidget);
    expect(find.text('影视飓风'), findsNothing);

    await tester.tap(find.byTooltip('删除缓存'));
    await tester.pumpAndSettle();
    expect(find.text('删除缓存音频？'), findsOneWidget);
  });

  testWidgets('删除数据包后可通过撤销恢复', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final SharedPreferences prefs = await _prefsWith(<AiPack>[
      _pack('a', '影视飓风'),
      _pack('b', '亿点点不一样'),
    ]);
    await tester.pumpWidget(_app(prefs));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('删除').first);
    await tester.pumpAndSettle();
    expect(find.text('影视飓风'), findsNothing);
    expect(find.text('已删除「影视飓风」的数据包'), findsOneWidget);

    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(find.text('影视飓风'), findsOneWidget);
  });

  testWidgets('删除数据包提示会自动消失', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final SharedPreferences prefs = await _prefsWith(<AiPack>[
      _pack('a', '影视飓风'),
    ]);
    await tester.pumpWidget(_app(prefs));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('删除').first);
    await tester.pumpAndSettle();
    expect(find.text('已删除「影视飓风」的数据包'), findsOneWidget);
    final SnackBar snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snackBar.persist, isFalse);
    expect(snackBar.duration, const Duration(seconds: 3));

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('已删除「影视飓风」的数据包'), findsNothing);
  });
}
