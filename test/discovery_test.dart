import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:podcast/catalog.dart';
import 'package:podcast/charts.dart';
import 'package:podcast/listening_clock.dart';
import 'package:podcast/recommendations.dart';
import 'package:podcast/topics.dart';
import 'package:podcast/user_library.dart';

import 'history_test.dart' show TestPreferences;

final now = DateTime.utc(2026, 12, 8, 4);
String chartFixture(String region) =>
    File('test/fixtures/chart_$region.json').readAsStringSync();

Episode fixtureEpisode(String id, PodcastTopic topic) => Episode(
  id: id,
  title: 'Synthetic episode',
  show: 'Synthetic podcast',
  audio: Uri.parse('https://example.org/fixtures/audio.mp3'),
  topic: topic,
);

void main() {
  test('Apple category terms and original ordinal ranks survive malformed and duplicate rows', () {
    final cn = parseAppleChart(chartFixture('cn'), DirectoryStore.china, now);
    expect(cn.entries.map((row) => row.rank), [1, 4]);
    expect(cn.entries.first.title, '合成中国区榜单节目');
    expect(cn.entries.first.topic, PodcastTopic.business);
    expect(cn.entries.last.topic, PodcastTopic.technology);
    final us = parseAppleChart(
      chartFixture('us'),
      DirectoryStore.international,
      now,
    );
    expect(us.entries.single.topic, PodcastTopic.news);
    expect(
      () => parseAppleChart(
        chartFixture('cn'),
        DirectoryStore.international,
        now,
      ),
      throwsFormatException,
    );
    expect(
      () => parseAppleChart(
        chartFixture('cn'),
        DirectoryStore.china,
        now.add(const Duration(days: 8)),
      ),
      throwsFormatException,
    );
  });

  test(
    'real chart cache survives restart and bad responses, but expires offline',
    () async {
      final preferences = TestPreferences();
      var time = now;
      Future<String> offline(DirectoryStore _) async =>
          throw const CatalogError('offline');
      final online = ChartRepository(
        readCache: preferences.getString,
        writeCache: preferences.setString,
        now: () => time,
        fetch: (region) async => chartFixture(region.country.toLowerCase()),
      );
      final live = await online.load(DirectoryStore.china);
      expect(live.fromCache, isFalse);
      expect(live.snapshot?.entries.first.appleId, 702);
      expect(
        preferences.storage,
        contains(ChartRepository.cacheKey(DirectoryStore.china)),
      );

      time = now.add(const Duration(hours: 2));
      final warm = await ChartRepository(
        readCache: preferences.getString,
        writeCache: preferences.setString,
        now: () => time,
        fetch: offline,
      ).load(DirectoryStore.china);
      expect(warm.fromCache, isTrue);
      expect(warm.refreshFailed, isFalse);

      time = now.add(const Duration(hours: 5));
      final saved =
          preferences.storage[ChartRepository.cacheKey(DirectoryStore.china)];
      final invalid = ChartRepository(
        readCache: preferences.getString,
        writeCache: preferences.setString,
        now: () => time,
        fetch: (_) async => chartFixture('us'),
      );
      final fallback = await invalid.load(DirectoryStore.china, refresh: true);
      expect(fallback.snapshot?.entries.first.rank, 1);
      expect(fallback.fromCache, isTrue);
      expect(fallback.refreshFailed, isTrue);
      expect(
        preferences.storage[ChartRepository.cacheKey(DirectoryStore.china)],
        saved,
      );

      final unpopulated = await invalid.load(
        DirectoryStore.international,
        refresh: true,
      );
      expect(unpopulated.snapshot?.region, DirectoryStore.international);
      time = now.add(const Duration(days: 8));
      final expired = await ChartRepository(
        readCache: preferences.getString,
        writeCache: preferences.setString,
        now: () => time,
        fetch: offline,
      ).load(DirectoryStore.china);
      expect(expired.snapshot, isNull);
      expect(expired.fromCache, isFalse);
      expect(expired.refreshFailed, isTrue);
      expect(decodeChartCache('{broken', DirectoryStore.china, now), isNull);
    },
  );

  test('rank is deterministic and interest, follows and effective listening each change it', () {
    final library = UserLibrary();
    final baseline = recommendShows(editorialPicks, library);
    expect(
      recommendShows(
        editorialPicks.reversed,
        library,
      ).map((row) => row.pick.key),
      baseline.map((row) => row.pick.key),
    );
    expect(baseline.first.reasons, isEmpty);

    library.toggleInterest(PodcastTopic.technology);
    expect(recommendShows(editorialPicks, library).first.pick.title, 'Syntax');
    expect(recommendShows(editorialPicks, library).first.reasons, [
      '你选择了「科技」兴趣',
    ]);
    expect(
      recommendShows(
        editorialPicks,
        library,
        filter: PodcastTopic.arts,
      ).single.pick.title,
      '故事FM',
    );
    library.toggleInterest(PodcastTopic.technology);

    final follow = FollowedShow(
      title: 'Followed fake social show',
      author: 'Fake',
      feed: Uri.parse('https://example.org/society.xml'),
      topic: PodcastTopic.society,
    );
    library.toggleFollow(follow);
    expect(
      recommendShows(editorialPicks, library).first.pick.title,
      'Round Table China',
    );
    expect(
      recommendShows(editorialPicks, library).first.reasons.single,
      '你关注了同分类节目',
    );
    library.toggleFollow(follow);

    library.recordEffective(fixtureEpisode('news episode', PodcastTopic.news));
    final listened = recommendShows(editorialPicks, library).first;
    expect(listened.pick.title, 'Podnews Daily');
    expect(listened.reasons.single, '你在本机有效收听过同分类单集');
    library.setUseListening(false);
    expect(
      recommendShows(editorialPicks, library).first.pick.key,
      baseline.first.pick.key,
    );
    library.dispose();
  });

  test('the three library controls and opt-out are preserved across restart and cancel', () async {
    final preferences = TestPreferences();
    final library = UserLibrary(preferences);
    final follow = FollowedShow(
      title: 'Synthetic title',
      author: '',
      feed: Uri.parse('https://example.org'),
      topic: PodcastTopic.technology,
    );
    final item = fixtureEpisode('stable-id', PodcastTopic.technology);
    library
      ..toggleFollow(follow)
      ..toggleFavorite(item)
      ..toggleInterest(PodcastTopic.technology)
      ..recordEffective(item)
      ..recordEffective(item)
      ..setUseListening(false);
    await library.pendingWrites;
    final restored = UserLibrary(preferences);
    await restored.restore();
    expect(
      restored.followsFeed(Uri.parse('https://EXAMPLE.org:443/#show')),
      isTrue,
    );
    expect(restored.isFavorite(item.id), isTrue);
    expect(restored.interests, {PodcastTopic.technology});
    expect(restored.useListening, isFalse);
    expect(restored.listenCount(PodcastTopic.technology), 0);

    restored
      ..setUseListening(true)
      ..toggleFavorite(item)
      ..toggleFollow(follow)
      ..toggleInterest(PodcastTopic.technology);
    expect(restored.listenCount(PodcastTopic.technology), 1);
    restored.clearListening();
    await restored.pendingWrites;
    final cleared = UserLibrary(preferences);
    await cleared.restore();
    expect(cleared.follows, isEmpty);
    expect(cleared.favorites, isEmpty);
    expect(cleared.interests, isEmpty);
    expect(cleared.listenCount(PodcastTopic.technology), 0);
    library.dispose();
    restored.dispose();
    cleared.dispose();
  });

  test('effective listening ignores jumps and counts actual wall time at two times speed', () {
    final meter = ListeningClock();
    bool tick(int seconds, int media) => meter.observe(
      episodeId: 'fixture',
      wall: Duration(seconds: seconds),
      position: Duration(seconds: media),
      speed: 2,
    );
    expect(tick(0, 0), isFalse);
    expect(tick(1, 1000), isFalse);
    meter.interrupt();
    expect(tick(90, 300), isFalse);
    for (var i = 1; i < 30; i++) {
      expect(tick(90 + i, 300 + 2 * i), isFalse);
    }
    expect(tick(120, 360), isTrue);
    expect(tick(121, 362), isFalse);
    expect(
      meter.observe(
        episodeId: 'different',
        wall: const Duration(seconds: 122),
        position: const Duration(hours: 3),
        speed: 2,
      ),
      isFalse,
    );
  });
}
