import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:podcast/catalog.dart';
import 'package:podcast/main.dart';
import 'package:podcast/transcript.dart';
import 'package:podcast/transcript_library.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import 'widget_test.dart' show FakePlayback, FixtureCatalog;

final manyCues = parseTranscript(
  Uint8List.fromList(
    utf8.encode(
      [
        'WEBVTT',
        for (var second = 1; second <= 35; second++)
          '00:${second.toString().padLeft(2, '0')}.000 --> '
              '00:${second.toString().padLeft(2, '0')}.900\nPublisher cue $second',
      ].join('\n\n'),
    ),
  ),
  TranscriptFormat.vtt,
);

class MemoryTranscriptLibrary extends TranscriptLibrary {
  MemoryTranscriptLibrary(Catalog catalog, this.onPublisher, {this.onPick})
    : super(catalog: catalog);
  final Future<TranscriptTimeline?> Function(Episode, SearchCancellation)
  onPublisher;
  final Future<PickedTranscript?> Function()? onPick;
  final saved = <String, ManualTranscript>{};

  @override
  Future<ManualTranscript?> read(String episodeId) async => saved[episodeId];

  @override
  Future<void> write(String episodeId, ManualTranscript entry) async {
    saved[episodeId] = entry;
  }

  @override
  Future<PickedTranscript?> pick() async {
    final pick = onPick;
    return pick == null ? null : await pick();
  }

  @override
  Future<TranscriptTimeline?> publisher(
    Episode episode,
    SearchCancellation cancellation,
  ) => onPublisher(episode, cancellation);
}

Future<void> enterPlayer(
  WidgetTester tester,
  FakePlayback playback,
  FixtureCatalog catalog,
  TranscriptLibrary library,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(420, 910);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    PodcastApp(catalog: catalog, playback: playback, transcripts: library),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('浏览单集'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Original English episode'));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('查看逐字稿'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'player highlights playback, cue seeks, manual scrolling pauses follow',
    (tester) async {
      final playback = FakePlayback();
      final catalog = FixtureCatalog();
      final library = MemoryTranscriptLibrary(
        catalog,
        (_, _) async => manyCues,
      );
      await enterPlayer(tester, playback, catalog, library);
      final cue = find.byKey(const ValueKey('transcript-cue-2'));
      await tester.ensureVisible(cue);
      await tester.tap(cue);
      await tester.pumpAndSettle();
      expect(playback.position, const Duration(seconds: 3));
      expect(tester.widget<Semantics>(cue).properties.selected, isTrue);
      await tester.drag(
        find.byType(ScrollablePositionedList),
        const Offset(0, -140),
      );
      await tester.pumpAndSettle();
      expect(find.text('回到当前句'), findsOneWidget);
      await playback.seek(const Duration(seconds: 30));
      await playback.setSpeed(1.75);
      await tester.pumpAndSettle();
      expect(find.text('回到当前句'), findsOneWidget);
      expect(find.text('Publisher cue 30').hitTestable(), findsNothing);
      await tester.tap(find.text('回到当前句'));
      await tester.pumpAndSettle();
      final later = find.byKey(const ValueKey('transcript-cue-29'));
      expect(tester.widget<Semantics>(later).properties.selected, isTrue);
      expect(find.text('回到当前句'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'local override and switching publisher preserve the stored payload',
    (tester) async {
      final playback = FakePlayback();
      final catalog = FixtureCatalog();
      final chosen = PickedTranscript(
        'sample.srt',
        Uint8List.fromList(
          utf8.encode('1\n00:00:01,500 --> 00:00:04,000\n本地原文'),
        ),
      );
      final library = MemoryTranscriptLibrary(
        catalog,
        (_, _) async => manyCues,
        onPick: () async => chosen,
      );
      await enterPlayer(tester, playback, catalog, library);
      final import = find.text('导入 SRT / VTT');
      await tester.ensureVisible(import);
      await tester.tap(import);
      await tester.pumpAndSettle();
      expect(find.text('本地字幕'), findsOneWidget);
      expect(find.text('本地原文'), findsOneWidget);
      expect(library.saved[playback.episode!.id]?.selected, isTrue);
      final publisher = find.text('切回发布者字幕');
      await tester.ensureVisible(publisher);
      await tester.tap(publisher);
      await tester.pumpAndSettle();
      expect(find.text('发布者字幕'), findsOneWidget);
      expect(library.saved[playback.episode!.id]?.selected, isFalse);
      expect(library.saved[playback.episode!.id]?.bytes, chosen.bytes);
      final local = find.text('使用本地字幕');
      await tester.ensureVisible(local);
      await tester.tap(local);
      await tester.pumpAndSettle();
      expect(find.text('本地原文'), findsOneWidget);
    },
  );

  testWidgets('fetch errors retry and a valid episode can have no transcript', (
    tester,
  ) async {
    final playback = FakePlayback();
    final catalog = FixtureCatalog();
    var attempts = 0;
    final library = MemoryTranscriptLibrary(catalog, (_, _) async {
      if (++attempts == 1) throw const CatalogError('offline');
      return null;
    });
    await enterPlayer(tester, playback, catalog, library);
    expect(find.textContaining('字幕加载失败'), findsOneWidget);
    final retry = find.text('重试字幕');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.text('暂无逐字稿'), findsOneWidget);
  });

  testWidgets(
    'switching the current episode suppresses an obsolete publisher response',
    (tester) async {
      final playback = FakePlayback();
      final catalog = FixtureCatalog();
      final late = Completer<TranscriptTimeline?>();
      SearchCancellation? request;
      final library = MemoryTranscriptLibrary(catalog, (
        item,
        cancellation,
      ) async {
        if (item.title == 'Original English episode') {
          request = cancellation;
          return late.future;
        }
        return null;
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(420, 910);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        PodcastApp(catalog: catalog, playback: playback, transcripts: library),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('浏览单集'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Original English episode'));
      await tester.pump(const Duration(milliseconds: 400));
      final other = (await catalog.load(catalog.feed.toString())).episodes.last;
      await playback.select(other);
      await tester.pump();
      await tester.pump();
      expect(request?.cancelled, isTrue);
      late.complete(manyCues);
      await tester.pumpAndSettle();
      expect(find.text('暂无逐字稿'), findsOneWidget);
      expect(find.text('发布者字幕'), findsNothing);
    },
  );
}
