class FeaturedUp {
  const FeaturedUp({
    required this.mid,
    required this.name,
    required this.tag,
    required this.face,
    required this.fans,
    required this.reason,
    this.group = '',
    this.archiveCount = 0,
    this.likes = 0,
    this.badge = '',
  });

  final String mid;
  final String name;
  final String tag;
  final String group;
  final String face;
  final int fans;
  final String reason;

  /// 账号级离线快照：投稿数、累计获赞、百大 / 官方认证徽章。
  final int archiveCount;
  final int likes;
  final String badge;

  factory FeaturedUp.fromJson(Map<String, dynamic> json) {
    return FeaturedUp(
      mid: '${json['mid'] ?? ''}',
      name: '${json['name'] ?? ''}',
      tag: '${json['tag'] ?? ''}',
      group: '${json['group'] ?? ''}',
      face: '${json['face'] ?? ''}',
      fans: (json['fans'] as num?)?.toInt() ?? 0,
      reason: '${json['reason'] ?? ''}',
      archiveCount: (json['archiveCount'] as num?)?.toInt() ?? 0,
      likes: (json['likes'] as num?)?.toInt() ?? 0,
      badge: '${json['badge'] ?? ''}',
    );
  }
}

class FeaturedSnapshot {
  const FeaturedSnapshot({required this.snapshot, required this.ups});

  final String snapshot;
  final List<FeaturedUp> ups;

  factory FeaturedSnapshot.fromJson(Map<String, dynamic> json) {
    final List<dynamic> raw =
        json['ups'] as List<dynamic>? ?? const <dynamic>[];
    return FeaturedSnapshot(
      snapshot: '${json['snapshot'] ?? ''}',
      ups: raw
          .whereType<Map>()
          .map(
            (Map item) => FeaturedUp.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(growable: false),
    );
  }
}
