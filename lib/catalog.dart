import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:xml/xml.dart';

import 'topics.dart';
import 'transcript.dart';

class CatalogError implements Exception {
  const CatalogError(this.message);
  final String message;
  @override
  String toString() => message;
}

Uri? httpsUrl(String? text, {Uri? base}) {
  if (text == null || text.trim().isEmpty) return null;
  final raw = text.trim();
  if (RegExp(
    r'^(?:[a-z][a-z0-9+.-]*:)?//[^/?#]*@',
    caseSensitive: false,
  ).hasMatch(raw)) {
    return null;
  }
  final parsed = Uri.tryParse(raw);
  if (parsed == null) return null;
  final uri = base?.resolveUri(parsed) ?? parsed;
  final host = uri.host.toLowerCase();
  if (uri.scheme != 'https' ||
      !uri.hasAuthority ||
      uri.authority.contains('@') ||
      uri.port != 443 ||
      !RegExp(r'^[a-z0-9-]+(?:\.[a-z0-9-]+)+$').hasMatch(host) ||
      InternetAddress.tryParse(host) != null ||
      !RegExp(r'[a-z]').hasMatch(host.split('.').last) ||
      RegExp(r'\.(localhost|local|internal|lan|test|invalid|onion)$')
          .hasMatch(host)) {
    return null;
  }
  return uri.removeFragment();
}

class ShowLink {
  const ShowLink(
    this.title,
    this.author,
    this.feed, {
    this.appleId,
    this.topic,
  });
  final String title;
  final String author;
  final Uri feed;
  final int? appleId;
  final PodcastTopic? topic;
}

enum DirectoryStore {
  china('CN', '中国大陆区'),
  international('US', '国际目录');

  const DirectoryStore(this.country, this.label);
  final String country;
  final String label;
}

class SearchResult {
  const SearchResult(this.links, {this.unavailable = const []});
  final List<ShowLink> links;
  final List<DirectoryStore> unavailable;
}

class SearchCancelled implements Exception {
  const SearchCancelled();
}

class SearchCancellation {
  final _stop = Completer<void>();
  bool get cancelled => _stop.isCompleted;

  void cancel() {
    if (!cancelled) _stop.complete();
  }

  Future<T> _race<T>(Future<T> operation) => Future.any([
    operation,
    _stop.future.then<T>((_) => throw const SearchCancelled()),
  ]);

  void _check() {
    if (cancelled) throw const SearchCancelled();
  }
}

Uri canonicalFeed(Uri feed) {
  final normalized = feed.normalizePath().removeFragment();
  return normalized.path.isEmpty ? normalized.replace(path: '/') : normalized;
}

class Podcast {
  const Podcast({
    required this.title,
    required this.author,
    required this.description,
    required this.feed,
    required this.art,
    required this.episodes,
    this.topic,
  });
  final String title;
  final String author;
  final String description;
  final Uri feed;
  final Uri? art;
  final List<Episode> episodes;
  final PodcastTopic? topic;
}

class Episode {
  const Episode({
    required this.id,
    required this.title,
    required this.show,
    required this.audio,
    this.art,
    this.date,
    this.duration,
    this.transcripts = const [],
    this.transcriptMetadataKnown = true,
    this.topic,
  });
  final String id;
  final String title;
  final String show;
  final Uri audio;
  final Uri? art;
  final String? date;
  final Duration? duration;
  final List<TranscriptSource> transcripts;
  final bool transcriptMetadataKnown;
  final PodcastTopic? topic;

  Uri? get feed {
    try {
      final parts = jsonDecode(id);
      return parts is List && parts.length == 2 && parts.first is String
          ? httpsUrl(parts.first as String)
          : null;
    } on FormatException {
      return null;
    }
  }

