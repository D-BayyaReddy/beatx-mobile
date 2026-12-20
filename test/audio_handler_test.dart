import 'dart:async';

import 'package:app/audio_handler.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

class FakePlayer implements AudioPlayer {
  final events = StreamController<PlaybackEvent>.broadcast();
  final loads = <Completer<Duration?>>[];
  int plays = 0;
  int pauses = 0;
  int stops = 0;
  @override
  Stream<PlaybackEvent> get playbackEventStream => events.stream;
  @override
  Future<Duration?> setAudioSource(
    AudioSource source, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) {
    final load = Completer<Duration?>();
    loads.add(load);
    return load.future;
  }

  @override
  Future<void> play() async {
    plays++;
  }

  @override
  Future<void> pause() async {
    pauses++;
  }

  @override
  Future<void> stop() async {
    stops++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('pause during load suppresses playback', () async {
    final player = FakePlayer();
    final handler = MyAudioHandler(player: player);
    final future = handler.playMediaItem(
      const MediaItem(id: 'https://example.com/a', title: 'A'),
    );
    await handler.pause();
    player.loads.single.complete(const Duration(seconds: 42));
    await future;
    expect(player.plays, 0);
    expect(player.pauses, 1);
    expect(handler.mediaItem.value?.duration, const Duration(seconds: 42));
    await player.events.close();
  });
  test('stop invalidates a pending load', () async {
    final player = FakePlayer();
    final handler = MyAudioHandler(player: player);
    final future = handler.playMediaItem(
      const MediaItem(id: 'https://example.com/a', title: 'A'),
    );
    await handler.stop();
    player.loads.single.complete(const Duration(seconds: 42));
    await future;
    expect(player.plays, 0);
    expect(player.stops, 1);
    expect(handler.mediaItem.value?.duration, isNull);
    await player.events.close();
  });
  test('resume during load restores playback intent', () async {
    final player = FakePlayer();
    final handler = MyAudioHandler(player: player);
    final future = handler.playMediaItem(
      const MediaItem(id: 'https://example.com/a', title: 'A'),
    );
    await handler.pause();
    await handler.play();
    expect(player.plays, 0);
    player.loads.single.complete(const Duration(seconds: 42));
    await future;
    expect(player.plays, 1);
    await player.events.close();
  });

  test('newer load wins over older completion', () async {
    final player = FakePlayer();
    final handler = MyAudioHandler(player: player);
    final first = handler.playMediaItem(
      const MediaItem(id: 'https://example.com/a', title: 'A'),
    );
    final second = handler.playMediaItem(
      const MediaItem(id: 'https://example.com/b', title: 'B'),
    );
    player.loads[1].complete(const Duration(seconds: 22));
    await second;
    player.loads[0].complete(const Duration(seconds: 99));
    await first;
    expect(player.plays, 1);
    expect(handler.mediaItem.value?.id, 'https://example.com/b');
    expect(handler.mediaItem.value?.duration, const Duration(seconds: 22));
    await player.events.close();
  });
}
