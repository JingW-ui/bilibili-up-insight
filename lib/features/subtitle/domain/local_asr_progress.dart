class LocalAsrException implements Exception {
  const LocalAsrException(this.message);
  final String message;

  @override
  String toString() => message;
}

enum LocalAsrStage {
  downloadingModel,
  preparingAudio,
  decoding,
  recognizing,
}

class LocalAsrProgress {
  const LocalAsrProgress({
    required this.stage,
    this.fraction,
    this.detail = '',
  });

  final LocalAsrStage stage;

  /// 0–1；null 表示当前阶段无法估算进度。
  final double? fraction;

  /// 额外说明，例如「78.2 MB / 228.2 MB」或「02:15 / 11:11」。
  final String detail;
}