import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../domain/featured_up.dart';
import '../../../../core/widgets/cached_image.dart';

class FeaturedCard extends StatelessWidget {
  const FeaturedCard({
    super.key,
    required this.up,
    required this.onTap,
    this.loggedIn = false,
    this.totalViews,
    this.totalViewsLoading = false,
    this.metricText = '',
  });

  final FeaturedUp up;
  final VoidCallback onTap;
  final bool loggedIn;
  final int? totalViews;
  final bool totalViewsLoading;

  /// 新晋榜在筛选涨粉 / 点赞 / 互动维度时展示的指标说明。
  final String metricText;

  @override
  Widget build(BuildContext context) {
    final String middleLabel = loggedIn ? '总播放' : '投稿';
    final String middleValue = loggedIn
        ? (totalViews != null
              ? fmtCount(totalViews!)
              : totalViewsLoading
              ? '···'
              : '—')
        : fmtCount(up.archiveCount);

    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.borderSoft, width: 0.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(9, 9, 9, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  _UpAvatar(name: up.name, face: up.face),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text.rich(
                          TextSpan(
                            children: <InlineSpan>[
                              TextSpan(text: up.name),
                              if (up.badge.isNotEmpty)
                                WidgetSpan(
                                  alignment: PlaceholderAlignment.middle,
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 3),
                                    child: Tooltip(
                                      message: up.badge,
                                      child: Icon(
                                        _badgeIcon(up.badge),
                                        size: 13,
                                        color: _badgeColor(up.badge),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        _TagPill(text: up.tag),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _PlainStat(value: fmtCount(up.fans), label: '粉丝'),
                  ),
                  Expanded(
                    child: _PlainStat(value: middleValue, label: middleLabel),
                  ),
                  Expanded(
                    child: _PlainStat(
                      value: up.likes > 0 ? fmtCount(up.likes) : '—',
                      label: '获赞',
                    ),
                  ),
                ],
              ),
              if (metricText.isNotEmpty) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  metricText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: AppColors.muted,
                    height: 1.2,
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Expanded(
                child: Text(
                  up.reason,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.42,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

IconData _badgeIcon(String badge) {
  if (badge.contains('百大')) return Icons.emoji_events_rounded;
  if (badge.contains('涨粉') ||
      badge.contains('黑马') ||
      badge.contains('爆款') ||
      badge.contains('热门') ||
      badge.contains('Toy')) {
    return Icons.trending_up_rounded;
  }
  if (badge.contains('新人')) return Icons.auto_awesome_rounded;
  return Icons.verified_rounded;
}

/// 新晋 / 涨粉榜的紧凑卡片：只保留头像、名称、核心数据和一条榜单项。
class RisingCard extends StatelessWidget {
  const RisingCard({
    super.key,
    required this.up,
    required this.onTap,
    this.note = '',
  });

  final FeaturedUp up;
  final VoidCallback onTap;

  /// 涨粉 / 点赞 / 互动等榜单说明；为空时展示账号徽章文字。
  final String note;

  @override
  Widget build(BuildContext context) {
    final String trailing = note.isNotEmpty ? note : up.badge;
    final bool isMetric = note.isNotEmpty;
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.borderSoft, width: 0.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(9, 9, 9, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  _UpAvatar(name: up.name, face: up.face, size: 42),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          up.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.8,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '${fmtCount(up.fans)}粉 · ${up.likes > 0 ? fmtCount(up.likes) : '—'}赞',
                            maxLines: 1,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                              color: AppColors.muted,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                height: 14,
                child: trailing.isEmpty
                    ? null
                    : Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            trailing,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 9.8,
                              fontWeight: isMetric
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: isMetric
                                  ? AppColors.ink
                                  : AppColors.tertiary,
                              height: 1.15,
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Color _badgeColor(String badge) {
  if (badge.contains('百大')) return const Color(0xFFC58416);
  if (badge.contains('涨粉') ||
      badge.contains('黑马') ||
      badge.contains('爆款') ||
      badge.contains('热门') ||
      badge.contains('Toy') ||
      badge.contains('新人')) {
    return AppColors.pink;
  }
  return const Color(0xFF2E86DE);
}

class _UpAvatar extends StatelessWidget {
  const _UpAvatar({required this.name, required this.face, this.size = 52});

  final String name;
  final String face;
  final double size;

  @override
  Widget build(BuildContext context) {
    final String initial = name.isEmpty ? 'U' : name.substring(0, 1);
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: face.isEmpty
            ? _fallback(initial)
            : CachedImage(
                face,
                fit: BoxFit.cover,
                cacheWidth: (size * 3.4).round(),
                placeholderBuilder: (BuildContext context) =>
                    _fallback(initial),
                errorBuilder:
                    (BuildContext context, Object error, StackTrace? stack) {
                      return _fallback(initial);
                    },
              ),
      ),
    );
  }

  Widget _fallback(String initial) {
    return ColoredBox(
      color: const Color(0xFFEAEEF2),
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            fontSize: size * 0.35,
            fontWeight: FontWeight.w800,
            color: AppColors.muted,
          ),
        ),
      ),
    );
  }
}

class _TagPill extends StatelessWidget {
  const _TagPill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.pinkSoft,
        borderRadius: BorderRadius.circular(100),
      ),
      child: Text(
        text,
        maxLines: 1,
        style: const TextStyle(
          fontSize: 8.8,
          fontWeight: FontWeight.w600,
          color: AppColors.pinkDark,
          height: 1.15,
        ),
      ),
    );
  }
}

class _PlainStat extends StatelessWidget {
  const _PlainStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: AppColors.muted,
                height: 1.2,
              ),
            ),
          ),
          const SizedBox(height: 1),
          Text(
            label,
            maxLines: 1,
            style: const TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w500,
              color: AppColors.tertiary,
              height: 1.15,
            ),
          ),
        ],
      ),
    );
  }
}
