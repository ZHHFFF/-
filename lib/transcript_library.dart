import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'catalog.dart';
import 'transcript.dart';

class PickedTranscript {
  const PickedTranscript(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

class ManualTranscript {
  const ManualTranscript(this.format, this.bytes, {this.selected = true});
  final TranscriptFormat format;
  final Uint8List bytes;
  final bool selected;

  ManualTranscript select(bool value) =>
      ManualTranscript(format, bytes, selected: value);
}

class TranscriptLibrary {
  TranscriptLibrary({
    required this.catalog,
    Future<Directory> Function()? directory,
    Future<PickedTranscript?> Function()? picker,
  }) : _directory = directory ?? getApplicationSupportDirectory,
       _picker = picker ?? _pickOnAndroid;

  final Catalog catalog;
  final Future<Directory> Function() _directory;
  final Future<PickedTranscript?> Function() _picker;

  static const _channel = MethodChannel('app.shiyin.podcast/transcript_picker');

  static Future<PickedTranscript?> _pickOnAndroid() async {
    final response = await _channel.invokeMapMethod<String, Object?>(
      'pickTranscript',
    );
    if (response == null) return null;
    final name = response['name'];
    final bytes = response['bytes'];
    if (name is! String || bytes is! Uint8List) {
      throw const FormatException('无法读取所选字幕文件。');
    }
    return PickedTranscript(name, bytes);
  }

  Future<PickedTranscript?> pick() => _picker();

  Future<File> _entry(String episodeId) async {
    final support = await _directory();
    final hash = sha256.convert(utf8.encode(episodeId));
    return File('${support.path}/transcripts/$hash');
  }

  Future<ManualTranscript?> read(String episodeId) async {
    final file = await _entry(episodeId);
    if (!await file.exists()) return null;
    final handle = await file.open();
    try {
      final bytes = await handle.read(transcriptByteLimit + 4);
      if (bytes.length < 4 ||
          bytes.length > transcriptByteLimit + 3 ||
          bytes[0] != 1 ||
          bytes[1] > 1 ||
          bytes[2] >= TranscriptFormat.values.length) {
        throw const FormatException('已保存的本地字幕无法读取。');
      }
      return ManualTranscript(
        TranscriptFormat.values[bytes[2]],
        Uint8List.sublistView(bytes, 3),
        selected: bytes[1] == 1,
      );
    } finally {
      await handle.close();
    }
  }

  Future<void> write(String episodeId, ManualTranscript entry) async {
    if (entry.bytes.length > transcriptByteLimit) {
      throw const FormatException('字幕文件超过 3 MB。');
    }
    final file = await _entry(episodeId);
    await file.parent.create(recursive: true);
    final temporary = await file.parent.createTemp('.import-');
    try {
      final pending = File('${temporary.path}/content');
      final payload = BytesBuilder(copy: false)
        ..add([1, entry.selected ? 1 : 0, entry.format.index])
        ..add(entry.bytes);
      await pending.writeAsBytes(payload.takeBytes(), flush: true);
      await pending.rename(file.path);
    } finally {
      await temporary.delete(recursive: true);
    }
  }

  Future<TranscriptTimeline?> publisher(
    Episode episode,
    SearchCancellation cancellation,
  ) async {
    final sources = await catalog.transcriptSourcesFor(episode, cancellation);
    Object? lastError;
    for (final source in sources) {
      if (cancellation.cancelled) throw const SearchCancelled();
      try {
        return await catalog.loadTranscript(source, cancellation);
      } on SearchCancelled {
        rethrow;
      } on Exception catch (error) {
        lastError = error;
      }
    }
    if (lastError != null) throw lastError;
    return null;
  }
}
