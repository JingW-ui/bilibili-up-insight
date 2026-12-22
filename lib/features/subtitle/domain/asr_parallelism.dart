import 'dart:math' as math;

/// 本地 SenseVoice 并行识别配置：多个识别 isolate × 每个 isolate 的 ONNX 线程数。
///
/// SenseVoice int8 模型约 228 MB，每个识别 isolate 会各自加载一份模型，
/// 因此不能无上限开线程：按 CPU 核心数和设备内存自动选择，兼顾速度与内存占用。
class AsrParallelism {
  const AsrParallelism({
    required this.workers,
    required this.threadsPerWorker,
    required this.reason,
  });

  final int workers;
  final int threadsPerWorker;
  final String reason;

  int get totalThreads => workers * threadsPerWorker;
}

AsrParallelism chooseAsrParallelism({
  required int cores,
  required int totalRamMb,
  bool lowRam = false,
}) {
  final int safeCores = math.max(1, cores);
  final int safeRam = math.max(0, totalRamMb);
  if (lowRam || safeCores <= 2) {
    return AsrParallelism(
      workers: 1,
      threadsPerWorker: math.min(4, safeCores),
      reason: '低内存设备：单识别线程',
    );
  }
  if (safeCores >= 8 && safeRam >= 6800) {
    return const AsrParallelism(
      workers: 3,
      threadsPerWorker: 2,
      reason: '8 核 + 8GB 内存：3 个并行识别线程',
    );
  }
  if (safeCores >= 4 && safeRam >= 4500) {
    return const AsrParallelism(
      workers: 2,
      threadsPerWorker: 2,
      reason: '中高配设备：2 个并行识别线程',
    );
  }
  if (safeCores >= 4 && safeRam >= 3000) {
    return const AsrParallelism(
      workers: 2,
      threadsPerWorker: 1,
      reason: '4GB 级设备：2 个轻量并行识别线程',
    );
  }
  if (safeCores >= 6 && safeRam == 0) {
    // 拿不到内存信息时按保守档位处理。
    return const AsrParallelism(
      workers: 2,
      threadsPerWorker: 2,
      reason: '设备信息不可用：默认 2 个并行识别线程',
    );
  }
  return AsrParallelism(
    workers: 1,
    threadsPerWorker: math.min(4, safeCores),
    reason: '普通设备：单识别线程多核加速',
  );
}
