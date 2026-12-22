import 'package:flutter/services.dart';

/// 调用 Android 原生 MediaStore 把文本保存到系统下载目录，无需额外存储权限。
class DownloadSaver {
  const DownloadSaver._();

  static const MethodChannel _channel = MethodChannel(
    'com.jingwui.bili_benchmark/files',
  );

  static Future<String> saveText({
    required String fileName,
    required String content,
    String mimeType = 'text/plain',
  }) async {
    final String? path = await _channel.invokeMethod<String>(
      'saveToDownloads',
      <String, dynamic>{
        'fileName': fileName,
        'content': content,
        'mimeType': mimeType,
      },
    );
    if (path == null || path.isEmpty) {
      throw PlatformException(code: 'SAVE_FAILED', message: '系统没有返回保存位置');
    }
    return path;
  }

  /// 把应用临时目录里的文件复制到系统下载目录（Android MediaStore）。
  static Future<String> saveFile({
    required String sourcePath,
    required String fileName,
    String mimeType = 'application/octet-stream',
  }) async {
    final String? path = await _channel.invokeMethod<String>(
      'saveFileToDownloads',
      <String, dynamic>{
        'sourcePath': sourcePath,
        'fileName': fileName,
        'mimeType': mimeType,
      },
    );
    if (path == null || path.isEmpty) {
      throw PlatformException(code: 'SAVE_FAILED', message: '系统没有返回保存位置');
    }
    return path;
  }
}
