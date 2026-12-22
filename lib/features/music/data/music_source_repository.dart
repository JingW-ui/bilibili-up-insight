import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/relay_client.dart';
import '../../../core/utils/formatters.dart';
import '../domain/music_classifier.dart';
import '../domain/music_track.dart';

/// 把 B 站视频解析成一首可加入音乐库的曲目（拿到 cid、标题、UP 主、封面、时长）。
class MusicSourceRepository {
  MusicSourceRepository(this._client);

  final RelayClient _client;
  final Map<String, MusicTrack> _cache = <String, MusicTrack>{};

  Future<MusicTrack> resolveTrack({
    required String bvid,
    String title = '',
    String owner = '',
    String cover = '',
    int durationSec = 0,
  }) async {
    final String id = bvid.trim();
    if (id.isEmpty) throw const RelayException(-1, '视频 BV 号为空');
    final MusicTrack? cached = _cache[id];
    if (cached != null) {
      return cached.copyWith(
        title: cached.title.trim().isEmpty ? title : cached.title,
        owner: cached.owner.trim().isEmpty ? owner : cached.owner,
        cover: cached.cover.trim().isEmpty ? cover : cached.cover,
        durationMs: cached.durationMs > 0
            ? cached.durationMs
            : durationSec * 1000,
      );
    }

    Map<String, dynamic> raw;
    try {
      raw = await _client.getWbiRaw(
        'x/web-interface/wbi/view',
        query: <String, dynamic>{'bvid': id},
        auth: true,
      );
    } catch (_) {
      raw = await _client.getRaw(
        'api',
        'x/web-interface/view',
        query: <String, dynamic>{'bvid': id},
        auth: true,
      );
    }
    final int code = (raw['code'] as num?)?.toInt() ?? -1;
    if (code != 0 || raw['data'] is! Map) {
      throw RelayException(
        code,
        '获取视频信息失败：${raw['message'] ?? 'code $code'}',
      );
    }
    final Map<String, dynamic> data = Map<String, dynamic>.from(
      raw['data'] as Map,
    );
    int cid = (data['cid'] as num?)?.toInt() ?? 0;
    int duration = (data['duration'] as num?)?.toInt() ?? 0;
    if (cid <= 0 && data['pages'] is List && (data['pages'] as List).isNotEmpty) {
      final dynamic first = (data['pages'] as List).first;
      if (first is Map) {
        cid = (first['cid'] as num?)?.toInt() ?? 0;
        duration = (first['duration'] as num?)?.toInt() ?? duration;
      }
    }
    if (cid <= 0) throw const RelayException(-1, '视频 cid 为空');

    final Map<String, dynamic> ownerMap = Map<String, dynamic>.from(
      data['owner'] as Map? ?? const <String, dynamic>{},
    );
    final String apiTitle = '${data['title'] ?? ''}'.trim();
    final String apiOwner = '${ownerMap['name'] ?? ''}'.trim();
    final String apiCover = picUrl(data['pic']);
    final int seconds = duration > 0 ? duration : durationSec;
    final String finalTitle = apiTitle.isNotEmpty ? apiTitle : title.trim();
    final MusicClassification classification = MusicClassifier.classify(
      title: finalTitle,
      desc: '${data['desc'] ?? ''}',
      tname: '${data['tname'] ?? ''}',
      durationSec: seconds,
    );
    final MusicTrack track = MusicTrack(
      bvid: id,
      cid: cid,
      title: finalTitle,
      owner: apiOwner.isNotEmpty ? apiOwner : owner.trim(),
      cover: apiCover.isNotEmpty ? apiCover : picUrl(cover),
      durationMs: seconds * 1000,
      mediaKind: classification.kind,
      mediaReason: classification.reason,
    );
    _cache[id] = track;
    return track;
  }
}

final musicSourceRepositoryProvider = Provider<MusicSourceRepository>(
  (Ref ref) => MusicSourceRepository(ref.watch(relayClientProvider)),
);