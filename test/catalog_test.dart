import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:podcast/catalog.dart';

void main() {
  test('reads namespaced RSS and preserves original languages', () {
    final show = parseRss(
      File('test/fixtures/show.xml').readAsStringSync(),
      Uri.parse('https://example.org/rss'),
    );
    expect(show.title, '测试节目 / Fixture Show');
    expect(show.author, 'Fixture Studio');
    expect(show.description, 'English and 中文。');
    expect(show.episodes.map((item) => item.title), [
      'Original English episode',
      '日本語タイトル',
    ]);
    expect(
      show.episodes.first.audio.toString(),
      'https://example.org/audio/test.mp3',
    );
    expect(show.episodes.first.duration, const Duration(seconds: 83));
    expect(show.episodes.last.art.toString(), 'https://example.org/cover.jpg');
  });

  test('validates HTTPS syntax and rejects invalid documents', () {
    for (final source in [
      'http://example.org/feed',
      'https://127.0.0.1/a',
      'https://[::1]/a',
      'https://service.local/a',
      'https://@example.org/a',
      'https://user@example.org/a',
      'https://example.org:888/a',
      'file:///etc/hosts',
    ]) {
      expect(httpsUrl(source), isNull, reason: source);
    }
    expect(
      httpsUrl('https://example.org/rss#feed').toString(),
      'https://example.org/rss',
    );
    expect(
      () => parseRss('<!DOCTYPE rss><rss/>', Uri.parse('https://example.org')),
      throwsA(isA<CatalogError>()),
    );
    expect(
      () => parseRss('<html/>', Uri.parse('https://example.org')),
      throwsA(isA<CatalogError>()),
    );
  });

  test(
    'filters Apple results without usable feeds and deduplicates by RSS',
    () {
      const mock = '''
    {"results":[
      {"kind":"podcast","trackId":42,"trackName":"测试节目","artistName":"作者","feedUrl":"https://example.org/rss"},
      {"kind":"podcast","trackName":"Duplicate","feedUrl":"https://example.org/rss"},
      {"kind":"podcast","trackName":"Unsafe","feedUrl":"http://example.org/rss"},
      {"kind":"song","trackName":"Wrong type","feedUrl":"https://example.org/other"}
    ]}
    ''';
      final results = parseSearch(mock);
      expect(results.single.appleId, 42);
      expect(results.single.title, '测试节目');
    },
  );

  test('saved items keep the episode id and reject malformed data', () {
    final episode = Episode(
      id: 'stable',
      title: 'Episode',
      show: 'Show',
      audio: Uri.parse('https://example.org/test.mp3'),
      duration: const Duration(minutes: 1),
    );
    final saved = Episode.fromJson(episode.toJson())!;
    expect(saved.id, episode.id);
    expect(saved.duration, episode.duration);
    expect(
      Episode.fromJson({...episode.toJson(), 'audio': 'file:///private'}),
      isNull,
    );
    expect(Episode.fromJson({'audio': 7}), isNull);
  });
  test(
    'keeps mainland ordering and deduplicates by ID and canonical RSS',
    () async {
      final china = [
        ShowLink(
          'CN original',
          '',
          Uri.parse('https://feed.example.org'),
          appleId: 5,
        ),
        ShowLink(
          'CN second',
          '',
          Uri.parse('https://two.example.org/rss'),
          appleId: 6,
        ),
      ];
      final usa = [
        ShowLink(
          'Duplicate ID',
          '',
          Uri.parse('https://mirror.example.org/rss'),
          appleId: 5,
        ),
        ShowLink(
          'Duplicate RSS',
          '',
          Uri.parse('https://FEED.example.org:443/#chapter'),
          appleId: 9,
        ),
        ShowLink(
          'US only',
          '',
          Uri.parse('https://international.example.org/rss'),
          appleId: 88,
        ),
      ];
      final waitChina = Completer<List<ShowLink>>();
      final catalog = DirectoryFixture(
        (store) async =>
            store == DirectoryStore.china ? await waitChina.future : usa,
      );
      final pending = catalog.search('anything');
      waitChina.complete(china);
      final result = await pending;
      expect(result.links.map((item) => item.title), [
        'CN original',
        'CN second',
        'US only',
      ]);
      expect(result.unavailable, isEmpty);
    },
  );

  test('reports a failed region without hiding the surviving region', () async {
    final catalog = DirectoryFixture((store) async {
      if (store == DirectoryStore.china) throw const CatalogError('timeout');
      return [ShowLink('US result', '', Uri.parse('https://example.org/rss'))];
    });
    final result = await catalog.search('anything');
    expect(result.unavailable, [DirectoryStore.china]);
    expect(result.links.single.title, 'US result');

    final failed = DirectoryFixture(
      (_) async => throw const CatalogError('timeout'),
    );
    await expectLater(failed.search('anything'), throwsA(isA<CatalogError>()));
  });

  test('cancels an old query without losing the next search', () async {
    final unfinished = Completer<List<ShowLink>>();
    var calls = 0;
    final catalog = DirectoryFixture((_) async {
      if (++calls <= 2) return unfinished.future;
      return [
        ShowLink('latest result', '', Uri.parse('https://example.org/rss')),
      ];
    });
    final cancellation = SearchCancellation();
    final old = catalog.search('old', cancellation: cancellation);
    final check = expectLater(old, throwsA(isA<SearchCancelled>()));
    cancellation.cancel();
    final current = await catalog.search('new');
    await check;
    expect(current.links.single.title, 'latest result');
    unfinished.complete([]);
  });
}

class DirectoryFixture extends Catalog {
  DirectoryFixture(this.loadDirectory) : super(searchInterval: Duration.zero);
  final Future<List<ShowLink>> Function(DirectoryStore store) loadDirectory;

  @override
  Future<List<ShowLink>> requestDirectory(
    String text,
    DirectoryStore store,
    SearchCancellation? cancellation,
  ) => loadDirectory(store);
}
