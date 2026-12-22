import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../subtitle/data/audio_download_repository.dart';
import '../../subtitle/data/subtitle_extract_repository.dart';
import '../../subtitle/domain/subtitle_document.dart';

class LocalLibrary {
  const LocalLibrary({required this.videos, required this.audios});

  final List<SubtitleSource> videos;
  final List<CachedAudio> audios;
}

/// 汇总本机已分析过的视频（字幕来源缓存）与已缓存音频，
/// 供「数据包」页直接查看和继续播放。
final localLibraryProvider = FutureProvider.autoDispose<LocalLibrary>((
  Ref ref,
) async {
  final SubtitleExtractRepository subtitleRepo = ref.watch(
    subtitleExtractRepositoryProvider,
  );
  final AudioDownloadRepository audioRepo = ref.watch(
    audioDownloadRepositoryProvider,
  );
  final List<SubtitleSource> videos = subtitleRepo.listCachedSources();
  final List<CachedAudio> rawAudios = await audioRepo.listCachedAudio();
  final Map<String, SubtitleSource> byBvid = <String, SubtitleSource>{
    for (final SubtitleSource s in videos) s.bvid: s,
  };
  final List<CachedAudio> audios = rawAudios.map((CachedAudio audio) {
    final SubtitleSource? source = byBvid[audio.bvid];
    if (source == null) return audio;
    return CachedAudio(
      path: audio.path,
      bvid: audio.bvid,
      cid: audio.cid,
      title: audio.title.isEmpty ? source.title : audio.title,
      owner: audio.owner.isEmpty ? source.owner : audio.owner,
      cover: audio.cover.isEmpty ? source.cover : audio.cover,
      sizeBytes: audio.sizeBytes,
      cachedAt: audio.cachedAt,
    );
  }).toList();
  return LocalLibrary(videos: videos, audios: audios);
});
