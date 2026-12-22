import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'preferences.dart';

const String _subCountKey = 'bili_sub_default_count_v1';
const String _includeSubtitleKey = 'bili_ai_pack_include_subtitle_v1';
const String _asrEngineKey = 'bili_asr_preferred_engine_v1';
const List<int> kSubtitleCountOptions = <int>[10, 20, 30, 50];

/// 用户偏好的语音识别引擎；系统 ASR 不可用时由使用方自动回退到 SenseVoice。
enum PreferredAsrEngine { senseVoice, system }

class PreferredAsrEngineNotifier extends Notifier<PreferredAsrEngine> {
  @override
  PreferredAsrEngine build() {
    final String? raw = ref.watch(sharedPreferencesProvider).getString(
      _asrEngineKey,
    );
    return raw == 'system'
        ? PreferredAsrEngine.system
        : PreferredAsrEngine.senseVoice;
  }

  Future<void> set(PreferredAsrEngine value) async {
    if (state == value) return;
    state = value;
    await ref
        .read(sharedPreferencesProvider)
        .setString(_asrEngineKey, value.name);
  }
}

final preferredAsrEngineProvider =
    NotifierProvider<PreferredAsrEngineNotifier, PreferredAsrEngine>(
      PreferredAsrEngineNotifier.new,
    );

/// 字幕分析默认条数（10 / 20 / 30 / 50），跨页面与重启记忆。
class SubtitleDefaultCountNotifier extends Notifier<int> {
  @override
  int build() {
    final int raw =
        ref.watch(sharedPreferencesProvider).getInt(_subCountKey) ?? 10;
    return kSubtitleCountOptions.contains(raw) ? raw : 10;
  }

  Future<void> set(int value) async {
    if (!kSubtitleCountOptions.contains(value)) return;
    state = value;
    await ref.read(sharedPreferencesProvider).setInt(_subCountKey, value);
  }
}

final subtitleDefaultCountProvider =
    NotifierProvider<SubtitleDefaultCountNotifier, int>(
      SubtitleDefaultCountNotifier.new,
    );

/// 生成 AI 数据包时是否自动附带字幕分析结果，默认开启。
class IncludeSubtitleInPackNotifier extends Notifier<bool> {
  @override
  bool build() {
    return ref.watch(sharedPreferencesProvider).getBool(_includeSubtitleKey) ??
        true;
  }

  Future<void> set(bool value) async {
    state = value;
    await ref
        .read(sharedPreferencesProvider)
        .setBool(_includeSubtitleKey, value);
  }
}

final includeSubtitleInPackProvider =
    NotifierProvider<IncludeSubtitleInPackNotifier, bool>(
      IncludeSubtitleInPackNotifier.new,
    );
