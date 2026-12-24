import 'package:bili_benchmark/core/storage/preferences.dart';
import 'package:bili_benchmark/features/benchmark/domain/up_video.dart';
import 'package:bili_benchmark/features/benchmark/presentation/widgets/recent_videos_section.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('最近投稿在封面底部展示播放、弹幕与时长并移除评论数', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final UpVideo video = UpVideo(
      bvid: 'BV1test',
      title: '我们拍到了蓝鲸！',
      pic: '',
      created: DateTime(2024, 5, 1).millisecondsSinceEpoch ~/ 1000,
      length: 166,
      play: 2699000,
      danmaku: 2179,
      comment: 4383,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 360,
                child: RecentVideosSection(videos: <UpVideo>[video]),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('最近投稿'), findsOneWidget);
    expect(find.text('269.9万'), findsOneWidget);
    expect(find.text('2179'), findsOneWidget);
    expect(find.text('2:46'), findsOneWidget);
    expect(find.text('2024-05-01'), findsOneWidget);
    expect(find.textContaining('4383'), findsNothing);
    expect(find.textContaining('评 '), findsNothing);
    expect(find.text('复制封面'), findsNothing);
    expect(find.text('复制标题'), findsNothing);
    expect(find.text('字幕'), findsOneWidget);
    expect(find.text('弹幕'), findsOneWidget);
    expect(find.text('更多'), findsOneWidget);

    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();
    expect(find.text('单集操作'), findsOneWidget);
    expect(find.text('复制给 AI（标题 + 封面）'), findsOneWidget);
    expect(find.text('复制封面链接'), findsOneWidget);
    expect(find.text('复制标题'), findsOneWidget);
    expect(find.text('加入音乐'), findsOneWidget);
    expect(find.text('弹幕分析'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
