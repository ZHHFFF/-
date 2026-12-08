import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:podcast/catalog.dart';
import 'package:podcast/main.dart';
import 'package:podcast/playback.dart';
import 'package:podcast/transcript_library.dart';

class FixtureCatalog extends Catalog {
  final feed = Uri.parse('https://example.org/rss');
  final queries = <String>[];
  final imports = <String>[];

  @override
  Future<SearchResult> search(
    String text, {
    SearchCancellation? cancellation,
  }) async {
    queries.add(text);
    return SearchResult([
      ShowLink('Fixture Search Result', 'Fixture Studio', feed),
    ]);
  }

  @override
  Future<Podcast> load(String text) async {
    imports.add(text);
    final fixture = File('test/fixtures/show.xml').readAsStringSync();
    final show = parseRss(fixture, feed);
    return Podcast(
      title: show.title,
      author: show.author,
      description: show.description,
      feed: feed,
      art: null,
      episodes: show.episodes
          .map(
            (item) => Episode(
              id: item.id,
              title: item.title,
              show: item.show,
              audio: item.audio,
              duration: item.duration,
            ),
          )
          .toList(),
    );
  }
}

class FixtureTranscriptLibrary extends TranscriptLibrary {
  FixtureTranscriptLibrary(Catalog catalog) : super(catalog: catalog);

  @override
  Future<ManualTranscript?> read(String episodeId) async => null;
}

class FakePlayback extends Playback {
  @override
  Episode? episode;
  @override
  Duration position = Duration.zero;
  @override
  Duration? get duration => episode?.duration;
  @override
  double speed = 1;
  @override
  bool playing = false;
  @override
  bool loading = false;
  @override
  String? error;

  @override
  Future<void> select(Episode item) async {
    episode = item;
    await play();
  }

  @override
  Future<void> play() async {
    playing = true;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    playing = false;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration next) async {
    position = next;
    notifyListeners();
  }

  @override
  Future<void> setSpeed(double next) async {
    speed = next;
    notifyListeners();
  }

  @override
  Future<void> flush() async {}
}

void main() {
  testWidgets('guest can open their library without an account entry', (
    tester,
  ) async {
    await tester.pumpWidget(
      PodcastApp(catalog: FixtureCatalog(), playback: FakePlayback()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();

    expect(find.text('继续收听'), findsOneWidget);
    expect(find.text('关注的节目'), findsOneWidget);
    expect(find.textContaining(RegExp(r'登录|Apple ID|同步')), findsNothing);
  });

  testWidgets(
    'search result opens RSS, selects an episode and controls playback',
    (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final playback = FakePlayback();
      final catalog = FixtureCatalog();
      await tester.pumpWidget(
        PodcastApp(
          catalog: catalog,
          playback: playback,
          transcripts: FixtureTranscriptLibrary(catalog),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MiuixNavigationBar), findsOneWidget);
      await tester.tap(find.text('搜索'));
      await tester.pumpAndSettle();
      expect(find.text('中国大陆区 + 国际'), findsOneWidget);
      await tester.enterText(find.byType(EditableText).first, '测试');
      await tester.tap(find.byTooltip('搜索节目'));
      await tester.pumpAndSettle();
      expect(catalog.queries, ['测试']);
      await tester.tap(find.text('Fixture Search Result'));
      await tester.pumpAndSettle();
      expect(catalog.imports, ['https://example.org/rss']);
      expect(find.text('单集 · 2'), findsOneWidget);
      await tester.tap(find.text('Original English episode'));
      await tester.pumpAndSettle();
      expect(playback.playing, isTrue);
      expect(find.text('正在播放'), findsOneWidget);
      await tester.tap(find.byTooltip('暂停'));
      await tester.pumpAndSettle();
      expect(playback.playing, isFalse);
      await tester.tap(find.byTooltip('前进 30 秒'));
      await tester.pumpAndSettle();
      expect(playback.position, const Duration(seconds: 30));
      final slider = find.byType(MiuixSlider);
      await tester.ensureVisible(slider);
      await tester.tap(slider);
      await tester.pumpAndSettle();
      expect(playback.position.inSeconds, inInclusiveRange(38, 45));
      await tester.drag(slider, const Offset(-80, 0));
      await tester.pumpAndSettle();
      expect(playback.position.inSeconds, lessThan(38));
      await tester.tap(find.byTooltip('播放倍速'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1.50×'));
      await tester.pumpAndSettle();
      expect(playback.speed, 1.5);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byTooltip('播放'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'direct import validates HTTPS and shows the original episode title',
    (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final playback = FakePlayback();
      final catalog = FixtureCatalog();
      await tester.pumpWidget(
        PodcastApp(
          catalog: catalog,
          playback: playback,
          transcripts: FixtureTranscriptLibrary(catalog),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MiuixNavigationBar), findsOneWidget);
      await tester.tap(find.text('搜索'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(EditableText).last,
        'http://example.org/rss',
      );
      await tester.tap(find.byTooltip('导入节目'));
      await tester.pumpAndSettle();
      expect(catalog.imports, isEmpty);
      expect(find.text('请输入公开的 HTTPS RSS 地址。'), findsOneWidget);
      await tester.enterText(
        find.byType(EditableText).last,
        catalog.feed.toString(),
      );
      await tester.tap(find.byTooltip('导入节目'));
      await tester.pumpAndSettle();
      expect(catalog.imports.single, catalog.feed.toString());
      expect(find.text('日本語タイトル'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(EditableText), findsNWidgets(2));
    },
  );
}
