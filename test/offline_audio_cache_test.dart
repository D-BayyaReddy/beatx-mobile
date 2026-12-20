import 'dart:io';
import 'package:app/offline_audio_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'current plus five survive outage, queue eviction and reconnect',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'beatx-cache-test',
      );
      addTearDown(() => directory.delete(recursive: true));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var online = true;
      var requests = 0;
      server.listen((request) async {
        requests++;
        request.response.statusCode = online ? 200 : 503;
        request.response.headers.contentType = ContentType('audio', 'wav');
        if (online) request.response.add(List.filled(128, 1));
        await request.response.close();
      });
      addTearDown(() => server.close(force: true));
      final origin = 'http://127.0.0.1:${server.port}';
      final cache = OfflineAudioCache(directory, allowedOrigins: {origin});
      final urls = List.generate(7, (index) => '$origin/$index.wav');
      await cache.updateQueue(urls);
      expect(requests, 6);
      online = false;
      for (final url in urls.take(6)) {
        expect(await cache.download(url), isNotNull);
      }
      expect(requests, 6);
      expect(await cache.get(urls[6]), isNull);
      await cache.updateQueue([urls[5], urls[6]]);
      expect(await cache.get(urls[0]), isNull);
      expect(await cache.get(urls[6]), isNull);
      online = true;
      await cache.updateQueue([urls[5], urls[6]]);
      expect(await cache.get(urls[6]), isNotNull);
      expect(await directory.list().length, 2);
    },
  );

  test(
    'unapproved origins, no-store, oversize and byte budget are respected',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'beatx-cache-policy',
      );
      addTearDown(() => directory.delete(recursive: true));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response.headers.contentType = ContentType('audio', 'wav');
        if (request.uri.path == '/private') {
          request.response.headers.set('Cache-Control', 'no-store');
        }
        request.response.add(
          List.filled(request.uri.path == '/large' ? 300 : 100, 1),
        );
        await request.response.close();
      });
      addTearDown(() => server.close(force: true));
      final origin = 'http://127.0.0.1:${server.port}';
      final blocked = OfflineAudioCache(directory, allowedOrigins: {});
      await blocked.updateQueue(['$origin/a']);
      expect(await blocked.get('$origin/a'), isNull);
      final cache = OfflineAudioCache(
        directory,
        allowedOrigins: {origin},
        maxTrackBytes: 200,
        maxBytes: 150,
      );
      await cache.updateQueue([
        '$origin/private',
        '$origin/large',
        '$origin/a',
        '$origin/b',
      ]);
      expect(await cache.get('$origin/private'), isNull);
      expect(await cache.get('$origin/large'), isNull);
      expect(await cache.get('$origin/a'), isNotNull);
      expect(await cache.get('$origin/b'), isNull);
      expect(await directory.list().length, 1);
    },
  );
}
