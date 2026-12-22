import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/network/relay_client.dart';
import '../../../core/platform/download_saver.dart';
import '../domain/audio_track.dart';
import '../domain/subtitle_document.dart' show safeFilePart;

/// 下载视频音频（m4a）到手机「下载/UP主解析/」。
///
/// 中转只负责签发 playurl 元数据；音频字节由设备直连 B 站 CDN 下载。
/// CDN 会校验请求头：必须使用桌面 UA + B 站 Referer，否则返回 403（x-error: 5）。
class AudioDownloadRepository {
  AudioDownloadRepository(
    this._client, {
    Dio? dio,
    Future<Directory> Function()? tempDirProvider,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 12),
               receiveTimeout: const Duration(minutes: 10),
             ),
           ),
       _tempDirProvider = tempDirProvider ?? getTemporaryDirectory;

  final RelayClient _client;
  final Dio _dio;
  final Future<Directory> Function() _tempDirProvider;

  static const String desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
  static const String cdnReferer = 'https://www.bilibili.com/';

  /// 通过中继取 playurl，挑选最高码率音频轨及其候选 CDN 地址。
  Future<AudioTrack> fetchAudioTrack({
    required String bvid,
    required int cid,
  }) async {
    if (cid <= 0) throw const RelayException(-1, '视频 cid 为空');
    final Map<String, dynamic> data = await _client.getApi(
      'x/player/playurl',
      query: <String, dynamic>{
        'bvid': bvid,
        'cid': cid,
        'fnval': 16,
        'qn': 80,
        'fourk': 1,
      },
      auth: false,
    );
    final AudioTrack? track = AudioTrack.fromPlayUrlData(data);
    if (track == null) {
      throw const RelayException(-1, '该视频没有可下载的音频轨');
    }
    return track;
  }

  /// 下载音频并保存到系统下载目录，返回保存位置（如 `下载/UP主解析/xxx_音频.m4a`）。
  Future<String> downloadAudio({
    required String bvid,
    required int cid,
    required String title,
    void Function(int received, int total)? onProgress,
  }) async {
    final String tempPath = await downloadAudioToCache(
      bvid: bvid,
      cid: cid,
      onProgress: onProgress,
    );
    try {
      final String fileName =
          '${safeFilePart(title.trim().isEmpty ? bvid : title)}_音频.m4a';
      return await DownloadSaver.saveFile(
        sourcePath: tempPath,
        fileName: fileName,
        mimeType: 'audio/mp4',
      );
    } on MissingPluginException {
      throw const RelayException(-1, '当前设备不支持保存到下载目录');
    } finally {
      await deleteCachedAudio(tempPath);
    }
  }

  /// 下载音频到临时缓存并返回文件路径；调用方使用完需删除该文件。
  ///
  /// 本地转字幕复用同一套 CDN 直连逻辑（桌面 UA + B 站 Referer）。
  Future<String> downloadAudioToCache({
    required String bvid,
    required int cid,
    void Function(int received, int total)? onProgress,
  }) async {
    final AudioTrack track = await fetchAudioTrack(bvid: bvid, cid: cid);
    final Directory tempDir = await _tempDirProvider();
    if (!await tempDir.exists()) {
      await tempDir.create(recursive: true);
    }
    final String tempPath =
        '${tempDir.path}/bili_audio_${DateTime.now().microsecondsSinceEpoch}.m4a';

    Object? lastError;
    for (final String url in track.candidateUrls) {
      try {
        await _dio.download(
          url,
          tempPath,
          onReceiveProgress: onProgress,
          deleteOnError: true,
          options: Options(
            headers: <String, dynamic>{
              'User-Agent': desktopUserAgent,
              'Referer': cdnReferer,
              'Accept-Encoding': 'identity',
            },
            followRedirects: true,
            receiveTimeout: const Duration(minutes: 10),
          ),
        );
        final File tempFile = File(tempPath);
        if (!await tempFile.exists() || await tempFile.length() <= 0) {
          throw const RelayException(-1, '下载到的音频内容为空');
        }
        return tempPath;
      } on DioException catch (e) {
        lastError = e;
      } catch (e) {
        lastError = e;
      }
      await deleteCachedAudio(tempPath);
    }
    throw RelayException(-1, _describeError(lastError));
  }

  Future<void> deleteCachedAudio(String path) async {
    try {
      final File tempFile = File(path);
      if (await tempFile.exists()) await tempFile.delete();
    } catch (_) {
      // 临时文件清理失败不影响结果。
    }
  }

  String _describeError(Object? error) {
    if (error is RelayException) return error.message;
    if (error is MissingPluginException) return '当前设备不支持保存到下载目录';
    if (error is DioException) {
      final int? status = error.response?.statusCode;
      if (status == 403) return '音频被 CDN 拒绝（403），已尝试全部备用节点';
      if (status != null && status > 0) return '音频下载失败（HTTP $status）';
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout) {
        return '音频下载超时，请检查网络后重试';
      }
      return '音频下载失败，请检查网络后重试';
    }
    return '音频下载失败：$error';
  }
}

final audioDownloadRepositoryProvider = Provider<AudioDownloadRepository>(
  (Ref ref) => AudioDownloadRepository(ref.watch(relayClientProvider)),
);
