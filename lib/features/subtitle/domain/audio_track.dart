/// B 站 playurl 返回的一条 DASH 音频轨，以及可直接下载的候选 CDN 地址。
class AudioTrack {
  const AudioTrack({
    required this.id,
    required this.bandwidth,
    required this.codecs,
    required this.mimeType,
    required this.candidateUrls,
  });

  final int id;
  final int bandwidth;
  final String codecs;
  final String mimeType;
  final List<String> candidateUrls;

  String get host {
    if (candidateUrls.isEmpty) return '';
    return Uri.tryParse(candidateUrls.first)?.host ?? '';
  }

  /// 从 `x/player/playurl` 的 `data` 中挑选码率最高的 mp4a 音频轨。
  ///
  /// B 站会把主地址放在 baseUrl/base_url，备用 CDN 放在 backupUrl/backup_url；
  /// 下载时逐个尝试，某个节点 403/超时不影响整条音频保存。
  static AudioTrack? fromPlayUrlData(Map<String, dynamic> data) {
    dynamic container = data;
    // 兼容直接传完整响应体的情况。
    if (container['dash'] is! Map && container['data'] is Map) {
      container = container['data'];
    }
    final dynamic dash = container['dash'];
    if (dash is! Map) return null;
    final dynamic rawList = dash['audio'];
    if (rawList is! List) return null;

    final List<AudioTrack> tracks = <AudioTrack>[];
    for (final dynamic raw in rawList) {
      if (raw is! Map) continue;
      final List<String> urls = <String>[];
      void addUrl(dynamic value) {
        if (value is! String) return;
        String u = value.trim();
        if (u.isEmpty) return;
        if (u.startsWith('//')) u = 'https:$u';
        if (u.startsWith('http://')) u = 'https://${u.substring(7)}';
        if (!u.startsWith('https://')) return;
        if (!urls.contains(u)) urls.add(u);
      }

      addUrl(raw['baseUrl'] ?? raw['base_url']);
      final dynamic backups = raw['backupUrl'] ?? raw['backup_url'];
      if (backups is List) {
        for (final dynamic b in backups) {
          addUrl(b);
        }
      }
      if (urls.isEmpty) continue;
      tracks.add(
        AudioTrack(
          id: (raw['id'] as num?)?.toInt() ?? 0,
          bandwidth: (raw['bandwidth'] as num?)?.toInt() ?? 0,
          codecs: '${raw['codecs'] ?? ''}',
          mimeType: '${raw['mimeType'] ?? raw['mime_type'] ?? ''}',
          candidateUrls: List<String>.unmodifiable(urls),
        ),
      );
    }
    if (tracks.isEmpty) return null;

    tracks.sort((AudioTrack a, AudioTrack b) {
      final int aAac = a.codecs.contains('mp4a') ? 0 : 1;
      final int bAac = b.codecs.contains('mp4a') ? 0 : 1;
      final int codecCmp = aAac.compareTo(bAac);
      if (codecCmp != 0) return codecCmp;
      final int bwCmp = b.bandwidth.compareTo(a.bandwidth);
      if (bwCmp != 0) return bwCmp;
      return b.id.compareTo(a.id);
    });
    return tracks.first;
  }
}
