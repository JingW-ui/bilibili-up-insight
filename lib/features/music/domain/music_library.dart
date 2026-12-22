import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai_package/domain/local_library.dart';
import '../../subtitle/data/audio_download_repository.dart';
import '../../subtitle/domain/subtitle_document.dart';
import 'music_classifier.dart';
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
      inLibrary: m.inLibrary,
      addedAt: m.addedAt,
      mediaKind: m.mediaKind != MusicMediaKind.unknown
          ? m.mediaKind
          : base.mediaKind,
    );
  }

  /// 自动收集的条目用轻量规则过滤明显非音乐内容；手动加入的（inLibrary）永远保留。
  bool autoAllowed(String key, String title, int durationSec) {
    final MusicMeta? m = meta[key];
    if (m?.inLibrary ?? false) return true;
    final MusicMediaKind kind =
        (m != null && m.mediaKind != MusicMediaKind.unknown)
        ? m.mediaKind
        : MusicClassifier.classify(
            title: title,
            durationSec: durationSec,
          ).kind;
    return kind != MusicMediaKind.nonMusic;
  }

  for (final SubtitleSource v in local.videos) {
    if (v.bvid.isEmpty) continue;
    final String key = '${v.bvid}_${v.cid}';
    final CachedAudio? audio = audioByKey[key];
    final String baseTitle = v.title.trim().isNotEmpty
        ? v.title
        : (audio?.title ?? v.bvid);
    if (!autoAllowed(key, baseTitle, v.duration)) continue;
    final MusicTrack base = MusicTrack(
      bvid: v.bvid,
      cid: v.cid,
      title: baseTitle,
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
    final String title = a.title.trim().isNotEmpty ? a.title : a.bvid;
    if (!autoAllowed(key, title, 0)) continue;
    final MusicTrack base = MusicTrack(
      bvid: a.bvid,
      cid: a.cid,
      title: title,
      owner: a.owner,
      cover: a.cover,
      audioPath: a.path,
      sizeBytes: a.sizeBytes,
      cachedAt: a.cachedAt,
    );
    merged[key] = withMeta(base);
  }

  // 用户通过视频卡片「加入音乐」显式收藏的条目：无需先下载音频，播放时再缓存。
  for (final MusicMeta m in meta.values) {
    if (!m.inLibrary || m.bvid.isEmpty || m.cid <= 0) continue;
    final String key = '${m.bvid}_${m.cid}';
    if (merged.containsKey(key)) continue;
    merged[key] = withMeta(
      MusicTrack(
        bvid: m.bvid,
        cid: m.cid,
        title: m.title.trim().isNotEmpty ? m.title : m.bvid,
        owner: m.owner,
        cover: m.cover,
        durationMs: m.durationMs,
        inLibrary: true,
        addedAt: m.addedAt,
      ),
      applyPosition: false,
    );
  }

  final List<MusicTrack> tracks = merged.values
      .where(
        (MusicTrack t) => !(meta[t.key]?.hiddenFromLibrary ?? false),
      )
      .toList();
  tracks.sort((MusicTrack a, MusicTrack b) {
    if (a.lastPlayedAt != b.lastPlayedAt) {
      return b.lastPlayedAt.compareTo(a.lastPlayedAt);
    }
    if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
    if (a.addedAt != b.addedAt) return b.addedAt.compareTo(a.addedAt);
    if (a.cachedAt != b.cachedAt) return b.cachedAt.compareTo(a.cachedAt);
    return a.displayTitle.compareTo(b.displayTitle);
  });
  return MusicLibraryData(tracks: tracks);
});
