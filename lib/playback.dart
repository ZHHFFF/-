import 'dart:async';
import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog.dart';
import 'listening_clock.dart';

const playbackRates = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

class ResumePoint {
  const ResumePoint(this.episode, this.position);
  final Episode episode;
  final Duration position;
}

abstract class Playback extends ChangeNotifier {
  Episode? get episode;
  Duration get position;
  Duration? get duration;
  double get speed;
  bool get playing;
  bool get loading;
  String? get error;
  List<ResumePoint> get resumable {
    final item = episode;
    return item == null || position <= Duration.zero
        ? const []
        : [ResumePoint(item, position)];
  }

  Future<void> select(Episode item);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setSpeed(double speed);
  Future<void> flush();
}

class PlaybackHistory {
  PlaybackHistory(this.preferences);
  final SharedPreferencesAsync preferences;
  static const key = 'shiyin.playback.v1';
  Episode? last;
  double speed = 1;
  final _positions = <String, int>{};
  final _recent = <String, Episode>{};
  static const _recentLimit = 40;
  Future<void> _writes = Future.value();

  Future<void> read() async {
    try {
      final raw = await preferences.getString(key);
      if (raw == null) return;
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic>) return;
      last = Episode.fromJson(data['last']);
      final recent = data['recent'];
      if (recent is List) {
        for (final row in recent.take(_recentLimit)) {
          final item = Episode.fromJson(row);
          if (item != null) _track(item);
        }
      }
      if (last case final item?) _track(item);
      final rate = data['speed'];
      if (rate is num && playbackRates.contains(rate.toDouble())) {
        speed = rate.toDouble();
      }
      final positions = data['positions'];
      if (positions is Map<String, dynamic>) {
        for (final entry in positions.entries.take(200)) {
          final position = entry.value;
          if (position is int && position >= 0) {
            _positions[entry.key] = position;
          }
        }
      }
    } on Object {
      // Playback still works if the platform store is unavailable or corrupt.
    }
  }

  Duration positionFor(Episode item) =>
      Duration(milliseconds: _positions[item.id] ?? 0);

  void select(Episode item) {
    last = item;
    _track(item);
  }

  void _track(Episode item) {
    _recent.remove(item.id);
    _recent[item.id] = item;
    if (_recent.length > _recentLimit) _recent.remove(_recent.keys.first);
  }

  List<ResumePoint> get resumable => [
    for (final item in _recent.values.toList(growable: false).reversed)
      if (positionFor(item) > Duration.zero)
        ResumePoint(item, positionFor(item)),
  ];

  void remember(Episode item, Duration position) {
    _track(item);
    _positions.remove(item.id);
    _positions[item.id] = position.inMilliseconds;
    if (_positions.length > 200) _positions.remove(_positions.keys.first);
  }

  Future<void> write() {
    final snapshot = jsonEncode({
      'last': last?.toJson(),
      'speed': speed,
      'positions': _positions,
      'recent': _recent.values.map((item) => item.toJson()).toList(),
    });
    return _writes = _writes.then((_) async {
      try {
        await preferences.setString(key, snapshot);
      } on Object {
        // The current session remains usable.
      }
    });
  }
}

class PodcastPlayback extends Playback {
  PodcastPlayback(this._catalog, this._history, {this.onEffectiveListening}) {
    _episode = _history.last;
    _subscriptions.addAll([
      _player.playerStateStream.listen(_onState),
      _player.positionStream.listen((_) => _onPosition()),
      _player.durationStream.listen((_) {
        if (_ready) _changed();
      }),
      _player.errorStream.listen((_) {
        if (_ready) _fail('音频连接中断，请点击播放重试。');
      }),
    ]);
  }

  final Catalog _catalog;
  final PlaybackHistory _history;
  final void Function(Episode)? onEffectiveListening;
  final _listening = ListeningClock();
  final _monotonic = Stopwatch()..start();
  bool _seeking = false;
  final _player = AudioPlayer(useProxyForRequestHeaders: false);
  final _subscriptions = <StreamSubscription<Object?>>[];
  Episode? _episode;
  Episode? _source;
  bool _loading = false;
  bool _wantsPlay = false;
  bool _closed = false;
  bool _pending = false;
  String? _error;
  int _generation = 0;
  DateTime? _savedAt;
  Future<void> _commands = Future.value();

  bool get _ready => _source != null && _source == _episode;
  @override
  Episode? get episode => _episode;
  @override
  Duration get position {
    final item = episode;
    if (item == null) return Duration.zero;
    return _ready ? _player.position : _history.positionFor(item);
  }

