import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// App 版本号的唯一来源：`pubspec.yaml` 的 `version` 字段。
///
/// Android 构建时 Flutter 会把 `1.9.32+49` 拆成 versionName / versionCode 注入
/// 安装包，运行期通过 `package_info_plus` 读取，Dart 代码里不再手写版本字符串，
/// 避免 `pubspec.yaml` 与设置页展示的版本号漂移。
final packageInfoProvider = FutureProvider<PackageInfo>((Ref ref) {
  return PackageInfo.fromPlatform();
});

/// 形如 `v1.9.32` 的版本文案；信息尚未就绪或读取失败时返回空字符串。
final appVersionLabelProvider = Provider<String>((Ref ref) {
  final String version =
      ref.watch(packageInfoProvider).asData?.value.version ?? '';
  return version.isEmpty ? '' : 'v$version';
});
