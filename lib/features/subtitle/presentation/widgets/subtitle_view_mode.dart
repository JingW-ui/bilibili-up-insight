/// 字幕页的五种查看模式。
enum SubtitleViewMode { timeline, script, plain, summary, style }

extension SubtitleViewModeLabel on SubtitleViewMode {
  String get label => switch (this) {
    SubtitleViewMode.timeline => '时间轴',
    SubtitleViewMode.script => '文稿模式',
    SubtitleViewMode.plain => '纯文本',
    SubtitleViewMode.summary => 'AI 总结',
    SubtitleViewMode.style => '风格分析',
  };
}
