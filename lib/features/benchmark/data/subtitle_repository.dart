import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/relay_client.dart';
import '../../../core/storage/preferences.dart';
import '../domain/subtitle_analysis.dart';

class SubtitleRunOutcome {
  const SubtitleRunOutcome({this.analysis, this.warning = '', this.error = ''});
  final SubtitleAnalysis? analysis;
  final String warning;
  final String error;
}

class SubtitleRepository {
  SubtitleRepository(this._client, this._prefs);

  final RelayClient _client;
  final SharedPreferences _prefs;

  static const int maxSubVideos = 50;
  static const int cacheMax = 400;
  static const String _cacheKey = 'bili_sub_cache_v1';
  static const List<int> _riskCodes = <int>[-412, -352, -799, -403];
  static const Map<String, String> _playerDmParams = <String, String>{
    'dm_img_list': '[]',
    'dm_img_str': 'V2ViR0wgMS4wIChPcGVuR0wgRVMgMi4wIENocm9taXVtKQ',
    'dm_cover_img_str':
        'QU5HTEUgKE5WSURJQSwgTlZJRElBIEdlRm9yY2UgUlRYIDQwNjAgTGFwdG9wIEdQVSAoMHgwMDAwMjhFMCkgRGlyZWN0M0QxMSB2c181XzAgcHNfNV8wLCBEM0QxMSlHb29nbGUgSW5jLiAoTlZJRElBKQ',
    'dm_img_inter': '{"ds":[],"wh":[5231,6067,75],"of":[475,950,475]}',
  };

  String _analysisKey(String mid) => 'bili_bench_sub_analysis_v1_$mid';

  Future<Map<String, dynamic>> _signedGetRaw(
    String path,
    String fallbackPath,
    Map<String, dynamic> query,
  ) async {
    try {
      return await _client.getWbiRaw(
        path,
        query: query,
        timeout: const Duration(seconds: 12),
      );
    } catch (_) {
      return _client.getRaw(
        'api',
        fallbackPath,
        query: query,
        timeout: const Duration(seconds: 12),
      );
    }
  }

