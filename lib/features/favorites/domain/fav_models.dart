import '../../../core/utils/formatters.dart';

class FavFolder {
  const FavFolder({
    required this.id,
    required this.title,
    required this.mediaCount,
    required this.cover,
    required this.favState,
  });

  /// 收藏夹 media_id，用于拉取收藏内容。
  final int id;
  final String title;
  final int mediaCount;
  final String cover;
  final int favState;

  factory FavFolder.fromJson(Map<String, dynamic> j) {
    return FavFolder(
      id: (j['id'] as num?)?.toInt() ?? 0,
      title: '${j['title'] ?? '未命名收藏夹'}',
      mediaCount: (j['media_count'] as num?)?.toInt() ?? 0,
      cover: picUrl(j['cover']),
      favState: (j['fav_state'] as num?)?.toInt() ?? 0,
    );
  }
}

class FavVideo {
  const FavVideo({
    required this.aid,
    required this.bvid,
    required this.title,
    required this.cover,
    required this.duration,
    required this.pubdate,
    required this.play,
    required this.danmaku,
    required this.upperMid,
    required this.upperName,
    required this.upperFace,
    required this.favTime,
  });

  final int aid;
  final String bvid;
  final String title;
  final String cover;
  final int duration;
  final int pubdate;
  final int play;
  final int danmaku;
  final String upperMid;
  final String upperName;
  final String upperFace;
  final int favTime;

  factory FavVideo.fromApi(Map<String, dynamic> j) {
    final Map<String, dynamic> upper = Map<String, dynamic>.from(
      j['upper'] as Map? ?? const <String, dynamic>{},
    );
    final Map<String, dynamic> cnt = Map<String, dynamic>.from(
      j['cnt_info'] as Map? ?? const <String, dynamic>{},
    );
    final Map<String, dynamic> stat = Map<String, dynamic>.from(
      j['stat'] as Map? ?? const <String, dynamic>{},
    );
    final String bvid = '${j['bvid'] ?? ''}';
    return FavVideo(
      aid: (j['id'] as num?)?.toInt() ?? (j['aid'] as num?)?.toInt() ?? 0,
      bvid: bvid,
      title: '${j['title'] ?? '未命名视频'}',
      cover: picUrl(j['cover']),
      duration: parseDurationSec(j['duration']),
      pubdate:
          (j['pubtime'] as num?)?.toInt() ?? (j['ctime'] as num?)?.toInt() ?? 0,
      play:
          (cnt['play'] as num?)?.toInt() ??
          (cnt['view'] as num?)?.toInt() ??
          (stat['view'] as num?)?.toInt() ??
          0,
      danmaku:
          (cnt['danmaku'] as num?)?.toInt() ??
          (stat['danmaku'] as num?)?.toInt() ??
          0,
      upperMid: '${upper['mid'] ?? ''}',
      upperName: '${upper['name'] ?? '未知 UP 主'}',
      upperFace: picUrl(upper['face']),
      favTime: (j['fav_time'] as num?)?.toInt() ?? 0,
    );
  }
}

class FavPageData {
  const FavPageData({
    required this.folderTitle,
    required this.mediaCount,
    required this.videos,
    required this.hasMore,
  });

  final String folderTitle;
  final int mediaCount;
  final List<FavVideo> videos;
  final bool hasMore;
}
