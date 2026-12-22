import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/relay_client.dart';
import '../domain/fav_models.dart';

class FavoritesRepository {
  const FavoritesRepository(this._client);

  final RelayClient _client;

  /// 当前登录账号创建的全部收藏夹。
  Future<List<FavFolder>> fetchFolders(String mid) async {
    final Map<String, dynamic> data = await _client.getApi(
      'x/v3/fav/folder/created/list-all',
      query: <String, dynamic>{'up_mid': mid},
    );
    final List<dynamic> raw =
        data['list'] as List<dynamic>? ?? const <dynamic>[];
    return raw
        .whereType<Map>()
        .map((Map e) => FavFolder.fromJson(Map<String, dynamic>.from(e)))
        .where((FavFolder f) => f.id > 0)
        .toList(growable: false);
  }

  /// 某个收藏夹内的视频（分页，每页最多 20 条）。
  Future<FavPageData> fetchFolderVideos(
    int mediaId, {
    int pn = 1,
    int ps = 20,
  }) async {
    final Map<String, dynamic> data = await _client.getApi(
      'x/v3/fav/resource/list',
      query: <String, dynamic>{
        'media_id': mediaId,
        'pn': pn,
        'ps': ps,
        'keyword': '',
        'order': 'mtime',
        'type': 0,
        'tid': 0,
        'platform': 'web',
      },
    );
    final Map<String, dynamic> info = Map<String, dynamic>.from(
      data['info'] as Map? ?? const <String, dynamic>{},
    );
    final List<dynamic> raw =
        data['medias'] as List<dynamic>? ?? const <dynamic>[];
    final List<FavVideo> videos = raw
        .whereType<Map>()
        .map((Map e) => FavVideo.fromApi(Map<String, dynamic>.from(e)))
        .where((FavVideo v) => v.bvid.isNotEmpty || v.upperMid.isNotEmpty)
        .toList(growable: false);
    return FavPageData(
      folderTitle: '${info['title'] ?? ''}',
      mediaCount: (info['media_count'] as num?)?.toInt() ?? 0,
      videos: videos,
      hasMore: data['has_more'] == true && videos.isNotEmpty,
    );
  }
}

final favoritesRepositoryProvider = Provider<FavoritesRepository>(
  (Ref ref) => FavoritesRepository(ref.watch(relayClientProvider)),
);
