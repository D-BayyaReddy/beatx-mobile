import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:app/offline_audio_cache.dart';
import 'package:app/audio_handler.dart';
import 'package:audio_service/audio_service.dart';

Uint8List tone() {
  const samples = 44100 * 5;
  final data = ByteData(44 + samples * 2);
  void text(int offset, String value) {
    for (var i = 0; i < value.length; i++) {
      data.setUint8(offset + i, value.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  data.setUint32(4, data.lengthInBytes - 8, Endian.little);
  text(8, 'WAVEfmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, 44100, Endian.little);
  data.setUint32(28, 88200, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  text(36, 'data');
  data.setUint32(40, samples * 2, Endian.little);
  for (var i = 0; i < samples; i++) {
    data.setInt16(
      44 + i * 2,
      (sin(i * 2 * pi * 440 / 44100) * 2000).round(),
      Endian.little,
    );
  }
  return data.buffer.asUint8List();
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const MaterialApp(
      home: Scaffold(
        body: Center(
          child: Text('BeatX isolated audio probe — see device logs'),
        ),
      ),
    ),
  );
  final root = await getTemporaryDirectory();
  final directory = await Directory('${root.path}/probe').createTemp();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  var online = true;
  final bytes = tone();
  server.listen((request) async {
    request.response.statusCode = online ? 200 : 503;
    request.response.headers.contentType = ContentType('audio', 'wav');
    if (online) request.response.add(bytes);
    await request.response.close();
  });
  final origin = 'http://127.0.0.1:${server.port}';
  final cache = OfflineAudioCache(directory, allowedOrigins: {origin});
  final urls = List.generate(6, (i) => '$origin/$i.wav');
  await cache.updateQueue(urls);
  online = false;
  final player = AudioPlayer();
  final handler = await AudioService.init(
    builder: () => MyAudioHandler(player: player, cache: cache),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.beatx.probe.audio',
      androidNotificationChannelName: 'BeatX probe',
      androidNotificationIcon: 'drawable/ic_stat_beatx',
    ),
  );
  debugPrint(
    'BEATX_PROBE cached six; server offline; beginning 30 seconds playback',
  );
  for (var i = 0; i < urls.length; i++) {
    final file = await cache.get(urls[i]);
    if (file == null) throw StateError('Missing cache $i');
    unawaited(handler.playMediaItem(MediaItem(id: urls[i], title: 'Probe $i')));
    await player.processingStateStream
        .firstWhere((state) => state == ProcessingState.completed)
        .timeout(const Duration(seconds: 15));
    debugPrint(
      'BEATX_PROBE track $i completed at ${player.position.inMilliseconds}ms',
    );
  }
  online = true;
  await cache.updateQueue(['$origin/reconnected.wav']);
  debugPrint(
    'BEATX_PROBE reconnect ${await cache.get('$origin/reconnected.wav') != null}',
  );
  await handler.stop();
  await server.close(force: true);
  debugPrint('BEATX_PROBE COMPLETE');
}
