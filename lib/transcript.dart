import 'dart:convert';
import 'dart:typed_data';

const transcriptByteLimit = 3 * 1024 * 1024;
const transcriptCueLimit = 10000;

enum TranscriptFormat {
  srt,
  vtt;

  static TranscriptFormat? fromPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.srt')) return srt;
    if (lower.endsWith('.vtt')) return vtt;
    return null;
  }
}

class TranscriptSource {
  const TranscriptSource(this.uri, this.format);
  final Uri uri;
  final TranscriptFormat format;
}

class TranscriptCue {
  const TranscriptCue(this.start, this.end, this.text);
  final Duration start;
  final Duration end;
  final String text;
}

class TranscriptTimeline {
  TranscriptTimeline(List<TranscriptCue> cues)
    : cues = List.unmodifiable(cues),
      _ends = _prefixEndTimes(cues);

  final List<TranscriptCue> cues;
  final List<int> _ends;

  static List<int> _prefixEndTimes(List<TranscriptCue> cues) {
    var latest = 0;
    return [
      for (final cue in cues)
        if (cue.end.inMicroseconds > latest)
          latest = cue.end.inMicroseconds
        else
          latest,
    ];
  }

  int? activeAt(Duration position) {
    final time = position.inMicroseconds;
    var start = 0;
    var end = cues.length;
    while (start < end) {
      final middle = (start + end) ~/ 2;
      if (cues[middle].start.inMicroseconds <= time) {
        start = middle + 1;
      } else {
        end = middle;
      }
    }
    for (var index = start - 1; index >= 0 && _ends[index] > time; index--) {
      if (cues[index].end.inMicroseconds > time) return index;
    }
    return null;
  }
}

final _timeLine = RegExp(
  r'^((?:\d{1,6}:)?\d{2}:\d{2}[,.]\d{3})[ \t]+-->[ \t]+'
  r'((?:\d{1,6}:)?\d{2}:\d{2}[,.]\d{3})(?:[ \t]+.*)?$',
);
final _blockBreak = RegExp(r'\n(?:[ \t]*\n)+');
final _vttHeader = RegExp(r'^WEBVTT(?:[ \t].*)?$');

TranscriptTimeline parseTranscript(Uint8List bytes, TranscriptFormat format) {
  if (bytes.length > transcriptByteLimit) {
    throw const FormatException('字幕文件超过 3 MB。');
  }
  final content = decodeUnicodeText(bytes)
      .replaceFirst(RegExp(r'^\uFEFF'), '')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');
  final blocks = content.split(_blockBreak);
  if (format == TranscriptFormat.vtt) {
    if (!_vttHeader.hasMatch(blocks.first.split('\n').first)) {
      throw const FormatException('缺少 WebVTT 文件标题。');
    }
  }

  final cues = <TranscriptCue>[];
  for (final block in blocks.skip(format == TranscriptFormat.vtt ? 1 : 0)) {
    final lines = block.split('\n');
    final head = lines.first.trim();
    if (format == TranscriptFormat.vtt &&
        (head == 'STYLE' ||
            head == 'REGION' ||
            RegExp(r'^NOTE(?:[ \t]|$)').hasMatch(head))) {
      continue;
    }
    var index = 0;
    var timing = _timeLine.firstMatch(head);
    if (timing == null && lines.length > 1) {
      index = 1; // An optional SRT index or WebVTT cue identifier.
      timing = _timeLine.firstMatch(lines[index].trim());
    }
    if (timing == null || lines.length <= index + 1) continue;
    final start = _timestamp(timing.group(1)!);
    final end = _timestamp(timing.group(2)!);
    if (start == null || end == null || end <= start) continue;
    final message = _cueText(lines.skip(index + 1).join('\n')).trim();
    if (message.isEmpty) continue;
    cues.add(TranscriptCue(start, end, message));
    if (cues.length > transcriptCueLimit) {
      throw const FormatException('字幕超过 10000 条。');
    }
  }
  if (cues.isEmpty) throw const FormatException('找不到有效的时间字幕。');
  final indexed = cues.indexed.toList()
    ..sort((a, b) {
      final byTime = a.$2.start.compareTo(b.$2.start);
      return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
    });
  return TranscriptTimeline([for (final (_, cue) in indexed) cue]);
}

Duration? _timestamp(String text) {
  final parts = text.split(RegExp(r'[:.,]')).map(int.parse).toList();
  final length = parts.length;
  final minutes = parts[length - 3];
  final seconds = parts[length - 2];
  if (minutes >= 60 || seconds >= 60) return null;
  return Duration(
    hours: length == 4 ? parts.first : 0,
    minutes: minutes,
    seconds: seconds,
    milliseconds: parts.last,
  );
}

final _voice = RegExp(r'<v(?:\.[^\s>]+)?[ \t]+([^>]+)>', caseSensitive: false);
final _presentation = RegExp(
  r'</?(?:b|i|u|ruby|rt|c|v|lang|font)(?:[. \t][^>\n]*)?>'
  r'|<(?:\d{1,6}:)?\d{2}:\d{2}\.\d{3}>',
  caseSensitive: false,
);
final _entity = RegExp(
  r'&(#x[0-9a-f]{1,6}|#[0-9]{1,7}|[a-z]{2,5});',
  caseSensitive: false,
);
const _namedEntities = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'nbsp': '\u00a0',
  'lrm': '\u200e',
  'rlm': '\u200f',
  'quot': '"',
  'apos': "'",
};

String _cueText(String value) => value
    .replaceAllMapped(_voice, (match) => '${match[1]}: ')
    .replaceAll(_presentation, '')
    .replaceAllMapped(_entity, (match) {
      final key = match[1]!;
      if (!key.startsWith('#')) return _namedEntities[key] ?? match[0]!;
      final hex = key.toLowerCase().startsWith('#x');
      final code = int.parse(key.substring(hex ? 2 : 1), radix: hex ? 16 : 10);
      if (code <= 0 || code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff)) {
        return match[0]!;
      }
      return String.fromCharCode(code);
    });

String decodeUnicodeText(Uint8List bytes) {
  if (bytes.length >= 2 &&
      ((bytes[0] == 0xff && bytes[1] == 0xfe) ||
          (bytes[0] == 0xfe && bytes[1] == 0xff))) {
    if (bytes.length.isOdd) throw const FormatException('Invalid UTF-16.');
    final view = ByteData.sublistView(bytes);
    final endian = bytes[0] == 0xff ? Endian.little : Endian.big;
    return String.fromCharCodes([
      for (var offset = 2; offset < bytes.length; offset += 2)
        view.getUint16(offset, endian),
    ]);
  }
  return utf8.decode(bytes);
}
