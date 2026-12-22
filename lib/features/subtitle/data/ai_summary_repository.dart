import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/storage/preferences.dart';
import '../domain/ai_summary.dart';

/// 本机缓存每个视频每条字幕轨最近一次 AI 总结，重复打开不再消耗额度。
class AiSummaryRepository {
  AiSummaryRepository(this._prefs);

  final SharedPreferences _prefs;

  static const String _storageKey = 'bili_ai_summary_cache_v1';
  static const int _maxEntries = 80;

  String _entryKey(String bvid, String lan) => '$bvid|$lan';

  Map<String, dynamic> _readAll() {
    final String? raw = _prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      // 本地缓存损坏时忽略，重新生成即可。
    }
    return <String, dynamic>{};
  }

  AiSummary? load(String bvid, String lan) {
    if (bvid.isEmpty || lan.isEmpty) return null;
    final Map<String, dynamic> all = _readAll();
    final dynamic entry = all[_entryKey(bvid, lan)];
    if (entry is! Map) return null;
    return AiSummary.fromJson(entry);
  }

  Future<void> save(String bvid, String lan, AiSummary summary) async {
    if (bvid.isEmpty || lan.isEmpty) return;
    final Map<String, dynamic> all = _readAll();
    final String key = _entryKey(bvid, lan);
    all.remove(key);
    all[key] = summary.toJson();
    while (all.length > _maxEntries) {
      all.remove(all.keys.first);
    }
    await _prefs.setString(_storageKey, jsonEncode(all));
  }

  Future<void> remove(String bvid, String lan) async {
    final Map<String, dynamic> all = _readAll();
    if (all.remove(_entryKey(bvid, lan)) == null) return;
    await _prefs.setString(_storageKey, jsonEncode(all));
  }
}

final Provider<AiSummaryRepository> aiSummaryRepositoryProvider =
    Provider<AiSummaryRepository>((Ref ref) {
      return AiSummaryRepository(ref.watch(sharedPreferencesProvider));
    });

