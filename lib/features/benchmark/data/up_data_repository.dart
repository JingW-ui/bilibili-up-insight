import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/relay_client.dart';
import '../../../core/network/wbi.dart';
import '../../../core/storage/preferences.dart';
import '../domain/collection.dart';
import '../domain/up_video.dart';

const Map<String, dynamic> _dmParams = <String, dynamic>{
  'dm_img_list': '[]',
  'dm_img_str': 'V2ViR0wgMS4wIChPcGVuR0wgRVMgMi4wIENocm9taXVtKQ',
  'dm_cover_img_str': 'QU5HTEUgKEludGVsLCBJbnRlbChSKSBVSEQgR3JhcGhpY3MgNjMwICgweDAwMDAzRTlCKSBEaXJlY3QzRDExIHZzXzVfMCBwc181XzAsIEQzRDExKUdvb2dsZSBJbmMuIChJbnRlbC',
  'dm_img_inter': '{"ds":[],"wh":[0,0,0],"of":[0,0,0]}',
};

class UpLocalSnapshot {
  const UpLocalSnapshot({
    required this.savedAt,
    required this.videos,
    required this.videoTotal,
    required this.meta,
    required this.collections,
  });
  final int savedAt;
  final List<UpVideo> videos;
  final int videoTotal;
  final FetchMeta meta;
  final List<CollectionInfo> collections;
}

class UpDataRepository {
  UpDataRepository(this._client, this._prefs);

  final RelayClient _client;
  final SharedPreferences _prefs;

  static const int fetchPageSize = 30;
  static const int fetchMaxPages = 12;
  static const int fetchWindowDays = 60;
  static const int expandedFetchWindowDays = 365;
  static const int activeWindowDays = 30;
  static const int upCacheTtlMs = 30 * 60 * 1000;

  String? _wbiImg;
  String? _wbiSub;
  int _wbiAt = 0;

  Future<Map<String, String>> _wbiKeys({bool force = false}) async {
    final int now = DateTime.now().millisecondsSinceEpoch;
    if (!force &&
        _wbiImg != null &&
        _wbiSub != null &&
        now - _wbiAt < 6 * 3600 * 1000) {
      return <String, String>{'img': _wbiImg!, 'sub': _wbiSub!};
    }
    final Map<String, dynamic> nav = await _client.getRaw(
      'api',
      'x/web-interface/nav',
      auth: false,
    );
    final Map<String, dynamic>? data = nav['data'] is Map
        ? Map<String, dynamic>.from(nav['data'] as Map)
        : null;
    final Map<String, dynamic>? wbi = data?['wbi_img'] is Map
        ? Map<String, dynamic>.from(data!['wbi_img'] as Map)
        : null;
    final String imgUrl = '${wbi?['img_url'] ?? ''}';
    final String subUrl = '${wbi?['sub_url'] ?? ''}';
    if (imgUrl.isEmpty || subUrl.isEmpty) {
      throw const RelayException(-1, '无法获取 WBI 签名密钥');
    }
    String keyOf(String url) {
      final String file = url.split('/').last;
      final int dot = file.indexOf('.');
      return dot >= 0 ? file.substring(0, dot) : file;
    }

    _wbiImg = keyOf(imgUrl);
    _wbiSub = keyOf(subUrl);
    _wbiAt = now;
    return <String, String>{'img': _wbiImg!, 'sub': _wbiSub!};
  }

  Future<Map<String, dynamic>> signedGet(
    String path,
    Map<String, dynamic> params,
  ) async {
    for (int attempt = 0; attempt < 2; attempt++) {
      final Map<String, String> keys = await _wbiKeys(force: attempt > 0);
      final String qs = wbiSign(params, keys['img']!, keys['sub']!);
      final Map<String, dynamic> body = await _client.getRaw(
        'api',
        path,
        rawQuery: qs,
      );
      if (body['code'] == -352 || body['code'] == -403) {
        // 签名/风控偶发失败：强制刷新一次 WBI 密钥重试
        await _wbiKeys(force: true);
        if (attempt == 0) continue;
      }
      return body;
    }
    throw const RelayException(-1, '签名请求失败');
  }

  static int _jitter(int baseMs, int jitterMs) =>
      baseMs + math.Random().nextInt(jitterMs + 1);

