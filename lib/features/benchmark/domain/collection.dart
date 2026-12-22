import '../../../core/utils/formatters.dart';

class CollectionInfo {
  const CollectionInfo({
    required this.key,
    required this.type,
    required this.id,
    required this.name,
    required this.cover,
    required this.total,
    required this.updated,
  });

  final String key;
  final String type; // season | series
  final int id;
  final String name;
  final String cover;
  final int total;
  final int updated;

  bool get isSeason => type == 'season';
  String get typeLabel => isSeason ? '合集' : '系列';

  factory CollectionInfo.fromMeta({
    required bool season,
    required Map<String, dynamic> meta,
  }) {
    if (season) {
      final int id = (meta['season_id'] as num?)?.toInt() ?? 0;
      return CollectionInfo(
        key: 's-$id',
        type: 'season',
        id: id,
        name: '${meta['title'] ?? meta['name'] ?? '未命名合集'}',
        cover: picUrl(meta['cover']),
        total: (meta['total'] as num?)?.toInt() ?? 0,
        updated: (meta['ptime'] as num?)?.toInt() ?? 0,
      );
    }
    final int id = (meta['series_id'] as num?)?.toInt() ?? 0;
    return CollectionInfo(
      key: 'r-$id',
      type: 'series',
      id: id,
      name: '${meta['name'] ?? '未命名系列'}',
      cover: picUrl(meta['cover']),
      total: (meta['total'] as num?)?.toInt() ?? 0,
      updated:
          ((meta['mtime'] ?? meta['last_update_ts']) as num?)?.toInt() ?? 0,
    );
  }
}

class CollectionItem {
  const CollectionItem({
    required this.bvid,
    required this.title,
    required this.pic,
    required this.play,
    required this.danmaku,
    required this.duration,
    required this.pubdate,
  });

  final String bvid;
  final String title;
  final String pic;
  final int play;
  final int danmaku;
  final int duration;
  final int pubdate;

  factory CollectionItem.fromApi(Map<String, dynamic> a) {
    final Map<String, dynamic> stat = Map<String, dynamic>.from(
      a['stat'] as Map? ?? const <String, dynamic>{},
    );
    return CollectionItem(
      bvid: '${a['bvid'] ?? ''}',
      title: '${a['title'] ?? ''}',
      pic: picUrl(a['pic']),
      play: (stat['view'] as num?)?.toInt() ?? 0,
      danmaku: (stat['danmaku'] as num?)?.toInt() ?? 0,
      duration: parseDurationSec(a['duration']),
      pubdate: (a['pubdate'] as num?)?.toInt() ?? 0,
    );
  }
}