  @override
  Duration? get duration =>
      (_ready ? _player.duration : null) ?? episode?.duration;
  @override
  double get speed => _history.speed;
  @override
  List<ResumePoint> get resumable => _history.resumable;
  @override
  bool get playing =>
      _error == null &&
      _ready &&
      _player.playing &&
      _player.processingState != ProcessingState.completed;
  @override
  bool get loading =>
      _loading ||
      (playing && _player.processingState == ProcessingState.buffering);
  @override
  String? get error => _error;

  Future<void> _run(Future<void> Function() task) {
    final generation = _generation;
    return _commands = _commands
        .then((_) async {
          if (!_closed) await task();
        })
        .catchError((Object error, StackTrace trace) {
          if (_current(generation)) _fail('播放控制失败，请点击播放重试。');
        });
  }

  @override
  Future<void> select(Episode item) => _open(item, autoplay: true);

  Future<void> _open(
    Episode item, {
    required bool autoplay,
    bool retry = false,
  }) async {
    if (_closed) return;
    if (!retry &&
        episode?.id == item.id &&
        (_pending || _ready) &&
        _error == null) {
      if (autoplay) await play();
      return;
    }
    final generation = ++_generation;
    _record(force: true);
    _wantsPlay = autoplay;
    _source = null;
    _episode = item;
    _error = null;
    _loading = true;
    _pending = true;
    _savedAt = null;
    _history.select(item);
    _listening.interrupt();
    unawaited(_history.write());
    _changed();
    unawaited(
      _run(() async {
        if (generation == _generation) await _player.stop();
      }),
    );
    try {
      final url = await _catalog.resolveAudio(item.audio);
      if (!_current(generation)) return;
      await _run(() async {
        if (!_current(generation)) return;
        try {
          final resume = _history.positionFor(item);
          final length = await _player
              .setUrl(url.toString(), initialPosition: resume)
              .timeout(const Duration(seconds: 18));
          if (length != null && resume >= length) {
            await _player.seek(Duration.zero);
          }
          if (!_current(generation)) return;
          await _player.setSpeed(speed);
          if (!_current(generation)) return;
          _source = item;
          _loading = false;
          _pending = false;
          _changed();
          if (_wantsPlay) _start(generation);
        } on Object {
          await _player.stop();
          if (_current(generation)) _fail('音频加载失败，请检查网络后重试。');
        }
      });
    } on CatalogError catch (error) {
      if (_current(generation)) _fail(error.message);
    } on Object {
      if (_current(generation)) _fail('音频加载失败，请稍后重试。');
    }
  }

  bool _current(int generation) => !_closed && generation == _generation;

  void _start(int generation) {
    unawaited(
      _player.play().catchError((Object error, StackTrace trace) {
        if (_current(generation)) _fail('暂时无法播放，请稍后重试。');
      }),
    );
  }

  @override
  Future<void> play() async {
    final item = episode;
    if (item == null || _closed) return;
    _wantsPlay = true;
    if (_pending) return;
    if (!_ready || _error != null) {
      await _open(item, autoplay: true, retry: true);
      return;
    }
    final generation = _generation;
    await _run(() async {
      if (!_current(generation) || !_wantsPlay || !_ready) return;
      if (_player.processingState == ProcessingState.completed) {
        await _player.seek(Duration.zero);
      }
      if (_current(generation) && _wantsPlay) _start(generation);
    });
  }

  @override
  Future<void> pause() async {
    _wantsPlay = false;
    final generation = _generation;
    await _run(() async {
      if (!_current(generation) || !_ready || _wantsPlay) return;
      await _player.pause();
      await flush();
    });
  }

  Future<void> stop() async {
    ++_generation;
    _listening.interrupt();
    _wantsPlay = false;
    _record(force: true);
    _source = null;
    _loading = false;
    _pending = false;
    _changed();
    await _run(_player.stop);
  }

  @override
  Future<void> seek(Duration value) async {
    final generation = _generation;
    await _run(() async {
      final item = episode;
      if (!_current(generation) || item == null || _pending || _error != null) {
        return;
      }
      final max = duration;
      final next = value.isNegative
          ? Duration.zero
          : max != null && value > max
          ? max
          : value;
      if (_ready) {
        _listening.interrupt();
        _seeking = true;
        try {
          await _player.seek(next);
        } finally {
          _seeking = false;
          _listening.interrupt();
        }
        _changed();
        await flush();
      } else {
        _history.remember(item, next);
        _changed();
        await _history.write();
      }
    });
  }

  @override
  Future<void> setSpeed(double value) async {
    if (!playbackRates.contains(value)) return;
    _listening.interrupt();
    _history.speed = value;
    _changed();
    unawaited(_history.write());
    await _run(() async {
      if (_ready) await _player.setSpeed(speed);
    });
  }

