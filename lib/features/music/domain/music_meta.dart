import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/storage/preferences.dart';
import 'music_classifier.dart';
import 'music_track.dart';

class MusicMeta {
  const MusicMeta({
    required this.key,
    required this.bvid,
    required this.cid,
    required this.title,
    required this.owner,
    required this.cover,
    this.durationMs = 0,
    this.positionMs = 0,
    this.lastPlayedAt = 0,
    this.playCount = 0,
    this.favorite = false,
    this.inLibrary = false,
    this.addedAt = 0,
    this.hiddenFromLibrary = false,
    this.mediaKind = MusicMediaKind.unknown,
  });

  final String key;
  final String bvid;
  final int cid;
  final String title;
  final String owner;
  final String cover;
  final int durationMs;
  final int positionMs;
  final int lastPlayedAt;
  final int playCount;
  final bool favorite;

  /// 用户通过「加入音乐」显式加入音乐库，不要求提前下载音频。
  final bool inLibrary;
  final int addedAt;

  /// 用户从音乐库显式删除后隐藏该条目，避免自动收集的视频/缓存音频再次出现。
  final bool hiddenFromLibrary;
  final MusicMediaKind mediaKind;

  MusicMeta copyWith({
    String? title,
    String? owner,
    String? cover,
    int? durationMs,
    int? positionMs,
    int? lastPlayedAt,
    int? playCount,
    bool? favorite,
    bool? inLibrary,
    int? addedAt,
    bool? hiddenFromLibrary,
    MusicMediaKind? mediaKind,
  }) {
    return MusicMeta(
      key: key,
      bvid: bvid,
      cid: cid,
      title: title ?? this.title,
      owner: owner ?? this.owner,
      cover: cover ?? this.cover,
      durationMs: durationMs ?? this.durationMs,
      positionMs: positionMs ?? this.positionMs,
      lastPlayedAt: lastPlayedAt ?? this.lastPlayedAt,
      playCount: playCount ?? this.playCount,
      favorite: favorite ?? this.favorite,
      inLibrary: inLibrary ?? this.inLibrary,
      addedAt: addedAt ?? this.addedAt,
      hiddenFromLibrary: hiddenFromLibrary ?? this.hiddenFromLibrary,
      mediaKind: mediaKind ?? this.mediaKind,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'key': key,
    'bvid': bvid,
    'cid': cid,
    'title': title,
    'owner': owner,
    'cover': cover,
    'durationMs': durationMs,
    'positionMs': positionMs,
    'lastPlayedAt': lastPlayedAt,
    'playCount': playCount,
    'favorite': favorite,
    'inLibrary': inLibrary,
    'addedAt': addedAt,
    'hiddenFromLibrary': hiddenFromLibrary,
    'mediaKind': mediaKind.name,
  };

  factory MusicMeta.fromJson(Map<String, dynamic> j) => MusicMeta(
    key: '${j['key'] ?? ''}',
    bvid: '${j['bvid'] ?? ''}',
    cid: (j['cid'] as num?)?.toInt() ?? 0,
    title: '${j['title'] ?? ''}',
    owner: '${j['owner'] ?? ''}',
    cover: '${j['cover'] ?? ''}',
    durationMs: (j['durationMs'] as num?)?.toInt() ?? 0,
    positionMs: (j['positionMs'] as num?)?.toInt() ?? 0,
    lastPlayedAt: (j['lastPlayedAt'] as num?)?.toInt() ?? 0,
    playCount: (j['playCount'] as num?)?.toInt() ?? 0,
    favorite: j['favorite'] == true,
    inLibrary: j['inLibrary'] == true,
    addedAt: (j['addedAt'] as num?)?.toInt() ?? 0,
    hiddenFromLibrary: j['hiddenFromLibrary'] == true,
    mediaKind: _kindFromName('${j['mediaKind'] ?? ''}'),
  );
}

MusicMediaKind _kindFromName(String name) {
  for (final MusicMediaKind k in MusicMediaKind.values) {
    if (k.name == name) return k;
  }
  return MusicMediaKind.unknown;
}

/// 本机音乐库的轻量元数据：喜欢、最近播放与断点续播进度。
class MusicMetaNotifier extends Notifier<Map<String, MusicMeta>> {
  static const String _storageKey = 'music_meta_v1';
  static const int _maxEntries = 300;

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  Map<String, MusicMeta> build() {
    final String? raw = _prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return <String, MusicMeta>{};
    try {
      final dynamic decoded = jsonDecode(raw);
      final List<MapEntry<dynamic, dynamic>> entries =
          <MapEntry<dynamic, dynamic>>[];
      if (decoded is Map) {
        decoded.forEach((dynamic k, dynamic v) {
          entries.add(MapEntry<dynamic, dynamic>(k, v));
        });
      } else if (decoded is List) {
        for (final dynamic item in decoded) {
          if (item is Map) {
            entries.add(MapEntry<dynamic, dynamic>(item['key'] ?? '', item));
          }
        }
      } else {
        return <String, MusicMeta>{};
      }
      final Map<String, MusicMeta> result = <String, MusicMeta>{};
      for (final MapEntry<dynamic, dynamic> entry in entries) {
        final dynamic v = entry.value;
        if (v is Map) {
          final MusicMeta meta = MusicMeta.fromJson(
            Map<String, dynamic>.from(v),
          );
          final String key = meta.key.isNotEmpty ? meta.key : '${entry.key}';
          if (key.isNotEmpty) {
            result[key] = MusicMeta(
              key: key,
              bvid: meta.bvid,
              cid: meta.cid,
              title: meta.title,
              owner: meta.owner,
              cover: meta.cover,
              durationMs: meta.durationMs,
              positionMs: meta.positionMs,
              lastPlayedAt: meta.lastPlayedAt,
              playCount: meta.playCount,
              favorite: meta.favorite,
              inLibrary: meta.inLibrary,
              addedAt: meta.addedAt,
              hiddenFromLibrary: meta.hiddenFromLibrary,
              mediaKind: meta.mediaKind,
            );
          }
        }
      }
      return result;
    } catch (_) {
      return <String, MusicMeta>{};
    }
  }

