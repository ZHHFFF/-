import 'dart:io';

import 'package:podcast/catalog.dart';
import 'package:podcast/transcript.dart';

Future<void> main() async {
  final catalog = Catalog(timeout: const Duration(seconds: 25));
  final cancellation = SearchCancellation();
  final podnews = await catalog.load('https://podnews.net/rss');
  final sample = podnews.episodes.singleWhere(
    (episode) => episode.title == 'New Zealand Podcast Awards announce winners',
  );
  final sources = await catalog.transcriptSourcesFor(sample, cancellation);
  final source = sources.singleWhere(
    (item) =>
        item.uri.toString() ==
            'https://podnews.net/audio/podnews261207.mp3.vtt' &&
        item.format == TranscriptFormat.vtt,
  );
  final timeline = await catalog.loadTranscript(source, cancellation);
  final seek = const Duration(milliseconds: 15860);
  final index = timeline.activeAt(seek);
  if (index == null ||
      timeline.cues[index].start != seek ||
      timeline.activeAt(const Duration(milliseconds: 479)) != null ||
      timeline.activeAt(const Duration(milliseconds: 480)) != 0) {
    throw StateError('Unexpected Podnews cue boundaries');
  }
  stdout.writeln(
    'RSS: ${podnews.feed}\nEpisode: ${sample.title}\nVTT: ${source.uri}',
  );
  stdout.writeln(
    'Cues: ${timeline.cues.length} | first: ${timeline.cues.first.start.inMilliseconds} ms | seek: ${seek.inMilliseconds} ms (cue index $index)',
  );
  stdout.writeln(
    'Audio enclosure: ${sample.audio}\nResolved audio: ${await catalog.resolveAudio(sample.audio)}',
  );
  final roundTable = await catalog.load(
    'https://aezfm.meldingcloud.com/rss/program/11',
  );
  if (roundTable.episodes.any((episode) => episode.transcripts.isNotEmpty)) {
    throw StateError(
      'Round Table China now advertises a supported timed transcript',
    );
  }
  stdout.writeln(
    'Round Table China: ${roundTable.episodes.length} audio episodes; no timed transcript declaration',
  );
}