  Episode tagged(PodcastTopic? fallback) {
    if (topic != null || fallback == null) return this;
    return Episode(
      id: id,
      title: title,
      show: show,
      audio: audio,
      art: art,
      date: date,
      duration: duration,
      transcripts: transcripts,
      transcriptMetadataKnown: transcriptMetadataKnown,
      topic: fallback,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'show': show,
    'audio': audio.toString(),
    'art': art?.toString(),
    'duration': duration?.inMilliseconds,
    if (date != null) 'date': date,
    if (topic != null) 'topic': topic!.name,
    if (transcriptMetadataKnown)
      'transcripts': [
        for (final source in transcripts)
          {'url': source.uri.toString(), 'type': source.format.name},
      ],
  };

  static Episode? fromJson(Object? json) {
    if (json is! Map<String, dynamic> ||
        json['id'] is! String ||
        json['title'] is! String ||
        json['show'] is! String ||
        json['audio'] is! String) {
      return null;
    }
    final audio = httpsUrl(json['audio'] as String);
    if (audio == null) return null;
    return Episode(
      id: json['id'] as String,
      title: json['title'] as String,
      show: json['show'] as String,
      audio: audio,
      date: json['date'] is String ? json['date'] as String : null,
      topic: PodcastTopic.fromKey(json['topic']),
      transcripts: _savedTranscripts(json['transcripts']),
      transcriptMetadataKnown: json['transcripts'] is List,
      art: httpsUrl(json['art'] is String ? json['art'] as String : null),
      duration: switch (json['duration']) {
        final int milliseconds when milliseconds > 0 => Duration(
          milliseconds: milliseconds,
        ),
        _ => null,
      },
    );
  }
}

List<ShowLink> parseSearch(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! Map<String, dynamic> || decoded['results'] is! List) {
    throw const CatalogError('节目目录返回的格式无法读取。');
  }
  final seen = <Uri>{};
  final links = <ShowLink>[];
  for (final row in decoded['results'] as List) {
    if (row is! Map<String, dynamic> || row['kind'] != 'podcast') continue;
    final title = row['trackName'] ?? row['collectionName'];
    final url = row['feedUrl'];
    if (title is! String || title.trim().isEmpty || url is! String) continue;
    final feed = httpsUrl(url);
    if (feed == null || !seen.add(feed)) continue;
    links.add(
      ShowLink(
        title,
        row['artistName'] is String ? row['artistName'] as String : '',
        feed,
        appleId: row['trackId'] is int ? row['trackId'] as int : null,
        topic: PodcastTopic.fromLabel(
          row['primaryGenreName'] is String
              ? row['primaryGenreName'] as String
              : null,
        ),
      ),
    );
  }
  return links;
}

Podcast parseRss(String text, Uri feed) {
  if (RegExp(r'<!DOCTYPE\b', caseSensitive: false).hasMatch(text)) {
    throw const CatalogError('此 RSS 使用了不支持的文档声明。');
  }
  final document = XmlDocument.parse(text);
  final root = document.rootElement;
  final channel = _child(root, 'channel');
  final title = channel == null ? '' : _value(channel, 'title');
  if (root.name.local != 'rss' || channel == null || title.isEmpty) {
    throw const CatalogError('此地址没有返回可读取的播客 RSS。');
  }
  final art = _art(channel, feed);
  final topic = _rssTopic(channel);
  final episodes = <Episode>[];
  final seen = <String>{};
  for (final item in channel.childElements) {
    if (item.name.local != 'item') continue;
    final name = _value(item, 'title');
    if (name.isEmpty) continue;
    Uri? audio;
    for (final enclosure in item.childElements) {
      if (enclosure.name.local != 'enclosure' ||
          !_audioType(
            enclosure
                .getAttribute('type')
                ?.split(';')
                .first
                .trim()
                .toLowerCase(),
          )) {
        continue;
      }
      audio = httpsUrl(enclosure.getAttribute('url'), base: feed);
      if (audio != null) break;
    }
    if (audio == null) continue;
    final guid = _value(item, 'guid');
    final id = jsonEncode([
      feed.toString(),
      guid.isEmpty ? audio.toString() : guid,
    ]);
    if (!seen.add(id)) continue;
    episodes.add(
      Episode(
        id: id,
        title: name,
        show: title,
        audio: audio,
        art: _art(item, feed) ?? art,
        date: _value(item, 'pubDate'),
        duration: _duration(_value(item, 'duration', _itunes)),
        transcripts: _rssTranscripts(item, feed),
        topic: _rssTopic(item) ?? topic,
      ),
    );
  }
  if (episodes.isEmpty) throw const CatalogError('此节目没有可用的 HTTPS 音频单集。');
  final author = _value(channel, 'author', _itunes);
  return Podcast(
    title: title,
    author: author.isEmpty ? _value(channel, 'author') : author,
    description: _value(channel, 'description')
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim(),
    feed: feed,
    art: art,
    episodes: List.unmodifiable(episodes),
    topic: topic,
  );
}

