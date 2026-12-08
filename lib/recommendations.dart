import 'dart:math' as math;

import 'catalog.dart';
import 'charts.dart';
import 'topics.dart';
import 'user_library.dart';

class DiscoveryPick {
  const DiscoveryPick({
    required this.title,
    required this.author,
    required this.topic,
    this.feed,
    this.appleId,
    this.region,
    this.rank,
    this.cached = false,
  }) : assert(feed != null || (appleId != null && region != null));

  factory DiscoveryPick.fromChart(
    ChartEntry row,
    DirectoryStore region, {
    bool cached = false,
  }) => DiscoveryPick(
    title: row.title,
    author: row.author,
    topic: row.topic,
    appleId: row.appleId,
    region: region,
    rank: row.rank,
    cached: cached,
  );

  final String title;
  final String author;
  final PodcastTopic topic;
  final Uri? feed;
  final int? appleId;
  final DirectoryStore? region;
  final int? rank;
  final bool cached;

  String get key =>
      appleId == null ? canonicalFeed(feed!).toString() : 'apple/$appleId';
  String get sourceLabel => switch (region) {
    DirectoryStore.china => 'Apple ${cached ? '缓存榜单' : '榜单'} · 中国大陆',
    DirectoryStore.international => 'Apple ${cached ? '缓存榜单' : '榜单'} · 美国',
    null => '编辑精选',
  };
}

final editorialPicks = List<DiscoveryPick>.unmodifiable([
  DiscoveryPick(
    title: 'Round Table China',
    author: 'China Plus',
    topic: PodcastTopic.society,
    feed: Uri.parse('https://aezfm.meldingcloud.com/rss/program/11'),
    appleId: 793040690,
  ),
  DiscoveryPick(
    title: '故事FM',
    author: '故事FM',
    topic: PodcastTopic.arts,
    feed: Uri.parse('https://feeds.storyfm.cn/storyfm.xml'),
    appleId: 1256399960,
  ),
  DiscoveryPick(
    title: 'Podnews Daily',
    author: 'Podnews',
    topic: PodcastTopic.news,
    feed: Uri.parse('https://podnews.net/rss'),
  ),
  DiscoveryPick(
    title: 'Acquired',
    author: 'Ben Gilbert and David Rosenthal',
    topic: PodcastTopic.business,
    feed: Uri.parse('https://feeds.transistor.fm/acquired'),
    appleId: 1050462261,
  ),
  DiscoveryPick(
    title: 'Syntax',
    author: 'Syntax',
    topic: PodcastTopic.technology,
    feed: Uri.parse('https://feeds.megaphone.fm/FSI1483080183'),
  ),
]);

class Recommendation {
  const Recommendation(this.pick, this.score, this.reasons);
  final DiscoveryPick pick;
  final int score;
  final List<String> reasons;
}

int _sourceOrder(DiscoveryPick pick) =>
    pick.region == null ? 0 : pick.region!.index + 1;

int _bySource(DiscoveryPick a, DiscoveryPick b) {
  final source = _sourceOrder(a).compareTo(_sourceOrder(b));
  if (source != 0) return source;
  final rank = (a.rank ?? 0).compareTo(b.rank ?? 0);
  if (rank != 0) return rank;
  return a.key.compareTo(b.key);
}

List<Recommendation> recommendShows(
  Iterable<DiscoveryPick> candidates,
  UserLibrary library, {
  PodcastTopic? filter,
  int limit = 6,
}) {
  final followingIds = {
    for (final show in library.follows)
      if (show.appleId != null) show.appleId,
  };
  final interests = library.interests;
  final ids = <int>{};
  final feeds = <Uri>{};
  final result = <Recommendation>[];
  for (final pick in candidates.toList()..sort(_bySource)) {
    final id = pick.appleId;
    final rawFeed = pick.feed;
    final knownId = id != null && !ids.add(id);
    final knownFeed = rawFeed != null && !feeds.add(canonicalFeed(rawFeed));
    if (knownId ||
        knownFeed ||
        followingIds.contains(id) ||
        (rawFeed != null && library.followsFeed(rawFeed)) ||
        (filter != null && filter != pick.topic)) {
      continue;
    }
    final topic = pick.topic;
    final interest = interests.contains(topic);
    final follow = topic == PodcastTopic.other
        ? 0
        : math.min(library.followCount(topic), 3);
    final listened = math.min(library.listenCount(topic), 4);
    final reasons = [
      if (interest) '你选择了「${topic.label}」兴趣',
      if (follow > 0) '你关注了同分类节目',
      if (listened > 0) '你在本机有效收听过同分类单集',
    ];
    result.add(
      Recommendation(
        pick,
        (interest ? 6 : 0) + follow * 3 + listened * 2,
        List.unmodifiable(reasons),
      ),
    );
  }
  result.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    return byScore != 0 ? byScore : _bySource(a.pick, b.pick);
  });
  return result.take(limit).toList(growable: false);
}
