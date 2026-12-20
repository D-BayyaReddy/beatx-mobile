import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'offline_audio_cache.dart';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

Future<AudioHandler> initAudioService() async {
  final session = await AudioSession.instance;
  await session.configure(AudioSessionConfiguration.music());

  final root = await getTemporaryDirectory();
  final directory = Directory('${root.path}/beatx-audio');
  if (await directory.exists()) await directory.delete(recursive: true);
  final cache = OfflineAudioCache(
    directory,
    allowedOrigins: const String.fromEnvironment(
      'BEATX_CACHE_ORIGINS',
    ).split(',').where((s) => s.isNotEmpty).toSet(),
  );
  return await AudioService.init(
    builder: () => MyAudioHandler(cache: cache),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.beatx.app.channel.audio',
      androidNotificationChannelName: 'Music Playback',
      androidNotificationIcon: 'drawable/ic_stat_beatx',
      androidNotificationOngoing: true,
      androidShowNotificationBadge: true,
    ),
  );
}

/// Full-featured audio handler backed by just_audio.
class MyAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  final AudioPlayer _player;
  final OfflineAudioCache? cache;
  int _loadGeneration = 0;
  bool _loading = false;
  bool _wantsPlayback = false;

  MyAudioHandler({AudioPlayer? player, this.cache})
    : _player = player ?? AudioPlayer() {
    // Forward player events to audio_service
    _player.playbackEventStream.map(_transformEvent).pipe(playbackState);
  }

  // Getter to expose the underlying AudioPlayer
  AudioPlayer get player => _player;

  // Load a new media item and play it
  @override
  Future<void> playMediaItem(MediaItem mediaItem) async {
    final generation = ++_loadGeneration;
    _wantsPlayback = true;
    _loading = true;
    this.mediaItem.add(mediaItem);
    try {
      final cached = cache == null ? null : await cache!.download(mediaItem.id);
      if (generation != _loadGeneration) return;
      final duration = await _player.setAudioSource(
        AudioSource.uri(cached?.uri ?? Uri.parse(mediaItem.id)),
      );
      if (generation != _loadGeneration) {
        return;
      }
      _loading = false;
      if (duration != null) {
        this.mediaItem.add(mediaItem.copyWith(duration: duration));
      }
      if (_wantsPlayback) {
        await _player.play();
      }
    } catch (e) {
      if (generation == _loadGeneration) {
        _loading = false;
      }
      debugPrint("Error loading audio source in Flutter: $e");
    }
  }

  @override
  Future<void> play() {
    _wantsPlayback = true;
    return _loading ? Future<void>.value() : _player.play();
  }

  @override
  Future<void> pause() {
    _wantsPlayback = false;
    return _player.pause();
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> stop() {
    _wantsPlayback = false;
    _loading = false;
    ++_loadGeneration;
    return _player.stop();
  }

  // Custom callback hooks that can be set by the UI to trigger next/prev on the WebView
  Future<void> Function()? onNextCallback;
  Future<void> Function()? onPrevCallback;
  Future<void> Function()? onLikeCallback;

  @override
  Future<void> skipToNext() async {
    if (onNextCallback != null) {
      await onNextCallback!();
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (onPrevCallback != null) {
      await onPrevCallback!();
    }
  }

  @override
  Future<void> customAction(String name, [Map<String, dynamic>? extras]) async {
    if (name == 'like') {
      if (onLikeCallback != null) {
        await onLikeCallback!();
      }
    }
  }

  // Transform just_audio events to audio_service events
  PlaybackState _transformEvent(PlaybackEvent event) {
    return PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (_player.playing) MediaControl.pause else MediaControl.play,
        MediaControl.stop,
        MediaControl.skipToNext,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
      },
      androidCompactActionIndices: const [0, 1, 3],
      processingState: const {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[_player.processingState]!,
      playing: _player.playing,
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: event.currentIndex,
    );
  }
}

/// Fallback no-op handler used when AudioService.init() fails.
/// Keeps the app alive so the WebView can still play audio via HTML5.
class NoOpAudioHandler extends BaseAudioHandler {
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> skipToNext() async {}
  @override
  Future<void> skipToPrevious() async {}
}
