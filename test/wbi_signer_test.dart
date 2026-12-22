import 'package:bili_benchmark/core/network/wbi_signer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const String imgKey = '7cd084941338484aae1ad9425b84077c';
  const String subKey = '4932caff0ff746eab6f01bf08b70ac45';

  test('mixinKey 与 B 站网页端算法一致', () {
    expect(
      WbiSigner.mixinKey(imgKey, subKey),
      'ea1db124af3c7062474693fa704f4ff8',
    );
  });

  test('signedQuery 生成稳定的 w_rid 与排序参数', () {
    final String query = WbiSigner.signedQuery(
      <String, dynamic>{'foo': '114', 'bar': '514', 'zab': '1919810'},
      imgKey: imgKey,
      subKey: subKey,
      wts: 1702204169,
    );
    expect(
      query,
      'bar=514&foo=114&wts=1702204169&zab=1919810'
      '&w_rid=8f6f2b5b3d485fe1886cec6a0be8c5d4',
    );
  });

  test('签名前过滤特殊字符并编码参数值', () {
    final String query = WbiSigner.signedQuery(
      <String, dynamic>{'keyword': "a!b'c(d)* 中文"},
      imgKey: imgKey,
      subKey: subKey,
      wts: 1,
    );
    expect(query, contains('keyword=abcd%20%E4%B8%AD%E6%96%87'));
  });

  test('keysFromNav 从 wbi_img 链接解析两把 key', () {
    final WbiKeys? keys = WbiSigner.keysFromNav(<String, dynamic>{
      'code': -101,
      'data': <String, dynamic>{
        'wbi_img': <String, dynamic>{
          'img_url':
              'https://i0.hdslb.com/bfs/wbi/$imgKey.png',
          'sub_url':
              'https://i0.hdslb.com/bfs/wbi/$subKey.png',
        },
      },
    });
    expect(keys, isNotNull);
    expect(keys!.imgKey, imgKey);
    expect(keys.subKey, subKey);
    expect(WbiSigner.keysFromNav(<String, dynamic>{'code': -101}), isNull);
  });
}