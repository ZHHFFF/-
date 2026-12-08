import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog.dart';
import 'topics.dart';

class FollowedShow {
  const FollowedShow({
    required this.title,
    required this.author,
    required this.feed,
    this.topic,
    this.appleId,
  });

  final String title;
  final String author;
  final Uri feed;
  final PodcastTopic? topic;
  final int? appleId;

  Map<String, Object?> toJson() => {
    'title': title,
    'author': author,
    'feed': feed.toString(),
    'topic': topic?.name,
    'appleId': appleId,
  };

  static FollowedShow? fromJson(Object? value) {
    if (value is! Map ||
        value['feed'] is! String ||
        value['title'] is! String ||
        value['author'] is! String) {
      return null;
    }
    final feed = httpsUrl(value['feed'] as String);
    if (feed == null) return null;
    return FollowedShow(
      title: value['title'] as String,
      author: value['author'] as String,
      feed: feed,
      topic: PodcastTopic.fromKey(value['topic']),
      appleId: value['appleId'] is int ? value['appleId'] as int : null,
    );
  }
}

class UserLibrary extends ChangeNotifier {
  UserLibrary([this._preferences]);

  static const key = 'shiyin.library.v1';
  static const _limit = 100;
  final SharedPreferencesAsync? _preferences;
  final _follows = <Uri, FollowedShow>{};
  final _favorites = <String, Episode>{};
  final _interests = <PodcastTopic>{};
  final _listened = <String, PodcastTopic>{};
  Future<void> _pendingWrites = Future.value();
  bool _useListening = true;
  bool _disposed = false;
  bool _saveFailed = false;

  List<FollowedShow> get follows =>
      _follows.values.toList(growable: false).reversed.toList();
  List<Episode> get favorites =>
      _favorites.values.toList(growable: false).reversed.toList();
  Set<PodcastTopic> get interests => Set.unmodifiable(_interests);
  bool get useListening => _useListening;
  bool get hasListeningSignals => _listened.isNotEmpty;
  bool get saveFailed => _saveFailed;
  Future<void> get pendingWrites => _pendingWrites;

  bool followsFeed(Uri feed) => _follows.containsKey(canonicalFeed(feed));
  bool isFavorite(String id) => _favorites.containsKey(id);
  int followCount(PodcastTopic topic) =>
      _follows.values.where((item) => item.topic == topic).length;
  int listenCount(PodcastTopic topic) => _useListening
      ? _listened.values.where((value) => value == topic).length
      : 0;

  Future<void> restore() async {
    try {
      final serialized = await _preferences?.getString(key);
      if (serialized == null) return;
      final value = jsonDecode(serialized);
      if (value is! Map) return;
      _useListening = value['useListening'] != false;
      final followRows = value['follows'];
      if (followRows is List) {
        for (final row in followRows.take(_limit)) {
          final item = FollowedShow.fromJson(row);
          if (item != null) _follows[canonicalFeed(item.feed)] = item;
        }
      }
      final favoriteRows = value['favorites'];
      if (favoriteRows is List) {
        for (final row in favoriteRows.take(_limit)) {
          final item = Episode.fromJson(row);
          if (item != null) _favorites[item.id] = item;
        }
      }
      final interested = value['interests'];
      if (interested is List) {
        for (final key in interested.take(PodcastTopic.values.length)) {
          final topic = PodcastTopic.fromKey(key);
          if (topic != null && topic != PodcastTopic.other) {
            _interests.add(topic);
          }
        }
      }
      final listened = value['listened'];
      if (listened is Map) {
        for (final row in listened.entries.take(_limit)) {
          final topic = PodcastTopic.fromKey(row.value);
          if (row.key is String &&
              topic != null &&
              topic != PodcastTopic.other) {
            _listened[row.key as String] = topic;
          }
        }
      }
    } on Exception {
      // The library remains usable when the device store is unavailable.
    }
    _notify();
  }

  void toggleFollow(FollowedShow show) {
    final id = canonicalFeed(show.feed);
    if (_follows.remove(id) == null) {
      _follows[id] = show;
      _trim(_follows);
    }
    _commit();
  }

  void toggleFavorite(Episode episode) {
    if (_favorites.remove(episode.id) == null) {
      _favorites[episode.id] = episode;
      _trim(_favorites);
    }
    _commit();
  }

  void toggleInterest(PodcastTopic topic) {
    if (topic == PodcastTopic.other) return;
    if (!_interests.remove(topic)) _interests.add(topic);
    _commit();
  }

  void setUseListening(bool value) {
    if (_useListening == value) return;
    _useListening = value;
    _commit();
  }

  void clearListening() {
    if (_listened.isEmpty) return;
    _listened.clear();
    _commit();
  }

  void recordEffective(Episode item) {
    final topic = item.topic;
    if (!_useListening ||
        topic == null ||
        topic == PodcastTopic.other ||
        _listened.containsKey(item.id)) {
      return;
    }
    _listened[item.id] = topic;
    _trim(_listened);
    _commit();
  }

  void _trim<K, V>(Map<K, V> values) {
    if (values.length > _limit) values.remove(values.keys.first);
  }

  void _commit() {
    _notify();
    final preferences = _preferences;
    if (preferences == null) return;
    final snapshot = jsonEncode({
      'follows': _follows.values.map((item) => item.toJson()).toList(),
      'favorites': _favorites.values.map((item) => item.toJson()).toList(),
      'interests': _interests.map((topic) => topic.name).toList(),
      'useListening': _useListening,
      'listened': _listened.map((id, topic) => MapEntry(id, topic.name)),
    });
    _pendingWrites = _pendingWrites.then((_) async {
      var failed = false;
      try {
        await preferences.setString(key, snapshot);
      } on Exception {
        failed = true;
      }
      if (_saveFailed != failed) {
        _saveFailed = failed;
        _notify();
      }
    });
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
