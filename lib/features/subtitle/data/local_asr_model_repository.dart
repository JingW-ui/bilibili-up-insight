import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../domain/local_asr_progress.dart';

class LocalAsrPaths {
  const LocalAsrPaths({
    required this.modelPath,
    required this.tokensPath,
    required this.vadPath,
  });

  final String modelPath;
  final String tokensPath;
  final String vadPath;
}

/// 本地 SenseVoice 模型与内置资源管理。
///
/// APK 只内置词表（tokens.txt，309 KB）和 Silero VAD（629 KB）；
/// 228 MB 的 SenseVoice int8 模型在首次使用「本地转字幕」时下载到应用私有目录，
/// 校验大小与 SHA-256 后完全离线运行，不占用系统下载目录。
class LocalAsrModelRepository {
  LocalAsrModelRepository({Dio? dio}) : _dio = dio;

  final Dio? _dio;

  static const String modelFileName = 'model.int8.onnx';
  static const String modelPartName = 'model.int8.onnx.part';
  static const int modelSize = 239233841;
  static const String modelSha256 =
      'c71f0ce00bec95b07744e116345e33d8cbbe08cef896382cf907bf4b51a2cd51';

  static const String tokensFileName = 'tokens.txt';
  static const int tokensSize = 315894;
  static const String tokensSha256 =
      'f449eb28dc567533d7fa59be34e2abca8784f771850c78a47fb731a31429a1dc';
  static const String tokensAsset = 'assets/models/tokens.txt';

  static const String vadFileName = 'silero_vad.onnx';
  static const int vadSize = 643854;
  static const String vadSha256 =
      '9e2449e1087496d8d4caba907f23e0bd3f78d91fa552479bb9c23ac09cbb1fd6';
  static const String vadAsset = 'assets/models/silero_vad.onnx';

  static const List<String> modelUrls = <String>[
    'https://hf-mirror.com/csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17/resolve/main/model.int8.onnx',
    'https://huggingface.co/csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17/resolve/main/model.int8.onnx',
  ];

  static const String _disclaimer =
      'SenseVoice Small（FunASR Model License 1.1）';

  static String get modelAttribution => _disclaimer;

