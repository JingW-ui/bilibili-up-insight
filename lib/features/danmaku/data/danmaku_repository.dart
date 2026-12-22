import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/relay_client.dart';
import '../../../core/utils/formatters.dart';
import '../domain/danmaku_document.dart';

/// 进度回调：已完成分段、总分分段、已解析到的弹幕条数。
typedef DanmakuProgressCallback = void Function(
  int completedSegments,
  int totalSegments,
  int entries,
);

class DanmakuRepository {
  DanmakuRepository(this._client);

  final RelayClient _client;
  final Map<String, DanmakuVideoData> _cache = <String, DanmakuVideoData>{};

  /// B 站弹幕分段接口每段覆盖 6 分钟；最多拉 24 段（约 2.4 小时）。
  static const int _segmentSeconds = 360;
  static const int _maxSegments = 24;
  static const int _maxEntries = 24000;
  static const int _segmentAttempts = 3;

  Future<DanmakuVideoData> fetch(
    String bvid, {
    bool force = false,
    DanmakuProgressCallback? onProgress,
  }) async {
    if (!force && _cache.containsKey(bvid)) return _cache[bvid]!;
    final Map<String, dynamic> view = await _client.getRaw(
      'api',
      'x/web-interface/view',
      query: <String, dynamic>{'bvid': bvid},
      auth: false,
      timeout: const Duration(seconds: 15),
    );
    final int viewCode = (view['code'] as num?)?.toInt() ?? -1;
    if (viewCode != 0 || view['data'] is! Map) {
      throw RelayException(
        viewCode,
        '视频信息失败：${view['message'] ?? 'code $viewCode'}',
      );
    }
    final Map<String, dynamic> data = Map<String, dynamic>.from(
      view['data'] as Map,
    );
    final int cid = (data['cid'] as num?)?.toInt() ?? 0;
    if (cid <= 0) throw const RelayException(-1, '视频 cid 为空');
    final Map<String, dynamic> owner = Map<String, dynamic>.from(
      data['owner'] as Map? ?? const <String, dynamic>{},
    );
    final Map<String, dynamic> stat = Map<String, dynamic>.from(
      data['stat'] as Map? ?? const <String, dynamic>{},
    );
    final int durationSec = (data['duration'] as num?)?.toInt() ?? 0;

    final int estimatedSegments = durationSec > 0
        ? ((durationSec + _segmentSeconds - 1) ~/ _segmentSeconds).clamp(
            1,
            _maxSegments,
          )
        : 1;
    bool truncated = durationSec > _maxSegments * _segmentSeconds;
    onProgress?.call(0, estimatedSegments, 0);

    final List<DanmakuEntry> entries = <DanmakuEntry>[];
    int segments = 0;
    bool hadFailure = false;
    String? lastError;

    for (int seg = 1; seg <= estimatedSegments; seg++) {
      if (entries.length >= _maxEntries) {
        truncated = true;
        break;
      }
      Uint8List bytes = Uint8List(0);
      bool ok = false;
      for (int attempt = 1; attempt <= _segmentAttempts; attempt++) {
        try {
          bytes = await _client.getBytes(
            'api',
            'x/v2/dm/web/seg.so',
            query: <String, dynamic>{
              'type': 1,
              'oid': cid,
              'segment_index': seg,
            },
            timeout: const Duration(seconds: 18),
          );
          ok = true;
          break;
        } on RelayException catch (e) {
          lastError ??= e.message;
          if (attempt < _segmentAttempts) {
            await Future<void>.delayed(Duration(milliseconds: 200 * attempt));
          }
        }
      }
      if (!ok) {
        // 单段偶发超时不再中断后续分段，尽量保留完整数据。
        hadFailure = true;
        onProgress?.call(seg, estimatedSegments, entries.length);
        continue;
      }
      if (bytes.isEmpty) {
        onProgress?.call(seg, estimatedSegments, entries.length);
        continue;
      }
      final List<DanmakuEntry> part = parseDanmakuSegment(bytes);
      if (part.isEmpty) {
        hadFailure = true;
        onProgress?.call(seg, estimatedSegments, entries.length);
        continue;
      }
      segments++;
      if (entries.length + part.length > _maxEntries) {
        entries.addAll(part.take(_maxEntries - entries.length));
        truncated = true;
        onProgress?.call(seg, estimatedSegments, entries.length);
        break;
      }
      entries.addAll(part);
      onProgress?.call(seg, estimatedSegments, entries.length);
    }
    if (entries.isEmpty) {
      throw RelayException(
        -1,
        lastError != null ? '弹幕拉取失败：$lastError' : '暂未获取到弹幕',
      );
    }
    if (hadFailure) truncated = true;

    final DanmakuVideoData result = DanmakuVideoData(
      bvid: bvid,
      cid: cid,
      title: '${data['title'] ?? ''}'.trim(),
      owner: '${owner['name'] ?? ''}'.trim(),
      ownerMid: '${owner['mid'] ?? ''}'.trim() == '0'
          ? ''
          : '${owner['mid'] ?? ''}'.trim(),
      cover: picUrl(data['pic']),
      play: (stat['view'] as num?)?.toInt() ?? 0,
      duration: durationSec,
      totalDanmaku: (stat['danmaku'] as num?)?.toInt() ?? 0,
      entries: entries,
      segmentsFetched: segments,
      truncated: truncated,
    );
    _cache[bvid] = result;
    return result;
  }
}

final danmakuRepositoryProvider = Provider<DanmakuRepository>((Ref ref) {
  return DanmakuRepository(ref.watch(relayClientProvider));
});
