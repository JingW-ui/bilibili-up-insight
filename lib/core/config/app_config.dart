class AppConfig {
  const AppConfig._();

  static const String appName = 'UP主解析';

  /// 版本号不在这里维护：统一来自 `pubspec.yaml`，见 `app_info.dart`。

  /// B 站接口所需的 WBI 签名、Cookie 与风控由自建中继处理。
  /// 开源仓库不内置公共中继地址，请在启动或构建时通过
  /// `--dart-define=RELAY_BASE_URL=https://your-relay.example.com` 配置。
  static const String relayBaseUrl = String.fromEnvironment(
    'RELAY_BASE_URL',
    defaultValue: '',
  );

  /// 可选：与自建中继约定的访问口令，会作为 x-relay-key 请求头发送。
  static const String relayAppKey = String.fromEnvironment(
    'RELAY_APP_KEY',
    defaultValue: '',
  );

  static bool get hasRelay => relayBaseUrl.isNotEmpty;

  static const String webUrl =
      'https://jingw-ui.github.io/tools/bili-benchmark/';
  static const String subtitleToolUrl =
      'https://jingw-ui.github.io/tools/bili-subtitle/';
}
