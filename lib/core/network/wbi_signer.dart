import 'dart:convert' show utf8;

import 'package:crypto/crypto.dart' as crypto;

/// B 站 WBI 签名工具，算法与网页端播放器保持一致。
class WbiSigner {
  const WbiSigner._();

  static const List<int> _tab = <int>[
    46, 47, 18, 2, 53, 8, 23, 32, 15, 50, 10, 31, 58, 3, 45, 35, 27, 43, 5, 49,
    33, 9, 42, 19, 29, 28, 14, 39, 12, 38, 41, 13, 37, 48, 7, 16, 24, 55, 40,
    61, 26, 17, 0, 1, 60, 51, 30, 4, 22, 25, 54, 21, 56, 59, 6, 63, 57, 62, 11,
    36, 20, 34, 44, 52,
  ];

  /// 由 nav 接口返回的 img/sub key 推导 32 位 mixin key。
  static String mixinKey(String imgKey, String subKey) {
    final String orig = '$imgKey$subKey';
    final StringBuffer buf = StringBuffer();
    for (final int index in _tab) {
      if (index < orig.length) buf.write(orig[index]);
      if (buf.length >= 32) break;
    }
    return buf.toString();
  }

  /// 对参数做 WBI 签名并返回完整 query string（含 wts 与 w_rid）。
  static String signedQuery(
    Map<String, dynamic> params, {
    required String imgKey,
    required String subKey,
    int? wts,
  }) {
    final String mixin = mixinKey(imgKey, subKey);
    final Map<String, dynamic> all = <String, dynamic>{
      ...params,
      'wts': wts ?? DateTime.now().millisecondsSinceEpoch ~/ 1000,
    };
    final List<String> keys = all.keys.toList()..sort();
    final String query = keys
        .map((String key) {
          final String value = '${all[key]}'.replaceAll(
            RegExp(r"[!'()*]"),
            '',
          );
          return '$key=${Uri.encodeComponent(value)}';
        })
        .join('&');
    final String wRid = crypto.md5
        .convert(utf8.encode('$query$mixin'))
        .toString();
    return '$query&w_rid=$wRid';
  }

  /// 从 nav 响应解析 wbi_img 的两把 key；解析失败返回 null。
  static WbiKeys? keysFromNav(Map<String, dynamic> nav) {
    final dynamic data = nav['data'];
    if (data is! Map) return null;
    final dynamic wbi = data['wbi_img'];
    if (wbi is! Map) return null;
    final String imgUrl = '${wbi['img_url'] ?? ''}';
    final String subUrl = '${wbi['sub_url'] ?? ''}';
    final String img = _keyFromUrl(imgUrl);
    final String sub = _keyFromUrl(subUrl);
    if (img.isEmpty || sub.isEmpty) return null;
    return WbiKeys(imgKey: img, subKey: sub);
  }

  static String _keyFromUrl(String url) {
    if (url.isEmpty) return '';
    final String last = url.split('/').last;
    final int dot = last.indexOf('.');
    return dot > 0 ? last.substring(0, dot) : last;
  }
}

class WbiKeys {
  const WbiKeys({required this.imgKey, required this.subKey});

  final String imgKey;
  final String subKey;
}