  Map<String, dynamic> _loadCache() {
    final String? raw = _prefs.getString(_cacheKey);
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

  Future<void> _persistCache(Map<String, dynamic> cache) async {
    if (cache.length > cacheMax) {
      final List<MapEntry<String, dynamic>> entries = cache.entries.toList()
        ..sort((MapEntry<String, dynamic> a, MapEntry<String, dynamic> b) {
          final int ta = ((a.value as Map)['ts'] as num?)?.toInt() ?? 0;
          final int tb = ((b.value as Map)['ts'] as num?)?.toInt() ?? 0;
          return tb.compareTo(ta);
        });
      final Map<String, dynamic> trimmed = <String, dynamic>{};
      for (final MapEntry<String, dynamic> e in entries.take(cacheMax)) {
        trimmed[e.key] = e.value;
      }
      cache.clear();
      cache.addAll(trimmed);
    }
    await _prefs.setString(_cacheKey, jsonEncode(cache));
  }

  int get cachedSubtitleCount {
    final Set<String> bvids = <String>{..._loadCache().keys};
    final String? rawFull = _prefs.getString('bili_sub_full_v1');
    if (rawFull != null && rawFull.isNotEmpty) {
      try {
        final dynamic decoded = jsonDecode(rawFull);
        if (decoded is Map) {
          for (final String key in decoded.keys.map((dynamic k) => '$k')) {
            bvids.add(key.split('|').first);
          }
        }
      } catch (_) {}
    }
    return bvids.length;
  }

  Future<void> clearSubtitleCache() async {
    await _prefs.remove(_cacheKey);
    await _prefs.remove('bili_sub_full_v1');
    await _prefs.remove('bili_sub_meta_v1');
  }

  SubtitleAnalysis? loadAnalysis(String mid) {
    final String? raw = _prefs.getString(_analysisKey(mid));
    if (raw == null || raw.isEmpty) return null;
    try {
      return SubtitleAnalysis.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveAnalysis(String mid, SubtitleAnalysis analysis) async {
    await _prefs.setString(_analysisKey(mid), jsonEncode(analysis.toJson()));
  }

  Future<SubtitleRunOutcome> analyze({
    required String mid,
    required String scopeName,
    required List<SubtitleScopeItem> items,
    required bool truncated,
    required void Function(int done, int total, String stage) onProgress,
  }) async {
    if (items.isEmpty) {
      return const SubtitleRunOutcome(error: '没有可分析的视频');
    }
    final Map<String, dynamic> cache = _loadCache();
    final List<VideoSubtitleRow> results = <VideoSubtitleRow>[];
    String riskMsg = '';
    final math.Random rnd = math.Random();

    for (int i = 0; i < items.length; i++) {
      final SubtitleScopeItem v = items[i];
      onProgress(
        i,
        items.length,
        '正在处理《${v.title.length > 18 ? v.title.substring(0, 18) : v.title}》…',
      );

      final dynamic cached = cache[v.bvid];
      if (cached is Map && cached['ok'] == true) {
        final VideoSubtitleRow row = VideoSubtitleRow.fromJson(
          Map<String, dynamic>.from(cached),
        );
        row.bvid = v.bvid;
        row.title = v.title;
        row.pic = v.pic;
        row.play = v.play;
        results.add(row);
        onProgress(i + 1, items.length, '命中本地缓存');
        continue;
      }

      final VideoSubtitleRow row = VideoSubtitleRow(
        bvid: v.bvid,
        title: v.title,
        pic: v.pic,
        play: v.play,
      );
      try {
        final Map<String, dynamic> view = await _signedGetRaw(
          'x/web-interface/wbi/view',
          'x/web-interface/view',
          <String, dynamic>{'bvid': v.bvid},
        );
        final int viewCode = (view['code'] as num?)?.toInt() ?? -1;
        if (viewCode != 0 || view['data'] is! Map) {
          throw RelayException(
            viewCode,
            '视频信息失败：${view['message'] ?? 'code $viewCode'}',
          );
        }
        final Map<String, dynamic> d = Map<String, dynamic>.from(
          view['data'] as Map,
        );
        row.title = v.title.isNotEmpty ? v.title : '${d['title'] ?? ''}';
        row.pic = v.pic.isNotEmpty ? v.pic : picUrlFrom(d['pic']);
        final Map<String, dynamic> stat = Map<String, dynamic>.from(
          d['stat'] as Map? ?? const <String, dynamic>{},
        );
        row.play = (stat['view'] as num?)?.toInt() ?? v.play;
        final int cid = (d['cid'] as num?)?.toInt() ?? 0;
        if (cid <= 0) throw const RelayException(-1, '视频 cid 为空');

        final Map<String, dynamic> pv = await _signedGetRaw(
          'x/player/wbi/v2',
          'x/player/v2',
          <String, dynamic>{
            'bvid': v.bvid,
            'cid': cid,
            ..._playerDmParams,
          },
        );
        final int pvCode = (pv['code'] as num?)?.toInt() ?? -1;
        if (pvCode != 0) {
          if (_riskCodes.contains(pvCode)) {
            riskMsg = 'B 站返回 $pvCode（${pv['message'] ?? '风控校验'}）';
            break;
          }
          throw RelayException(
            pvCode,
            '字幕列表失败：${pv['message'] ?? 'code $pvCode'}',
          );
        }
        final Map<String, dynamic> pvData = Map<String, dynamic>.from(
          pv['data'] as Map? ?? const <String, dynamic>{},
        );
        final Map<String, dynamic> subtitle = Map<String, dynamic>.from(
          pv['subtitle'] ?? pvData['subtitle'] ?? const <String, dynamic>{},
        );
        final List<dynamic> subs =
            (subtitle['subtitles'] as List<dynamic>?) ?? const <dynamic>[];
        Map<String, dynamic>? chosen;
        for (final dynamic s in subs) {
          if (s is Map && s['lan'] == 'ai-zh') {
            chosen = Map<String, dynamic>.from(s);
            break;
          }
        }
        chosen ??= _firstPrefixLang(subs, 'zh');
        chosen ??= subs.isNotEmpty && subs.first is Map
            ? Map<String, dynamic>.from(subs.first as Map)
            : null;
        if (chosen == null) {
          row.ok = true;
          row.hasSub = false;
          row.note = '该视频没有可用字幕';
        } else {
          String subUrl = '${chosen['subtitle_url'] ?? ''}';
          if (subUrl.startsWith('//')) subUrl = 'https:$subUrl';
          final Map<String, dynamic> sj = await _client.getCdnJson(subUrl);
          final List<dynamic> rawCues =
              (sj['body'] as List<dynamic>?) ?? const <dynamic>[];
          final List<SubtitleCue> cues = <SubtitleCue>[];
          for (final dynamic c in rawCues) {
            if (c is Map && c['content'] is String) {
              cues.add(
                SubtitleCue(
                  from: (c['from'] as num?)?.toDouble() ?? 0,
                  to: (c['to'] as num?)?.toDouble() ?? 0,
                  content: '${c['content']}',
                ),
              );
            }
          }
          if (cues.isEmpty) {
            row.ok = true;
            row.hasSub = false;
            row.note = '字幕内容为空';
          } else {
            row.applyMetrics(SubtitleMetrics.analyzeCues(cues));
            row.ok = true;
            row.hasSub = true;
            row.lan = '${chosen['lan'] ?? ''}';
            row.note = '';
          }
        }
      } on RelayException catch (e) {
        if (e.code == 412 || e.code == 429 || _riskCodes.contains(e.code)) {
          riskMsg = e.message;
          break;
        }
        row.ok = false;
        row.hasSub = false;
        row.error = e.message;
      } catch (e) {
        row.ok = false;
        row.hasSub = false;
        row.error = '$e';
      }

      if (row.ok) {
        final Map<String, dynamic> strip = row.toJson();
        strip['ts'] = DateTime.now().millisecondsSinceEpoch;
        cache[row.bvid] = strip;
        await _persistCache(cache);
      }
      results.add(row);
      onProgress(
        i + 1,
        items.length,
        '已完成《${row.title.length > 18 ? row.title.substring(0, 18) : row.title}》',
      );

      final bool isLast = i == items.length - 1;
      if (!isLast) {
        await Future<void>.delayed(
          Duration(milliseconds: 1200 + rnd.nextInt(351)),
        );
      }
    }

    if (results.isEmpty) {
      return SubtitleRunOutcome(
        error: '${riskMsg.isNotEmpty ? riskMsg : '没有拿到任何可用数据'}。未产生分析结果，请稍后重试。',
      );
    }

    final SubtitleAnalysis analysis = SubtitleAnalysis(
      scopeName: scopeName + (truncated ? '（仅取前 $maxSubVideos 集）' : ''),
      results: results,
      agg: SubtitleAgg.aggregate(results),
      at: DateTime.now().millisecondsSinceEpoch,
      truncated: truncated,
    );
    await saveAnalysis(mid, analysis);
    final String warning = riskMsg.isNotEmpty
        ? '$riskMsg。已停止抓取并保留前面已分析的结果。B 站播放器接口的限流一般需要等 5–15 分钟才恢复，建议稍后再试，或把分析范围调小。'
        : '';
    return SubtitleRunOutcome(analysis: analysis, warning: warning);
  }

  Map<String, dynamic>? _firstPrefixLang(List<dynamic> subs, String prefix) {
    for (final dynamic s in subs) {
      if (s is Map && '${s['lan'] ?? ''}'.startsWith(prefix)) {
        return Map<String, dynamic>.from(s);
      }
    }
    return null;
  }

  String picUrlFrom(dynamic v) {
    String u = '${v ?? ''}';
    if (u.startsWith('//')) return 'https:$u';
    if (u.startsWith('http://')) return 'https://${u.substring(7)}';
    return u;
  }
}

class SubtitleScopeItem {
  const SubtitleScopeItem({
    required this.bvid,
    required this.title,
    required this.pic,
    required this.play,
  });
  final String bvid;
  final String title;
  final String pic;
  final int play;
}

final subtitleRepositoryProvider = Provider<SubtitleRepository>(
  (Ref ref) => SubtitleRepository(
    ref.watch(relayClientProvider),
    ref.watch(sharedPreferencesProvider),
  ),
);
