import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('版本号只来源于 pubspec.yaml，Dart 代码不重复维护版本字符串', () {
    final String pubspec = File('pubspec.yaml').readAsStringSync();
    final RegExpMatch? match = RegExp(
      r'^version:\s*(\d+\.\d+\.\d+)\+\d+\s*$',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(match, isNotNull, reason: 'pubspec.yaml 需要 version: x.y.z+n 形式');

    final RegExp inlineVersion = RegExp(
      r'''static\s+const\s+String\s+version\s*=|'v?\d+\.\d+\.\d+\s*·|"v?\d+\.\d+\.\d+\s*·''',
    );
    final List<String> offenders = <String>[];
    for (final FileSystemEntity entity in Directory(
      'lib',
    ).listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (inlineVersion.hasMatch(entity.readAsStringSync())) {
        offenders.add(entity.path);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          '版本号应通过 appVersionLabelProvider 从 package_info_plus 读取，'
          '而不是在 Dart 代码里硬编码',
    );
  });
}
