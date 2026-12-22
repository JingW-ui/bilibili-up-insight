import 'package:bili_benchmark/features/subtitle/domain/asr_parallelism.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('低内存或双核设备退回单识别线程', () {
    final AsrParallelism lowRam = chooseAsrParallelism(
      cores: 8,
      totalRamMb: 8000,
      lowRam: true,
    );
    expect(lowRam.workers, 1);
    expect(lowRam.threadsPerWorker, 4);
    expect(lowRam.totalThreads, 4);

    final AsrParallelism twoCores = chooseAsrParallelism(
      cores: 2,
      totalRamMb: 8000,
    );
    expect(twoCores.workers, 1);
    expect(twoCores.threadsPerWorker, 2);
  });

  test('旗舰设备使用 3 个并行识别线程', () {
    final AsrParallelism plan = chooseAsrParallelism(
      cores: 8,
      totalRamMb: 8192,
    );
    expect(plan.workers, 3);
    expect(plan.threadsPerWorker, 2);
    expect(plan.totalThreads, 6);
  });

  test('中高配与 4GB 设备按内存分档', () {
    final AsrParallelism midHigh = chooseAsrParallelism(
      cores: 8,
      totalRamMb: 6000,
    );
    expect(midHigh.workers, 2);
    expect(midHigh.threadsPerWorker, 2);

    final AsrParallelism mid = chooseAsrParallelism(cores: 8, totalRamMb: 4000);
    expect(mid.workers, 2);
    expect(mid.threadsPerWorker, 1);

    final AsrParallelism unknownRamHighCores = chooseAsrParallelism(
      cores: 8,
      totalRamMb: 0,
    );
    expect(unknownRamHighCores.workers, 2);
    expect(unknownRamHighCores.threadsPerWorker, 2);
  });

  test('普通 4 核 3GB 设备保持低占用', () {
    final AsrParallelism low = chooseAsrParallelism(cores: 4, totalRamMb: 2000);
    expect(low.workers, 1);
    expect(low.threadsPerWorker, 4);
  });
}