  MusicMeta? metaFor(String key) => state[key];

  Future<void> _persist(Map<String, MusicMeta> map) async {
    Map<String, MusicMeta> next = map;
    if (next.length > _maxEntries) {
      final List<MusicMeta> sorted = next.values.toList()
        ..sort((MusicMeta a, MusicMeta b) {
          if (a.inLibrary != b.inLibrary) return a.inLibrary ? -1 : 1;
          return b.lastPlayedAt.compareTo(a.lastPlayedAt);
        });
      next = <String, MusicMeta>{
        for (final MusicMeta m in sorted.take(_maxEntries)) m.key: m,
      };
    }
    await _prefs.setString(
      _storageKey,
      jsonEncode(next.values.map((MusicMeta m) => m.toJson()).toList()),
    );
  }

  MusicMeta _baseFromTrack(MusicTrack track) {
    final MusicMeta? old = state[track.key];
    return MusicMeta(
      key: track.key,
      bvid: track.bvid,
      cid: track.cid,
      title: track.title.trim().isNotEmpty ? track.title : (old?.title ?? ''),
      owner: track.owner.trim().isNotEmpty ? track.owner : (old?.owner ?? ''),
      cover: track.cover.trim().isNotEmpty ? track.cover : (old?.cover ?? ''),
      durationMs: track.durationMs > 0
          ? track.durationMs
          : (old?.durationMs ?? 0),
      positionMs: old?.positionMs ?? track.positionMs,
      lastPlayedAt: old?.lastPlayedAt ?? track.lastPlayedAt,
      playCount: old?.playCount ?? track.playCount,
      favorite: old?.favorite ?? track.favorite,
      inLibrary: old?.inLibrary ?? track.inLibrary,
      addedAt: old?.addedAt ?? track.addedAt,
      hiddenFromLibrary: old?.hiddenFromLibrary ?? false,
      mediaKind: track.mediaKind != MusicMediaKind.unknown
          ? track.mediaKind
          : (old?.mediaKind ?? MusicMediaKind.unknown),
    );
  }

