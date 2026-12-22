import 'package:url_launcher/url_launcher.dart';

import '../config/app_config.dart';

String bilibiliVideoUrl(String bvid) => 'https://www.bilibili.com/video/$bvid';

/// B 站客户端视频深链，官方 App 注册了 bilibili scheme。
Uri bilibiliVideoAppUri(String bvid) =>
    Uri.parse('bilibili://video/${bvid.trim()}');

String bilibiliSpaceUrl(String mid) => 'https://space.bilibili.com/$mid';

String subtitleToolUrl(String bvid) =>
    '${AppConfig.subtitleToolUrl}?bvid=${Uri.encodeComponent(bvid)}&from=benchmark';

Future<bool> openExternal(String url) async {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null) return false;
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// 优先直接打开 B 站 App 播放页；未安装或拉起失败时才回退到网页。
Future<bool> openBilibiliVideo(String bvid) async {
  final String id = bvid.trim();
  if (id.isEmpty) return false;
  try {
    final bool opened = await launchUrl(
      bilibiliVideoAppUri(id),
      mode: LaunchMode.externalApplication,
    );
    if (opened) return true;
  } catch (_) {
    // 未安装 B 站 App 或系统拒绝深链时回退网页。
  }
  return openExternal(bilibiliVideoUrl(id));
}
