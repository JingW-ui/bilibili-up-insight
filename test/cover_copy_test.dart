import 'package:bili_benchmark/features/benchmark/domain/cover_copy_text.dart';
import 'package:bili_benchmark/features/benchmark/presentation/widgets/copy_action_button.dart';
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
