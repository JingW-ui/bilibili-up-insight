import 'package:bili_benchmark/core/utils/links.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('B 站视频深链使用官方 bilibili scheme 并去掉首尾空白', () {
    expect(
      bilibiliVideoAppUri(' BV1xx411c7mD ').toString(),
      'bilibili://video/BV1xx411c7mD',
    );
  });

  test('网页地址保留为未安装 B 站 App 时的回退', () {
    expect(
      bilibiliVideoUrl('BV1xx411c7mD'),
      'https://www.bilibili.com/video/BV1xx411c7mD',
    );
  });
}