  Future<UpVideosResult> fetchVideos(
    String mid, {
    void Function(int page, int loaded)? onProgress,
  }) async {
    final double nowSec = DateTime.now().millisecondsSinceEpoch / 1000;
    final double cutoffBase = nowSec - fetchWindowDays * 86400;
    final double cutoffExpanded = nowSec - expandedFetchWindowDays * 86400;
    double cutoffTarget = cutoffBase;
    final List<UpVideo> all = <UpVideo>[];
    final Set<String> seen = <String>{};
    int pageNum = 1;
    int pages = 0;
    int total = 0;
    bool reachedEnd = false;
    int oldestCreated = 0;
    int newestCreated = 0;

    while (pageNum <= fetchMaxPages) {
      if (pageNum > 1) {
        await Future<void>.delayed(Duration(milliseconds: _jitter(420, 180)));
      }
      onProgress?.call(pageNum, all.length);
      Map<String, dynamic> body;
      try {
        body = await signedGet('x/space/wbi/arc/search', <String, dynamic>{
          'mid': mid,
          'pn': pageNum,
          'ps': fetchPageSize,
          'order': 'pubdate',
          'platform': 'web',
          'web_location': 1550101,
          ..._dmParams,
        });
      } on RelayException catch (e) {
        if (pageNum == 1) {
          if (e.code == 412 || e.code == -352 || e.code == -799) {
            throw RelayException(e.code, '投稿列表被 B 站风控拦截，请确认已登录后稍后重试');
          }
          rethrow;
        }
        break;
      }
      final int code = (body['code'] as num?)?.toInt() ?? -1;
      final Map<String, dynamic>? data = body['data'] is Map
          ? Map<String, dynamic>.from(body['data'] as Map)
          : null;
      if (code != 0 || data == null) {
        if (pageNum == 1) {
          final String msg = '${body['message'] ?? 'code $code'}';
          if (code == -101 || code == -352 || code == -799 || code == -412) {
            throw RelayException(code, '获取投稿列表失败：$msg（可能需要登录或触发风控校验，请登录 B 站后重试）');
          }
          throw RelayException(code, '获取投稿列表失败：$msg');
        }
        break;
      }
      pages = pageNum;
      final Map<String, dynamic> listObj = data['list'] is Map
          ? Map<String, dynamic>.from(data['list'] as Map)
          : const <String, dynamic>{};
      final List<dynamic> rawList =
          (listObj['vlist'] as List<dynamic>?) ?? const <dynamic>[];
      final Map<String, dynamic> pageObj = data['page'] is Map
          ? Map<String, dynamic>.from(data['page'] as Map)
          : const <String, dynamic>{};
      if (pageNum == 1) {
        total = (pageObj['count'] as num?)?.toInt() ?? rawList.length;
      }
      if (rawList.isEmpty) {
        reachedEnd = true;
        break;
      }
      for (final dynamic item in rawList) {
        if (item is! Map) continue;
        final UpVideo v = UpVideo.fromVlist(Map<String, dynamic>.from(item));
        if (v.created > newestCreated) newestCreated = v.created;
        if (v.bvid.isEmpty || !seen.add(v.bvid)) continue;
        all.add(v);
      }
      if (pageNum == 1 &&
          newestCreated > 0 &&
          newestCreated < nowSec - activeWindowDays * 86400) {
        // 最近 30 天没有更新：扩展到一年窗口，供画像自动放大统计周期。
        cutoffTarget = cutoffExpanded;
      }
      final Map<String, dynamic> last = Map<String, dynamic>.from(
        rawList.last as Map? ?? const <String, dynamic>{},
      );
      final int lastCreated = (last['created'] as num?)?.toInt() ?? 0;
      if (lastCreated > 0) {
        oldestCreated = oldestCreated == 0
            ? lastCreated
            : math.min(oldestCreated, lastCreated);
      }
      if (rawList.length < fetchPageSize) {
        reachedEnd = true;
        break;
      }
      if (total > 0 && all.length >= total) {
        reachedEnd = true;
        break;
      }
      if (lastCreated > 0 && lastCreated < cutoffTarget) break;
      pageNum++;
    }

    all.sort((UpVideo a, UpVideo b) => b.created.compareTo(a.created));
    if (all.isEmpty) {
      throw const RelayException(-1, '没有获取到任何投稿数据');
    }
    final int oldest = all.last.created > 0 ? all.last.created : oldestCreated;
    final bool coveredBase = reachedEnd || (oldest > 0 && oldest < cutoffBase);
    final bool coveredTarget =
        reachedEnd || (oldest > 0 && oldest < cutoffTarget);
    final FetchMeta meta = FetchMeta(
      pages: pages == 0 ? 1 : pages,
      fetched: all.length,
      total: total == 0 ? all.length : total,
      truncated: !coveredTarget,
      exhausted: reachedEnd,
      oldestCreated: oldest,
      prevComplete: coveredBase,
      coveredDays: oldest > 0 ? math.max(0, (nowSec - oldest) / 86400) : 0,
    );
    return UpVideosResult(videos: all, total: meta.total, meta: meta);
  }

