import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/relay_client.dart';
import '../../../core/storage/preferences.dart';
import '../../../core/utils/formatters.dart';
import '../../benchmark/domain/subtitle_analysis.dart';
import '../domain/subtitle_document.dart';

class SubtitleExtractRepository {
  SubtitleExtractRepository(this._client, this._prefs);

  final RelayClient _client;
  final SharedPreferences _prefs;

  static const String fullCacheKey = 'bili_sub_full_v1';
  static const String metaCacheKey = 'bili_sub_meta_v1';
  static const int _maxCachedDocs = 100;
  static const int _maxCachedMeta = 80;

  Map<String, dynamic> _loadMap(String key) {
    final String? raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    try {
      final dynamic decoded = jsonDecode(raw);
      return decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<void> _trimMap(String key, Map<String, dynamic> map, int max) async {
    if (map.length <= max) {
      await _prefs.setString(key, jsonEncode(map));
      return;
    }
    final List<MapEntry<String, dynamic>> entries = map.entries.toList()
      ..sort((MapEntry<String, dynamic> a, MapEntry<String, dynamic> b) {
        final int ta = ((a.value as Map?)?['ts'] as num?)?.toInt() ?? 0;
        final int tb = ((b.value as Map?)?['ts'] as num?)?.toInt() ?? 0;
        return tb.compareTo(ta);
      });
    final Map<String, dynamic> trimmed = <String, dynamic>{};
    for (final MapEntry<String, dynamic> e in entries.take(max)) {
      trimmed[e.key] = e.value;
    }
    await _prefs.setString(key, jsonEncode(trimmed));
  }

  SubtitleSource? loadCachedSource(String bvid) {
    final Map<String, dynamic> meta = _loadMap(metaCacheKey);
    final dynamic raw = meta[bvid];
    if (raw is! Map) return null;
    try {
      return SubtitleSource.fromJson(Map<String, dynamic>.from(raw));
    } catch (_) {
      return null;
    }
  }

  /// 列出本机缓存过的视频来源（按最近查看/更新排序）。
  List<SubtitleSource> listCachedSources() {
    final Map<String, dynamic> meta = _loadMap(metaCacheKey);
    final List<MapEntry<SubtitleSource, int>> items =
        <MapEntry<SubtitleSource, int>>[];
    for (final MapEntry<String, dynamic> entry in meta.entries) {
      final dynamic raw = entry.value;
      if (raw is! Map) continue;
      try {
        final SubtitleSource source = SubtitleSource.fromJson(
          Map<String, dynamic>.from(raw),
        );
        items.add(
          MapEntry<SubtitleSource, int>(
            source,
            (raw['ts'] as num?)?.toInt() ?? 0,
          ),
        );
      } catch (_) {
        // 跳过损坏的缓存条目。
      }
    }
    items.sort(
      (MapEntry<SubtitleSource, int> a, MapEntry<SubtitleSource, int> b) =>
          b.value.compareTo(a.value),
    );
    return items.map((MapEntry<SubtitleSource, int> e) => e.key).toList();
  }

  Future<void> _saveSource(SubtitleSource source) async {
    final Map<String, dynamic> meta = _loadMap(metaCacheKey);
    final Map<String, dynamic> entry = source.toJson()
      ..['ts'] = DateTime.now().millisecondsSinceEpoch;
    meta[source.bvid] = entry;
    await _trimMap(metaCacheKey, meta, _maxCachedMeta);
  }

  static const Map<String, String> _playerDmParams = <String, String>{
    'dm_img_list': '[]',
    'dm_img_str': 'V2ViR0wgMS4wIChPcGVuR0wgRVMgMi4wIENocm9taXVtKQ',
    'dm_cover_img_str':
        'QU5HTEUgKE5WSURJQSwgTlZJRElBIEdlRm9yY2UgUlRYIDQwNjAgTGFwdG9wIEdQVSAoMHgwMDAwMjhFMCkgRGlyZWN0M0QxMSB2c181XzAgcHNfNV8wLCBEM0QxMSlHb29nbGUgSW5jLiAoTlZJRElBKQ',
    'dm_img_inter': '{"ds":[],"wh":[5231,6067,75],"of":[475,950,475]}',
  };

  /// 优先使用与网页端一致的 WBI 签名接口，签名密钥获取失败时回退旧路径。
  Future<Map<String, dynamic>> _signedGetRaw(
    String path,
    String fallbackPath,
    Map<String, dynamic> query, {
    bool auth = true,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    try {
      return await _client.getWbiRaw(
        path,
        query: query,
        auth: auth,
        timeout: timeout,
      );
    } catch (_) {
      return _client.getRaw(
        'api',
        fallbackPath,
        query: query,
        auth: auth,
        timeout: timeout,
      );
    }
  }

  Future<SubtitleSource> fetchSource(String bvid) async {
    final Map<String, dynamic> view = await _signedGetRaw(
      'x/web-interface/wbi/view',
      'x/web-interface/view',
      <String, dynamic>{'bvid': bvid},
      auth: true,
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

    List<SubtitleTrackOption> tracks = <SubtitleTrackOption>[];
    try {
      final Map<String, dynamic> pv = await _signedGetRaw(
        'x/player/wbi/v2',
        'x/player/v2',
        <String, dynamic>{
          'bvid': bvid,
          'cid': cid,
          ..._playerDmParams,
        },
      );
      final int pvCode = (pv['code'] as num?)?.toInt() ?? -1;
      if (pvCode == 0) {
        final Map<String, dynamic> pvData = Map<String, dynamic>.from(
          pv['data'] as Map? ?? const <String, dynamic>{},
        );
        final Map<String, dynamic> subtitle = Map<String, dynamic>.from(
          pv['subtitle'] ??
              pvData['subtitle'] ??
              const <String, dynamic>{},
        );
        final List<dynamic> subs =
            (subtitle['subtitles'] as List<dynamic>?) ?? const <dynamic>[];
        final Set<String> seenLan = <String>{};
        for (final dynamic raw in subs) {
          if (raw is! Map) continue;
          final String lan = '${raw['lan'] ?? ''}'.trim();
          String url = '${raw['subtitle_url'] ?? ''}'.trim();
          if (url.startsWith('//')) url = 'https:$url';
          if (url.isEmpty || !seenLan.add(lan)) continue;
          final bool isAi =
              lan.startsWith('ai-') ||
              (raw['type'] as num?)?.toInt() == 1 ||
              (raw['ai_type'] as num?)?.toInt() == 1;
          tracks.add(
            SubtitleTrackOption(
              lan: lan,
              lanDoc: '${raw['lan_doc'] ?? ''}'.trim(),
              isAi: isAi,
              subtitleUrl: url,
            ),
          );
        }
      }
    } catch (_) {
      // 字幕列表失败不阻塞页面：没有可用 CC 时由页面自动生成字幕。
    }
    // 保留本机已经生成过的本地转写字幕轨（页面不会展示来源，只用于缓存读取）。
    final SubtitleSource? cached = loadCachedSource(bvid);
    if (cached != null) {
      final Set<String> seenLan = tracks
          .map((SubtitleTrackOption t) => t.lan)
          .toSet();
      for (final SubtitleTrackOption t in cached.tracks) {
        if (!t.lan.startsWith('local-')) continue;
        if (seenLan.contains(t.lan)) continue;
        if (loadCachedDocument(bvid, t.lan) == null) continue;
        tracks.add(t);
        seenLan.add(t.lan);
      }
    }
    final SubtitleSource source = SubtitleSource(
      bvid: bvid,
      title: '${data['title'] ?? ''}'.trim(),
      owner: '${owner['name'] ?? ''}'.trim(),
      ownerMid: '${owner['mid'] ?? ''}'.trim() == '0'
          ? ''
          : '${owner['mid'] ?? ''}'.trim(),
      cover: picUrl(data['pic']),
      play: (stat['view'] as num?)?.toInt() ?? 0,
      pubdate:
          (data['pubdate'] as num?)?.toInt() ??
          (data['ctime'] as num?)?.toInt() ??
          0,
      danmaku: (stat['danmaku'] as num?)?.toInt() ?? 0,
      like: (stat['like'] as num?)?.toInt() ?? 0,
      coin: (stat['coin'] as num?)?.toInt() ?? 0,
      favorite: (stat['favorite'] as num?)?.toInt() ?? 0,
      comment: (stat['reply'] as num?)?.toInt() ?? 0,
      share: (stat['share'] as num?)?.toInt() ?? 0,
      duration: (data['duration'] as num?)?.toInt() ?? 0,
      cid: cid,
      tracks: tracks,
    );
    await _saveSource(source);
    return source;
  }

  /// 只刷新播放/互动/发布时间等元数据，保留已有的字幕轨缓存。
  /// 供「AI 借鉴数据包」为旧缓存补全统计信息，失败时返回 null 不阻塞页面。
  Future<SubtitleSource?> refreshSourceStats(SubtitleSource source) async {
    try {
      final Map<String, dynamic> view = await _signedGetRaw(
        'x/web-interface/wbi/view',
        'x/web-interface/view',
        <String, dynamic>{'bvid': source.bvid},
        auth: true,
      );
      final int code = (view['code'] as num?)?.toInt() ?? -1;
      if (code != 0 || view['data'] is! Map) return null;
      final Map<String, dynamic> data = Map<String, dynamic>.from(
        view['data'] as Map,
      );
      final Map<String, dynamic> owner = Map<String, dynamic>.from(
        data['owner'] as Map? ?? const <String, dynamic>{},
      );
      final Map<String, dynamic> stat = Map<String, dynamic>.from(
        data['stat'] as Map? ?? const <String, dynamic>{},
      );
      final int mid = (owner['mid'] as num?)?.toInt() ?? 0;
      final SubtitleSource updated = SubtitleSource(
        bvid: source.bvid,
        title: '${data['title'] ?? source.title}'.trim(),
        owner: '${owner['name'] ?? source.owner}'.trim(),
        ownerMid: mid > 0 ? '$mid' : source.ownerMid,
        cover: picUrl(data['pic']).isEmpty
            ? source.cover
            : picUrl(data['pic']),
        play: (stat['view'] as num?)?.toInt() ?? source.play,
        pubdate:
            (data['pubdate'] as num?)?.toInt() ??
            (data['ctime'] as num?)?.toInt() ??
            source.pubdate,
        danmaku: (stat['danmaku'] as num?)?.toInt() ?? source.danmaku,
        like: (stat['like'] as num?)?.toInt() ?? source.like,
        coin: (stat['coin'] as num?)?.toInt() ?? source.coin,
        favorite: (stat['favorite'] as num?)?.toInt() ?? source.favorite,
        comment: (stat['reply'] as num?)?.toInt() ?? source.comment,
        share: (stat['share'] as num?)?.toInt() ?? source.share,
        duration: (data['duration'] as num?)?.toInt() ?? source.duration,
        cid: source.cid,
        tracks: source.tracks,
      );
      await _saveSource(updated);
      return updated;
    } catch (_) {
      return null;
    }
  }

  /// 保存本地转写字幕，并把本地字幕轨合并进视频信息缓存。
  Future<void> saveLocalDocument(
    SubtitleSource source,
    SubtitleDocument doc,
  ) async {
    final Map<String, dynamic> docs = _loadMap(fullCacheKey);
    final Map<String, dynamic> entry = doc.toJson()
      ..['ts'] = DateTime.now().millisecondsSinceEpoch;
    docs['${source.bvid}|${doc.track.lan}'] = entry;
    await _trimMap(fullCacheKey, docs, _maxCachedDocs);

    final List<SubtitleTrackOption> tracks = List<SubtitleTrackOption>.of(
      source.tracks,
    );
    if (!tracks.any((SubtitleTrackOption t) => t.lan == doc.track.lan)) {
      tracks.add(doc.track);
    }
    await _saveSource(
      SubtitleSource(
        bvid: source.bvid,
        title: source.title,
        owner: source.owner,
        ownerMid: source.ownerMid,
        cover: source.cover,
        play: source.play,
        pubdate: source.pubdate,
        danmaku: source.danmaku,
        like: source.like,
        coin: source.coin,
        favorite: source.favorite,
        comment: source.comment,
        share: source.share,
        duration: source.duration,
        cid: source.cid,
        tracks: tracks,
      ),
    );
  }

  SubtitleDocument? loadCachedDocument(String bvid, String lan) {
    final Map<String, dynamic> docs = _loadMap(fullCacheKey);
    final dynamic raw = docs['$bvid|$lan'];
    if (raw is! Map) return null;
    try {
      final SubtitleDocument doc = SubtitleDocument.fromJson(
        Map<String, dynamic>.from(raw),
      );
      return doc.cues.isEmpty ? null : doc;
    } catch (_) {
      return null;
    }
  }

  Future<SubtitleDocument> fetchDocument(
    SubtitleSource source,
    SubtitleTrackOption track, {
    bool force = false,
  }) async {
    if (track.subtitleUrl.isEmpty) {
      throw const RelayException(-1, '该字幕轨没有下载地址');
    }
    final SubtitleDocument? cached = force
        ? null
        : loadCachedDocument(source.bvid, track.lan);
    if (cached != null && cached.cues.isNotEmpty) {
      return SubtitleDocument(
        bvid: source.bvid,
        title: source.title.isNotEmpty ? source.title : cached.title,
        owner: source.owner.isNotEmpty ? source.owner : cached.owner,
        cover: source.cover.isNotEmpty ? source.cover : cached.cover,
        duration: source.duration > 0 ? source.duration : cached.duration,
        track: cached.track,
        cues: cached.cues,
      );
    }

    final Map<String, dynamic> sj = await _client.getCdnJson(track.subtitleUrl);
    final List<dynamic> rawCues =
        (sj['body'] as List<dynamic>?) ?? const <dynamic>[];
    final List<SubtitleCue> cues = <SubtitleCue>[];
    for (final dynamic c in rawCues) {
      if (c is Map && c['content'] is String) {
        final String content = '${c['content']}';
        if (content.trim().isEmpty) continue;
        cues.add(
          SubtitleCue(
            from: (c['from'] as num?)?.toDouble() ?? 0,
            to: (c['to'] as num?)?.toDouble() ?? 0,
            content: content,
          ),
        );
      }
    }
    if (cues.isEmpty) throw const RelayException(-1, '字幕内容为空');
    final SubtitleDocument doc = SubtitleDocument(
      bvid: source.bvid,
      title: source.title,
      owner: source.owner,
      cover: source.cover,
      duration: source.duration,
      track: track,
      cues: cues,
    );
    final Map<String, dynamic> docs = _loadMap(fullCacheKey);
    final Map<String, dynamic> entry = doc.toJson()
      ..['ts'] = DateTime.now().millisecondsSinceEpoch;
    docs['${source.bvid}|${track.lan}'] = entry;
    await _trimMap(fullCacheKey, docs, _maxCachedDocs);
    return doc;
  }

  int get cachedDocumentCount {
    final Set<String> bvids = <String>{};
    for (final String key in _loadMap(fullCacheKey).keys) {
      bvids.add(key.split('|').first);
    }
    return bvids.length;
  }

  Future<void> clearCaches() async {
    await _prefs.remove(fullCacheKey);
    await _prefs.remove(metaCacheKey);
  }
}

final subtitleExtractRepositoryProvider = Provider<SubtitleExtractRepository>(
  (Ref ref) => SubtitleExtractRepository(
    ref.watch(relayClientProvider),
    ref.watch(sharedPreferencesProvider),
  ),
);
