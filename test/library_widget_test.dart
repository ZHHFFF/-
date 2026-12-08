import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:podcast/catalog.dart';
import 'package:podcast/charts.dart';
import 'package:podcast/main.dart';
import 'package:podcast/playback.dart';
import 'package:podcast/user_library.dart';

import 'discovery_test.dart' show chartFixture, now;
import 'history_test.dart' show TestPreferences;
import 'widget_test.dart'
    show FakePlayback, FixtureCatalog, FixtureTranscriptLibrary;

class _RestorablePlayback extends FakePlayback {
  _RestorablePlayback(this.history) {
    episode = history.last;
    if (episode case final item?) position = history.positionFor(item);
  }

  final PlaybackHistory history;

  @override
  List<ResumePoint> get resumable => history.resumable;

  @override
  Future<void> select(Episode item) async {
    history.select(item);
    position = history.positionFor(item);
    await super.select(item);
    await history.write();
  }

  @override
  Future<void> seek(Duration next) async {
    await super.seek(next);
    if (episode case final item?) history.remember(item, next);
    await history.write();
  }
}

class _ChartCatalog extends FixtureCatalog {
  final lookups = <(int, DirectoryStore)>[];
  @override
  Future<ShowLink> lookupPodcast(int id, DirectoryStore region) async {
    lookups.add((id, region));
    return ShowLink('Fixture', 'Fixture artist', feed, appleId: id);
  }
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(420, 920);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _touch(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'follow and favorite survive restart alongside the actual saved resume position',
    (tester) async {
      _phone(tester);
      final prefs = TestPreferences();
      final catalog = FixtureCatalog();
      final library = UserLibrary(prefs);
      final playback = _RestorablePlayback(PlaybackHistory(prefs));
      Future<void> render(UserLibrary book, FakePlayback player) async {
        await tester.pumpWidget(
          PodcastApp(
            catalog: catalog,
            playback: player,
            transcripts: FixtureTranscriptLibrary(catalog),
            library: book,
          ),
        );
        await tester.pumpAndSettle();
      }

      await render(library, playback);
      await _touch(tester, find.text('浏览单集'));
      await _touch(tester, find.text('关注节目'));
      expect(find.text('取消关注节目'), findsOneWidget);
      await _touch(tester, find.byTooltip('收藏单集 Original English episode'));
      expect(find.byTooltip('取消收藏单集 Original English episode'), findsOneWidget);
      await _touch(tester, find.text('Original English episode'));
      expect(find.byTooltip('取消收藏单集'), findsOneWidget);
      await playback.seek(const Duration(seconds: 43));
      await tester.pumpAndSettle();
      await library.pendingWrites;
      await tester.pumpWidget(const SizedBox.shrink());

      final nextLibrary = UserLibrary(prefs);
      await nextLibrary.restore();
      final nextHistory = PlaybackHistory(prefs);
      await nextHistory.read();
      final resumed = _RestorablePlayback(nextHistory);
      await render(nextLibrary, resumed);
      await _touch(tester, find.text('我的').first);
      expect(find.text('继续收听'), findsOneWidget);
      expect(find.textContaining('已听 0:43'), findsOneWidget);
      expect(find.byTooltip('取消收藏单集 Original English episode'), findsOneWidget);
      expect(find.byTooltip('取消关注 测试节目 / Fixture Show'), findsOneWidget);

      await _touch(tester, find.textContaining('已听 0:43'));
      expect(resumed.position, const Duration(seconds: 43));
      expect(resumed.playing, isTrue);
      await _touch(tester, find.byTooltip('收起播放器'));
      await _touch(tester, find.byTooltip('取消收藏单集 Original English episode'));
      expect(nextLibrary.favorites, isEmpty);
      await _touch(tester, find.byTooltip('取消关注 测试节目 / Fixture Show'));
      expect(nextLibrary.follows, isEmpty);
    },
  );

  testWidgets(
    'category browse adds and cancels an interest and visibly reorders all recommendations',
    (tester) async {
      _phone(tester);
      final catalog = FixtureCatalog();
      final library = UserLibrary();
      await tester.pumpWidget(
        PodcastApp(
          catalog: catalog,
          playback: FakePlayback(),
          library: library,
          transcripts: FixtureTranscriptLibrary(catalog),
        ),
      );
      await tester.pumpAndSettle();

      Iterable<String> order() => find
          .byWidgetPredicate((widget) {
            final key = widget.key;
            return key is ValueKey<String> &&
                key.value.startsWith('recommend/');
          })
          .evaluate()
          .map((element) => (element.widget.key! as ValueKey<String>).value);
      final baseline = order().toList();
      expect(baseline, hasLength(5));

      await _touch(tester, find.text('科技'));
      expect(order(), hasLength(1));
      await _touch(tester, find.text('添加「科技」兴趣'));
      expect(find.textContaining('你选择了「科技」兴趣'), findsOneWidget);
      await _touch(tester, find.text('全部分类'));
      expect(
        order().first,
        'recommend/https://feeds.megaphone.fm/FSI1483080183',
      );

      await _touch(tester, find.text('科技'));
      await _touch(tester, find.text('取消「科技」兴趣'));
      await _touch(tester, find.text('全部分类'));
      expect(order(), baseline);
    },
  );

  testWidgets(
    'the visible Apple rankings change region and open a regional RSS lookup',
    (tester) async {
      _phone(tester);
      final catalog = _ChartCatalog();
      final chart = ChartRepository(
        now: () => now,
        fetch: (region) async => chartFixture(region.country.toLowerCase()),
      );
      await tester.pumpWidget(
        PodcastApp(catalog: catalog, playback: FakePlayback(), charts: chart),
      );
      await tester.pumpAndSettle();
      await _touch(tester, find.text('地区榜单'));
      expect(find.text('Apple iTunes Store · 中国大陆区'), findsOneWidget);
      expect(find.text('合成中国区榜单节目'), findsOneWidget);

      await _touch(tester, find.text('美国区（国际）'));
      expect(find.text('Apple iTunes Store · 美国区'), findsOneWidget);
      expect(find.text('合成中国区榜单节目'), findsNothing);
      await _touch(tester, find.text('Fixture International Podcast'));
      expect(catalog.lookups, [(4502, DirectoryStore.international)]);
      expect(find.text('测试节目 / Fixture Show'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Apple iTunes Store · 美国区'), findsOneWidget);
    },
  );
  testWidgets(
    'a failed region has a curated fallback and leaves the other chart available',
    (tester) async {
      _phone(tester);
      await tester.pumpWidget(
        PodcastApp(
          catalog: _ChartCatalog(),
          playback: FakePlayback(),
          charts: ChartRepository(
            now: () => now,
            fetch: (region) async {
              if (region == DirectoryStore.china) {
                throw const FormatException('fixture failure');
              }
              return chartFixture('us');
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('编辑精选'), findsWidgets);
      await _touch(tester, find.text('地区榜单'));
      expect(find.text('榜单暂不可用，暂无有效缓存。'), findsOneWidget);
      expect(find.text('去看编辑精选'), findsOneWidget);
      expect(find.text('合成中国区榜单节目'), findsNothing);
      await _touch(tester, find.text('美国区（国际）'));
      expect(find.text('Fixture International Podcast'), findsOneWidget);
      await _touch(tester, find.text('为你推荐'));
      expect(find.textContaining('编辑精选'), findsWidgets);
      expect(find.text('Fixture International Podcast'), findsOneWidget);
    },
  );
}
