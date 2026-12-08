import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:podcast/catalog.dart';
import 'package:podcast/playback.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TestPreferences implements SharedPreferencesAsync {
  final storage = <String, String>{};

  @override
  Future<String?> getString(String key) async => storage[key];

  @override
  Future<void> setString(String key, String value) async {
    storage[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'history restores the last selection, per-episode progress and speed',
    () async {
      final prefs = TestPreferences();
      final item = Episode(
        id: 'episode',
        title: 'Original title',
        show: 'Original show',
        audio: Uri.parse('https://example.org/audio.mp3'),
      );
      final history = PlaybackHistory(prefs)
        ..last = item
        ..speed = 1.5
        ..remember(item, const Duration(seconds: 22));
      final firstWrite = history.write();
      history.remember(item, const Duration(seconds: 33));
      await Future.wait([firstWrite, history.write()]);
      final restored = PlaybackHistory(prefs);
      await restored.read();
      expect(restored.last?.title, item.title);
      expect(restored.speed, 1.5);
      expect(restored.positionFor(item), const Duration(seconds: 33));
    },
  );

  test(
    'upgrades old progress and restores multiple unfinished episodes',
    () async {
      final prefs = TestPreferences();
      Episode episode(String id) => Episode(
        id: id,
        title: id,
        show: 'Fixture show',
        audio: Uri.https('example.org', '/$id.mp3'),
      );
      final first = episode('first');
      final second = episode('second');
      final finished = episode('finished');
      await prefs.setString(
        PlaybackHistory.key,
        jsonEncode({
          'last': first.toJson(),
          'positions': {'first': 22000},
          'speed': 1.25,
        }),
      );
      final migrated = PlaybackHistory(prefs);
      await migrated.read();
      expect(migrated.resumable.single.position, const Duration(seconds: 22));
      expect(migrated.speed, 1.25);

      migrated.select(second);
      migrated.remember(second, const Duration(seconds: 47));
      migrated.select(finished);
      migrated.remember(finished, Duration.zero);
      await migrated.write();
      final restored = PlaybackHistory(prefs);
      await restored.read();
      expect(restored.resumable.map((row) => row.episode.id), [
        'second',
        'first',
      ]);
      expect(restored.resumable.first.position, const Duration(seconds: 47));
      expect(restored.last?.id, finished.id);
    },
  );

  test('corrupt history starts with usable defaults', () async {
    final prefs = TestPreferences();
    await prefs.setString(PlaybackHistory.key, 'broken-json');
    final restored = PlaybackHistory(prefs);
    await restored.read();
    expect(restored.last, isNull);
    expect(restored.speed, 1.0);
  });
}
