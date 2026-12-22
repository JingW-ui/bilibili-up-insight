import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// 从视频字幕/弹幕分析页回到该 UP 主的分析页。
class UpAnalysisLink extends StatelessWidget {
  const UpAnalysisLink({super.key, required this.mid, required this.name});

  final String mid;
  final String name;

  @override
  Widget build(BuildContext context) {
    final String ownerMid = mid.trim();
    if (ownerMid.isEmpty) return const SizedBox.shrink();
    final String ownerName = name.trim();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => context.push(
        Uri(
          path: '/up/$ownerMid',
          queryParameters: <String, String>{
            if (ownerName.isNotEmpty) 'name': ownerName,
          },
        ).toString(),
      ),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 1, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.person_search_rounded,
              size: 12,
              color: AppColors.tertiary,
            ),
            SizedBox(width: 2),
            Text(
              'UP 主分析',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
                color: AppColors.muted,
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 14,
              color: AppColors.tertiary,
            ),
          ],
        ),
      ),
    );
  }
}
