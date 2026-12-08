import 'dart:async';

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import 'catalog.dart';
import 'playback.dart';
import 'transcript.dart';
import 'transcript_library.dart';

class TranscriptPanel extends StatefulWidget {
  const TranscriptPanel({
    super.key,
    required this.episode,
    required this.playback,
    required this.library,
  });

  final Episode episode;
  final Playback playback;
  final TranscriptLibrary library;

  @override
  State<TranscriptPanel> createState() => _TranscriptPanelState();
}

class _TranscriptPanelState extends State<TranscriptPanel>
    with AutomaticKeepAliveClientMixin {
  final _scroll = ItemScrollController();
  final _visible = ItemPositionsListener.create();
  SearchCancellation? _request;
  TranscriptTimeline? _timeline;
  ManualTranscript? _manual;
  int? _active;
  bool _following = true;
  bool _loading = true;
  bool _editing = false;
  bool _local = false;
  String? _error;
  String? _actionError;
  int _sourceRevision = 0;
  bool _queuedFollow = false;
  bool _forceFollow = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.playback.addListener(_onPosition);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant TranscriptPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playback != widget.playback) {
      oldWidget.playback.removeListener(_onPosition);
      widget.playback.addListener(_onPosition);
      _onPosition();
    }
  }

  @override
  void dispose() {
    _request?.cancel();
    widget.playback.removeListener(_onPosition);
    super.dispose();
  }

  Future<void> _load() async {
    _request?.cancel();
    final token = _request = SearchCancellation();
    setState(() {
      _loading = true;
      _error = null;
      _actionError = null;
    });
    ManualTranscript? manual;
    String? localError;
    try {
      manual = await widget.library.read(widget.episode.id);
    } on Exception {
      localError = '无法读取已保存的本地字幕。可以重新导入。';
    }
    if (!_isCurrent(token)) return;

    try {
      if (manual?.selected == true) {
        try {
          final timeline = parseTranscript(manual!.bytes, manual.format);
          _show(timeline, manual, local: true);
          return;
        } on FormatException {
          localError = '已保存的本地字幕格式无效。可以重新导入。';
        }
      }
      final publisher = await widget.library.publisher(widget.episode, token);
      if (!_isCurrent(token)) return;
      _show(publisher, manual, local: false, actionError: localError);
    } on SearchCancelled {
      return;
    } on Exception {
      if (!_isCurrent(token)) return;
      _show(
        null,
        manual,
        local: false,
        actionError: localError,
        error: '字幕加载失败。请检查网络或重试。',
      );
    } finally {
      if (_request == token) {
        _request = null;
        token.cancel();
      }
    }
  }

  bool _isCurrent(SearchCancellation token) =>
      mounted && _request == token && !token.cancelled;

  void _show(
    TranscriptTimeline? timeline,
    ManualTranscript? manual, {
    required bool local,
    String? error,
    String? actionError,
  }) {
    setState(() {
      _timeline = timeline;
      _manual = manual;
      _local = local;
      _loading = false;
      _following = true;
      _error = error;
      _actionError = actionError;
      _active = timeline?.activeAt(widget.playback.position);
      _sourceRevision++;
    });
  }

  Future<void> _import() async {
    setState(() {
      _editing = true;
      _actionError = null;
    });
    try {
      final file = await widget.library.pick();
      if (!mounted || file == null) return;
      final format = TranscriptFormat.fromPath(file.name);
      if (format == null) throw const FormatException('请选择 .srt 或 .vtt 字幕文件。');
      final timeline = parseTranscript(file.bytes, format);
      final entry = ManualTranscript(format, file.bytes);
      await widget.library.write(widget.episode.id, entry);
      if (!mounted) return;
      _request?.cancel();
      _show(timeline, entry, local: true);
    } on FormatException catch (error) {
      if (mounted) setState(() => _actionError = error.message);
    } on PlatformException catch (error) {
      if (mounted) setState(() => _actionError = error.message ?? '无法读取所选字幕。');
    } on Exception {
      if (mounted) setState(() => _actionError = '无法保存所选字幕。');
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  Future<void> _switchSource() async {
    final manual = _manual;
    if (manual == null) return;
    final entry = manual.select(!_local);
    setState(() {
      _editing = true;
      _actionError = null;
    });
    try {
      if (entry.selected) parseTranscript(entry.bytes, entry.format);
      await widget.library.write(widget.episode.id, entry);
      if (mounted) await _load();
    } on FormatException catch (error) {
      if (mounted) setState(() => _actionError = error.message);
    } on Exception {
      if (mounted) setState(() => _actionError = '无法更改字幕来源。');
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  void _onPosition() {
    final index = _timeline?.activeAt(widget.playback.position);
    if (index == _active) return;
    setState(() => _active = index);
    if (_following) _queueFollow();
  }

  void _queueFollow({bool force = false}) {
    _forceFollow |= force;
    if (_queuedFollow) return;
    _queuedFollow = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queuedFollow = false;
      final force = _forceFollow;
      _forceFollow = false;
      final index = _active;
      if (!mounted || !_following || index == null || !_scroll.isAttached) {
        return;
      }
      final visible = _visible.itemPositions.value.any(
        (item) =>
            item.index == index &&
            item.itemLeadingEdge >= 0 &&
            item.itemTrailingEdge <= 1,
      );
      if (force || !visible) _scroll.jumpTo(index: index, alignment: 0.16);
    });
  }

  bool _observeUserScroll(ScrollNotification notice) {
    if (_following &&
        (notice is ScrollStartNotification && notice.dragDetails != null ||
            notice is UserScrollNotification &&
                notice.direction != ScrollDirection.idle)) {
      setState(() => _following = false);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = MiuixTheme.of(context).colors;
    final timeline = _timeline;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: const MiuixText(
                  '逐字稿',
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (timeline != null && !_following)
              MiuixButton(
                minWidth: 0,
                minHeight: 44,
                onPressed: () {
                  setState(() => _following = true);
                  _queueFollow(force: true);
                },
                child: const Text('回到当前句'),
              ),
          ],
        ),
        const SizedBox(height: 5),
        if (_loading)
          Semantics(
            label: '正在加载字幕',
            child: const MiuixLinearProgressIndicator(),
          )
        else if (_error case final error?)
          Text(error, style: TextStyle(color: colors.error))
        else if (timeline == null)
          Text('暂无逐字稿', style: TextStyle(color: colors.onSurfaceVariantSummary))
        else ...[
          Text(
            _local ? '本地字幕' : '发布者字幕',
            style: TextStyle(color: colors.onSurfaceVariantSummary),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: (MediaQuery.sizeOf(context).height * 0.32).clamp(
              168.0,
              310.0,
            ),
            child: ClipPath(
              clipper: const ShapeBorderClipper(
                shape: MiuixSquircleBorder(cornerRadius: 15),
              ),
              child: ColoredBox(
                color: colors.surfaceContainerHigh,
                child: NotificationListener<ScrollNotification>(
                  onNotification: _observeUserScroll,
                  child: ScrollablePositionedList.builder(
                    key: ValueKey(_sourceRevision),
                    itemCount: timeline.cues.length,
                    itemScrollController: _scroll,
                    itemPositionsListener: _visible,
                    initialScrollIndex: _active ?? 0,
                    initialAlignment: 0.16,
                    itemBuilder: (context, index) {
                      final cue = timeline.cues[index];
                      final selected = _active == index;
                      return Semantics(
                        key: ValueKey('transcript-cue-$index'),
                        selected: selected,
                        child: Material(
                          color: selected
                              ? colors.primaryVariant
                              : Colors.transparent,
                          child: InkWell(
                            onTap:
                                widget.playback.loading ||
                                    widget.playback.error != null
                                ? null
                                : () => unawaited(
                                    widget.playback.seek(cue.start),
                                  ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    formatPlaybackTime(cue.start),
                                    style: TextStyle(
                                      color: colors.onSurfaceVariantSummary,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      cue.text,
                                      style: TextStyle(
                                        color: selected
                                            ? colors.onPrimaryVariant
                                            : colors.onSurface,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.normal,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ],
        if (_actionError case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(error, style: TextStyle(color: colors.error)),
          ),
        Wrap(
          spacing: 10,
          children: [
            MiuixButton(
              minWidth: 0,
              minHeight: 44,
              onPressed: _editing ? null : _import,
              child: const Text('导入 SRT / VTT'),
            ),
            if (_manual != null && !_loading)
              MiuixButton(
                minWidth: 0,
                minHeight: 44,
                onPressed: _editing ? null : _switchSource,
                child: Text(_local ? '切回发布者字幕' : '使用本地字幕'),
              ),
            if (_error != null)
              MiuixButton(
                minWidth: 0,
                minHeight: 44,
                onPressed: _editing ? null : _load,
                child: const Text('重试字幕'),
              ),
          ],
        ),
      ],
    );
  }
}