const _podcastNamespaces = {
  'https://podcastindex.org/namespace/1.0',
  'https://podcastindex.org/namespace/1.0/',
  'https://github.com/Podcastindex-org/podcast-namespace/blob/main/docs/1.0.md',
};

List<TranscriptSource> _rssTranscripts(XmlElement item, Uri feed) {
  final formatGroups = <TranscriptFormat, List<TranscriptSource>>{};
  final seen = <Uri>{};
  for (final tag in item.childElements) {
    if (tag.name.local != 'transcript' ||
        !_podcastNamespaces.contains(tag.namespaceUri)) {
      continue;
    }
    final url = httpsUrl(tag.getAttribute('url'), base: feed);
    if (url == null) continue;
    final type = tag
        .getAttribute('type')
        ?.split(';')
        .first
        .trim()
        .toLowerCase();
    final format = switch (type) {
      'text/vtt' => TranscriptFormat.vtt,
      'application/x-subrip' ||
      'application/srt' ||
      'text/srt' ||
      'text/x-srt' => TranscriptFormat.srt,
      null ||
      '' ||
      'text/plain' ||
      'application/octet-stream' => TranscriptFormat.fromPath(url.path),
      _ => null,
    };
    if (format == null || !seen.add(url)) continue;
    (formatGroups[format] ??= []).add(TranscriptSource(url, format));
  }
  return List.unmodifiable([
    ...?formatGroups[TranscriptFormat.vtt],
    ...?formatGroups[TranscriptFormat.srt],
  ]);
}

List<TranscriptSource> _savedTranscripts(Object? saved) {
  if (saved is! List) return const [];
  final sources = <TranscriptSource>[];
  for (final item in saved) {
    if (item is! Map || item['url'] is! String) continue;
    final uri = httpsUrl(item['url'] as String);
    final format = switch (item['type']) {
      'srt' => TranscriptFormat.srt,
      'vtt' => TranscriptFormat.vtt,
      _ => null,
    };
    if (uri != null && format != null) {
      sources.add(TranscriptSource(uri, format));
    }
  }
  return List.unmodifiable(sources);
}

PodcastTopic? _rssTopic(XmlElement element) {
  for (final tag in element.childElements) {
    if (tag.name.local != 'category') continue;
    final label = tag.namespaceUri == _itunes
        ? tag.getAttribute('text')
        : tag.namespaceUri == null
        ? tag.innerText
        : null;
    final topic = PodcastTopic.fromLabel(label);
    if (topic != null) return topic;
  }
  return null;
}

const _itunes = 'http://www.itunes.com/dtds/podcast-1.0.dtd';

XmlElement? _child(XmlElement node, String name, [String? namespace]) {
  for (final child in node.childElements) {
    if (child.name.local == name && child.namespaceUri == namespace) {
      return child;
    }
  }
  return null;
}

String _value(XmlElement node, String name, [String? namespace]) =>
    _child(node, name, namespace)?.innerText.trim() ?? '';

Uri? _art(XmlElement node, Uri base) {
  final image = _child(node, 'image');
  return httpsUrl(
        _child(node, 'image', _itunes)?.getAttribute('href'),
        base: base,
      ) ??
      (image == null ? null : httpsUrl(_value(image, 'url'), base: base));
}

Duration? _duration(String value) {
  if (!RegExp(r'^\d{1,7}(?::[0-5]?\d){0,2}$').hasMatch(value)) return null;
  var seconds = 0;
  for (final part in value.split(':')) {
    seconds = seconds * 60 + int.parse(part);
  }
  return seconds > 0 ? Duration(seconds: seconds) : null;
}

bool _audioType(String? type) =>
    type == null ||
    type.isEmpty ||
    type.startsWith('audio/') ||
    type == 'application/octet-stream';