  /// 仅拉取最新几条投稿，供首页「新晋动态」轻量展示，不翻页也不写投稿缓存。
  Future<List<UpVideo>> fetchLatestVideos(String mid, {int limit = 2}) async {
    final Map<String, dynamic> body = await signedGet(
      'x/space/wbi/arc/search',
      <String, dynamic>{
        'mid': mid,
        'pn': 1,
        'ps': limit,
        'order': 'pubdate',
        'platform': 'web',
        'web_location': 1550101,
        ..._dmParams,
      },
    );
    final int code = (body['code'] as num?)?.toInt() ?? -1;
    if (code != 0 || body['data'] is! Map) return <UpVideo>[];
    final Map<String, dynamic> data = Map<String, dynamic>.from(
      body['data'] as Map,
    );
    final Map<String, dynamic> listObj = data['list'] is Map
        ? Map<String, dynamic>.from(data['list'] as Map)
        : const <String, dynamic>{};
    final List<dynamic> raw =
        (listObj['vlist'] as List<dynamic>?) ?? const <dynamic>[];
    final List<UpVideo> out = <UpVideo>[];
    for (final dynamic item in raw) {
      if (item is! Map) continue;
      final UpVideo v = UpVideo.fromVlist(Map<String, dynamic>.from(item));
      if (v.bvid.isEmpty) continue;
      out.add(v);
      if (out.length >= limit) break;
    }
    return out;
  }

  /// 拉取单条视频公开互动统计，用于新晋榜的点赞 / 互动速度排序。
  Future<VideoEngagement?> fetchVideoEngagement(String bvid) async {
    if (bvid.isEmpty) return null;
    final Map<String, dynamic> body = await _client.getRaw(
      'api',
      'x/web-interface/view',
      query: <String, dynamic>{'bvid': bvid},
      auth: false,
      timeout: const Duration(seconds: 12),
    );
    final int code = (body['code'] as num?)?.toInt() ?? -1;
    if (code != 0 || body['data'] is! Map) return null;
    return VideoEngagement.fromViewData(
      Map<String, dynamic>.from(body['data'] as Map),
    );
  }

