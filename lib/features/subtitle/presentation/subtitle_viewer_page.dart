import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/auth/auth_state.dart';
import '../../../core/network/relay_client.dart';
import '../../../core/platform/download_saver.dart';
import '../../../core/storage/app_settings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/links.dart';
import '../../benchmark/domain/subtitle_analysis.dart';
import '../../benchmark/presentation/widgets/bench_widgets.dart';
import '../application/local_asr_task_manager.dart';
import '../data/ai_summary_repository.dart';
import '../data/audio_download_repository.dart';
import '../data/subtitle_extract_repository.dart';
import '../data/system_asr_repository.dart';
import '../domain/ai_summary.dart';
import '../domain/local_asr_cues.dart';
import '../domain/local_asr_progress.dart';
import '../domain/subtitle_document.dart';
import '../domain/subtitle_script.dart';
import '../domain/subtitle_style_copy.dart';
import 'audio_player_page.dart';
import 'widgets/subtitle_action_bar.dart';
import 'widgets/subtitle_ai_summary_view.dart';
import 'widgets/subtitle_pending_view.dart';
import 'widgets/subtitle_style_analysis_view.dart';
import 'widgets/subtitle_text_views.dart';
import 'widgets/subtitle_video_header.dart';
import 'widgets/subtitle_view_mode.dart';

class SubtitleViewerPage extends ConsumerStatefulWidget {
  const SubtitleViewerPage({
    super.key,
    required this.bvid,
    this.initialTitle = '',
  });

  final String bvid;
  final String initialTitle;

  @override
  ConsumerState<SubtitleViewerPage> createState() => _SubtitleViewerPageState();
}

class _SubtitleViewerPageState extends ConsumerState<SubtitleViewerPage> {
  SubtitleSource? _source;
  SubtitleDocument? _doc;
  String _selectedLan = '';
  bool _loading = false;
  bool _loadingDoc = false;
  String _error = '';
  String _docError = '';
  SubtitleViewMode _view = SubtitleViewMode.timeline;
  bool _saving = false;
  String _scriptCacheKey = '';
  SubtitleScript? _scriptCache;
  AiSummary? _summary;
  bool _summaryLoading = false;
  String _summaryError = '';
  int _summarySeq = 0;
  bool _audioDownloading = false;
  bool _audioCached = false;
  double? _audioProgress;
  LocalAsrStage? _lastAsrStage;
  late final LocalAsrTaskManager _asrTasks;
  int _seenAsrOutcomeId = 0;
  int _loadSeq = 0;
  bool _autoAsrPending = false;
  String _autoAsrError = '';
  LocalAsrEngine? _autoEngine;
  SubtitleDocument? _autoFallbackDoc;
  bool _waitingOtherTask = false;
  bool _autoCheckInFlight = false;

