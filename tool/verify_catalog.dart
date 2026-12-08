import 'dart:io';

import 'package:podcast/catalog.dart';

Future<void> main(List<String> arguments) async {
  final catalog = Catalog(timeout: const Duration(seconds: 25));
  final matches = await catalog.requestDirectory(
    'round table',
    DirectoryStore.china,
    null,
  );
  final roundTable = matches.singleWhere((link) => link.appleId == 793040690);
  final officialFeed = Uri.parse(
    'https://aezfm.meldingcloud.com/rss/program/11',
  );
  if (roundTable.feed != officialFeed) {
    throw StateError('Round Table China RSS changed: ${roundTable.feed}');
  }
  final other = (await catalog.requestDirectory(
    '故事FM',
    DirectoryStore.china,
    null,
  )).singleWhere((link) => link.appleId == 1256399960);
  stdout.writeln(
    'CN search: ${roundTable.title} | ${roundTable.appleId} | ${roundTable.feed}',
  );
  stdout.writeln(
    'CN search: ${other.title} | ${other.appleId} | ${other.feed}',
  );
  final international = (await catalog.requestDirectory(
    'Acquired',
    DirectoryStore.international,
    null,
  )).singleWhere((link) => link.appleId == 1050462261);
  stdout.writeln(
    'US search: ${international.title} | ${international.appleId} | ${international.feed}',
  );
  final merged = await catalog.search('round table');
  if (merged.links.where((link) => link.appleId == 793040690).length != 1 ||
      merged.unavailable.isNotEmpty) {
    throw StateError(
      'Combined directory did not return both regions and one Round Table result.',
    );
  }
  stdout.writeln('CN + US merged: ${merged.links.length} unique results');
  final bySearch = await catalog.load(roundTable.feed.toString());
  final imported = await catalog.load(officialFeed.toString());
  if (bySearch.title != imported.title || imported.episodes.isEmpty) {
    throw StateError('Public RSS did not return the expected show.');
  }
  final episode = imported.episodes.first;
  final media = await catalog.resolveAudio(episode.audio);
  stdout.writeln(
    'Direct RSS: ${imported.title} | ${imported.episodes.length} episodes',
  );
  stdout.writeln(
    'Episode: ${episode.title}\nEnclosure: ${episode.audio}\nResolved: $media',
  );
  if (arguments.isEmpty) return;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final request = await client.getUrl(media);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-131071');
    final response = await request.close().timeout(const Duration(seconds: 12));
    if (response.statusCode != 206) {
      throw StateError(
        'Expected byte-range HTTP 206, got ${response.statusCode}',
      );
    }
    final file = File(arguments.single);
    final sink = file.openWrite();
    var size = 0;
    try {
      await for (final bytes in response.timeout(const Duration(seconds: 12))) {
        size += bytes.length;
        if (size > 131072) throw StateError('Unexpected byte-range size');
        sink.add(bytes);
      }
    } finally {
      await sink.close();
    }
    stdout.writeln(
      'Audio bytes: $size | HTTP ${response.statusCode} | ${response.headers.value(HttpHeaders.contentRangeHeader)}',
    );
  } finally {
    client.close(force: true);
  }
}
