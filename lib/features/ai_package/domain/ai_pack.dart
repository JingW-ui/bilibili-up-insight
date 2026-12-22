import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/storage/preferences.dart';

class AiPack {
  const AiPack({
    required this.id,
    required this.mid,
    required this.upName,
    required this.markdown,
    required this.createdAt,
    required this.hasSubtitle,
  });

  final String id;
  final String mid;
  final String upName;
  final String markdown;
  final int createdAt;
  final bool hasSubtitle;

  String get title => '$upName · AI 借鉴数据包';

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'mid': mid,
    'upName': upName,
    'markdown': markdown,
    'createdAt': createdAt,
    'hasSubtitle': hasSubtitle,
  };

  factory AiPack.fromJson(Map<String, dynamic> j) => AiPack(
    id: '${j['id'] ?? ''}',
    mid: '${j['mid'] ?? ''}',
    upName: '${j['upName'] ?? ''}',
    markdown: '${j['markdown'] ?? ''}',
    createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
    hasSubtitle: j['hasSubtitle'] == true,
  );
}

class AiPackNotifier extends Notifier<List<AiPack>> {
  static const String _storageKey = 'bili_ai_packs_v1';
  static const int _maxPacks = 30;

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  List<AiPack> build() {
    final String? raw = _prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return const <AiPack>[];
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! List) return const <AiPack>[];
      return decoded
          .whereType<Map>()
          .map((Map e) => AiPack.fromJson(Map<String, dynamic>.from(e)))
          .where((AiPack p) => p.markdown.isNotEmpty)
          .toList();
    } catch (_) {
      return const <AiPack>[];
    }
  }

  Future<void> _persist(List<AiPack> list) async {
    await _prefs.setString(
      _storageKey,
      jsonEncode(list.map((AiPack p) => p.toJson()).toList()),
    );
  }

  Future<AiPack> add({
    required String mid,
    required String upName,
    required String markdown,
    required bool hasSubtitle,
  }) async {
    final int now = DateTime.now().millisecondsSinceEpoch;
    final AiPack pack = AiPack(
      id: 'pack-$now',
      mid: mid,
      upName: upName,
      markdown: markdown,
      createdAt: now,
      hasSubtitle: hasSubtitle,
    );
    final List<AiPack> next = <AiPack>[pack, ...state].take(_maxPacks).toList();
    state = next;
    await _persist(next);
    return pack;
  }

  Future<void> remove(String id) async {
    final List<AiPack> next = state.where((AiPack p) => p.id != id).toList();
    state = next;
    await _persist(next);
  }

  Future<void> restore(AiPack pack) async {
    if (state.any((AiPack p) => p.id == pack.id)) return;
    final List<AiPack> next = <AiPack>[pack, ...state]
      ..sort((AiPack a, AiPack b) => b.createdAt.compareTo(a.createdAt));
    state = next.take(_maxPacks).toList();
    await _persist(state);
  }
}

final aiPacksProvider = NotifierProvider<AiPackNotifier, List<AiPack>>(
  AiPackNotifier.new,
);
