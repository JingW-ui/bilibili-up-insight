import '../../../core/utils/formatters.dart';

class UpVideo {
  const UpVideo({
    required this.bvid,
    required this.title,
    required this.pic,
    required this.created,
    required this.length,
    required this.play,
    required this.danmaku,
    required this.comment,
  });

  final String bvid;
  final String title;
  final String pic;
  final int created;
  final int length;
  final int play;
  final int danmaku;
  final int comment;

  factory UpVideo.fromVlist(Map<String, dynamic> v) => UpVideo(
    bvid: '${v['bvid'] ?? ''}',
    title: '${v['title'] ?? ''}',
    pic: picUrl(v['pic']),
    created: (v['created'] as num?)?.toInt() ?? 0,
    length: parseDurationSec(v['length']),
    play: (v['play'] as num?)?.toInt() ?? 0,
    danmaku: (v['video_review'] as num?)?.toInt() ?? 0,
    comment: (v['comment'] as num?)?.toInt() ?? 0,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'bvid': bvid,
    'title': title,
    'pic': pic,
    'created': created,
    'length': length,
    'play': play,
    'danmaku': danmaku,
    'comment': comment,
  };

  factory UpVideo.fromJson(Map<String, dynamic> json) => UpVideo(
    bvid: '${json['bvid'] ?? ''}',
    title: '${json['title'] ?? ''}',
    pic: '${json['pic'] ?? ''}',
    created: (json['created'] as num?)?.toInt() ?? 0,
    length: (json['length'] as num?)?.toInt() ?? 0,
    play: (json['play'] as num?)?.toInt() ?? 0,
    danmaku: (json['danmaku'] as num?)?.toInt() ?? 0,
    comment: (json['comment'] as num?)?.toInt() ?? 0,
  );
}

class FetchMeta {
  const FetchMeta({
    required this.pages,
    required this.fetched,
    required this.total,
    required this.truncated,
    required this.exhausted,
    required this.oldestCreated,
    required this.prevComplete,
    required this.coveredDays,
  });

  final int pages;
  final int fetched;
  final int total;
  final bool truncated;
  final bool exhausted;
  final int oldestCreated;
  final bool prevComplete;
  final double coveredDays;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'pages': pages,
    'fetched': fetched,
    'total': total,
    'truncated': truncated,
    'exhausted': exhausted,
    'oldestCreated': oldestCreated,
    'prevComplete': prevComplete,
    'coveredDays': coveredDays,
  };

  factory FetchMeta.fromJson(Map<String, dynamic> json) => FetchMeta(
    pages: (json['pages'] as num?)?.toInt() ?? 1,
    fetched: (json['fetched'] as num?)?.toInt() ?? 0,
    total: (json['total'] as num?)?.toInt() ?? 0,
    truncated: json['truncated'] == true,
    exhausted: json['exhausted'] == true,
    oldestCreated: (json['oldestCreated'] as num?)?.toInt() ?? 0,
    prevComplete: json['prevComplete'] == true,
    coveredDays: (json['coveredDays'] as num?)?.toDouble() ?? 0,
  );
}

class UpVideosResult {
  const UpVideosResult({
    required this.videos,
    required this.total,
    required this.meta,
  });

  final List<UpVideo> videos;
  final int total;
  final FetchMeta meta;
}

/// 单条视频的公开互动统计（来自 x/web-interface/view 的 stat 字段）。
class VideoEngagement {
  const VideoEngagement({
    required this.view,
    required this.like,
    required this.coin,
    required this.favorite,
    required this.reply,
    required this.danmaku,
    required this.share,
  });

  final int view;
  final int like;
  final int coin;
  final int favorite;
  final int reply;
  final int danmaku;
  final int share;

  int get interactions => like + coin + favorite + reply + danmaku + share;

  factory VideoEngagement.fromViewData(Map<String, dynamic> data) {
    final Map<String, dynamic> stat = data['stat'] is Map
        ? Map<String, dynamic>.from(data['stat'] as Map)
        : const <String, dynamic>{};
    int read(String key) => (stat[key] as num?)?.toInt() ?? 0;
    return VideoEngagement(
      view: read('view'),
      like: read('like'),
      coin: read('coin'),
      favorite: read('favorite'),
      reply: read('reply'),
      danmaku: read('danmaku'),
      share: read('share'),
    );
  }
}
