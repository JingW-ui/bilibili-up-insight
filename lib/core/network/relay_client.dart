import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_state.dart';
import '../config/app_config.dart';

class RelayException implements Exception {
  const RelayException(this.code, this.message);

  final int code;
  final String message;

  @override
  String toString() => code == 0 ? message : '$message（code $code）';
}

/// 所有 B 站请求统一走现有阿里云 FC 中继。
/// App 不直连 B 站接口，避免设备指纹/WBI 签名与 412 风控差异。
class RelayClient {
  RelayClient({Dio? dio, this.cookieHeader = ''})
    : _usingCustomDio = dio != null,
      _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: AppConfig.hasRelay
                  ? AppConfig.relayBaseUrl
                  : 'https://relay.invalid',
              connectTimeout: const Duration(seconds: 12),
              receiveTimeout: const Duration(seconds: 22),
              headers: const {
                'User-Agent': 'UPBenchmarkApp/1.0 (Android)',
                'Accept': 'application/json',
              },
            ),
          );

  final Dio _dio;
  final bool _usingCustomDio;
  final String cookieHeader;

  void _ensureRelayConfigured() {
    if (!_usingCustomDio && !AppConfig.hasRelay) {
      throw const RelayException(
        -1,
        '未配置中继地址：请使用 --dart-define=RELAY_BASE_URL=https://your-relay.example.com 启动或构建',
      );
    }
  }

  Map<String, String> _headers({bool auth = true, String? cookieOverride}) {
    final String cookie = cookieOverride ?? cookieHeader;
    return <String, String>{
      if (auth && cookie.isNotEmpty) 'x-bili-cookie': cookie,
      if (AppConfig.relayAppKey.isNotEmpty)
        'x-relay-key': AppConfig.relayAppKey,
    };
  }

  /// 返回中继透传的完整 JSON 体（保留 code/data/顶层 bili_cookies 等字段）。
  Future<Map<String, dynamic>> getRaw(
    String kind,
    String path, {
    Map<String, dynamic>? query,
    String? rawQuery,
    bool auth = true,
    String? cookieOverride,
    Duration? timeout,
  }) async {
    _ensureRelayConfigured();
    try {
      final String url = rawQuery != null && rawQuery.isNotEmpty
          ? '/bili/$kind/$path?$rawQuery'
          : '/bili/$kind/$path';
      final Response<dynamic> res = await _dio.get<dynamic>(
        url,
        queryParameters: rawQuery == null ? query : null,
        options: Options(
          headers: _headers(auth: auth, cookieOverride: cookieOverride),
          receiveTimeout: timeout,
          sendTimeout: timeout,
        ),
      );
      final dynamic body = res.data;
      if (body is! Map) {
        throw const RelayException(-1, '中继返回格式异常');
      }
      return Map<String, dynamic>.from(body);
    } on RelayException {
      rethrow;
    } on DioException catch (e) {
      _mapDioError(e);
    }
  }

  /// 二进制代理（如 B 站弹幕分段 protobuf），返回原始字节。
  Future<Uint8List> getBytes(
    String kind,
    String path, {
    Map<String, dynamic>? query,
    bool auth = false,
    Duration? timeout,
  }) async {
    _ensureRelayConfigured();
    try {
      final Response<dynamic> res = await _dio.get<dynamic>(
        '/bili/$kind/$path',
        queryParameters: query,
        options: Options(
          responseType: ResponseType.bytes,
          headers: _headers(auth: auth),
          receiveTimeout: timeout,
          sendTimeout: timeout,
        ),
      );
      final dynamic body = res.data;
      if (body is List<int>) return Uint8List.fromList(body);
      if (body is Uint8List) return body;
      throw const RelayException(-1, '中继返回格式异常');
    } on RelayException {
      rethrow;
    } on DioException catch (e) {
      _mapDioError(e);
    }
  }

  /// 常规 api 接口：code != 0 时抛出异常，只返回 data 字段。
  Future<Map<String, dynamic>> getApi(
    String path, {
    Map<String, dynamic>? query,
    bool auth = true,
  }) async {
    final Map<String, dynamic> body = await getRaw(
      'api',
      path,
      query: query,
      auth: auth,
    );
    final int code = (body['code'] as num?)?.toInt() ?? -1;
    if (code != 0) {
      throw RelayException(code, '${body['message'] ?? '请求失败'}');
    }
    final dynamic data = body['data'];
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  /// 通过中继拉取 hdslb.com 字幕 JSON。
  Future<Map<String, dynamic>> getCdnJson(String subtitleUrl) async {
    _ensureRelayConfigured();
    try {
      final Response<dynamic> res = await _dio.get<dynamic>(
        '/bili/cdn',
        queryParameters: <String, dynamic>{'url': subtitleUrl},
        options: Options(
          headers: _headers(),
          receiveTimeout: const Duration(seconds: 24),
        ),
      );
      final dynamic body = res.data;
      if (body is! Map) throw const RelayException(-1, '字幕内容格式异常');
      return Map<String, dynamic>.from(body);
    } on RelayException {
      rethrow;
    } on DioException catch (e) {
      _mapDioError(e);
    }
  }

  Never _mapDioError(DioException e) {
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.sendTimeout) {
      throw const RelayException(-2, '网络超时，请检查网络后重试');
    }
    final int status = e.response?.statusCode ?? -1;
    if (status == 412 || status == 429) {
      throw RelayException(status, '请求触发 B 站限流（HTTP $status），请稍后再试');
    }
    throw RelayException(
      status,
      status == -1 ? '网络连接失败' : '请求失败（HTTP $status）',
    );
  }
}

/// 登录态变化时自动重建客户端，后续所有请求都会携带 Cookie。
final relayClientProvider = Provider<RelayClient>((Ref ref) {
  final AuthState auth = ref.watch(authProvider);
  return RelayClient(cookieHeader: auth.cookieHeader);
});
