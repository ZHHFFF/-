import 'dart:io';

import 'package:podcast/catalog.dart';
import 'package:podcast/charts.dart';

Future<void> main() async {
  final catalog = Catalog(timeout: const Duration(seconds: 25));
  final charts = ChartRepository(fetch: catalog.fetchChart);
  for (final region in DirectoryStore.values) {
    final view = await charts.load(region, refresh: true);
    final chart = view.snapshot;
    if (chart == null || view.fromCache || view.refreshFailed) {
      throw StateError(
        'Unable to verify live Apple chart for ${region.country}',
      );
    }
    if (chart.entries.first.rank != 1 || chart.entries.length < 3) {
      throw StateError('Unexpected chart rows for ${region.country}');
    }
    stdout.writeln('${region.country} ${Catalog.chartUrl(region)}');
    stdout.writeln(
      'Published: ${chart.published.toUtc().toIso8601String()} | ${chart.entries.length} entries',
    );
    for (final item in chart.entries.take(3)) {
      stdout.writeln(
        '${item.rank}. ${item.title} | ${item.appleId} | ${item.topic.label}',
      );
    }
    final top = chart.entries.first;
    final link = await catalog.lookupPodcast(top.appleId, region);
    stdout.writeln('Rank 1 regional lookup: ${link.title} | ${link.feed}');
    if (region == DirectoryStore.china) {
      final podcast = await catalog.load(link.feed.toString());
      stdout.writeln(
        'Directory → publisher RSS: ${podcast.title} | ${podcast.episodes.length} audio episodes',
      );
      if (podcast.episodes.isEmpty) {
        throw StateError('No playable RSS episode metadata');
      }
    }
  }
}
