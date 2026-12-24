import '../../benchmark/domain/subtitle_analysis.dart';
import 'local_asr_cues.dart' show systemAsrTrackLan;

class SubtitleTrackOption {
  const SubtitleTrackOption({
    required this.lan,
    required this.lanDoc,
    required this.isAi,
    required this.subtitleUrl,
  });

  final String lan;
  final String lanDoc;
  final bool isAi;
  final String subtitleUrl;

  String get displayName {
    if (lanDoc.isNotEmpty) return lanDoc;
    if (isAi) return '中文（自动生成）';
    return lan.isEmpty ? '字幕' : lan.toUpperCase();
  }

  String get shortName {
    if (lan == systemAsrTrackLan) return '系统字幕';
    if (lan.startsWith('local-')) return '本地字幕';
    if (isAi) return 'AI 字幕';
    if (lan.startsWith('zh')) return '中文字幕';
    if (lanDoc.isNotEmpty) return lanDoc;
    return lan.isEmpty ? '字幕' : lan.toUpperCase();
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'lan': lan,
    'lanDoc': lanDoc,
    'isAi': isAi,
    'subtitleUrl': subtitleUrl,
  };

  factory SubtitleTrackOption.fromJson(Map<String, dynamic> j) =>
      SubtitleTrackOption(
        lan: '${j['lan'] ?? ''}',
        lanDoc: '${j['lanDoc'] ?? ''}',
        isAi: j['isAi'] == true,
        subtitleUrl: '${j['subtitleUrl'] ?? ''}',
      );

  int get preferenceRank {
    if (lan == systemAsrTrackLan) return 6;
    if (lan.startsWith('local-')) return 5;
    if (lan == 'ai-zh') return 0;
    if (lan == 'zh-CN' || lan == 'zh-Hans' || lan == 'zh') return 1;
    if (lan.startsWith('ai-')) return 2;
    if (lan.startsWith('zh')) return 3;
    return 4;
  }
}

class SubtitleSource {
  const SubtitleSource({
    required this.bvid,
    required this.title,
    required this.owner,
    this.ownerMid = '',
    required this.cover,
    this.play = 0,
    this.pubdate = 0,
    this.danmaku = 0,
    this.like = 0,
    this.coin = 0,
    this.favorite = 0,
    this.comment = 0,
    this.share = 0,
    required this.duration,
    required this.cid,
    required this.tracks,
  });

  final String bvid;
  final String title;
  final String owner;
  final String ownerMid;
  final String cover;
  final int play;

  /// 视频发布时间（秒级时间戳），0 表示未知。
  final int pubdate;
  final int danmaku;
  final int like;
  final int coin;
  final int favorite;
  final int comment;
  final int share;
  final int duration;
  final int cid;
  final List<SubtitleTrackOption> tracks;

  /// 是否仍缺少播放/互动/发布时间的元数据，需要回源刷新。
  bool get missingStats =>
      pubdate <= 0 || (danmaku == 0 && like == 0 && comment == 0);

  SubtitleTrackOption? get preferredTrack {
    if (tracks.isEmpty) return null;
    final List<SubtitleTrackOption> sorted =
        List<SubtitleTrackOption>.of(tracks)..sort(
          (SubtitleTrackOption a, SubtitleTrackOption b) =>
              a.preferenceRank.compareTo(b.preferenceRank),
        );
    return sorted.first;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'bvid': bvid,
    'title': title,
    'owner': owner,
    'ownerMid': ownerMid,
    'cover': cover,
    'play': play,
    'pubdate': pubdate,
    'danmaku': danmaku,
    'like': like,
    'coin': coin,
    'favorite': favorite,
    'comment': comment,
    'share': share,
    'duration': duration,
    'cid': cid,
    'tracks': tracks.map((SubtitleTrackOption t) => t.toJson()).toList(),
  };

