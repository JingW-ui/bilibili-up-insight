/// 音乐 / 非音乐 / 待确认的轻量分类。
///
/// 判断只依赖 B 站视频元数据（分区、标题、简介、时长），不调用模型，
/// 目标是过滤掉“教程、评测、解说、Vlog”等明显不适合进音乐库的内容；
/// 不确定的内容不会自动剔除，非音乐也始终保留手动加入入口。
enum MusicMediaKind { unknown, music, uncertain, nonMusic }

class MusicClassification {
  const MusicClassification({
    required this.kind,
    required this.score,
    required this.reason,
  });

  final MusicMediaKind kind;
  final int score;
  final String reason;

  bool get isMusic => kind == MusicMediaKind.music;
  bool get isNonMusic => kind == MusicMediaKind.nonMusic;
}

class MusicClassifier {
  const MusicClassifier._();

  static const List<String> _strongPositive = <String>[
    '纯音乐',
    '歌词版',
    '官方mv',
    '音乐现场',
    '演唱会',
    '主题曲',
    '片头曲',
    '片尾曲',
    '原声带',
    'vocaloid',
    'remix',
    'ost',
  ];

  static const List<String> _positive = <String>[
    '翻唱',
    'cover',
    '钢琴',
    '吉他',
    '小提琴',
    '古筝',
    '二胡',
    '演奏',
    '歌曲',
    '新歌',
    '单曲',
    '专辑',
    '原曲',
    'bgm',
    '合唱',
    '说唱',
    'rap',
    '摇滚',
    '民谣',
    '流行',
    '经典老歌',
    '音乐',
    'lyric',
    '歌词',
  ];

  static const List<String> _strongNegative = <String>[
    '教程',
    '教学',
    '评测',
    '测评',
    '开箱',
    '实况',
    '攻略',
    '速通',
    '解说',
    '讲座',
    '课程',
    '公开课',
    '科普',
    'vlog',
    '采访',
    '花絮',
    '幕后',
    '纪录片',
    '综艺',
    '发布会',
    '新闻',
    '试玩',
    '挑战',
    'reaction',
    '吐槽',
    '编程',
    '考研',
    '论文',
    '答辩',
    '解析',
    '讲解',
    '分析',
    '指南',
    '入门',
  ];

  static const List<String> _weakNegative = <String>[
    '分享',
    '复盘',
    '对比',
  ];

  static const List<String> _nonMusicZones = <String>[
    '知识',
    '科技',
    '数码',
    '游戏',
    '动画',
    '影视',
    '娱乐',
    '生活',
    '美食',
    '时尚',
    '汽车',
    '动物',
    '舞蹈',
    '资讯',
    '纪录片',
    '电影',
    '电视剧',
    '综艺',
    '体育',
    '运动',
    '军事',
    '财经',
    '商业',
    '教育',
    '健康',
    '医疗',
    '母婴',
    '户外',
    '旅游',
    '手工',
    '绘画',
    '摄影',
    '设计',
    '编程',
    '鬼畜',
  ];

  static const List<String> _musicZones = <String>[
    '音乐',
    'mv',
    'vocaloid',
    '电音',
    '翻唱',
    '演奏',
  ];

  static MusicClassification classify({
    required String title,
    String desc = '',
    String tname = '',
    int durationSec = 0,
  }) {
    final String t = title.trim().toLowerCase();
    final String d = desc.trim().toLowerCase();
    final String zone = tname.trim().toLowerCase();
    final String text = '$t $d';

    int score = 30;
    final List<String> reasons = <String>[];

    if (zone.isNotEmpty) {
      final bool musicZone = _musicZones.any(zone.contains);
      final bool nonMusicZone = _nonMusicZones.any(zone.contains);
      if (musicZone && !nonMusicZone) {
        score += 30;
        reasons.add('音乐分区');
      } else if (nonMusicZone && !musicZone) {
        score -= 40;
        reasons.add('非音乐分区');
      }
    }

    bool strongPositive = false;
    for (final String k in _strongPositive) {
      if (t.contains(k)) {
        strongPositive = true;
        reasons.add('标题含“$k”');
        break;
      }
    }
    if (!strongPositive && RegExp(r'(^|[^a-z])mv([^a-z]|$)').hasMatch(t)) {
      strongPositive = true;
      reasons.add('标题含“MV”');
    }
    if (strongPositive) {
      score += 35;
    } else {
      int positiveHits = 0;
      for (final String k in _positive) {
        if (text.contains(k)) positiveHits++;
      }
      if (positiveHits > 0) {
        score += 12 + (positiveHits - 1).clamp(0, 2).toInt() * 6;
        reasons.add('音乐关键词');
      }
    }

    String? strongNeg;
    for (final String k in _strongNegative) {
      if (t.contains(k)) {
        strongNeg = k;
        break;
      }
    }
    if (strongNeg != null) {
      score -= 60;
      reasons.add('标题含“$strongNeg”');
    } else {
      int weakHits = 0;
      for (final String k in _weakNegative) {
        if (t.contains(k)) weakHits++;
      }
      if (weakHits > 0) {
        score -= (weakHits * 15).clamp(0, 30).toInt();
        reasons.add('讲解/分析类标题');
      }
    }

    if (durationSec > 0) {
      if (durationSec < 20) {
        score -= 25;
        reasons.add('时长过短');
      } else if (durationSec > 2400) {
        score -= 40;
        reasons.add('时长超过 40 分钟');
      } else if (durationSec > 1200) {
        score -= 20;
        reasons.add('时长超过 20 分钟');
      } else if (durationSec >= 45 && durationSec <= 600) {
        score += 8;
      }
    }

    score = score.clamp(0, 100);
    if (strongNeg != null && score > 20) {
      // 明确是教程/解说/评测的内容，即使挂着音乐分区也不自动当歌曲。
      score = 20;
    }

    final MusicMediaKind kind;
    if (score >= 55) {
      kind = MusicMediaKind.music;
    } else if (score <= 20) {
      kind = MusicMediaKind.nonMusic;
    } else {
      kind = MusicMediaKind.uncertain;
    }
    return MusicClassification(
      kind: kind,
      score: score,
      reason: reasons.isEmpty ? '缺少明显信号' : reasons.join('、'),
    );
  }
}