  void _onState(PlayerState state) {
    if (!state.playing || state.processingState != ProcessingState.ready) {
      _listening.interrupt();
    }
    if (!_ready) return;
    if (!state.playing || state.processingState == ProcessingState.completed) {
      _record(force: true);
    }
    _changed();
  }

  void _onPosition() {
    if (!_ready) return;
    if (playing) _record();
    final item = _episode;
    if (item != null &&
        playing &&
        !_seeking &&
        _player.processingState == ProcessingState.ready) {
      final qualified = _listening.observe(
        episodeId: item.id,
        wall: _monotonic.elapsed,
        position: _player.position,
        speed: _player.speed,
      );
      if (qualified) onEffectiveListening?.call(item);
    }
    _changed();
  }

  void _record({bool force = false}) {
    final item = episode;
    if (item == null || !_ready) return;
    final now = DateTime.now();
    if (!force &&
        _savedAt != null &&
        now.difference(_savedAt!) < const Duration(seconds: 2)) {
      return;
    }
    _savedAt = now;
    final completed = _player.processingState == ProcessingState.completed;
    _history.remember(item, completed ? Duration.zero : _player.position);
    unawaited(_history.write());
  }

  @override
  Future<void> flush() async {
    _record(force: true);
    await _history.write();
  }

  void _fail(String message) {
    _error = message;
    _loading = false;
    _pending = false;
    _changed();
  }

  void _changed() {
    if (!_closed) notifyListeners();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    ++_generation;
    await flush();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _player.dispose();
    super.dispose();
  }
}

class PodcastAudioHandler extends BaseAudioHandler {
  PodcastAudioHandler(this.player) {
    player.addListener(_publish);
    _publish();
  }

  final PodcastPlayback player;
  Episode? _publishedEpisode;
  Duration? _publishedDuration;

  void _publish() {
    final item = player.episode;
    final length = player.duration;
    if (item != _publishedEpisode || length != _publishedDuration) {
      _publishedEpisode = item;
      _publishedDuration = length;
      mediaItem.add(
        item == null
            ? null
            : MediaItem(
                id: item.id,
                title: item.title,
                album: item.show,
                artUri: item.art,
                duration: length,
              ),
      );
    }
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.rewind,
          player.playing ? MediaControl.pause : MediaControl.play,
          MediaControl.fastForward,
        ],
        systemActions: const {MediaAction.seek},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: item == null || (!player._ready && !player.loading)
            ? AudioProcessingState.idle
            : player.loading
            ? AudioProcessingState.buffering
            : AudioProcessingState.ready,
        playing: player.playing,
        updatePosition: player.position,
        bufferedPosition: player._ready
            ? player._player.bufferedPosition
            : player.position,
        speed: player.speed,
        errorMessage: player.error,
      ),
    );
  }

  @override
  Future<void> play() => player.play();
  @override
  Future<void> pause() => player.pause();
  @override
  Future<void> stop() => player.stop();
  @override
  Future<void> seek(Duration position) => player.seek(position);
  @override
  Future<void> rewind() => seek(player.position - const Duration(seconds: 15));
  @override
  Future<void> fastForward() =>
      seek(player.position + const Duration(seconds: 30));
  @override
  Future<void> setSpeed(double speed) => player.setSpeed(speed);

  @override
  Future<void> onTaskRemoved() async {
    await player.flush();
    if (!player.playing) await player.stop();
  }
}

Future<Playback> initializePlayback(
  Catalog catalog, {
  void Function(Episode)? onEffectiveListening,
}) async {
  final history = PlaybackHistory(SharedPreferencesAsync());
  await history.read();
  final player = PodcastPlayback(
    catalog,
    history,
    onEffectiveListening: onEffectiveListening,
  );
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.speech());
  await AudioService.init(
    builder: () => PodcastAudioHandler(player),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'app.shiyin.podcast.playback',
      androidNotificationChannelName: '拾音播客播放',
      androidStopForegroundOnPause: false,
      rewindInterval: Duration(seconds: 15),
      fastForwardInterval: Duration(seconds: 30),
    ),
  );
  return player;
}

String formatPlaybackTime(Duration time) {
  final seconds = time.inSeconds.clamp(0, 8640000);
  final hours = seconds ~/ 3600;
  final minutes = (seconds ~/ 60) % 60;
  final remainder = (seconds % 60).toString().padLeft(2, '0');
  return hours == 0
      ? '$minutes:$remainder'
      : '$hours:${minutes.toString().padLeft(2, '0')}:$remainder';
}