  Future<Directory> _ensureDir() async {
    final Directory support = await getApplicationSupportDirectory();
    final Directory dir = Directory('${support.path}/local_asr');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<LocalAsrPaths> preparePaths() async {
    final Directory dir = await _ensureDir();
    await _ensureAsset(
      dir: dir,
      fileName: tokensFileName,
      assetPath: tokensAsset,
      expectedSize: tokensSize,
      expectedSha: tokensSha256,
    );
    final String vadPath = await _prepareVadInDir(dir);
    return LocalAsrPaths(
      modelPath: '${dir.path}/$modelFileName',
      tokensPath: '${dir.path}/$tokensFileName',
      vadPath: vadPath,
    );
  }

  /// 只准备内置的 Silero VAD 资源（系统 ASR 实验轨不需要下载 228 MB 语音模型）。
  Future<String> prepareVadPath() async {
    final Directory dir = await _ensureDir();
    return _prepareVadInDir(dir);
  }

  Future<String> _prepareVadInDir(Directory dir) async {
    await _ensureAsset(
      dir: dir,
      fileName: vadFileName,
      assetPath: vadAsset,
      expectedSize: vadSize,
      expectedSha: vadSha256,
    );
    return '${dir.path}/$vadFileName';
  }

  Future<void> _ensureAsset({
    required Directory dir,
    required String fileName,
    required String assetPath,
    required int expectedSize,
    required String expectedSha,
  }) async {
    final File file = File('${dir.path}/$fileName');
    final File marker = File('${dir.path}/.$fileName.ok');
    if (await file.exists() &&
        await file.length() == expectedSize &&
        await marker.exists() &&
        (await marker.readAsString()).trim() == expectedSha) {
      return;
    }
    final ByteData data = await rootBundle.load(assetPath);
    final Uint8List bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    if (bytes.length != expectedSize) {
      throw LocalAsrException('内置资源损坏：$fileName，请重新安装 App');
    }
    final String digest = sha256.convert(bytes).toString();
    if (digest != expectedSha) {
      throw LocalAsrException('内置资源校验失败：$fileName，请重新安装 App');
    }
    final File tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    if (await file.exists()) await file.delete();
    await tmp.rename(file.path);
    await marker.writeAsString(expectedSha, flush: true);
  }

  /// 模型是否已就绪（文件大小正确且校验标记匹配）。
  Future<bool> isModelReady() async {
    final Directory dir = await _ensureDir();
    final File file = File('${dir.path}/$modelFileName');
    if (!await file.exists()) return false;
    if (await file.length() != modelSize) return false;
    final File marker = File('${dir.path}/.$modelFileName.ok');
    if (await marker.exists()) {
      return (await marker.readAsString()).trim() == modelSha256;
    }
    // 上次可能在 rename 之后、写标记之前退出，补一次 SHA-256 校验。
    try {
      final String digest = await _sha256FileIsolate(file.path);
      if (digest != modelSha256) {
        await file.delete();
        return false;
      }
      await marker.writeAsString(modelSha256, flush: true);
      return true;
    } catch (_) {
      return false;
    }
  }

  static int? parseContentRangeTotal(String? header) {
    if (header == null) return null;
    final RegExpMatch? m = RegExp(r'/(\d+)\s*$').firstMatch(header);
    if (m == null) return null;
    return int.tryParse(m.group(1)!);
  }

  /// 下载 228 MB 模型到应用私有目录；支持断点续传和镜像自动切换。
  Future<void> downloadModel({
    void Function(int received, int total)? onProgress,
    void Function()? onVerifying,
  }) async {
    final Directory dir = await _ensureDir();
    final File file = File('${dir.path}/$modelFileName');
    final File part = File('${dir.path}/$modelPartName');
    final File marker = File('${dir.path}/.$modelFileName.ok');

    if (await isModelReady()) return;

    final List<String> errors = <String>[];
    for (final String url in modelUrls) {
      for (int attempt = 0; attempt < 2; attempt++) {
        try {
          await _downloadFromUrl(url, part, onProgress: onProgress);
          final int size = await part.length();
          if (size != modelSize) {
            throw LocalAsrException('模型下载不完整（$size / $modelSize 字节）');
          }
          onVerifying?.call();
          final String digest = await _sha256FileIsolate(part.path);
          if (digest != modelSha256) {
            await part.delete();
            throw const LocalAsrException('模型校验失败，请重试');
          }
          if (await file.exists()) await file.delete();
          await part.rename(file.path);
          await marker.writeAsString(modelSha256, flush: true);
          await _cleanupPart(part);
          return;
        } catch (e) {
          errors.add(_friendlyDownloadError(e));
          try {
            if (await part.exists() && await part.length() > modelSize) {
              await part.delete();
            }
          } catch (_) {
            // 保留可续传的分片。
          }
        }
      }
    }
    final String detail = errors.isEmpty ? '请检查网络后重试' : errors.last;
    throw LocalAsrException('模型下载失败：$detail');
  }

  Future<void> _downloadFromUrl(
    String url,
    File part, {
    void Function(int received, int total)? onProgress,
  }) async {
    final Dio dio =
        _dio ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(minutes: 3),
            followRedirects: true,
            headers: const <String, String>{
              'User-Agent':
                  'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
                  '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
            },
          ),
        );
    int existing = await part.exists() ? await part.length() : 0;
    if (existing > modelSize) {
      await part.delete();
      existing = 0;
    }
    final Response<ResponseBody> res = await dio.get<ResponseBody>(
      url,
      options: Options(
        responseType: ResponseType.stream,
        headers: <String, dynamic>{
          if (existing > 0) 'Range': 'bytes=$existing-',
          'Accept-Encoding': 'identity',
        },
        validateStatus: (int? s) => s == 200 || s == 206,
        receiveTimeout: const Duration(minutes: 3),
        sendTimeout: const Duration(seconds: 30),
      ),
    );
    final ResponseBody body = res.data!;
    final int status = res.statusCode ?? 0;
    int writeFrom;
    int total;
    if (status == 206 && existing > 0) {
      total =
          parseContentRangeTotal(res.headers.value('content-range')) ??
          modelSize;
      writeFrom = existing;
    } else {
      // 镜像不支持 Range 时会返回 200，从头重写。
      writeFrom = 0;
      total =
          int.tryParse(res.headers.value(Headers.contentLengthHeader) ?? '') ??
          modelSize;
      if (total <= 0 || total > modelSize) total = modelSize;
    }
    final RandomAccessFile raf = await part.open(
      mode: writeFrom > 0 ? FileMode.append : FileMode.write,
    );
    int received = writeFrom;
    try {
      await for (final List<int> chunk in body.stream) {
        // 异步写盘，避免 228 MB 下载期间在主 isolate 上反复同步 IO。
        await raf.writeFrom(chunk);
        received += chunk.length;
        if (received > modelSize) {
          throw const LocalAsrException('模型文件大小异常，请重试');
        }
        onProgress?.call(received, total > 0 ? total : modelSize);
      }
      await raf.flush();
    } finally {
      await raf.close();
    }
    if (received != modelSize) {
      throw LocalAsrException('模型下载中断（$received / $modelSize 字节）');
    }
  }

  Future<void> _cleanupPart(File part) async {
    try {
      if (await part.exists()) await part.delete();
    } catch (_) {
      // 清理失败不影响模型使用。
    }
  }

  String _friendlyDownloadError(Object e) {
    if (e is LocalAsrException) return e.message;
    if (e is DioException) {
      final int? status = e.response?.statusCode;
      if (status != null && status > 0) return '模型地址返回 HTTP $status';
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout) {
        return '下载超时，请检查网络后重试';
      }
      return '网络连接失败，请检查网络后重试';
    }
    return '$e';
  }
}

Future<String> _sha256FileIsolate(String path) =>
    Isolate.run(() => sha256FileSync(path));

/// 分块计算文件 SHA-256，避免把 228 MB 模型整块读入内存。
String sha256FileSync(String path) {
  final RandomAccessFile raf = File(path).openSync();
  final _DigestSink sink = _DigestSink();
  final ByteConversionSink hasher = sha256.startChunkedConversion(sink);
  try {
    const int chunkSize = 1024 * 1024;
    while (true) {
      final List<int> bytes = raf.readSync(chunkSize);
      if (bytes.isEmpty) break;
      hasher.add(bytes);
    }
  } finally {
    raf.closeSync();
  }
  hasher.close();
  final Digest? digest = sink.value;
  if (digest == null) throw StateError('无法计算文件校验值');
  return digest.toString();
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}
