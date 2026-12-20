import 'dart:async';
import 'dart:io';

/// Session-only cache for explicitly licensed origins. Never caches by default.
class OfflineAudioCache {
  OfflineAudioCache(
    this.directory, {
    required this.allowedOrigins,
    this.maxBytes = 160 * 1024 * 1024,
    this.maxTrackBytes = 24 * 1024 * 1024,
  });
  final Directory directory;
  final Set<String> allowedOrigins;
  final int maxBytes, maxTrackBytes;
  final Map<String, File> _files = {};
  final Map<String, DateTime> _expires = {};
  final Map<String, Future<File?>> _pending = {};
  Set<String> _wanted = {};
  int _generation = 0, _serial = 0;

  Future<File?> get(String url) async {
    final file = _files[url];
    final expiry = _expires[url];
    if (file != null && expiry != null && !DateTime.now().isBefore(expiry)) {
      _files.remove(url);
      _expires.remove(url);
      if (await file.exists()) await file.delete();
      return null;
    }
    return file != null && await file.exists() ? file : null;
  }

  Future<void> updateQueue(List<String> urls) async {
    final generation = ++_generation;
    _wanted = urls.take(6).toSet();
    for (final url in _files.keys.toList()) {
      if (!_wanted.contains(url)) {
        final obsolete = _files.remove(url);
        _expires.remove(url);
        if (obsolete != null && await obsolete.exists()) {
          await obsolete.delete();
        }
      }
    }
    for (final url in _wanted.toList()) {
      if (generation != _generation) return;
      await download(url);
    }
  }

  Future<File?> download(String url) {
    return _pending.putIfAbsent(url, () => _load(url));
  }

  Future<File?> _load(String url) async {
    try {
      return await get(url) ?? await _download(url);
    } finally {
      _pending.remove(url);
    }
  }

  Future<File?> _download(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !_wanted.contains(url) ||
        !['https', 'http'].contains(uri.scheme) ||
        !allowedOrigins.contains(uri.origin)) {
      return null;
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    File? partial;
    IOSink? sink;
    final timer = Timer(
      const Duration(seconds: 20),
      () => client.close(force: true),
    );
    try {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      final response = await request.close();
      final policy =
          response.headers.value('cache-control')?.toLowerCase() ?? '';
      final mime = response.headers.contentType?.mimeType ?? '';
      final age = int.tryParse(response.headers.value('age') ?? '') ?? 0;
      final maxAge = RegExp(r'max-age\s*=\s*"?(\d+)').firstMatch(policy);
      var expiry = DateTime.now().add(const Duration(minutes: 30));
      if (maxAge != null) {
        final sourceExpiry = DateTime.now().add(
          Duration(seconds: int.parse(maxAge[1]!) - age),
        );
        if (sourceExpiry.isBefore(expiry)) expiry = sourceExpiry;
      } else if (response.headers.value('expires') != null) {
        final sourceExpiry = HttpDate.parse(response.headers.value('expires')!);
        if (sourceExpiry.isBefore(expiry)) expiry = sourceExpiry;
      }
      if (response.statusCode != 200 ||
          !DateTime.now().isBefore(expiry) ||
          policy.contains('no-store') ||
          policy.contains('no-cache') ||
          !mime.startsWith('audio/') ||
          response.contentLength > maxTrackBytes) {
        return null;
      }
      await directory.create(recursive: true);
      partial = File('${directory.path}/${_serial++}.audio');
      sink = partial.openWrite();
      var bytes = 0;
      await for (final chunk in response) {
        bytes += chunk.length;
        if (bytes > maxTrackBytes) {
          throw const FormatException('Track exceeds cache limit');
        }
        sink.add(chunk);
      }
      await sink.close();
      sink = null;
      if (bytes == 0 ||
          (response.contentLength >= 0 && bytes != response.contentLength) ||
          !_wanted.contains(url)) {
        return null;
      }
      var total = bytes;
      for (final file in _files.values) {
        total += await file.length();
      }
      if (total > maxBytes) return null;
      _files[url] = partial;
      _expires[url] = expiry;
      partial = null;
      return _files[url];
    } catch (_) {
      return null;
    } finally {
      timer.cancel();
      client.close(force: true);
      await sink?.close();
      if (partial != null && await partial.exists()) await partial.delete();
    }
  }
}