  @override
  void initState() {
    super.initState();
    _asrTasks = ref.read(localAsrTaskManagerProvider);
    _seenAsrOutcomeId = _asrTasks.lastOutcome?.id ?? 0;
    _asrTasks.addListener(_onAsrTaskChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _asrTasks.removeListener(_onAsrTaskChanged);
    super.dispose();
  }

  List<SubtitleTrackOption> _visibleTracks(SubtitleSource source) {
    final List<SubtitleTrackOption> list = source.tracks
        .where((SubtitleTrackOption t) => !t.lan.startsWith('local-'))
        .toList();
    list.sort(
      (SubtitleTrackOption a, SubtitleTrackOption b) =>
          a.preferenceRank.compareTo(b.preferenceRank),
    );
    return list;
  }

  String _displayTrackName(
    SubtitleTrackOption? track, [
    SubtitleDocument? doc,
  ]) {
    final String lan = doc?.track.lan ?? track?.lan ?? '';
    if (lan.startsWith('local-')) return '中文字幕';
    final String name = (doc?.track.displayName ?? track?.displayName ?? '')
        .trim();
    return name.isEmpty ? '字幕' : name;
  }

  SubtitleSource _sourceWithLocalTrack(
    SubtitleSource source,
    SubtitleDocument doc,
  ) {
    final List<SubtitleTrackOption> tracks = List<SubtitleTrackOption>.of(
      source.tracks,
    );
    if (!tracks.any((SubtitleTrackOption t) => t.lan == doc.track.lan)) {
      tracks.add(doc.track);
    }
    return SubtitleSource(
      bvid: source.bvid,
      title: source.title,
      owner: source.owner,
      ownerMid: source.ownerMid,
      cover: source.cover,
      play: source.play,
      pubdate: source.pubdate,
      danmaku: source.danmaku,
      like: source.like,
      coin: source.coin,
      favorite: source.favorite,
      comment: source.comment,
      share: source.share,
      duration: source.duration,
      cid: source.cid,
      tracks: tracks,
    );
  }

  SubtitleDocument? _cachedLocalDoc(
    SubtitleExtractRepository repo,
    String bvid,
  ) {
    final SubtitleDocument? sense = repo.loadCachedDocument(
      bvid,
      localAsrTrackLan,
    );
    if (sense != null && sense.cues.isNotEmpty) return sense;
    final SubtitleDocument? system = repo.loadCachedDocument(
      bvid,
      systemAsrTrackLan,
    );
    if (system != null && system.cues.isNotEmpty) return system;
    return null;
  }

  void _onAsrTaskChanged() {
    final LocalAsrOutcome? outcome = _asrTasks.lastOutcome;
    if (outcome != null && outcome.id > _seenAsrOutcomeId) {
      _seenAsrOutcomeId = outcome.id;
      if (mounted && outcome.bvid == widget.bvid) {
        final SubtitleDocument? doc = outcome.doc;
        if (doc != null) {
          _applyLocalDocument(doc);
          _toast('字幕已生成，共 ${doc.cues.length} 条');
        } else if ((outcome.error ?? '').isNotEmpty) {
          _handleAutoAsrFailure(outcome);
        }
      }
    }

    final LocalAsrTaskSnapshot? active = _asrTasks.active;
    final bool mine = active != null && active.bvid == widget.bvid;
    if (mine) {
      final LocalAsrStage stage = active.progress.stage;
      if (stage != _lastAsrStage) {
        _lastAsrStage = stage;
        if (stage == LocalAsrStage.decoding ||
            stage == LocalAsrStage.recognizing) {
          unawaited(_refreshAudioCached());
        }
      }
      if (mounted) {
        setState(() {
          _autoAsrPending = true;
          _autoAsrError = '';
        });
      }
    } else if (_lastAsrStage != null) {
      _lastAsrStage = null;
      unawaited(_refreshAudioCached());
      if (mounted) setState(() {});
    }
    if (active == null && _waitingOtherTask) {
      _waitingOtherTask = false;
      unawaited(_ensureAutoSubtitles());
    }
  }

  void _handleAutoAsrFailure(LocalAsrOutcome outcome) {
    final bool shouldRetrySenseVoice =
        _autoEngine == LocalAsrEngine.system &&
        outcome.engine == LocalAsrEngine.system &&
        _source != null;
    if (shouldRetrySenseVoice) {
      _autoEngine = LocalAsrEngine.senseVoice;
      if (mounted) {
        setState(() {
          _autoAsrPending = true;
          _autoAsrError = '';
        });
      }
      final bool started = _asrTasks.start(
        source: _source!,
        engine: LocalAsrEngine.senseVoice,
      );
      if (!started && mounted) {
        setState(() {
          _autoAsrPending = false;
          _autoAsrError = (outcome.error ?? '字幕生成失败').trim();
        });
      }
      return;
    }
    final SubtitleDocument? fallback = _autoFallbackDoc;
    if (fallback != null && mounted) {
      _applyFallbackDocument(fallback);
      return;
    }
    if (mounted) {
      setState(() {
        _autoAsrPending = false;
        _autoAsrError = (outcome.error ?? '字幕生成失败').trim();
      });
    }
  }

  void _applyLocalDocument(SubtitleDocument localDoc) {
    final SubtitleSource? source = _source;
    if (source == null) return;
    final SubtitleSource updated = _sourceWithLocalTrack(source, localDoc);
    setState(() {
      _source = updated;
      _selectedLan = localDoc.track.lan;
      _doc = localDoc;
      _docError = '';
      _loadingDoc = false;
      _autoAsrPending = false;
      _autoAsrError = '';
      _autoFallbackDoc = null;
    });
    _syncSummaryForTrack();
  }

  void _applyFallbackDocument(SubtitleDocument doc) {
    setState(() {
      _selectedLan = doc.track.lan;
      _doc = doc;
      _docError = '';
      _loadingDoc = false;
      _autoAsrPending = false;
      _autoAsrError = '';
      _autoFallbackDoc = null;
    });
    _syncSummaryForTrack();
  }

  void _syncSummaryForTrack() {
    final String lan = _selectedLan;
    _summarySeq++;
    final AiSummary? cached = lan.isEmpty
        ? null
        : ref.read(aiSummaryRepositoryProvider).load(widget.bvid, lan);
    if (!mounted) return;
    setState(() {
      _summary = cached;
      _summaryLoading = false;
      _summaryError = '';
    });
    if (_view == SubtitleViewMode.summary) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensureSummaryGenerated();
      });
    }
  }

  void _selectView(SubtitleViewMode view) {
    setState(() => _view = view);
    if (view == SubtitleViewMode.summary) _ensureSummaryGenerated();
  }

  /// 点开「AI 总结」即自动生成；已有缓存不重复请求，失败后由错误面板重试。
  void _ensureSummaryGenerated() {
    if (_summary != null || _summaryLoading || _summaryError.isNotEmpty) return;
    unawaited(_generateSummary());
  }

  Future<void> _load({bool force = false}) async {
    if (_loading) return;
    final int seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _error = '';
      _docError = '';
      _autoAsrError = '';
      _autoAsrPending = false;
      _autoFallbackDoc = null;
      _autoEngine = null;
      _waitingOtherTask = false;
    });
    final SubtitleExtractRepository repo = ref.read(
      subtitleExtractRepositoryProvider,
    );
    SubtitleSource? source;
    try {
      source = await repo.fetchSource(widget.bvid);
    } catch (e) {
      source = repo.loadCachedSource(widget.bvid);
      if (source == null) {
        if (!mounted || seq != _loadSeq) return;
        setState(() {
          _loading = false;
          _error = e is RelayException ? e.message : '$e';
        });
        return;
      }
    }
    if (!mounted || seq != _loadSeq) return;
    final List<SubtitleTrackOption> visible = _visibleTracks(source);
    final SubtitleTrackOption? preferred = visible.isEmpty
        ? null
        : visible.first;

    // 与网页端一致：按 CC/AI 字幕列表优先尝试完整字幕；没有完整 CC 时再由
    // 本地识别无缝补全，页面只展示可用字幕，不暴露来源与“不全”提示。
    SubtitleDocument? complete;
    SubtitleDocument? partial;
    SubtitleTrackOption? partialTrack;
    for (final SubtitleTrackOption track in visible) {
      final SubtitleDocument? cached = force
          ? null
          : repo.loadCachedDocument(widget.bvid, track.lan);
      if (cached != null && cached.cues.isNotEmpty && !cached.isIncomplete) {
        complete = cached;
        break;
      }
      try {
        final SubtitleDocument doc = await repo.fetchDocument(
          source,
          track,
          force: true,
        );
        if (!mounted || seq != _loadSeq) return;
        if (doc.cues.isNotEmpty && !doc.isIncomplete) {
          complete = doc;
          break;
        }
        if (doc.cues.isNotEmpty && partial == null) {
          partial = doc;
          partialTrack = track;
        }
      } catch (_) {
        if (!mounted || seq != _loadSeq) return;
        if (cached != null && cached.cues.isNotEmpty) {
          if (!cached.isIncomplete) {
            complete = cached;
            break;
          }
          if (partial == null) {
            partial = cached;
            partialTrack = track;
          }
        }
      }
    }
    if (!mounted || seq != _loadSeq) return;

    if (complete != null) {
      setState(() {
        _source = source;
        _selectedLan = complete!.track.lan;
        _doc = complete;
        _loading = false;
        _loadingDoc = false;
        _docError = '';
        _autoAsrPending = false;
        _autoAsrError = '';
        _autoFallbackDoc = null;
      });
      _syncSummaryForTrack();
      unawaited(_refreshAudioCached());
      return;
    }

    final SubtitleDocument? local = _cachedLocalDoc(repo, widget.bvid);
    if (local != null) {
      final SubtitleSource updated = _sourceWithLocalTrack(source, local);
      setState(() {
        _source = updated;
        _selectedLan = local.track.lan;
        _doc = local;
        _loading = false;
        _loadingDoc = false;
        _docError = '';
        _autoAsrPending = false;
        _autoAsrError = '';
        _autoFallbackDoc = null;
      });
      _syncSummaryForTrack();
      unawaited(_refreshAudioCached());
      return;
    }

    setState(() {
      _source = source;
      _selectedLan = partialTrack?.lan ?? preferred?.lan ?? '';
      _doc = null;
      _loading = false;
      _loadingDoc = false;
      _docError = '';
      _autoFallbackDoc = partial;
      _autoAsrPending = true;
      _autoAsrError = '';
      _autoEngine = null;
    });
    _syncSummaryForTrack();
    unawaited(_refreshAudioCached());
    unawaited(_ensureAutoSubtitles());
  }

  Future<void> _ensureAutoSubtitles({bool retry = false}) async {
    if (!mounted || _source == null) return;
    if (_autoCheckInFlight) return;
    _autoCheckInFlight = true;
    try {
      final SubtitleSource source = _source!;
      final SubtitleDocument? current = _doc;
      if (current != null &&
          (current.track.lan.startsWith('local-') || !current.isIncomplete)) {
        return;
      }
      if (retry) {
        _autoAsrError = '';
        _autoEngine = null;
      }
      final SubtitleExtractRepository repo = ref.read(
        subtitleExtractRepositoryProvider,
      );
      final SubtitleDocument? local = _cachedLocalDoc(repo, widget.bvid);
      if (local != null) {
        if (mounted) _applyLocalDocument(local);
        return;
      }
      final LocalAsrTaskSnapshot? active = _asrTasks.active;
      if (active != null) {
        if (mounted) setState(() => _autoAsrPending = true);
        _waitingOtherTask = active.bvid != widget.bvid;
        return;
      }
      _waitingOtherTask = false;
      if (_autoAsrError.isNotEmpty) {
        if (mounted) setState(() => _autoAsrPending = false);
        return;
      }
      if (_autoEngine == null) {
        LocalAsrEngine engine = LocalAsrEngine.senseVoice;
        if (ref.read(preferredAsrEngineProvider) == PreferredAsrEngine.system) {
          try {
            if (await ref.read(systemAsrRepositoryProvider).isAvailable()) {
              engine = LocalAsrEngine.system;
            }
          } catch (_) {
            engine = LocalAsrEngine.senseVoice;
          }
        }
        _autoEngine = engine;
      }
      if (!mounted) return;
      final bool started = _asrTasks.start(
        source: source,
        engine: _autoEngine!,
      );
      if (!mounted) return;
      setState(() => _autoAsrPending = true);
      if (!started) _autoEngine = null;
    } finally {
      _autoCheckInFlight = false;
    }
  }

  void _retryAutoSubtitles() {
    if (_source == null) return;
    _autoEngine = null;
    _waitingOtherTask = false;
    setState(() {
      _autoAsrError = '';
      _autoAsrPending = true;
      _doc = null;
      _docError = '';
    });
    unawaited(_ensureAutoSubtitles(retry: true));
  }

  Future<void> _selectTrack(SubtitleTrackOption track) async {
    if (_selectedLan == track.lan && (_doc != null || _loadingDoc)) return;
    final SubtitleSource? src = _source;
    if (src == null) return;
    final SubtitleExtractRepository repo = ref.read(
      subtitleExtractRepositoryProvider,
    );
    final SubtitleDocument? cached = repo.loadCachedDocument(
      widget.bvid,
      track.lan,
    );
    if (cached != null && cached.cues.isNotEmpty && !cached.isIncomplete) {
      setState(() {
        _selectedLan = track.lan;
        _doc = cached;
        _docError = '';
        _loadingDoc = false;
        _autoAsrPending = false;
        _autoAsrError = '';
        _autoFallbackDoc = null;
      });
      _syncSummaryForTrack();
      return;
    }
    setState(() {
      _selectedLan = track.lan;
      _doc = null;
      _docError = '';
      _loadingDoc = true;
      _autoAsrPending = false;
      _autoAsrError = '';
      _autoFallbackDoc = null;
      _autoEngine = null;
    });
    _syncSummaryForTrack();
    try {
      final SubtitleDocument doc = await repo.fetchDocument(
        src,
        track,
        force: true,
      );
      if (!mounted || _selectedLan != track.lan) return;
      if (doc.cues.isNotEmpty && !doc.isIncomplete) {
        setState(() {
          _doc = doc;
          _loadingDoc = false;
          _docError = '';
        });
        return;
      }
      setState(() {
        _loadingDoc = false;
        _autoFallbackDoc = doc.cues.isNotEmpty ? doc : null;
      });
    } catch (_) {
      if (!mounted || _selectedLan != track.lan) return;
      setState(() => _loadingDoc = false);
    }
    final SubtitleDocument? local = _cachedLocalDoc(repo, widget.bvid);
    if (local != null) {
      _applyLocalDocument(local);
      return;
    }
    if (!mounted) return;
    setState(() => _autoAsrPending = true);
    await _ensureAutoSubtitles();
  }

  Future<void> _pickTrack() async {
    final SubtitleSource? source = _source;
    if (source == null) return;
    final List<SubtitleTrackOption> tracks = _visibleTracks(source);
    if (tracks.length <= 1) return;
    final SubtitleTrackOption? picked =
        await showModalBottomSheet<SubtitleTrackOption>(
          context: context,
          backgroundColor: Colors.white,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
          builder: (BuildContext sheetContext) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                child: Column(
                  key: const ValueKey<String>('subtitle-track-picker'),
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Center(
                      child: Container(
                        width: 34,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: AppColors.borderSoft,
                          borderRadius: BorderRadius.circular(100),
                        ),
                      ),
                    ),
                    const Text(
                      '选择字幕语言',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (final SubtitleTrackOption t in tracks)
                      InkWell(
                        onTap: () => Navigator.of(sheetContext).pop(t),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 12,
                            horizontal: 4,
                          ),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  _displayTrackName(t),
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.ink,
                                  ),
                                ),
                              ),
                              if (_selectedLan == t.lan)
                                const Icon(
                                  Icons.check_rounded,
                                  size: 19,
                                  color: AppColors.pinkDark,
                                )
                              else
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  size: 19,
                                  color: AppColors.border,
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
    if (picked != null) await _selectTrack(picked);
  }

  SubtitleScript _scriptFor(SubtitleDocument doc) {
    final String key =
        '${doc.bvid}|${doc.track.lan}|${doc.cues.length}|'
        '${doc.cues.isEmpty ? '' : doc.cues.last.to}|'
        '${doc.cues.isEmpty ? '' : doc.cues.last.content.hashCode}';
    if (_scriptCacheKey != key || _scriptCache == null) {
      _scriptCache = buildSubtitleScript(doc.cues);
      _scriptCacheKey = key;
    }
    return _scriptCache!;
  }

  String get _copyLabel {
    if (_view == SubtitleViewMode.script) return '复制文稿';
    if (_view == SubtitleViewMode.summary && _summary != null) return '复制总结';
    return '复制全文';
  }

  Future<void> _copyAll() async {
    final SubtitleDocument? doc = _doc;
    if (doc == null) return;
    if (_view == SubtitleViewMode.script) {
      final SubtitleScript script = _scriptFor(doc);
      await Clipboard.setData(ClipboardData(text: script.text));
      if (mounted) _toast('已复制文稿（${script.paragraphs.length} 段）');
      return;
    }
    if (_view == SubtitleViewMode.summary && _summary != null) {
      await Clipboard.setData(
        ClipboardData(text: formatAiSummaryText(_summary!, title: doc.title)),
      );
      if (mounted) _toast('已复制 AI 总结');
      return;
    }
    await Clipboard.setData(ClipboardData(text: doc.plainText));
    if (mounted) {
      _toast('已复制字幕全文（${doc.cues.length} 条）');
    }
  }

  Future<void> _copySummary() async {
    final AiSummary? summary = _summary;
    final SubtitleDocument? doc = _doc;
    if (summary == null || doc == null) return;
    await Clipboard.setData(
      ClipboardData(text: formatAiSummaryText(summary, title: doc.title)),
    );
    if (mounted) _toast('已复制 AI 总结');
  }

  Future<void> _generateSummary() async {
    final SubtitleDocument? doc = _doc;
    final SubtitleSource? source = _source;
    if (doc == null || source == null || _summaryLoading) return;
    final String lan = doc.track.lan;
    if (lan.isEmpty || lan.startsWith('local-')) return;
    final AuthState auth = ref.read(authProvider);
    if (!auth.isLoggedIn) {
      setState(() => _summaryError = 'AI 总结需要先登录 B 站');
      return;
    }
    final int seq = ++_summarySeq;
    setState(() {
      _summaryLoading = true;
      _summaryError = '';
    });
    try {
      final Map<String, dynamic> data = await ref
          .read(relayClientProvider)
          .postAiSummary(bvid: source.bvid, cid: source.cid, lan: lan);
      final AiSummary? parsed = AiSummary.fromApi(data);
      if (parsed == null) {
        throw const RelayException(-1, 'AI 返回内容为空，请重试');
      }
      await ref
          .read(aiSummaryRepositoryProvider)
          .save(source.bvid, lan, parsed);
      if (!mounted || seq != _summarySeq) return;
      setState(() {
        _summary = parsed;
        _summaryLoading = false;
        _summaryError = '';
      });
    } catch (e) {
      if (!mounted || seq != _summarySeq) return;
      setState(() {
        _summaryLoading = false;
        _summaryError = e is RelayException ? e.message : 'AI 总结失败，请稍后重试';
      });
    }
  }

  Future<void> _download({required bool asSrt}) async {
    final SubtitleDocument? doc = _doc;
    if (doc == null || _saving) return;
    setState(() => _saving = true);
    try {
      final String base = safeFilePart(
        doc.title.isEmpty ? widget.bvid : doc.title,
      );
      final String trackName = safeFilePart(_displayTrackName(doc.track, doc));
      String content = doc.plainText;
      String suffix = '';
      if (!asSrt && _view == SubtitleViewMode.script) {
        content = _scriptFor(doc).text;
        suffix = '_文稿';
      } else if (!asSrt &&
          _view == SubtitleViewMode.summary &&
          _summary != null) {
        content = formatAiSummaryText(_summary!, title: doc.title);
        suffix = '_AI总结';
      } else if (asSrt) {
        content = doc.srt;
      }
      final String fileName =
          '${base}_$trackName$suffix.${asSrt ? 'srt' : 'txt'}';
      final String path = await DownloadSaver.saveText(
        fileName: fileName,
        content: content,
        mimeType: asSrt ? 'application/x-subrip' : 'text/plain',
      );
      if (mounted) _toast('已保存到 $path');
    } catch (e) {
      if (mounted) {
        final String message = e is MissingPluginException
            ? '当前设备不支持保存到下载目录'
            : '$e';
        _toast('保存失败：$message');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _refreshAudioCached() async {
    final SubtitleSource? source = _source;
    if (source == null) return;
    final bool cached = await ref
        .read(audioDownloadRepositoryProvider)
        .isAudioCached(bvid: source.bvid, cid: source.cid);
    if (mounted && cached != _audioCached) {
      setState(() => _audioCached = cached);
    }
  }

  Future<void> _pushPlayer(String path, SubtitleSource source) async {
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => AudioPlayerPage(
          audioPath: path,
          bvid: source.bvid,
          cid: source.cid,
          durationMs: (source.duration * 1000).round(),
          title: source.title,
          owner: source.owner,
          cover: source.cover,
        ),
      ),
    );
  }

  Future<void> _onAudioTap() async {
    final SubtitleSource? source = _source;
    if (source == null || _audioDownloading) return;
    final AudioDownloadRepository repo = ref.read(
      audioDownloadRepositoryProvider,
    );
    if (_audioCached &&
        await repo.isAudioCached(bvid: source.bvid, cid: source.cid)) {
      final String path = await repo.cachedAudioPath(
        bvid: source.bvid,
        cid: source.cid,
      );
      if (!mounted) return;
      await _pushPlayer(path, source);
      return;
    }
    if (!mounted) return;
    setState(() {
      _audioDownloading = true;
      _audioProgress = null;
      _audioCached = false;
    });
    try {
      final String path = await repo.ensureAudioCached(
        bvid: source.bvid,
        cid: source.cid,
        title: source.title,
        owner: source.owner,
        cover: source.cover,
        onProgress: (int received, int total) {
          if (!mounted) return;
          final double? next = total > 0
              ? (received / total).clamp(0.0, 1.0).toDouble()
              : null;
          if (next != _audioProgress) {
            setState(() => _audioProgress = next);
          }
        },
      );
      if (!mounted) return;
      setState(() {
        _audioDownloading = false;
        _audioProgress = null;
        _audioCached = true;
      });
      await _pushPlayer(path, source);
    } catch (e) {
      if (mounted) {
        _toast(e is RelayException ? e.message : '音频下载失败：$e');
      }
    } finally {
      if (mounted && (_audioDownloading || _audioProgress != null)) {
        setState(() {
          _audioDownloading = false;
          _audioProgress = null;
        });
      }
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authProvider, (AuthState? previous, AuthState next) {
      if ((previous?.cookieHeader ?? '') != next.cookieHeader) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _load());
      }
    });

    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: const Text('字幕提取'),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : () => _load(force: true),
            icon: const Icon(
              Icons.refresh_rounded,
              size: 22,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(top: false, child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_loading && _source == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 80),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
      );
    }
    if (_error.isNotEmpty && _source == null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 40),
        children: <Widget>[
          NoticePanel(
            icon: Icons.error_outline_rounded,
            text: _error,
            actionLabel: '重试',
            onAction: _load,
            isError: true,
          ),
        ],
      );
    }
    final SubtitleSource? source = _source;
    if (source == null) return const SizedBox.shrink();

    final String title = source.title.isNotEmpty
        ? source.title
        : (widget.initialTitle.isNotEmpty ? widget.initialTitle : widget.bvid);
    final SubtitleTrackOption? selectedTrack = _trackFor(source, _selectedLan);
    final List<SubtitleTrackOption> visibleTracks = _visibleTracks(source);
    final LocalAsrTaskSnapshot? activeAsr = _asrTasks.active;
    final bool asrPreparing =
        activeAsr != null &&
        activeAsr.bvid == widget.bvid &&
        activeAsr.progress.stage == LocalAsrStage.preparingAudio;
    final bool audioBusy = _audioDownloading || asrPreparing;
    final double? audioFraction = _audioDownloading
        ? _audioProgress
        : (asrPreparing ? activeAsr.progress.fraction : null);
    final SubtitleDocument? doc = _doc;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SubtitleHeaderCard(
            source: source,
            title: title,
            trackName: _displayTrackName(selectedTrack, doc),
            showTrackRow:
                visibleTracks.isNotEmpty ||
                doc != null ||
                selectedTrack != null,
            showTrackPicker: visibleTracks.length > 1,
            docMeta: doc == null
                ? null
                : '${doc.cues.length} 条 · ${fmtSec(doc.coveredUntil)}',
            audioCached: _audioCached,
            audioBusy: audioBusy,
            audioFraction: audioFraction,
            onTapVideo: () => unawaited(openBilibiliVideo(source.bvid)),
            onPickTrack: _pickTrack,
            onAudioTap: _onAudioTap,
          ),
        ),
        if (doc != null) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: SubtitleActionBar(
              copyLabel: _copyLabel,
              saving: _saving,
              onCopy: _copyAll,
              onDownloadSrt: () => _download(asSrt: true),
              onDownloadTxt: () => _download(asSrt: false),
            ),
          ),
          SubtitleModeTabs(selected: _view, onSelect: _selectView),
          Expanded(child: _buildDocumentArea()),
        ] else
          Expanded(
            child: SubtitlePendingView(
              loadingDoc: _loadingDoc,
              error: _autoAsrError,
              onRetry: _retryAutoSubtitles,
              activeAsr: activeAsr,
              bvid: widget.bvid,
              autoAsrPending: _autoAsrPending,
            ),
          ),
      ],
    );
  }

  SubtitleTrackOption? _trackFor(SubtitleSource source, String lan) {
    for (final SubtitleTrackOption t in source.tracks) {
      if (t.lan == lan) return t;
    }
    return null;
  }

  Widget _buildDocumentArea() {
    if (_loadingDoc) {
      return const SubtitleLoadingCenter(label: '正在加载字幕…');
    }
    if (_docError.isNotEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        children: <Widget>[
          NoticePanel(
            icon: Icons.error_outline_rounded,
            text: '字幕加载失败：$_docError',
            actionLabel: '重试',
            onAction: _load,
            isError: true,
          ),
        ],
      );
    }
    final SubtitleDocument? doc = _doc;
    if (doc == null) return const SizedBox.shrink();
    switch (_view) {
      case SubtitleViewMode.script:
        return SubtitleScriptView(script: _scriptFor(doc));
      case SubtitleViewMode.summary:
        return SubtitleAiSummaryView(
          doc: doc,
          trackName: _displayTrackName(doc.track, doc),
          summary: _summary,
          loading: _summaryLoading,
          error: _summaryError,
          onCopy: _copySummary,
          onRegenerate: _generateSummary,
        );
      case SubtitleViewMode.style:
        return SubtitleStyleAnalysisView(
          doc: doc,
          play: _source?.play ?? 0,
          onCopyMetrics: _copyStyleMetrics,
        );
      case SubtitleViewMode.plain:
        return SubtitlePlainView(doc: doc);
      case SubtitleViewMode.timeline:
        return SubtitleTimelineView(doc: doc);
    }
  }

  Future<void> _copyStyleMetrics(SubtitleAgg agg) async {
    final SubtitleDocument? doc = _doc;
    if (doc == null) return;
    await Clipboard.setData(
      ClipboardData(
        text: buildSubtitleStyleCopyText(
          agg: agg,
          trackName: _displayTrackName(doc.track, doc),
        ),
      ),
    );
    if (mounted) _toast('已复制字幕风格要求');
  }
}