  Future<List<CollectionInfo>> fetchCollections(String mid) async {
    final List<CollectionInfo> out = <CollectionInfo>[];
    int pageNum = 1;
    int fetched = 0;
    int total = 0;
    while (pageNum <= 3) {
      final Map<String, dynamic> body = await _client.getRaw(
        'api',
        'x/polymer/web-space/seasons_series_list',
        query: <String, dynamic>{
          'mid': mid,
          'page_num': pageNum,
          'page_size': 20,
        },
      );
      if (body['code'] != 0 || body['data'] is! Map) break;
      final Map<String, dynamic> data = Map<String, dynamic>.from(
        body['data'] as Map,
      );
      final Map<String, dynamic>? il = data['items_lists'] is Map
          ? Map<String, dynamic>.from(data['items_lists'] as Map)
          : null;
      if (il == null) break;
      final Map<String, dynamic> page = il['page'] is Map
          ? Map<String, dynamic>.from(il['page'] as Map)
          : const <String, dynamic>{};
      total = (page['total'] as num?)?.toInt() ?? 0;
      final List<dynamic> seasons =
          (il['seasons_list'] as List<dynamic>?) ?? const <dynamic>[];
      final List<dynamic> series =
          (il['series_list'] as List<dynamic>?) ?? const <dynamic>[];
      for (final dynamic s in seasons) {
        if (s is Map && s['meta'] is Map) {
          out.add(
            CollectionInfo.fromMeta(
              season: true,
              meta: Map<String, dynamic>.from(s['meta'] as Map),
            ),
          );
        }
      }
      for (final dynamic s in series) {
        if (s is Map && s['meta'] is Map) {
          out.add(
            CollectionInfo.fromMeta(
              season: false,
              meta: Map<String, dynamic>.from(s['meta'] as Map),
            ),
          );
        }
      }
      fetched += seasons.length + series.length;
      if (total == 0 || fetched >= total) break;
      pageNum++;
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    return out;
  }

  Future<List<CollectionItem>> fetchCollectionArchives(
    String mid,
    CollectionInfo c,
  ) async {
    final List<CollectionItem> out = <CollectionItem>[];
    int pn = 1;
    int total = c.total;
    while (pn <= 8) {
      final Map<String, dynamic> body = c.isSeason
          ? await _client.getRaw(
              'api',
              'x/polymer/web-space/seasons_archives_list',
              query: <String, dynamic>{
                'mid': mid,
                'season_id': c.id,
                'page_num': pn,
                'page_size': 30,
              },
            )
          : await _client.getRaw(
              'api',
              'x/series/archives',
              query: <String, dynamic>{
                'mid': mid,
                'series_id': c.id,
                'pn': pn,
                'ps': 30,
              },
            );
      final int code = (body['code'] as num?)?.toInt() ?? -1;
      if (code != 0 || body['data'] is! Map) {
        throw RelayException(code, '${body['message'] ?? '合集内容获取失败'}');
      }
      final Map<String, dynamic> data = Map<String, dynamic>.from(
        body['data'] as Map,
      );
      final List<dynamic> archives =
          (data['archives'] as List<dynamic>?) ?? const <dynamic>[];
      for (final dynamic a in archives) {
        if (a is Map) {
          out.add(CollectionItem.fromApi(Map<String, dynamic>.from(a)));
        }
      }
      final Map<String, dynamic> page = data['page'] is Map
          ? Map<String, dynamic>.from(data['page'] as Map)
          : const <String, dynamic>{};
      total =
          (page['total'] as num?)?.toInt() ?? (total > 0 ? total : out.length);
      if (archives.length < 30) break;
      if (total > 0 && out.length >= total) break;
      pn++;
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    return out;
  }

  static const String _cachePrefix = 'bili_bench_up_cache_v2_';

  String _cacheKey(String mid) => '$_cachePrefix$mid';

  /// 本机已缓存投稿/合集数据的账号数。
  int get cachedAccountCount =>
      _prefs.getKeys().where((String k) => k.startsWith(_cachePrefix)).length;

  /// 清除所有账号的投稿与合集本地缓存。
  Future<void> clearAllCaches() async {
    final List<String> keys = _prefs
        .getKeys()
        .where((String k) => k.startsWith('bili_bench_up_cache_'))
        .toList();
    for (final String k in keys) {
      await _prefs.remove(k);
    }
  }

  UpLocalSnapshot? loadCache(String mid) {
    final String? raw = _prefs.getString(_cacheKey(mid));
    if (raw == null || raw.isEmpty) return null;
    try {
      final Map<String, dynamic> json = jsonDecode(raw) as Map<String, dynamic>;
      final int savedAt = (json['savedAt'] as num?)?.toInt() ?? 0;
      if (DateTime.now().millisecondsSinceEpoch - savedAt > upCacheTtlMs) {
        return null;
      }
      final List<UpVideo> videos =
          ((json['videos'] as List<dynamic>?) ?? const <dynamic>[])
              .whereType<Map>()
              .map((Map e) => UpVideo.fromJson(Map<String, dynamic>.from(e)))
              .toList();
      final List<CollectionInfo> collections =
          ((json['collections'] as List<dynamic>?) ?? const <dynamic>[])
              .whereType<Map>()
              .map((Map e) {
                final Map<String, dynamic> m = Map<String, dynamic>.from(e);
                return CollectionInfo(
                  key: '${m['key'] ?? ''}',
                  type: '${m['type'] ?? 'season'}',
                  id: (m['id'] as num?)?.toInt() ?? 0,
                  name: '${m['name'] ?? ''}',
                  cover: '${m['cover'] ?? ''}',
                  total: (m['total'] as num?)?.toInt() ?? 0,
                  updated: (m['updated'] as num?)?.toInt() ?? 0,
                );
              })
              .toList();
      return UpLocalSnapshot(
        savedAt: savedAt,
        videos: videos,
        videoTotal: (json['videoTotal'] as num?)?.toInt() ?? videos.length,
        meta: FetchMeta.fromJson(
          Map<String, dynamic>.from(
            json['meta'] as Map? ?? const <String, dynamic>{},
          ),
        ),
        collections: collections,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCache(String mid, UpLocalSnapshot snapshot) async {
    Map<String, dynamic> colToJson(CollectionInfo c) => <String, dynamic>{
      'key': c.key,
      'type': c.type,
      'id': c.id,
      'name': c.name,
      'cover': c.cover,
      'total': c.total,
      'updated': c.updated,
    };
    final Map<String, dynamic> json = <String, dynamic>{
      'savedAt': snapshot.savedAt,
      'videos': snapshot.videos.map((UpVideo v) => v.toJson()).toList(),
      'videoTotal': snapshot.videoTotal,
      'meta': snapshot.meta.toJson(),
      'collections': snapshot.collections.map(colToJson).toList(),
    };
    await _prefs.setString(_cacheKey(mid), jsonEncode(json));
  }
}

final upDataRepositoryProvider = Provider<UpDataRepository>(
  (Ref ref) => UpDataRepository(
    ref.watch(relayClientProvider),
    ref.watch(sharedPreferencesProvider),
  ),
);
