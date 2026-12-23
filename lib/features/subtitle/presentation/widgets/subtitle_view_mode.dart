/// 字幕页的六种查看模式。
enum SubtitleViewMode { timeline, script, plain, summary, style, wordCloud }

extension SubtitleViewModeLabel on SubtitleViewMode {
  String get label => switch (this) {
    SubtitleViewMode.timeline => '时间轴',
    SubtitleViewMode.script => '文稿模式',
    SubtitleViewMode.plain => '纯文本',
    SubtitleViewMode.summary => 'AI 总结',
    SubtitleViewMode.style => '风格分析',
    SubtitleViewMode.wordCloud => '词云分析',
  };
}
