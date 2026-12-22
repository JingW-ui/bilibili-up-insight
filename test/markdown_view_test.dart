import 'package:bili_benchmark/core/widgets/markdown_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('MarkdownView 渲染标题、引用、列表、加粗与链接而不露出标记', (
    WidgetTester tester,
  ) async {
    const String md = '''
# B站 UP 主拆解：测试账号（UID 123）

> 来源：https://space.bilibili.com/123 · 生成时间：2026-12-21

## 一、账号概况
- 昵称：**测试账号**（知名 UP 主）
- 签名：`一起发现世界`

1. 第一条 **重点** 建议
2. 参考 [官方工具](https://jing-wui.github.io/tools/bili-benchmark/) 继续
  - 子条目
''';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: MarkdownView(data: md)),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.textContaining('B站 UP 主拆解：测试账号', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        '来源：https://space.bilibili.com/123',
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(find.textContaining('##', findRichText: true), findsNothing);
    expect(find.textContaining('**', findRichText: true), findsNothing);
    expect(find.textContaining('`', findRichText: true), findsNothing);
    expect(find.textContaining('[官方工具]', findRichText: true), findsNothing);
    expect(find.textContaining('官方工具', findRichText: true), findsOneWidget);
    expect(find.textContaining('一起发现世界', findRichText: true), findsOneWidget);
    expect(find.text('•', findRichText: true), findsWidgets);
    expect(find.text('1.', findRichText: true), findsOneWidget);
    expect(find.text('2.', findRichText: true), findsOneWidget);
  });
}
