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
import '../domain/subtitle_word_cloud.dart';
import 'audio_player_page.dart';
import 'widgets/word_cloud_view.dart';
import '../../../core/widgets/cached_image.dart';

enum _SubtitleView { timeline, script, plain, summary, style, wordCloud }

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
  _SubtitleView _view = _SubtitleView.timeline;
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

  String _displayTrackName(SubtitleTrackOption? track, [SubtitleDocument? doc]) {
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
      cover: source.cover,
      play: source.play,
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
    final SubtitleTrackOption? preferred = visible.isEmpty ? null : visible.first;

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
          (current.track.lan.startsWith('local-') ||
              !current.isIncomplete)) {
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
        if (ref.read(preferredAsrEngineProvider) ==
            PreferredAsrEngine.system) {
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
    if (_view == _SubtitleView.script) return '复制文稿';
    if (_view == _SubtitleView.summary && _summary != null) return '复制总结';
    return '复制全文';
  }

  Future<void> _copyAll() async {
    final SubtitleDocument? doc = _doc;
    if (doc == null) return;
    if (_view == _SubtitleView.script) {
      final SubtitleScript script = _scriptFor(doc);
      await Clipboard.setData(ClipboardData(text: script.text));
      if (mounted) _toast('已复制文稿（${script.paragraphs.length} 段）');
      return;
    }
    if (_view == _SubtitleView.summary && _summary != null) {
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
      final String trackName = safeFilePart(
        _displayTrackName(doc.track, doc),
      );
      String content = doc.plainText;
      String suffix = '';
      if (!asSrt && _view == _SubtitleView.script) {
        content = _scriptFor(doc).text;
        suffix = '_文稿';
      } else if (!asSrt && _view == _SubtitleView.summary && _summary != null) {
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: InfoPanel(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _VideoCover(url: source.cover),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: AppColors.ink,
                              height: 1.35,
                            ),
                          ),
                          if (source.owner.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 3),
                            Text(
                              source.owner,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: AppColors.muted,
                              ),
                            ),
                          ],
                          const SizedBox(height: 3),
                          Row(
                            children: <Widget>[
                              const Icon(
                                Icons.play_arrow_rounded,
                                size: 14,
                                color: AppColors.tertiary,
                              ),
                              Flexible(
                                child: Text(
                                  '${source.play > 0 ? fmtCount(source.play) : '—'} 播放'
                                  '${source.duration > 0 ? ' · ${fmtSec(source.duration)}' : ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.tertiary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (visibleTracks.isNotEmpty || _doc != null || selectedTrack != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: GestureDetector(
                          onTap: visibleTracks.length > 1 ? _pickTrack : null,
                          behavior: HitTestBehavior.opaque,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const Icon(
                                Icons.subtitles_rounded,
                                size: 15,
                                color: AppColors.muted,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  _displayTrackName(selectedTrack, _doc),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.muted,
                                  ),
                                ),
                              ),
                              if (visibleTracks.length > 1) ...<Widget>[
                                const SizedBox(width: 2),
                                const Icon(
                                  Icons.expand_more_rounded,
                                  size: 16,
                                  color: AppColors.tertiary,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      if (_doc != null)
                        Text(
                          '${_doc!.cues.length} 条 · ${fmtSec(_doc!.coveredUntil)}',
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: AppColors.tertiary,
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 9),
                Container(height: 1, color: AppColors.borderSoft),
                const SizedBox(height: 8),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: audioBusy ? null : _onAudioTap,
                  child: Row(
                    children: <Widget>[
                      const Icon(
                        Icons.graphic_eq_rounded,
                        size: 15,
                        color: AppColors.muted,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _audioCached && !audioBusy ? '已缓存 · 播放' : '下载音频',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          audioBusy
                              ? '正在缓存音频，完成后可播放或导出'
                              : (_audioCached
                                    ? '应用内缓存 · 可重复播放或导出'
                                    : 'm4a · 应用内播放，可导出'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: AppColors.tertiary,
                          ),
                        ),
                      ),
                      if (audioBusy)
                        Text(
                          audioFraction == null
                              ? '下载中…'
                              : '下载中 ${(audioFraction * 100).round()}%',
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.muted,
                          ),
                        )
                      else if (_audioCached)
                        const Icon(
                          Icons.play_arrow_rounded,
                          size: 18,
                          color: AppColors.pink,
                        )
                      else
                        const Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: AppColors.tertiary,
                        ),
                    ],
                  ),
                ),
                ],
            ),
          ),
        ),
        if (_doc != null) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: _ToolButton(
                    icon: Icons.copy_rounded,
                    label: _copyLabel,
                    onTap: _doc == null ? null : _copyAll,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ToolButton(
                    icon: Icons.download_rounded,
                    label: _saving ? '保存中…' : '下载 SRT',
                    onTap: _doc == null || _saving
                        ? null
                        : () => _download(asSrt: true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ToolButton(
                    icon: Icons.description_outlined,
                    label: '下载 TXT',
                    onTap: _doc == null || _saving
                        ? null
                        : () => _download(asSrt: false),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  _ModeTab(
                    label: '时间轴',
                    selected: _view == _SubtitleView.timeline,
                    onTap: () => setState(() => _view = _SubtitleView.timeline),
                  ),
                  _ModeTab(
                    label: '文稿模式',
                    selected: _view == _SubtitleView.script,
                    onTap: () => setState(() => _view = _SubtitleView.script),
                  ),
                  _ModeTab(
                    label: '纯文本',
                    selected: _view == _SubtitleView.plain,
                    onTap: () => setState(() => _view = _SubtitleView.plain),
                  ),
                  _ModeTab(
                    label: 'AI 总结',
                    selected: _view == _SubtitleView.summary,
                    onTap: () => setState(() => _view = _SubtitleView.summary),
                  ),
                  _ModeTab(
                    label: '风格分析',
                    selected: _view == _SubtitleView.style,
                    onTap: () => setState(() => _view = _SubtitleView.style),
                  ),
                  _ModeTab(
                    label: '词云分析',
                    selected: _view == _SubtitleView.wordCloud,
                    onTap: () =>
                        setState(() => _view = _SubtitleView.wordCloud),
                  ),
                ],
              ),
            ),
          ),
          Expanded(child: _buildDocumentArea()),
        ] else
          Expanded(child: _buildSubtitlePending(activeAsr)),
      ],
    );
  }

  SubtitleTrackOption? _trackFor(SubtitleSource source, String lan) {
    for (final SubtitleTrackOption t in source.tracks) {
      if (t.lan == lan) return t;
    }
    return null;
  }

  String _pendingStageLabel(LocalAsrProgress? p) {
    switch (p?.stage) {
      case LocalAsrStage.downloadingModel:
        if ((p?.detail ?? '').contains('校验')) return '正在校验字幕模型';
        return '正在准备字幕模型';
      case LocalAsrStage.preparingAudio:
        return '正在准备音频';
      case LocalAsrStage.decoding:
        return '正在解码音频';
      case LocalAsrStage.recognizing:
        return '正在生成字幕';
      case null:
        return '正在生成字幕…';
    }
  }

  Widget _buildSubtitlePending(LocalAsrTaskSnapshot? activeAsr) {
    if (_loadingDoc) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            SizedBox(height: 10),
            Text(
              '正在加载字幕…',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
        ),
      );
    }
    if (_autoAsrError.isNotEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        children: <Widget>[
          NoticePanel(
            key: const ValueKey<String>('subtitle-generate-error'),
            icon: Icons.subtitles_rounded,
            text: '字幕生成失败：$_autoAsrError',
            actionLabel: '重试',
            onAction: _retryAutoSubtitles,
            isError: true,
          ),
        ],
      );
    }
    final bool mine = activeAsr != null && activeAsr.bvid == widget.bvid;
    final LocalAsrProgress? p = mine ? activeAsr.progress : null;
    final String stage = p == null && !_autoAsrPending
        ? '正在准备字幕'
        : _pendingStageLabel(p);
    final String detail = (p?.detail ?? '').trim();
    final double? fraction = p?.fraction;
    final int? pct = fraction == null
        ? null
        : (fraction * 100).round().clamp(0, 100);
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 20, 32, 40),
        child: Column(
          key: const ValueKey<String>('subtitle-generating'),
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (fraction == null)
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              )
            else
              SizedBox(
                width: 180,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(100),
                  child: LinearProgressIndicator(
                    value: fraction.clamp(0.0, 1.0),
                    minHeight: 5,
                    color: AppColors.pink,
                    backgroundColor: AppColors.borderSoft,
                  ),
                ),
              ),
            const SizedBox(height: 14),
            Text(
              pct == null ? stage : '$stage $pct%',
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
            if (detail.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                detail,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.muted,
                  height: 1.45,
                ),
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              '正在生成字幕，可离开页面或切到后台，完成后会自动显示',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10.5,
                color: AppColors.tertiary,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStyleAnalysis(SubtitleDocument doc) {
    final SubtitleMetrics metrics = SubtitleMetrics.analyzeCues(doc.cues);
    final VideoSubtitleRow row = VideoSubtitleRow(
      bvid: doc.bvid,
      title: doc.title,
      pic: doc.cover,
      play: _source?.play ?? 0,
      ok: true,
      hasSub: true,
      lan: doc.track.lan,
    )..applyMetrics(metrics);
    final SubtitleAgg agg = SubtitleAgg.aggregate(<VideoSubtitleRow>[row]);
    if (agg.totalCues == 0) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        children: const <Widget>[
          NoticePanel(
            icon: Icons.subtitles_off_outlined,
            text: '当前字幕轨没有可分析的有效文本。',
          ),
        ],
      );
    }
    final String p90 = formatSubtitleP90(agg.p90Chars);
    return ListView(
      key: const ValueKey<String>('subtitle-style'),
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 40),
      children: <Widget>[
        InfoPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Text(
                    '核心指标',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                  const Spacer(),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _copyStyleMetrics(doc, agg),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.copy_rounded,
                            size: 13,
                            color: AppColors.tertiary,
                          ),
                          SizedBox(width: 4),
                          Text(
                            '复制',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.tertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              KpiGrid(
                tiles: <KpiTile>[
                  KpiTile(
                    label: '字幕条数',
                    value: '${agg.totalCues}',
                    unit: '条',
                    sub: '有效字幕时长 ${fmtSec(agg.totalDur)}',
                  ),
                  KpiTile(
                    label: '平均每条字数',
                    value: agg.avgChars.toStringAsFixed(1),
                    unit: '字',
                    sub: '中位数 ${agg.medianChars} 字',
                  ),
                  KpiTile(
                    label: '字数 P90',
                    value: p90,
                    unit: '字',
                    sub: '90% 字幕不超过此长度',
                  ),
                  KpiTile(
                    label: '语速',
                    value: agg.cps.toStringAsFixed(1),
                    unit: '字/秒',
                    sub: '约 ${(agg.cps * 60).round()} 字/分钟',
                  ),
                  KpiTile(
                    label: '字幕密度',
                    value: agg.cuesPerMin.toStringAsFixed(1),
                    unit: '条/分钟',
                    sub: '每条平均 ${agg.avgCueDur.toStringAsFixed(2)} 秒',
                  ),
                  KpiTile(
                    label: '条间停顿',
                    value: agg.avgGap.toStringAsFixed(2),
                    unit: '秒',
                    sub: '相邻两条平均间隔',
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _copyStyleMetrics(SubtitleDocument doc, SubtitleAgg agg) async {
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

  Widget _buildWordCloud(SubtitleDocument doc) {
    final List<SubtitleWordFreq> words = extractSubtitleWordFrequencies(
      doc.cues,
      limit: 32,
    );
    if (words.isEmpty) {
      return ListView(
        key: const ValueKey<String>('subtitle-word-cloud-empty'),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        children: const <Widget>[
          NoticePanel(
            icon: Icons.text_fields_rounded,
            text: '当前字幕有效文本太少，暂时无法生成词云。',
          ),
        ],
      );
    }
    final int maxCount = words.first.count;
    final List<SubtitleWordFreq> top = words.take(10).toList();
    return ListView(
      key: const ValueKey<String>('subtitle-word-cloud'),
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 40),
      children: <Widget>[
        InfoPanel(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                '字幕词云',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '基于当前字幕的全部文案提取 · 字号越大出现次数越多',
                style: const TextStyle(
                  fontSize: 10.5,
                  color: AppColors.tertiary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 6),
              WordCloudCanvas(words: words, height: 230),
            ],
          ),
        ),
        const SizedBox(height: 12),
        InfoPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '高频词 Top ${top.length}',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '共 ${fmtExact(doc.cues.length)} 条字幕 · 取前 ${words.length} 个高频词',
                style: const TextStyle(
                  fontSize: 10.5,
                  color: AppColors.tertiary,
                ),
              ),
              const SizedBox(height: 8),
              for (final SubtitleWordFreq w in top)
                DistBarRow(
                  label: _cloudLabel(w.word),
                  fraction: maxCount > 0 ? w.count / maxCount : 0,
                  value: '${fmtExact(w.count)} 次',
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          '* 词频基于当前字幕的全部字幕文本，已过滤常见虚词与口头禅；切换字幕语言后会自动重新计算。',
          style: TextStyle(
            fontSize: 10,
            color: AppColors.tertiary,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  String _cloudLabel(String word) =>
      word.length > 6 ? '${word.substring(0, 6)}…' : word;

  Widget _buildDocumentArea() {
    if (_loadingDoc) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            SizedBox(height: 10),
            Text(
              '正在加载字幕…',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
        ),
      );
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
      case _SubtitleView.script:
        return _buildScriptView(doc);
      case _SubtitleView.summary:
        return _buildAiSummaryView(doc);
      case _SubtitleView.style:
        return _buildStyleAnalysis(doc);
      case _SubtitleView.wordCloud:
        return _buildWordCloud(doc);
      case _SubtitleView.plain:
        return SingleChildScrollView(
          key: const ValueKey<String>('subtitle-plain'),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
          child: SelectableText(
            doc.plainText,
            style: const TextStyle(
              fontSize: 13,
              height: 1.75,
              color: AppColors.ink,
            ),
          ),
        );
      case _SubtitleView.timeline:
        return _buildTimeline(doc);
    }
  }

  Widget _buildTimeline(SubtitleDocument doc) {
    return ListView.separated(
      key: const ValueKey<String>('subtitle-timeline'),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
      itemCount: doc.cues.length,
      separatorBuilder: (BuildContext context, int index) =>
          const Divider(height: 1, color: AppColors.borderSoft),
      itemBuilder: (BuildContext context, int index) {
        final SubtitleCue cue = doc.cues[index];
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: 46,
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    fmtSec(cue.from),
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.tertiary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  cue.content.trim(),
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.55,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildScriptView(SubtitleDocument doc) {
    final SubtitleScript script = _scriptFor(doc);
    if (script.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        children: const <Widget>[
          NoticePanel(icon: Icons.article_outlined, text: '当前字幕没有可整理成文稿的有效文本。'),
        ],
      );
    }
    return ListView(
      key: const ValueKey<String>('subtitle-script'),
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 40),
      children: <Widget>[
        Text(
          '已把 ${script.originalCueCount} 条字幕整理为 ${script.paragraphs.length} 段 · 自动去语气词、补标点、按停顿分段',
          style: const TextStyle(
            fontSize: 10.5,
            color: AppColors.tertiary,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 14),
        SelectionArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (final String paragraph in script.paragraphs)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Text(
                    paragraph,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.85,
                      color: AppColors.ink,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAiSummaryView(SubtitleDocument doc) {
    final bool isLocalTrack = doc.track.lan.startsWith('local-');
    if (isLocalTrack) {
      return ListView(
        key: const ValueKey<String>('subtitle-ai-summary-local'),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        children: const <Widget>[
          NoticePanel(
            icon: Icons.auto_awesome_outlined,
            text: '当前字幕暂不支持 AI 总结。\n可以使用「文稿模式」查看整理后的全文。',
          ),
        ],
      );
    }
    if (_summaryLoading) {
      return ListView(
        key: const ValueKey<String>('subtitle-ai-summary-loading'),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        children: <Widget>[
          InfoPanel(
            padding: const EdgeInsets.fromLTRB(16, 22, 16, 22),
            child: Column(
              children: const <Widget>[
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
                SizedBox(height: 14),
                Text(
                  '正在阅读字幕并生成总结…',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  '通常需要几秒到十几秒，请保持页面打开',
                  style: TextStyle(fontSize: 10.5, color: AppColors.tertiary),
                ),
              ],
            ),
          ),
        ],
      );
    }
    if (_summaryError.isNotEmpty) {
      return ListView(
        key: const ValueKey<String>('subtitle-ai-summary-error'),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        children: <Widget>[
          NoticePanel(
            icon: Icons.auto_awesome_outlined,
            text: _summaryError,
            actionLabel: '重试',
            onAction: _generateSummary,
            isError: true,
          ),
        ],
      );
    }
    final AiSummary? summary = _summary;
    if (summary == null) {
      return ListView(
        key: const ValueKey<String>('subtitle-ai-summary-empty'),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        children: <Widget>[
          InfoPanel(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Row(
                  children: <Widget>[
                    Icon(
                      Icons.auto_awesome_outlined,
                      size: 16,
                      color: AppColors.pinkDark,
                    ),
                    SizedBox(width: 5),
                    Text(
                      'AI 总结',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '把当前字幕交给 AI，生成一句话总结、核心要点、章节时间线和关键词。',
                  style: const TextStyle(
                    fontSize: 11.5,
                    height: 1.55,
                    color: AppColors.muted,
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _generateSummary,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.pink,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(40),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    icon: const Icon(Icons.auto_awesome_outlined, size: 16),
                    label: const Text('生成 AI 总结'),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  '基于当前字幕生成，仅供参考；结果会缓存在本机，同一字幕重复查看不再消耗额度。',
                  style: TextStyle(
                    fontSize: 10,
                    height: 1.5,
                    color: AppColors.tertiary,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }
    return ListView(
      key: const ValueKey<String>('subtitle-ai-summary-result'),
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 40),
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '当前字幕：${_displayTrackName(doc.track, doc)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  color: AppColors.tertiary,
                ),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _copySummary,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.copy_rounded,
                      size: 13,
                      color: AppColors.tertiary,
                    ),
                    SizedBox(width: 3),
                    Text(
                      '复制',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _generateSummary,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.refresh_rounded,
                      size: 13,
                      color: AppColors.tertiary,
                    ),
                    SizedBox(width: 3),
                    Text(
                      '重新生成',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (summary.tldr.isNotEmpty) ...<Widget>[
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
            decoration: BoxDecoration(
              color: AppColors.pinkSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  '一句话总结',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.pinkDark,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(height: 5),
                SelectableText(
                  summary.tldr,
                  style: const TextStyle(
                    fontSize: 14.5,
                    height: 1.6,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (summary.points.isNotEmpty) ...<Widget>[
          const Text(
            '核心要点',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 10),
          for (int i = 0; i < summary.points.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 18,
                    height: 18,
                    margin: const EdgeInsets.only(top: 1),
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: AppColors.pinkSoft,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${i + 1}',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: AppColors.pinkDark,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SelectableText(
                      summary.points[i],
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.65,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
        ],
        if (summary.chapters.isNotEmpty) ...<Widget>[
          const Text(
            '章节时间线',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          for (final AiSummaryChapter chapter in summary.chapters)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSoft,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      chapter.time,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      chapter.title,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.5,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
        ],
        if (summary.keywords.isNotEmpty) ...<Widget>[
          const Text(
            '关键词',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final String keyword in summary.keywords)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSoft,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.borderSoft),
                  ),
                  child: Text(
                    keyword,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.muted,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        const Text(
          '由 AI 根据当前 B 站字幕生成，内容可能有误，请以原视频为准。',
          style: TextStyle(
            fontSize: 10,
            height: 1.5,
            color: AppColors.tertiary,
          ),
        ),
      ],
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.42,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 34,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(icon, size: 15, color: AppColors.muted),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeTab extends StatelessWidget {
  const _ModeTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? AppColors.pinkDark : AppColors.tertiary,
          ),
        ),
      ),
    );
  }
}

class _VideoCover extends StatelessWidget {
  const _VideoCover({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 116,
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              const ColoredBox(color: Color(0xFFE7ECF0)),
              if (url.isNotEmpty)
                CachedImage(
                  url,
                  fit: BoxFit.cover,
                  cacheWidth: 348,
                  errorBuilder:
                      (BuildContext context, Object error, StackTrace? stack) =>
                          const Icon(
                            Icons.ondemand_video_rounded,
                            size: 24,
                            color: AppColors.tertiary,
                          ),
                )
              else
                const Icon(
                  Icons.ondemand_video_rounded,
                  size: 24,
                  color: AppColors.tertiary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

