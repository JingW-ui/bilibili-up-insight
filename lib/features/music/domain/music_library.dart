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

String _firstNonEmpty(List<String> values) {
  for (final String value in values) {
    final String trimmed = value.trim();
    if (trimmed.isNotEmpty) return trimmed;
  }
  return '';
}

/// 音乐库只收录用户显式加入的曲目（「加入音乐」或在播放页点「喜欢」）。
/// 字幕分析缓存、本地 ASR 音频、音频下载都不会改变音乐库成员资格，
/// 它们只用于补全已加入曲目的封面、时长与本地缓存路径。
final musicLibraryProvider = FutureProvider.autoDispose<MusicLibraryData>((
  Ref ref,
) async {
  final LocalLibrary local = await ref.watch(localLibraryProvider.future);
  final Map<String, MusicMeta> meta = ref.watch(musicMetaProvider);

  final Map<String, CachedAudio> audioByKey = <String, CachedAudio>{
    for (final CachedAudio a in local.audios)
      if (a.bvid.isNotEmpty && a.cid > 0) '${a.bvid}_${a.cid}': a,
  };
  final Map<String, SubtitleSource> videoByBvid = <String, SubtitleSource>{
    for (final SubtitleSource v in local.videos)
      if (v.bvid.isNotEmpty) v.bvid: v,
  };

  final List<MusicTrack> tracks = <MusicTrack>[];
  for (final MusicMeta m in meta.values) {
    if (!m.inLibrary || m.hiddenFromLibrary) continue;
    if (m.bvid.isEmpty || m.cid <= 0) continue;
    final String key = '${m.bvid}_${m.cid}';
    final CachedAudio? audio = audioByKey[key];
    final SubtitleSource? video = videoByBvid[m.bvid];
    final bool sameCid =
        video != null && (video.cid == m.cid || video.cid <= 0);
    final int fallbackDurationMs = sameCid && video.duration > 0
        ? video.duration * 1000
        : 0;
    final MusicTrack track = MusicTrack(
      bvid: m.bvid,
      cid: m.cid,
      title: _firstNonEmpty(<String>[
        m.title,
        if (video != null) video.title,
        if (audio != null) audio.title,
        m.bvid,
      ]),
      owner: _firstNonEmpty(<String>[
        m.owner,
        if (video != null) video.owner,
        if (audio != null) audio.owner,
      ]),
      cover: _firstNonEmpty(<String>[
        m.cover,
        if (video != null) video.cover,
        if (audio != null) audio.cover,
      ]),
      audioPath: audio?.path ?? '',
      sizeBytes: audio?.sizeBytes ?? 0,
      cachedAt: audio?.cachedAt ?? 0,
      durationMs: m.durationMs > 0 ? m.durationMs : fallbackDurationMs,
      positionMs: m.positionMs,
      lastPlayedAt: m.lastPlayedAt,
      playCount: m.playCount,
      favorite: m.favorite,
      inLibrary: true,
      addedAt: m.addedAt,
      mediaKind: m.mediaKind,
    );
    tracks.add(track);
  }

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
