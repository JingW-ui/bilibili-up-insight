import '../../../core/utils/formatters.dart';
import '../../benchmark/domain/collection.dart';
import '../../benchmark/domain/month_stats.dart';
import '../../benchmark/domain/subtitle_analysis.dart';
import '../../benchmark/domain/up_profile.dart';
import '../../benchmark/domain/up_video.dart';
import '../domain/ai_pack.dart';

class AiPackBuilder {
  const AiPackBuilder._();

  static AiPack build({
    required UpProfile profile,
    required List<UpVideo> videos,
    required int videoTotal,
    required FetchMeta meta,
    required List<CollectionInfo> collections,
    SubtitleAnalysis? analysis,
  }) {
    final MonthStats? ms = videos.isEmpty
        ? null
        : MonthStats.compute(videos, meta);
    final List<String> L = <String>[];
    final DateTime now = DateTime.now();
    L.add('# B站 UP 主拆解：${profile.name}（UID ${profile.mid}）');
    L.add('');
    L.add(
      '> 来源：https://space.bilibili.com/${profile.mid} · 生成时间：${fmtDateTime(now)} · 工具：UP主解析 https://jing-wui.github.io/tools/bili-benchmark/',
    );
    L.add('');
    L.add('## 一、账号概况');
    L.add(
      '- 昵称：${profile.name}${profile.officialTitle.isNotEmpty ? '（${profile.officialTitle}）' : ''}',
    );
    L.add('- 签名：${profile.sign.isEmpty ? '—' : profile.sign}');
    L.add(
      '- 粉丝：${fmtExact(profile.fans)} · 投稿总数：${fmtExact(videoTotal > 0 ? videoTotal : profile.archiveCount)} · 等级：LV${profile.level}',
    );
    final int fetched = meta.fetched > 0 ? meta.fetched : videos.length;
    final String wl = ms?.windowLabel ?? '近 30 天';
    final bool expanded = ms?.expanded ?? false;
    L.add(
      '- $wl表现（${expanded ? '近 30 天无新投稿，已自动扩展统计窗口' : '滚动 30 天'}，已拉取 ${fmtExact(fetched)} 条投稿）：投稿 ${ms?.countWindow ?? 0} 条'
      '${ms != null && ms.prevComplete ? '（前 30 天 ${ms.countPrev} 条${ms.momPct != null ? '，环比 ${ms.momPct! > 0 ? '+' : ''}${ms.momPct!.toStringAsFixed(0)}%' : ''}）' : ''}'
      '，平均播放 ${ms != null && ms.countWindow > 0 ? fmtExact(ms.avgPlay) : '—'}，播放中位数 ${ms != null && ms.countWindow > 0 ? fmtExact(ms.medianPlay) : '—'}'
      '，最高 ${ms != null && ms.countWindow > 0 ? fmtExact(ms.maxPlay) : '—'}，爆款 ${ms?.hitCount ?? 0} 条（播放 ≥ $wl中位数 2 倍）',
    );
    L.add(
      '- 互动与节奏：互动率 ${(ms?.interactRate ?? 0).toStringAsFixed(1)}%（（弹幕+评论）/ 播放）· 周均更新 ${ms != null && ms.countWindow > 0 ? ms.avgWeekly.toStringAsFixed(1) : '0'} 条/周',
    );
    if (meta.truncated) {
      L.add('- 注意：该 UP 主投稿量较大，已拉取上限 12 页 / 360 条，更早数据未完整覆盖。');
    }
    L.add('');

    if (ms != null) {
      L.add('## 二、$wl创作画像');
      if (ms.expanded) {
        L.add(
          ms.historyFallback
              ? '- 统计窗口：近 30 天及近一年均无投稿，自动按最近 30 条历史投稿统计'
              : '- 统计窗口：近 30 天没有新投稿，已自动扩展为$wl（${ms.windowDays} 天）',
        );
      }
      L.add(
        '- 更新节奏：$wl投稿 ${ms.countWindow} 条；最近一次更新 ${ms.lastAgeDays != null ? (ms.lastAgeDays! < 1 ? '今天' : '${ms.lastAgeDays!.floor()} 天前') : '—'}'
        '${ms.medGap != null ? '；中位更新间隔 ${fmtDays(ms.medGap)}，平均 ${fmtDays(ms.avgGap)}，最长断更 ${fmtDays(ms.maxGap)}' : ''}',
      );
      L.add(
        '- 时长结构：平均 ${ms.avgDur > 0 ? fmtDuration(ms.avgDur) : '—'}，中位 ${ms.medDur > 0 ? fmtDuration(ms.medDur) : '—'}，P90 ${ms.p90Dur > 0 ? fmtDuration(ms.p90Dur) : '—'}'
        '，${ms.windowShort}总时长 ${ms.totalDur > 0 ? fmtDuration(ms.totalDur) : '—'}（${ms.durCount} 条有效时长）',
      );
      final String bTxt = ms.buckets
          .where((DurationBucket b) => b.count > 0)
          .map(
            (DurationBucket b) => '${b.label} ${b.count} 条（${b.pct.round()}%）',
          )
          .join('，');
      if (bTxt.isNotEmpty) L.add('- 时长档分布：$bTxt');
      final String playB = ms.buckets
          .where((DurationBucket b) => b.count > 0)
          .map(
            (DurationBucket b) =>
                '${b.label}：中位播放 ${fmtExact(b.medPlay)}${b.count < 3 ? '（样本少）' : ''}',
          )
          .join('；');
      if (playB.isNotEmpty) L.add('- 各时长档播放中位：$playB');
      final List<String> pref = <String>[];
      if (ms.topWeekday.isNotEmpty) {
        pref.add('最常在 ${ms.topWeekday} 发布（${ms.topWeekdayN} 条）');
      }
      if (ms.topSlot.isNotEmpty) {
        pref.add('高频时段 ${ms.topSlot}（${ms.topSlotN} 条）');
      }
      if (pref.isNotEmpty) L.add('- 发布时间偏好：${pref.join('；')}');
      L.add(
        '- 标题：平均 ${ms.countWindow > 0 ? ms.titleAvgLen.toStringAsFixed(1) : '—'} 字${ms.topWords.isNotEmpty ? '；高频词：${ms.topWords.take(10).map((WordCount w) => '${w.word}（${w.count}）').join('、')}' : '；暂无重复高频词'}',
      );
      if (ms.topVideos.isNotEmpty) {
        L.add('- $wl播放 Top 5：');
        for (int i = 0; i < ms.topVideos.length; i++) {
          final UpVideo v = ms.topVideos[i];
          L.add(
            '  ${i + 1}. 《${v.title}》 — 播放 ${fmtExact(v.play)} · 时长 ${fmtSec(v.length)} · ${fmtDate(v.created)} · https://www.bilibili.com/video/${v.bvid}',
          );
        }
      }
      L.add('');
    }

    L.add('## 三、合集与系列（${collections.length} 个）');
    if (collections.isNotEmpty) {
      for (final CollectionInfo c in collections) {
        L.add(
          '- [${c.typeLabel}] 《${c.name}》 共 ${c.total} 集${c.updated > 0 ? '，更新至 ${fmtDate(c.updated)}' : ''}',
        );
      }
    } else {
      L.add('- 无公开合集或系列');
    }
    L.add('');

    L.add('## 四、近期代表作（按已拉取投稿播放量 Top 8）');
    final List<UpVideo> top = List<UpVideo>.from(videos)
      ..sort((UpVideo a, UpVideo b) => b.play.compareTo(a.play));
    if (top.isEmpty) {
      L.add('- 暂无投稿样本');
    } else {
      for (int i = 0; i < top.take(8).length; i++) {
        final UpVideo v = top[i];
        L.add(
          '${i + 1}. 《${v.title}》 — 播放 ${fmtExact(v.play)} · 弹幕 ${fmtExact(v.danmaku)} · 评论 ${fmtExact(v.comment)} · 时长 ${fmtSec(v.length)} · ${fmtDate(v.created)} · https://www.bilibili.com/video/${v.bvid}',
        );
      }
    }
    L.add('');

    final SubtitleAgg? agg = analysis?.agg;
    final bool hasSub = agg != null && agg.hasSubVideos > 0;
    if (analysis != null && agg != null && hasSub) {
      const List<String> labels = <String>[
        '≤5 字',
        '6–10 字',
        '11–15 字',
        '16–20 字',
        '21–25 字',
        '>25 字',
      ];
      final int total = agg.buckets.fold<int>(0, (int a, int b) => a + b) == 0
          ? 1
          : agg.buckets.fold<int>(0, (int a, int b) => a + b);
      L.add(
        '## 五、字幕风格（范围：${analysis.scopeName}；${agg.hasSubVideos}/${agg.total} 条视频有字幕，共 ${agg.totalCues} 条字幕）',
      );
      L.add(
        '- 字幕长短：平均每条 ${agg.avgChars.toStringAsFixed(1)} 字，中位数 ${agg.medianChars} 字，P90 为 ${agg.p90Chars} 字',
      );
      L.add(
        '- 字数分布：${List<String>.generate(6, (int i) => '${labels[i]} ${(agg.buckets[i] / total * 100).round()}%').join('，')}',
      );
      L.add(
        '- 节奏：语速 ${agg.cps.toStringAsFixed(2)} 字/秒（约 ${(agg.cps * 60).round()} 字/分钟），字幕密度 ${agg.cuesPerMin.toStringAsFixed(1)} 条/分钟，每条平均 ${agg.avgCueDur.toStringAsFixed(2)} 秒，相邻字幕平均停顿 ${agg.avgGap.toStringAsFixed(2)} 秒',
      );
      L.add('- ${agg.styleFingerprint}');
      L.add('');
      L.add('### 开场白样本（每条视频字幕的前 3 条）');
      final List<VideoSubtitleRow> opens = analysis.results
          .where(
            (VideoSubtitleRow r) => r.ok && r.hasSub && r.opening.isNotEmpty,
          )
          .take(15)
          .toList();
      for (int i = 0; i < opens.length; i++) {
        final VideoSubtitleRow r = opens[i];
        final String txt = r.opening
            .map((SubtitleCue c) => c.content)
            .join(' / ');
        L.add('${i + 1}. 《${r.title}》（播放 ${fmtCount(r.play)}）：$txt');
      }
    } else {
      L.add('## 五、字幕风格');
      L.add('- 尚未运行「字幕风格分析」。请先在 UP 主解析页选择范围并点击「开始分析字幕」，再重新生成本数据包。');
    }
    L.add('');
    L.add('## 六、给 AI 的借鉴指令');
    L.add(
      '你是一名 B 站视频编导。请参考上面这位 UP 主的账号定位、${ms?.windowLabel ?? '近 30 天'}更新节奏、时长结构、合集选题、标题风格、字幕节奏和开场白句式，为我创作一期新视频的脚本：',
    );
    L.add('1. 给出 5 个有网感的标题备选（参考其标题句式、平均字数与高频词）；');
    L.add('2. 写 3 个开场钩子，每个不超过 2 句，参考「开场白样本」的句式；');
    if (hasSub) {
      L.add(
        '3. 按上面的字幕节奏（平均每条约 ${agg.avgChars.toStringAsFixed(1)} 字、语速约 ${agg.cps.toStringAsFixed(1)} 字/秒、每条平均 ${agg.avgGap.toStringAsFixed(2)} 秒停顿）写一段 60 秒口播稿，每条字幕单独一行，尽量短句；',
      );
    } else {
      L.add('3. 按参考 UP 主的节奏写一段 60 秒口播稿，每条字幕单独一行；');
    }
    L.add(
      '4. 参考其${ms?.windowLabel ?? '近 30 天'}时长结构（${ms != null && ms.medDur > 0 ? '中位约 ${fmtDuration(ms.medDur)}、平均约 ${fmtDuration(ms.avgDur)}' : '以参考 UP 主常见时长为准'}），给出适合的成片时长与结构建议；',
    );
    L.add('5. 我的主题是：【在这里填写你的主题】');
    return AiPack(
      id: 'pack-${now.millisecondsSinceEpoch}',
      mid: profile.mid,
      upName: profile.name,
      markdown: L.join('\n'),
      createdAt: now.millisecondsSinceEpoch,
      hasSubtitle: hasSub,
    );
  }
}
