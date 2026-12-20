import 'dart:convert';
import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';
import 'audio_handler.dart';

/// Dispatches the WebView JSON protocol to native playback.
Future<void> dispatchAudioMessage(
  String rawMessage,
  MyAudioHandler handler,
) async {
  final data = jsonDecode(rawMessage);
  if (data['action'] == 'cacheQueue') {
    final urls = (data['urls'] as List).whereType<String>().take(6).toList();
    await handler.cache?.updateQueue(urls);
  } else if (data['action'] == 'play') {
    final mediaItem = MediaItem(
      id: data['url'],
      album: 'Saavn Music',
      title: data['title'] ?? 'Unknown Title',
      artist: data['artist'] ?? 'Unknown Artist',
      artUri: Uri.parse(data['image'] ?? 'https://via.placeholder.com/150'),
      duration: Duration(milliseconds: data['duration'] ?? 0),
    );
    await handler.playMediaItem(mediaItem);
  } else if (data['action'] == 'pause') {
    await handler.pause();
  } else if (data['action'] == 'stop') {
    await handler.stop();
  } else if (data['action'] == 'resume') {
    await handler.play();
  } else if (data['action'] == 'seek') {
    final double positionSeconds = data['position'].toDouble();
    await handler.seek(
      Duration(milliseconds: (positionSeconds * 1000).round()),
    );
  } else if (data['action'] == 'loop') {
    final bool loopEnabled = data['loop'] == true;
    await handler.player.setLoopMode(loopEnabled ? LoopMode.one : LoopMode.off);
  }
}
