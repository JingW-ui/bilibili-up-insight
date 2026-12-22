class UpProfile {
  const UpProfile({
    required this.mid,
    required this.name,
    required this.face,
    required this.sign,
    required this.officialTitle,
    required this.level,
    required this.fans,
    required this.archiveCount,
    required this.likes,
  });

  final String mid;
  final String name;
  final String face;
  final String sign;
  final String officialTitle;
  final int level;
  final int fans;
  final int archiveCount;
  final int likes;

  factory UpProfile.fromCardApi(
    String requestedMid,
    Map<String, dynamic> data,
  ) {
    final Map<String, dynamic> card = Map<String, dynamic>.from(
      data['card'] as Map? ?? const <String, dynamic>{},
    );
    final Map<String, dynamic> level = Map<String, dynamic>.from(
      card['level_info'] as Map? ?? const <String, dynamic>{},
    );
    final Map<String, dynamic> official = Map<String, dynamic>.from(
      card['Official'] as Map? ?? const <String, dynamic>{},
    );
    return UpProfile(
      mid: '${card['mid'] ?? requestedMid}',
      name: '${card['name'] ?? ''}',
      face: '${card['face'] ?? ''}',
      sign: '${card['sign'] ?? ''}',
      officialTitle: '${official['title'] ?? ''}',
      level: (level['current_level'] as num?)?.toInt() ?? 0,
      fans: (data['follower'] as num?)?.toInt() ?? 0,
      archiveCount: (data['archive_count'] as num?)?.toInt() ?? 0,
      likes: (data['like_num'] as num?)?.toInt() ?? 0,
    );
  }
}
