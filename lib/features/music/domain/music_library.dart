import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai_package/domain/local_library.dart';
import '../../subtitle/data/audio_download_repository.dart';
import '../../subtitle/domain/subtitle_document.dart';
import 'music_meta.dart';
import 'music_track.dart';

class MusicLibraryData {
  const MusicLibraryData({required this.tracks});

  final List<MusicTrack> tracks;

  List<MusicTrack> get favorites =>
      tracks.where((MusicTrack t) => t.favorite).toList(growable: false);

  List<MusicTrack> get recent {
    final List<MusicTrack> list = tracks
        .where((MusicTrack t) => t.lastPlayedAt > 0)
        .toList();
    list.sort(
      (MusicTrack a, MusicTrack b) => b.lastPlayedAt.compareTo(a.lastPlayedAt),
    );
    return list;
  }

  int get cachedCount => tracks.where((MusicTrack t) => t.isCached).length;
}

/// 把“已分析过的视频 + 本地缓存音频 + 本机听歌元数据”合并成音乐库。
final musicLibraryProvider = FutureProvider.autoDispose<MusicLibraryData>((
  Ref ref,
) async {
  final LocalLibrary local = await ref.watch(localLibraryProvider.future);
  final Map<String, MusicMeta> meta = ref.watch(musicMetaProvider);

  final Map<String, CachedAudio> audioByKey = <String, CachedAudio>{
    for (final CachedAudio a in local.audios)
      if (a.bvid.isNotEmpty && a.cid > 0) '${a.bvid}_${a.cid}': a,
  };
  final Map<String, MusicTrack> merged = <String, MusicTrack>{};

  MusicTrack withMeta(MusicTrack base, {bool applyPosition = true}) {
    final MusicMeta? m = meta[base.key];
    if (m == null) return base;
    return base.copyWith(
      title: base.title.trim().isEmpty ? m.title : base.title,
      owner: base.owner.trim().isEmpty ? m.owner : base.owner,
      cover: base.cover.trim().isEmpty ? m.cover : base.cover,
      durationMs: m.durationMs > 0 ? m.durationMs : base.durationMs,
      positionMs: applyPosition ? m.positionMs : base.positionMs,
      lastPlayedAt: m.lastPlayedAt,
      playCount: m.playCount,
      favorite: m.favorite,
    );
  }

  for (final SubtitleSource v in local.videos) {
    if (v.bvid.isEmpty) continue;
    final String key = '${v.bvid}_${v.cid}';
    final CachedAudio? audio = audioByKey[key];
    final MusicTrack base = MusicTrack(
      bvid: v.bvid,
      cid: v.cid,
      title: v.title.trim().isNotEmpty ? v.title : (audio?.title ?? v.bvid),
      owner: v.owner.trim().isNotEmpty ? v.owner : (audio?.owner ?? ''),
      cover: v.cover.trim().isNotEmpty ? v.cover : (audio?.cover ?? ''),
      audioPath: audio?.path ?? '',
      sizeBytes: audio?.sizeBytes ?? 0,
      cachedAt: audio?.cachedAt ?? 0,
      durationMs: v.duration > 0 ? v.duration * 1000 : 0,
    );
    merged[key] = withMeta(base);
  }

  for (final CachedAudio a in local.audios) {
    if (a.bvid.isEmpty && a.path.isEmpty) continue;
    final String key = a.bvid.isNotEmpty
        ? '${a.bvid}_${a.cid}'
        : 'path:${a.path}';
    if (merged.containsKey(key)) continue;
    final MusicTrack base = MusicTrack(
      bvid: a.bvid,
      cid: a.cid,
      title: a.title.trim().isNotEmpty ? a.title : a.bvid,
      owner: a.owner,
      cover: a.cover,
      audioPath: a.path,
      sizeBytes: a.sizeBytes,
      cachedAt: a.cachedAt,
    );
    merged[key] = withMeta(base);
  }

  final List<MusicTrack> tracks = merged.values.toList();
  tracks.sort((MusicTrack a, MusicTrack b) {
    if (a.lastPlayedAt != b.lastPlayedAt) {
      return b.lastPlayedAt.compareTo(a.lastPlayedAt);
    }
    if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
    if (a.cachedAt != b.cachedAt) return b.cachedAt.compareTo(a.cachedAt);
    return a.displayTitle.compareTo(b.displayTitle);
  });
  return MusicLibraryData(tracks: tracks);
});
