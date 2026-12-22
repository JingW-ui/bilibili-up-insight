import 'package:flutter/services.dart';

/// 桥接 Android 前台服务：转写开始时启动常驻进度通知并持有 WakeLock，
/// 切到后台、锁屏或从最近任务划掉界面后，进程和转写任务仍继续运行。
class AsrBackgroundService {
  const AsrBackgroundService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'com.jingwui.bili_benchmark/asr_background';

  final MethodChannel _channel;

  Future<void> start({
    required String title,
    required String detail,
    int? percent,
  }) => _invoke('start', title: title, detail: detail, percent: percent);

  Future<void> update({
    required String title,
    required String detail,
    int? percent,
  }) => _invoke('update', title: title, detail: detail, percent: percent);

  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      // 非 Android 或测试环境没有原生实现。
    } on PlatformException {
      // 停止前台服务失败不影响转写结果收尾。
    } catch (_) {}
  }

  Future<void> _invoke(
    String method, {
    required String title,
    required String detail,
    int? percent,
  }) async {
    try {
      await _channel.invokeMethod<void>(method, <String, dynamic>{
        'title': title,
        'detail': detail,
        'percent': percent,
      });
    } on MissingPluginException {
      // 非 Android 或测试环境没有原生实现。
    } on PlatformException {
      // 后台进度通知是增强能力，失败时静默降级。
    } catch (_) {}
  }
}
