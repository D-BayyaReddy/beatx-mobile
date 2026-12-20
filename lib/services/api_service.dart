import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';

class ApiConfig {
  static const String baseUrl = "https://saavn.sumit.co/api";

  static const Map<String, String> endpoints = {
    'globalSearch': "/search",
    'searchSongs': "/search/songs",
    'searchAlbums': "/search/albums",
    'searchArtists': "/search/artists",
    'searchPlaylists': "/search/playlists",
    'getSong': "/songs",
    'getAlbum': "/albums",
    'getArtist': "/artists",
    'getPlaylist': "/playlists",
  };
}

class ApiService {
  static String decodeEntities(String text) {
    return text
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&#039;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }

  static dynamic cleanResponseData(dynamic data) {
    if (data is String) return decodeEntities(data);
    if (data is List) {
      return data.map((item) => cleanResponseData(item)).toList();
    }
    if (data is Map<String, dynamic>) {
      final Map<String, dynamic> cleaned = {};
      data.forEach((key, value) {
        cleaned[key] = cleanResponseData(value);
      });
      return cleaned;
    }
    return data;
  }

  static Future<dynamic> fetchApi(
    String endpoint, {
    Map<String, dynamic>? params,
  }) async {
    try {
      final queryParams = <String, String>{};

      if (params != null) {
        params.forEach((key, value) {
          if (value != null && value.toString().isNotEmpty) {
            queryParams[key] = value.toString();
          }
        });
      }

      final uri = Uri.parse(
        '${ApiConfig.baseUrl}$endpoint',
      ).replace(queryParameters: queryParams);

      debugPrint("API Request: $uri");
      final response = await http.get(uri);

      if (response.statusCode != 200) {
        throw Exception("API Error: ${response.statusCode}");
      }

      final data = json.decode(response.body);

      if (data['success'] == false) {
        throw Exception("API returned unsuccessful response");
      }

      final returnData = data['data'] ?? data;
      return cleanResponseData(returnData);
    } catch (e) {
      debugPrint("API Request Failed: $e");
      rethrow;
    }
  }

  static Future<dynamic> searchSongs(
    String query, {
    int page = 0,
    int limit = 10,
  }) {
    return fetchApi(
      ApiConfig.endpoints['searchSongs']!,
      params: {'query': query, 'page': page, 'limit': limit},
    );
  }

  static Future<dynamic> getSong(String id) {
    return fetchApi(ApiConfig.endpoints['getSong']!, params: {'ids': id});
  }

  static Future<dynamic> searchPlaylists(
    String query, {
    int page = 0,
    int limit = 10,
  }) {
    return fetchApi(
      ApiConfig.endpoints['searchPlaylists']!,
      params: {'query': query, 'page': page, 'limit': limit},
    );
  }

  static Future<dynamic> searchAlbums(
    String query, {
    int page = 0,
    int limit = 10,
  }) {
    return fetchApi(
      ApiConfig.endpoints['searchAlbums']!,
      params: {'query': query, 'page': page, 'limit': limit},
    );
  }

  static Future<dynamic> getAlbum(String id) {
    return fetchApi(ApiConfig.endpoints['getAlbum']!, params: {'id': id});
  }

  static Future<dynamic> getPlaylist(String id) {
    return fetchApi(ApiConfig.endpoints['getPlaylist']!, params: {'id': id});
  }

  static Future<dynamic> searchArtists(
    String query, {
    int page = 0,
    int limit = 10,
  }) {
    return fetchApi(
      ApiConfig.endpoints['searchArtists']!,
      params: {'query': query, 'page': page, 'limit': limit},
    );
  }

  static Future<dynamic> getArtist(String id) {
    return fetchApi(ApiConfig.endpoints['getArtist']!, params: {'id': id});
  }

  static String? getBestImage(dynamic images) {
    if (images == null) return null;
    if (images is String) return images;

    if (images is List) {
      if (images.isEmpty) return null;

      const qualityOrder = [
        "500x500",
        "150x150",
        "50x50",
        "128x128",
        "320x320",
      ];
      for (final quality in qualityOrder) {
        final image = images.firstWhere(
          (img) => img is Map && img['quality'] == quality,
          orElse: () => null,
        );
        if (image != null) {
          return image['link'] ?? image['url'];
        }
      }
      final fallback = images.last;
      if (fallback is Map) {
        return fallback['link'] ?? fallback['url'];
      }
    }
    return null;
  }

  static String? getBestDownloadUrl(dynamic downloadUrls) {
    if (downloadUrls == null) return null;
    if (downloadUrls is String) return downloadUrls;

    if (downloadUrls is List) {
      if (downloadUrls.isEmpty) return null;

      const qualityOrder = ["320kbps", "160kbps", "96kbps", "48kbps", "12kbps"];
      for (final quality in qualityOrder) {
        final urlObj = downloadUrls.firstWhere(
          (u) =>
              u is Map &&
              (u['quality'] == quality ||
                  u['quality'] == quality.replaceAll('kbps', '')),
          orElse: () => null,
        );
        if (urlObj != null) {
          return urlObj['link'] ?? urlObj['url'];
        }
      }

      final fallback = downloadUrls.last;
      if (fallback is Map) {
        return fallback['link'] ?? fallback['url'];
      }
    }
    return null;
  }

  static String formatDuration(dynamic secondsInput) {
    if (secondsInput == null) return "0:00";

    double seconds = 0;
    if (secondsInput is num) {
      seconds = secondsInput.toDouble();
    } else if (secondsInput is String) {
      seconds = double.tryParse(secondsInput) ?? 0;
    }

    int mins = (seconds / 60).floor();
    int secs = (seconds % 60).floor();
    return "$mins:${secs.toString().padLeft(2, '0')}";
  }

  static String extractPrimaryArtists(dynamic artists) {
    if (artists == null) return "Unknown Artist";
    if (artists is String) return artists;

    if (artists is Map && artists['primary'] is List) {
      return (artists['primary'] as List).map((a) => a['name']).join(", ");
    }

    if (artists is List) {
      return artists.map((a) => a is Map ? a['name'] : a.toString()).join(", ");
    }

    if (artists is Map && artists['all'] is List) {
      final all = artists['all'] as List;
      final singers = all
          .where((a) => a is Map && a['role'] == "singer")
          .toList();
      if (singers.isNotEmpty) {
        return singers.map((a) => a['name']).join(", ");
      }
      return all.map((a) => a is Map ? a['name'] : a.toString()).join(", ");
    }

    return "Unknown Artist";
  }
}