  factory SubtitleSource.fromJson(Map<String, dynamic> j) => SubtitleSource(
    bvid: '${j['bvid'] ?? ''}',
    title: '${j['title'] ?? ''}',
    owner: '${j['owner'] ?? ''}',
    ownerMid: '${j['ownerMid'] ?? ''}',
    cover: '${j['cover'] ?? ''}',
    play: (j['play'] as num?)?.toInt() ?? 0,
    pubdate: (j['pubdate'] as num?)?.toInt() ?? 0,
    danmaku: (j['danmaku'] as num?)?.toInt() ?? 0,
    like: (j['like'] as num?)?.toInt() ?? 0,
    coin: (j['coin'] as num?)?.toInt() ?? 0,
    favorite: (j['favorite'] as num?)?.toInt() ?? 0,
    comment: (j['comment'] as num?)?.toInt() ?? 0,
    share: (j['share'] as num?)?.toInt() ?? 0,
    duration: (j['duration'] as num?)?.toInt() ?? 0,
    cid: (j['cid'] as num?)?.toInt() ?? 0,
    tracks: ((j['tracks'] as List<dynamic>?) ?? const <dynamic>[])
        .whereType<Map>()
        .map(
          (Map e) => SubtitleTrackOption.fromJson(Map<String, dynamic>.from(e)),
        )
        .toList(growable: false),
  );
}

String _pad2(int n) => n < 10 ? '0$n' : '$n';

String formatSrtTime(double seconds) {
  final int ms = (seconds * 1000).round().clamp(0, 2147483647);
  final int h = ms ~/ 3600000;
  final int m = (ms % 3600000) ~/ 60000;
  final int s = (ms % 60000) ~/ 1000;
  final int milli = ms % 1000;
  return '${_pad2(h)}:${_pad2(m)}:${_pad2(s)},${milli.toString().padLeft(3, '0')}';
}

String safeFilePart(String text) {
  final String cleaned = text
      .replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (cleaned.isEmpty) return '字幕';
  return cleaned.length > 48 ? cleaned.substring(0, 48).trim() : cleaned;
}

class SubtitleDocument {
  const SubtitleDocument({
    required this.bvid,
    required this.title,
    required this.owner,
    required this.cover,
    required this.duration,
    required this.track,
    required this.cues,
  });

  final String bvid;
  final String title;
  final String owner;
  final String cover;
  final int duration;
  final SubtitleTrackOption track;
  final List<SubtitleCue> cues;

  /// 最后一条字幕的结束时间（秒）。
  double get coveredUntil {
    double end = 0;
    for (final SubtitleCue c in cues) {
      if (c.to > end) end = c.to;
    }
    return end;
  }

  /// 字幕时间轴覆盖视频总时长的比例，0–1。
  double get coverageRatio {
    if (duration <= 0 || cues.isEmpty) return 0;
    return (coveredUntil / duration).clamp(0.0, 1.0);
  }

  /// 视频尾部超过 30 秒且覆盖率低于 80% 时视为字幕不全。
  bool get isIncomplete {
    if (duration <= 0 || cues.isEmpty) return false;
    final double missing = duration - coveredUntil;
    return missing > 30 && coverageRatio < 0.8;
  }

  String get plainText {
    final List<String> lines = <String>[];
    for (final SubtitleCue c in cues) {
      final String text = c.content.trim();
      if (text.isNotEmpty) lines.add(text);
    }
    return lines.join('\n');
  }

  String get srt {
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < cues.length; i++) {
      final SubtitleCue c = cues[i];
      out.writeln('${i + 1}');
      out.writeln('${formatSrtTime(c.from)} --> ${formatSrtTime(c.to)}');
      out.writeln(c.content.trim());
      out.writeln();
    }
    return out.toString();
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'bvid': bvid,
    'title': title,
    'owner': owner,
    'cover': cover,
    'duration': duration,
    'track': track.toJson(),
    'cues': cues.map((SubtitleCue c) => c.toJson()).toList(),
  };

  factory SubtitleDocument.fromJson(Map<String, dynamic> j) => SubtitleDocument(
    bvid: '${j['bvid'] ?? ''}',
    title: '${j['title'] ?? ''}',
    owner: '${j['owner'] ?? ''}',
    cover: '${j['cover'] ?? ''}',
    duration: (j['duration'] as num?)?.toInt() ?? 0,
    track: SubtitleTrackOption.fromJson(
      Map<String, dynamic>.from(
        j['track'] as Map? ?? const <String, dynamic>{},
      ),
    ),
    cues: ((j['cues'] as List<dynamic>?) ?? const <dynamic>[])
        .whereType<Map>()
        .map((Map e) => SubtitleCue.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false),
  );
}