class Catalog {
  Catalog({
    this.timeout = const Duration(seconds: 15),
    this.searchInterval = const Duration(seconds: 6),
  });
  final Duration timeout;
  final Duration searchInterval;
  static const _redirects = {301, 302, 303, 307, 308};
  DateTime? _lastSearch;
  final _searchCache = <String, ({DateTime time, SearchResult result})>{};

  Future<SearchResult> search(
    String text, {
    SearchCancellation? cancellation,
  }) async {
    final query = text.trim();
    cancellation?._check();
    if (query.isEmpty) return const SearchResult([]);
    final key = query.toLowerCase();
    final cached = _searchCache[key];
    if (cached != null &&
        DateTime.now().difference(cached.time) < const Duration(minutes: 2)) {
      return cached.result;
    }

    while (_lastSearch != null) {
      final remaining =
          searchInterval - DateTime.now().difference(_lastSearch!);
      if (remaining <= Duration.zero) break;
      final wait = Future<void>.delayed(remaining);
      await (cancellation?._race(wait) ?? wait);
    }
    cancellation?._check();
    _lastSearch = DateTime.now();

    final batches = await Future.wait([
      for (final store in DirectoryStore.values)
        _readDirectory(query, store, cancellation),
    ]);
    cancellation?._check();
    final unavailable = <DirectoryStore>[];
    final links = <ShowLink>[];
    final ids = <int>{};
    final feeds = <Uri>{};
    for (final (index, batch) in batches.indexed) {
      if (batch == null) {
        unavailable.add(DirectoryStore.values[index]);
        continue;
      }
      for (final link in batch) {
        final id = link.appleId;
        final newId = id == null || ids.add(id);
        final newFeed = feeds.add(canonicalFeed(link.feed));
        if (newId && newFeed) links.add(link);
      }
    }
    if (unavailable.length == DirectoryStore.values.length) {
      throw const CatalogError('两个节目目录暂时都不可用。请稍后重试，或导入公开 RSS。');
    }
    final result = SearchResult(
      List.unmodifiable(links),
      unavailable: List.unmodifiable(unavailable),
    );
    if (unavailable.isEmpty) {
      _searchCache.remove(key);
      if (_searchCache.length >= 12) {
        _searchCache.remove(_searchCache.keys.first);
      }
      _searchCache[key] = (time: DateTime.now(), result: result);
    }
    return result;
  }

  Future<List<ShowLink>?> _readDirectory(
    String query,
    DirectoryStore store,
    SearchCancellation? cancellation,
  ) async {
    try {
      final pending = requestDirectory(query, store, cancellation);
      return await (cancellation?._race(pending) ?? pending);
    } on SearchCancelled {
      rethrow;
    } on Object {
      return null;
    }
  }

  Future<List<ShowLink>> requestDirectory(
    String text,
    DirectoryStore store,
    SearchCancellation? cancellation,
  ) async {
    final url = Uri.https('itunes.apple.com', '/search', {
      'term': text,
      'country': store.country,
      'media': 'podcast',
      'entity': 'podcast',
      'limit': '20',
    });
    final response = await _fetch(
      url,
      1024 * 1024,
      host: url.host,
      cancellation: cancellation,
    );
    try {
      return parseSearch(decodeUnicodeText(response.bytes));
    } on FormatException {
      throw const CatalogError('节目目录返回的格式无法读取。');
    }
  }

  static Uri chartUrl(DirectoryStore region) => Uri.https(
    'itunes.apple.com',
    '/${region.country.toLowerCase()}/rss/toppodcasts/limit=25/json',
  );

  Future<String> fetchChart(DirectoryStore region) async {
    final url = chartUrl(region);
    final response = await _fetch(url, 1024 * 1024, host: url.host);
    return decodeUnicodeText(response.bytes);
  }

  Future<ShowLink> lookupPodcast(int id, DirectoryStore region) async {
    final url = Uri.https('itunes.apple.com', '/lookup', {
      'id': id.toString(),
      'country': region.country,
      'entity': 'podcast',
    });
    final response = await _fetch(url, 1024 * 1024, host: url.host);
    try {
      for (final item in parseSearch(decodeUnicodeText(response.bytes))) {
        if (item.appleId == id) return item;
      }
    } on FormatException {
      throw const CatalogError('榜单节目的目录信息格式无法读取。');
    }
    throw const CatalogError('这个地区的目录没有为此节目提供公开 HTTPS RSS。');
  }

