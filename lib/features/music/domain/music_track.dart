/// 音乐库里的一首“歌”：本质上是 B 站视频的音频缓存，
/// 既可以是已分析过的视频（可随播随缓存），也可以是本地已缓存的音频。
class MusicTrack {
  const MusicTrack({
    required this.bvid,
    required this.cid,
    required this.title,
    required this.owner,
    required this.cover,
    this.audioPath = '',
    this.sizeBytes = 0,
    this.cachedAt = 0,
    this.durationMs = 0,
    this.positionMs = 0,
    this.lastPlayedAt = 0,
    this.playCount = 0,
    this.favorite = false,
  });

  final String bvid;
  final int cid;
  final String title;
  final String owner;
  final String cover;
  final String audioPath;
  final int sizeBytes;
  final int cachedAt;
  final int durationMs;
  final int positionMs;
  final int lastPlayedAt;
  final int playCount;
  final bool favorite;

  String get key => bvid.isEmpty ? 'path:$audioPath' : '${bvid}_$cid';
  bool get isCached => audioPath.isNotEmpty;
  String get displayTitle => title.trim().isEmpty ? bvid : title.trim();

  MusicTrack copyWith({
    String? bvid,
    int? cid,
    String? title,
    String? owner,
    String? cover,
    String? audioPath,
    int? sizeBytes,
    int? cachedAt,
    int? durationMs,
    int? positionMs,
    int? lastPlayedAt,
    int? playCount,
    bool? favorite,
  }) {
    return MusicTrack(
      bvid: bvid ?? this.bvid,
      cid: cid ?? this.cid,
      title: title ?? this.title,
      owner: owner ?? this.owner,
      cover: cover ?? this.cover,
      audioPath: audioPath ?? this.audioPath,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      cachedAt: cachedAt ?? this.cachedAt,
      durationMs: durationMs ?? this.durationMs,
      positionMs: positionMs ?? this.positionMs,
      lastPlayedAt: lastPlayedAt ?? this.lastPlayedAt,
      playCount: playCount ?? this.playCount,
      favorite: favorite ?? this.favorite,
    );
  }
}
