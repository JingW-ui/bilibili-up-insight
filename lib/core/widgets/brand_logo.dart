import 'package:material_ui/material_ui.dart';

enum BrandLogoStyle {
  /// 粉底白标：用于桌面图标与品牌展示。
  appIcon,

  /// 白底粉标：用于页面标题与启动页。
  markOnLight,

  /// 透明底纯白标：用于粉色/深色背景。
  markOnDark,
}

/// 直接使用定稿的 C3 Logo 图片（assets/brand/app_icon.png），不再用代码重绘。
class BrandLogo extends StatelessWidget {
  const BrandLogo({
    super.key,
    required this.size,
    this.style = BrandLogoStyle.markOnLight,
  });

  final double size;
  final BrandLogoStyle style;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/brand/app_icon.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      semanticLabel: 'UP主解析 Logo',
    );
  }
}
