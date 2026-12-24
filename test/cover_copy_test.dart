import 'package:bili_benchmark/features/benchmark/domain/collection.dart';
import 'package:bili_benchmark/features/benchmark/domain/cover_copy_text.dart';
import 'package:bili_benchmark/features/benchmark/presentation/widgets/copy_action_button.dart';
import 'package:bili_benchmark/features/benchmark/presentation/widgets/copy_for_ai_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('封面链接补全协议并去重，一行一个', () {
    expect(
      buildCoverLinksText(<String>[
        '//i0.hdslb.com/a.jpg',
        'http://i1.hdslb.com/b.png',
        '//i0.hdslb.com/a.jpg',
        '  ',
      ]),
      'https://i0.hdslb.com/a.jpg\nhttps://i1.hdslb.com/b.png',
    );
  });

  test('标题逐行整理并清理多余空白', () {
    expect(
      buildTitlesText(<String>['  第一期  封面  ', '\n第二期\n标题 ', '']),
      '第一期 封面\n第二期 标题',
    );
  });

  test('标题与封面按集配对，保留序号并跳过空项', () {
    expect(
      buildCoverTitlePairsText(<({String title, String pic})>[
        (title: '  第一期  封面  ', pic: '//i0.hdslb.com/a.jpg'),
        (title: '', pic: ''),
        (title: '第二期\n标题', pic: 'http://i1.hdslb.com/b.png'),
      ]),
      '1. 第一期 封面\nhttps://i0.hdslb.com/a.jpg\n\n'
      '2. 第二期 标题\nhttps://i1.hdslb.com/b.png',
    );
    expect(
      buildCoverTitlePairsText(<({String title, String pic})>[
        (title: '单条视频', pic: '//i0.hdslb.com/a.jpg'),
      ], numbered: false),
      '单条视频\nhttps://i0.hdslb.com/a.jpg',
    );
  });

  testWidgets('复制给 AI 面板支持格式与范围，并写入配对文本', (WidgetTester tester) async {
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (
          MethodCall call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final List<CollectionItem> items = List<CollectionItem>.generate(
      12,
      (int i) => CollectionItem(
        bvid: 'BV$i',
        title: '第 ${i + 1} 集',
        pic: '//i0.hdslb.com/$i.jpg',
        play: 0,
        danmaku: 0,
        duration: 0,
        pubdate: 0,
      ),
    );
    CopyForAiResult? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () async {
                result = await showCopyForAiSheet(context, items: items);
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.text('复制给 AI'), findsOneWidget);
    expect(find.text('最近 10 集'), findsOneWidget);

    await tester.tap(find.text('仅标题'));
    await tester.pump();
    await tester.tap(find.text('最近 10 集'));
    await tester.pump();
    await tester.tap(find.text('复制 10 集'));
    await tester.pumpAndSettle();

    expect(result?.count, 10);
    expect(result?.format, CopyForAiFormat.titlesOnly);
    expect(
      copied,
      List<String>.generate(10, (int i) => '第 ${i + 1} 集').join('\n'),
    );
  });

  testWidgets('复制按钮写入剪贴板并展示已复制状态', (WidgetTester tester) async {
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (
          MethodCall call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CopyActionButton(label: '复制标题', buildText: () => '测试标题'),
        ),
      ),
    );
    await tester.tap(find.text('复制标题'));
    await tester.pump();
    expect(copied, '测试标题');
    expect(find.text('已复制'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1700));
    expect(find.text('复制标题'), findsOneWidget);
  });
}
