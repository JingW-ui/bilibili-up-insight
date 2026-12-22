import 'package:bili_benchmark/features/subtitle/data/asr_background_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel(AsrBackgroundService.channelName);
  late List<MethodCall> calls;

  setUp(() {
    calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call);
          return true;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('start/update/stop 携带标题、阶段与百分比', () async {
    const AsrBackgroundService service = AsrBackgroundService();
    await service.start(title: '测试视频', detail: '正在本地识别 10%', percent: 10);
    await service.update(title: '测试视频', detail: '已完成 3 / 10 段', percent: 55);
    await service.stop();

    expect(calls.length, 3);
    expect(calls[0].method, 'start');
    expect(calls[0].arguments, <String, dynamic>{
      'title': '测试视频',
      'detail': '正在本地识别 10%',
      'percent': 10,
    });
    expect(calls[1].method, 'update');
    expect((calls[1].arguments as Map<dynamic, dynamic>)['percent'], 55);
    expect(calls[2].method, 'stop');
    expect(calls[2].arguments, isNull);
  });

  test('原生通道缺失或报错时静默降级', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          throw PlatformException(code: 'BOOM', message: '失败');
        });
    const AsrBackgroundService service = AsrBackgroundService();
    await expectLater(
      service.start(title: '视频', detail: '准备中', percent: null),
      completes,
    );
    await expectLater(
      service.update(title: '视频', detail: '识别中', percent: 20),
      completes,
    );
    await expectLater(service.stop(), completes);
  });
}
