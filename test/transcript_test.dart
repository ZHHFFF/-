import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:podcast/catalog.dart';
import 'package:podcast/transcript.dart';
import 'package:podcast/transcript_library.dart';

void main() {
  test('WebVTT cue IDs, notes, cue settings, overlap and exact boundaries', () {
    final bytes = File('test/fixtures/transcript.vtt').readAsBytesSync();
    final timeline = parseTranscript(bytes, TranscriptFormat.vtt);
    expect(timeline.cues.map((cue) => cue.text), [
      'Aya: 日本語 & English',
      '重叠 second',
      'Third line\n继续原文',
    ]);
    int? at(int ms) => timeline.activeAt(Duration(milliseconds: ms));
    expect(
      [
        at(999),
        at(1000),
        at(1999),
        at(2000),
        at(3199),
        at(3200),
        at(3999),
        at(4000),
        at(6249),
        at(6250),
        at(8000),
      ],
      [null, 0, 0, 1, 1, 0, 0, null, null, 2, null],
    );
  });

  test(
    'SRT accepts CRLF plus UTF-8 and UTF-16 BOM without translating text',
    () {
      final raw = File('test/fixtures/transcript.srt')
          .readAsStringSync()
          .replaceAll('\n', '\r\n');
      final utf8Bom = Uint8List.fromList([
        0xef,
        0xbb,
        0xbf,
        ...utf8.encode(raw),
      ]);
      final utf16 = ByteData(2 + 2 * raw.length)
        ..setUint16(0, 0xfeff, Endian.little);
      for (var i = 0; i < raw.length; i++) {
        utf16.setUint16(2 + 2 * i, raw.codeUnitAt(i), Endian.little);
      }
      for (final bytes in [utf8Bom, utf16.buffer.asUint8List()]) {
        final timeline = parseTranscript(bytes, TranscriptFormat.srt);
        expect(timeline.cues.first.start, const Duration(milliseconds: 5250));
        expect(timeline.cues.first.text, '本地字幕 & audio');
        expect(
          timeline.cues.last.start,
          const Duration(hours: 1, minutes: 4, seconds: 5),
        );
        expect(timeline.cues.last.text, '原文 deuxième ligne');
      }
    },
  );

  test('invalid time, malformed WebVTT, oversized bytes and cue count are rejected', () {
    final invalid = Uint8List.fromList(
      utf8.encode('1\n00:00:60,000 --> 01:00:00,000\ninvalid'),
    );
    expect(
      () => parseTranscript(invalid, TranscriptFormat.srt),
      throwsFormatException,
    );
    expect(
      () => parseTranscript(invalid, TranscriptFormat.vtt),
      throwsFormatException,
    );
    expect(
      () => parseTranscript(
        Uint8List(transcriptByteLimit + 1),
        TranscriptFormat.srt,
      ),
      throwsFormatException,
    );
    final long = List.filled(
      transcriptCueLimit + 1,
      '00:00:01,000 --> 00:00:02,000\nline',
    ).join('\n\n');
    expect(
      () => parseTranscript(
        Uint8List.fromList(utf8.encode(long)),
        TranscriptFormat.srt,
      ),
      throwsFormatException,
    );
  });

  test('RSS accepts only its namespace and safe supported sources; history round-trips', () {
    const xml = '''
<rss xmlns:p="https://podcastindex.org/namespace/1.0" xmlns:other="https://example.org/wrong">
<channel><title>Test</title><item><title>Episode</title><guid>ep1</guid>
<enclosure url="https://example.org/audio.mp3" type="audio/mpeg"/>
<p:transcript url="/old.srt" type="application/x-subrip"/>
<p:transcript url="/new.vtt" type="text/vtt"/>
<p:transcript url="/new.vtt" type="text/vtt"/>
<p:transcript url="https://localhost.example.local/a.vtt" type="text/vtt"/>
<p:transcript url="http://example.org/plain.vtt" type="text/vtt"/>
<p:transcript url="/untimed" type="text/plain"/>
<other:transcript url="https://example.org/untrusted.vtt" type="text/vtt"/>
</item></channel></rss>
''';
    final episode = parseRss(
      xml,
      Uri.parse('https://example.org/rss'),
    ).episodes.single;
    expect(episode.transcripts.map((source) => source.format), [
      TranscriptFormat.vtt,
      TranscriptFormat.srt,
    ]);
    expect(episode.transcripts.map((source) => source.uri.path), [
      '/new.vtt',
      '/old.srt',
    ]);
    final saved = Episode.fromJson(episode.toJson())!;
    expect(saved.transcriptMetadataKnown, isTrue);
    expect(saved.transcripts.first.uri, episode.transcripts.first.uri);
    final legacyJson = episode.toJson()..remove('transcripts');
    final legacy = Episode.fromJson(legacyJson)!;
    expect(legacy.transcriptMetadataKnown, isFalse);
    expect(legacy.toJson().containsKey('transcripts'), isFalse);
  });

  test('app-private manual choice survives a restart, remains per episode and can switch back', () async {
    final temp = await Directory.systemTemp.createTemp(
      'shiyin_transcript_test_',
    );
    addTearDown(() => temp.delete(recursive: true));
    TranscriptLibrary store() =>
        TranscriptLibrary(catalog: Catalog(), directory: () async => temp);
    final payload = File('test/fixtures/transcript.srt').readAsBytesSync();
    final first = ManualTranscript(TranscriptFormat.srt, payload);
    await store().write('episode-a', first);
    expect((await store().read('episode-a'))?.selected, isTrue);
    expect((await store().read('episode-a'))?.bytes, payload);
    expect(await store().read('episode-b'), isNull);
    await store().write('episode-a', first.select(false));
    final readAgain = await store().read('episode-a');
    expect(readAgain?.selected, isFalse);
    expect(readAgain?.bytes, payload);
  });
}
