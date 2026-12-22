import 'package:bili_benchmark/core/cache/image_cache.dart';
import 'package:bili_benchmark/core/widgets/cached_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('同一图片 URL 缓存键稳定且不同 URL 不冲突', () {
    const String url = 'https://i0.hdslb.com/bfs/face/demo.jpg';
    expect(AppImageCache.keyOf(url), AppImageCache.keyOf(url));
    expect(
      AppImageCache.keyOf(url),
      isNot(AppImageCache.keyOf('https://i0.hdslb.com/bfs/face/other.jpg')),
    );
    expect(AppImageCache.keyOf(url).length, 40);
    expect(AppImageCache.isCachedInMemory(url), isFalse);
  });

  testWidgets('缓存图片无地址时展示占位且不触发请求', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 52,
          height: 52,
          child: CachedImage(
            '',
            errorBuilder: (BuildContext context, Object e, StackTrace? s) =>
                const Text('失败'),
            placeholderBuilder: (BuildContext context) => const Text('占位'),
          ),
        ),
      ),
    );
    expect(find.text('占位'), findsOneWidget);
    expect(find.text('失败'), findsNothing);
  });
}
