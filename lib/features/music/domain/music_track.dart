import 'music_classifier.dart';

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
    this.inLibrary = false,
    this.addedAt = 0,
    this.mediaKind = MusicMediaKind.unknown,
    this.mediaReason = '',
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

  /// 用户是否通过「加入音乐」显式收藏进音乐库。
  final bool inLibrary;
  final int addedAt;

  /// 音乐/非音乐判断结果与依据（用于自动过滤和手动加入前的提醒）。
  final MusicMediaKind mediaKind;
  final String mediaReason;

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
    bool? inLibrary,
    int? addedAt,
    MusicMediaKind? mediaKind,
    String? mediaReason,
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
      inLibrary: inLibrary ?? this.inLibrary,
      addedAt: addedAt ?? this.addedAt,
      mediaKind: mediaKind ?? this.mediaKind,
      mediaReason: mediaReason ?? this.mediaReason,
    );
  }
}