  Future<Podcast> load(String text) async {
    final url = httpsUrl(text);
    if (url == null) throw const CatalogError('请输入公开的 HTTPS RSS 地址。');
    return _readFeed(url);
  }

  Future<Podcast> _readFeed(Uri url, {SearchCancellation? cancellation}) async {
    final response = await _fetch(
      url,
      12 * 1024 * 1024,
      cancellation: cancellation,
    );
    try {
      return parseRss(decodeUnicodeText(response.bytes), response.uri);
    } on FormatException {
      throw const CatalogError('此地址没有返回可读取的播客 RSS。');
    } on XmlException {
      throw const CatalogError('此地址没有返回可读取的播客 RSS。');
    }
  }

  Future<List<TranscriptSource>> transcriptSourcesFor(
    Episode episode,
    SearchCancellation cancellation,
  ) async {
    if (episode.transcriptMetadataKnown) return episode.transcripts;
    final feed = episode.feed;
    if (feed == null) return const [];
    final show = await _readFeed(feed, cancellation: cancellation);
    for (final item in show.episodes) {
      if (item.id == episode.id || item.audio == episode.audio) {
        return item.transcripts;
      }
    }
    return const [];
  }

  Future<TranscriptTimeline> loadTranscript(
    TranscriptSource source,
    SearchCancellation cancellation,
  ) async {
    final response = await _fetch(
      source.uri,
      transcriptByteLimit,
      cancellation: cancellation,
    );
    return parseTranscript(response.bytes, source.format);
  }

  Future<Uri> resolveAudio(Uri uri) async =>
      (await _fetch(uri, 0, audio: true)).uri;

  Future<({Uri uri, Uint8List bytes})> _fetch(
    Uri uri,
    int limit, {
    String? host,
    bool audio = false,
    SearchCancellation? cancellation,
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      cancellation?._check();
      final pending = _request(
        client,
        uri,
        limit,
        host,
        audio,
      ).timeout(timeout);
      return await (cancellation?._race(pending) ?? pending);
    } on TimeoutException {
      throw const CatalogError('连接超时，请稍后重试。');
    } on HandshakeException {
      throw const CatalogError('无法建立安全的 HTTPS 连接。');
    } on SocketException {
      throw const CatalogError('无法连接，请检查网络和地址后重试。');
    } on HttpException {
      throw const CatalogError('服务器连接中断，请稍后重试。');
    } finally {
      client.close(force: true);
    }
  }

  Future<({Uri uri, Uint8List bytes})> _request(
    HttpClient client,
    Uri start,
    int limit,
    String? host,
    bool audio,
  ) async {
    Uri? uri = httpsUrl(start.toString());
    final visited = <Uri>{};
    for (var hop = 0; hop < 6; hop++) {
      if (uri == null ||
          !visited.add(uri) ||
          (host != null && uri.host != host)) {
        throw const CatalogError('服务器返回了意外地址。');
      }
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      request.persistentConnection = false;
      request.headers.set(HttpHeaders.userAgentHeader, 'ShiyinPodcast/0.1');
      if (audio) request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
      final response = await request.close();
      if (_redirects.contains(response.statusCode)) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        unawaited(response.listen((_) {}).cancel());
        uri = httpsUrl(location, base: uri);
        continue;
      }
      if (response.statusCode != 200 &&
          !(audio && response.statusCode == 206)) {
        throw CatalogError('服务器返回 HTTP ${response.statusCode}。');
      }
      if (audio) {
        final type = response.headers.contentType?.mimeType.toLowerCase();
        if (!_audioType(type) && type != 'video/mp4') {
          throw const CatalogError('这个地址没有返回可辨认的音频。');
        }
        return (uri: uri, bytes: Uint8List(0));
      }
      if (response.contentLength > limit) {
        throw const CatalogError('服务器返回的数据过大。');
      }
      final buffer = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (buffer.length + chunk.length > limit) {
          throw const CatalogError('服务器返回的数据过大。');
        }
        buffer.add(chunk);
      }
      return (uri: uri, bytes: buffer.takeBytes());
    }
    throw const CatalogError('服务器重定向次数过多。');
  }
}
