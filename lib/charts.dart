import 'dart:convert';

import 'catalog.dart';
import 'topics.dart';

const chartLimit = 25;
const chartMaxAge = Duration(days: 7);

class ChartEntry {
  const ChartEntry({
    required this.rank,
    required this.appleId,
    required this.title,
    required this.author,
    required this.topic,
  });

  final int rank;
  final int appleId;
  final String title;
  final String author;
  final PodcastTopic topic;

  Map<String, Object> toJson() => {
    'rank': rank,
    'id': appleId,
    'title': title,
    'author': author,
    'topic': topic.name,
  };

  static ChartEntry? fromJson(Object? row) {
    if (row is! Map ||
        row['rank'] is! int ||
        row['id'] is! int ||
        row['title'] is! String ||
        row['author'] is! String) {
      return null;
    }
    final rank = row['rank'] as int;
    final id = row['id'] as int;
    final title = row['title'] as String;
    final author = row['author'] as String;
    if (rank < 1 ||
        rank > chartLimit ||
        id < 1 ||
        title.trim().isEmpty ||
        title.length > 300 ||
        author.length > 300) {
      return null;
    }
    return ChartEntry(
      rank: rank,
      appleId: id,
      title: title,
      author: author,
      topic: PodcastTopic.fromKey(row['topic']) ?? PodcastTopic.other,
    );
  }
}

class ChartSnapshot {
  const ChartSnapshot({
    required this.region,
    required this.published,
    required this.fetched,
    required this.entries,
  });
  final DirectoryStore region;
  final DateTime published;
  final DateTime fetched;
  final List<ChartEntry> entries;

  String encode() => jsonEncode({
    'region': region.country,
    'published': published.toUtc().toIso8601String(),
    'fetched': fetched.toUtc().toIso8601String(),
    'entries': entries.map((item) => item.toJson()).toList(),
  });

  bool isUsableAt(DateTime now) =>
      !published.isAfter(now.add(const Duration(hours: 1))) &&
      !fetched.isAfter(now.add(const Duration(hours: 1))) &&
      now.difference(published) <= chartMaxAge &&
      now.difference(fetched) <= chartMaxAge;
}

class ChartView {
  const ChartView({
    this.snapshot,
    this.fromCache = false,
    this.refreshFailed = false,
  });
  final ChartSnapshot? snapshot;
  final bool fromCache;
  final bool refreshFailed;
}

String? _text(Object? parent, String key) {
  final node = parent is Map ? parent[key] : null;
  return node is Map && node['label'] is String
      ? (node['label'] as String).trim()
      : null;
}

ChartSnapshot parseAppleChart(
  String body,
  DirectoryStore region,
  DateTime now,
) {
  final root = jsonDecode(body);
  final feed = root is Map ? root['feed'] : null;
  final label = _text(feed, 'id');
  final updated = _text(feed, 'updated');
  final published = updated == null ? null : DateTime.tryParse(updated);
  final rows = feed is Map ? feed['entry'] : null;
  if (label == null ||
      Uri.tryParse(label) != Catalog.chartUrl(region) ||
      published == null ||
      rows is! List ||
      rows.length > chartLimit) {
    throw const FormatException('榜单来源、地区或格式无效。');
  }

  final ids = <int>{};
  final entries = <ChartEntry>[];
  for (final (index, row) in rows.indexed) {
    if (row is! Map) continue;
    final identifier = row['id'];
    final attributes = identifier is Map ? identifier['attributes'] : null;
    final id = attributes is Map
        ? int.tryParse('${attributes['im:id']}')
        : null;
    final category = row['category'];
    final tags = category is Map ? category['attributes'] : null;
    final topic = tags is Map
        ? PodcastTopic.fromLabel(
                tags['term'] is String ? tags['term'] as String : null,
              ) ??
              PodcastTopic.fromLabel(
                tags['label'] is String ? tags['label'] as String : null,
              )
        : null;
    final entry = ChartEntry.fromJson({
      'rank': index + 1,
      'id': id,
      'title': _text(row, 'im:name'),
      'author': _text(row, 'im:artist') ?? '',
      'topic': topic?.name,
    });
    if (entry != null && ids.add(entry.appleId)) entries.add(entry);
  }
  final result = ChartSnapshot(
    region: region,
    published: published,
    fetched: now,
    entries: List.unmodifiable(entries),
  );
  if (entries.isEmpty || !result.isUsableAt(now)) {
    throw const FormatException('榜单已失效或没有有效节目。');
  }
  return result;
}

ChartSnapshot? decodeChartCache(
  String? raw,
  DirectoryStore region,
  DateTime now,
) {
  if (raw == null || raw.length > 65536) return null;
  try {
    final data = jsonDecode(raw);
    if (data is! Map ||
        data['region'] != region.country ||
        data['published'] is! String ||
        data['fetched'] is! String) {
      return null;
    }
    final published = DateTime.tryParse(data['published'] as String);
    final fetched = DateTime.tryParse(data['fetched'] as String);
    final rows = data['entries'];
    if (published == null ||
        fetched == null ||
        rows is! List ||
        rows.isEmpty ||
        rows.length > chartLimit) {
      return null;
    }
    final ids = <int>{};
    final entries = <ChartEntry>[];
    for (final row in rows) {
      final entry = ChartEntry.fromJson(row);
      if (entry == null ||
          !ids.add(entry.appleId) ||
          (entries.isNotEmpty && entries.last.rank >= entry.rank)) {
        return null;
      }
      entries.add(entry);
    }
    final snapshot = ChartSnapshot(
      region: region,
      published: published,
      fetched: fetched,
      entries: List.unmodifiable(entries),
    );
    return snapshot.isUsableAt(now) ? snapshot : null;
  } on FormatException {
    return null;
  }
}

class ChartRepository {
  ChartRepository({
    required this.fetch,
    this.readCache,
    this.writeCache,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Future<String> Function(DirectoryStore) fetch;
  final Future<String?> Function(String key)? readCache;
  final Future<void> Function(String key, String value)? writeCache;
  final DateTime Function() _now;
  static const freshFor = Duration(hours: 4);
  final _memory = <DirectoryStore, ChartSnapshot>{};
  final _requests = <DirectoryStore, Future<ChartView>>{};

  static String cacheKey(DirectoryStore region) =>
      'shiyin.chart.v1.${region.country}';

  Future<ChartView> load(DirectoryStore region, {bool refresh = false}) {
    return _requests.putIfAbsent(
      region,
      () => _load(region, refresh).whenComplete(() {
        _requests.remove(region);
      }),
    );
  }

  Future<ChartView> _load(DirectoryStore region, bool refresh) async {
    final now = _now();
    var cached = _memory[region];
    if (cached == null || !cached.isUsableAt(now)) {
      try {
        cached = decodeChartCache(
          await readCache?.call(cacheKey(region)),
          region,
          now,
        );
      } on Exception {
        cached = null;
      }
    }
    if (cached != null &&
        !refresh &&
        now.difference(cached.fetched) < freshFor) {
      return ChartView(snapshot: cached, fromCache: true);
    }
    try {
      final response = await fetch(region);
      final snapshot = parseAppleChart(response, region, _now());
      _memory[region] = snapshot;
      try {
        await writeCache?.call(cacheKey(region), snapshot.encode());
      } on Exception {
        // The successful result can still be rendered for this session.
      }
      return ChartView(snapshot: snapshot);
    } on Exception {
      if (cached != null && !cached.isUsableAt(_now())) cached = null;
      return ChartView(
        snapshot: cached,
        fromCache: cached != null,
        refreshFailed: true,
      );
    }
  }
}
