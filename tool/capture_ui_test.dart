import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:podcast/catalog.dart';
import 'package:podcast/main.dart';

import '../test/transcript_widget_test.dart'
    show MemoryTranscriptLibrary, manyCues;
import '../test/widget_test.dart' show FakePlayback, FixtureCatalog;

class _EvidenceCatalog extends FixtureCatalog {
  @override
  Future<Podcast> load(String text) async {
    final fixture = await super.load(text);
    return Podcast(
      title: 'Round Table China',
      author: 'China Plus',
      description: 'An English-language podcast about everyday life and ideas.',
      feed: fixture.feed,
      art: null,
      episodes: [
        Episode(
          id: 'evidence-episode',
          title: 'How we listen to the city',
          show: 'Round Table China',
          audio: fixture.episodes.first.audio,
          duration: const Duration(minutes: 26),
        ),
        Episode(
          id: 'another-evidence-episode',
          title: 'Conversations on the way home',
          show: 'Round Table China',
          audio: fixture.episodes.last.audio,
          duration: const Duration(minutes: 34),
        ),
      ],
    );
  }
}

void main() {
  final output = Platform.environment['SHIYIN_UI_CAPTURE_DIR'];
  if (output == null) {
    test('UI evidence is opt-in', () {}, skip: 'Set SHIYIN_UI_CAPTURE_DIR');
    return;
  }
  final folder = Directory(output);
  final font =
      Platform.environment['SHIYIN_UI_CAPTURE_FONT'] ??
      '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc';
  final iconFont =
      Platform.environment['SHIYIN_UI_CAPTURE_ICON_FONT'] ??
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  setUpAll(() async {
    await folder.create(recursive: true);
    final bytes = ByteData.sublistView(await File(font).readAsBytes());
    final icons = FontLoader('MaterialIcons')
      ..addFont(File(iconFont).readAsBytes().then(ByteData.sublistView));
    await icons.load();
    for (final family in ['Roboto', 'Ahem', 'sans-serif', 'MiSans']) {
      final loader = FontLoader(family)..addFont(Future.value(bytes));
      await loader.load();
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('render actual player fixtures in ${brightness.name}', (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 915);
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 18);
      tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 18);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final snapshot = GlobalKey();
      final catalog = _EvidenceCatalog();
      final playback = FakePlayback();
      final transcripts = MemoryTranscriptLibrary(
        catalog,
        (_, _) async => manyCues,
      );
      Future<void> capture(String page) async {
        expect(tester.takeException(), isNull);
        await tester.runAsync(() async {
          final boundary =
              snapshot.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 1);
          try {
            final data = (await image.toByteData(
              format: ui.ImageByteFormat.png,
            ))!;
            await File('$output/${brightness.name}-$page.png').writeAsBytes(
              data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            );
          } finally {
            image.dispose();
          }
        });
      }

      await tester.pumpWidget(
        RepaintBoundary(
          key: snapshot,
          child: PodcastApp(
            catalog: catalog,
            playback: playback,
            transcripts: transcripts,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await capture('discover');
      await tester.tap(find.text('浏览单集'));
      await tester.pumpAndSettle();
      await capture('show');
      await tester.tap(find.text('How we listen to the city'));
      await tester.pumpAndSettle();
      await playback.seek(const Duration(milliseconds: 3150));
      await tester.pumpAndSettle();
      await capture('player');
      await tester.tap(find.byTooltip('查看逐字稿'));
      await tester.pumpAndSettle();
      await capture('transcript');
    });
  }
}
