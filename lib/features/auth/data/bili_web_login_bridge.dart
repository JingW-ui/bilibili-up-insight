import 'package:flutter/services.dart';

/// 与 Android 原生 WebView CookieManager 通信，读取 B 站官方登录页的登录凭证。
class BiliWebLoginBridge {
  const BiliWebLoginBridge._();

  static const MethodChannel _channel = MethodChannel(
    'com.jingwui.bili_benchmark/files',
  );

  static Future<BiliWebCookie?> readCookie() async {
    try {
      final dynamic raw = await _channel.invokeMethod<dynamic>(
        'getBiliWebCookies',
      );
      if (raw is! Map) return null;
      final String sessdata = '${raw['sessdata'] ?? ''}'.trim();
      final String dede = '${raw['dede'] ?? ''}'.trim();
      if (sessdata.isEmpty) return null;
      return BiliWebCookie(sessdata: sessdata, dede: dede);
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearCookies() async {
    try {
      await _channel.invokeMethod<void>('clearBiliWebCookies');
    } catch (_) {
      // 非 Android 环境或页面未加载时忽略。
    }
  }
}

class BiliWebCookie {
  const BiliWebCookie({required this.sessdata, required this.dede});

  final String sessdata;
  final String dede;

  String get cookieHeader =>
      'SESSDATA=$sessdata${dede.isNotEmpty ? '; DedeUserID=$dede' : ''}';
}