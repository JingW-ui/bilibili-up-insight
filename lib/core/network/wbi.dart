import 'dart:convert';

import 'package:crypto/crypto.dart';

const List<int> _wbiTab = <int>[
  46,
  47,
  18,
  2,
  53,
  8,
  23,
  32,
  15,
  50,
  10,
  31,
  58,
  3,
  45,
  35,
  27,
  43,
  5,
  49,
  33,
  9,
  42,
  19,
  29,
  28,
  14,
  39,
  12,
  38,
  41,
  13,
  37,
  48,
  7,
  16,
  24,
  55,
  40,
  61,
  26,
  17,
  0,
  1,
  60,
  51,
  30,
  4,
  22,
  25,
  54,
  21,
  56,
  59,
  6,
  63,
  57,
  62,
  11,
  36,
  20,
  34,
  44,
  52,
];

String getWbiMixinKey(String orig) {
  final StringBuffer s = StringBuffer();
  for (final int i in _wbiTab) {
    if (i < orig.length) s.write(orig[i]);
  }
  final String out = s.toString();
  return out.length > 32 ? out.substring(0, 32) : out;
}

String md5Hex(String input) => md5.convert(utf8.encode(input)).toString();

/// 与网页版 benchmark.js 的 wbiSign 保持一致：参数按 key 排序、过滤 !'()*、URL 编码、附加 wts 与 w_rid。
String wbiSign(
  Map<String, dynamic> params,
  String imgKey,
  String subKey, {
  int? nowSeconds,
}) {
  final String mixin = getWbiMixinKey(imgKey + subKey);
  final Map<String, dynamic> all = <String, dynamic>{
    ...params,
    'wts':
        nowSeconds ??
        (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString(),
  };
  final List<String> keys = all.keys.toList()..sort();
  final String query = keys
      .map((String k) {
        final String value = '${all[k]}'.replaceAll(RegExp(r"[!'()*]"), '');
        return '$k=${Uri.encodeComponent(value)}';
      })
      .join('&');
  return '$query&w_rid=${md5Hex(query + mixin)}';
}