  void _put(MusicMeta meta, {bool persist = true}) {
    final Map<String, MusicMeta> next = <String, MusicMeta>{
      ...state,
      meta.key: meta,
    };
    state = next;
    if (persist) {
      _persist(next);
    }
  }

  bool isBvidInLibrary(String bvid) {
    if (bvid.isEmpty) return false;
    return state.values.any((MusicMeta m) => m.bvid == bvid && m.inLibrary);
  }

  /// 快捷入口：不要求已有本地音频，先记录进音乐库，播放时再按需缓存。
  void addToLibrary(MusicTrack track) {
    final MusicMeta base = _baseFromTrack(track);
    final int now = DateTime.now().millisecondsSinceEpoch;
    _put(
      base.copyWith(
        title: track.title.trim().isNotEmpty ? track.title : base.title,
        owner: track.owner.trim().isNotEmpty ? track.owner : base.owner,
        cover: track.cover.trim().isNotEmpty ? track.cover : base.cover,
        durationMs: track.durationMs > 0 ? track.durationMs : base.durationMs,
        inLibrary: true,
        addedAt: base.addedAt > 0 ? base.addedAt : now,
        hiddenFromLibrary: false,
        mediaKind: track.mediaKind != MusicMediaKind.unknown
            ? track.mediaKind
            : base.mediaKind,
      ),
    );
  }

  void removeFromLibrary(MusicTrack track) {
    final MusicMeta base = _baseFromTrack(track);
    _put(
      base.copyWith(
        inLibrary: false,
        addedAt: 0,
        favorite: false,
        hiddenFromLibrary: true,
      ),
    );
  }

  void toggleFavorite(MusicTrack track) {
    final MusicMeta base = _baseFromTrack(track);
    setFavorite(track, !base.favorite);
  }

  /// 在播放页点「喜欢」视为显式收藏，会同步加入音乐库。
  void setFavorite(MusicTrack track, bool favorite) {
    final MusicMeta base = _baseFromTrack(track);
    final bool canAdd = favorite && base.bvid.isNotEmpty && base.cid > 0;
    final int now = DateTime.now().millisecondsSinceEpoch;
    _put(
      base.copyWith(
        favorite: favorite,
        inLibrary: canAdd ? true : base.inLibrary,
        addedAt: canAdd && base.addedAt == 0 ? now : base.addedAt,
        hiddenFromLibrary: canAdd ? false : base.hiddenFromLibrary,
      ),
    );
  }

  void markStarted(MusicTrack track, {Duration? duration, Duration? position}) {
    final MusicMeta base = _baseFromTrack(track);
    final int now = DateTime.now().millisecondsSinceEpoch;
    _put(
      base.copyWith(
        title: track.title.trim().isNotEmpty ? track.title : base.title,
        owner: track.owner.trim().isNotEmpty ? track.owner : base.owner,
        cover: track.cover.trim().isNotEmpty ? track.cover : base.cover,
        durationMs: duration != null && duration.inMilliseconds > 0
            ? duration.inMilliseconds
            : base.durationMs,
        positionMs: position?.inMilliseconds ?? base.positionMs,
        lastPlayedAt: now,
        playCount: base.playCount + 1,
      ),
    );
  }

  void saveProgress(
    MusicTrack track, {
    required Duration position,
    required Duration duration,
  }) {
    final MusicMeta base = _baseFromTrack(track);
    _put(
      base.copyWith(
        durationMs: duration.inMilliseconds > 0
            ? duration.inMilliseconds
            : base.durationMs,
        positionMs: position.inMilliseconds.clamp(0, 1 << 40).toInt(),
      ),
    );
  }
}

final musicMetaProvider =
    NotifierProvider<MusicMetaNotifier, Map<String, MusicMeta>>(
      MusicMetaNotifier.new,
    );
