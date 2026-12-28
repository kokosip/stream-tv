import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'safe_http_client.dart';
import 'remote_config_service.dart';

class IdlixApiService {
  static final IdlixApiService _instance = IdlixApiService._internal();
  factory IdlixApiService() => _instance;
  IdlixApiService._internal();

  String get _baseUrl {
    var url = RemoteConfigService.instance.idlixBaseUrl.trim();
    if (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  static const String _defaultUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  Map<String, String> get _defaultHeaders => {
        'User-Agent': _defaultUserAgent,
        'Referer': '$_baseUrl/',
        'Origin': _baseUrl,
        'Accept': 'application/json',
      };

  String _formatTmdbImage(String? path, {String size = 'w342'}) {
    if (path == null || path.trim().isEmpty) return '';
    final clean = path.trim();
    if (clean.startsWith('http://') || clean.startsWith('https://')) return clean;
    return 'https://image.tmdb.org/t/p/$size$clean';
  }

  /// Search movies and TV series
  Future<List<Map<String, dynamic>>> search(String query, {int page = 1}) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return [];

    try {
      final searchUrl =
          '$_baseUrl/api/search?q=${Uri.encodeComponent(cleanQuery)}&page=$page&limit=12';
      final res = await SafeHttpClient.get(
        Uri.parse(searchUrl),
        headers: _defaultHeaders,
      );

      if (res.statusCode != 200) return [];

      final data = jsonDecode(res.body);
      final results = (data is Map && data['results'] is List)
          ? data['results'] as List
          : (data is List ? data : <dynamic>[]);

      final items = <Map<String, dynamic>>[];

      for (final item in results) {
        if (item is! Map) continue;
        final contentType = (item['contentType'] ?? item['type'] ?? 'movie').toString().toLowerCase();
        final isTv = contentType == 'tv_series' || contentType == 'series' || contentType == 'tv';
        final slug = (item['slug'] ?? '').toString().trim();
        final title = (item['title'] ?? item['name'] ?? 'Unknown').toString().trim();
        if (slug.isEmpty && title.isEmpty) continue;

        final posterPath = item['posterPath']?.toString();
        final cover = _formatTmdbImage(posterPath, size: 'w342');
        final voteAvg = item['voteAverage']?.toString() ?? '';
        final releaseDate = item['releaseDate']?.toString() ?? '';
        final year = releaseDate.isNotEmpty ? releaseDate.split('-').first : '';

        final subjectId = isTv ? 'idlix_series_$slug' : 'idlix_movie_$slug';

        items.add({
          'subjectId': subjectId,
          'subjectTitle': title,
          'title': title,
          'cover': cover,
          'coverUrl': cover,
          'poster_path': posterPath,
          'rating': voteAvg,
          'year': year,
          'releaseDate': releaseDate,
          'subjectType': isTv ? 2 : 1,
          'media_type': isTv ? 'tv' : 'movie',
          'provider': 'idlix',
          'slug': slug,
          'id': item['id']?.toString(),
        });
      }

      return items;
    } catch (e) {
      debugPrint('IdlixApiService.search error: $e');
      return [];
    }
  }

  /// Get Homepage items (combines movie and TV series catalogs)
  Future<Map<String, dynamic>> getHomepage({int page = 1, int tabId = 0}) async {
    try {
      final moviesUrl = '$_baseUrl/api/movies?page=$page&limit=24&sort=createdAt';
      final seriesUrl = '$_baseUrl/api/series?page=$page&limit=24&sort=createdAt';

      final responses = await Future.wait<http.Response?>([
        SafeHttpClient.get(Uri.parse(moviesUrl), headers: _defaultHeaders).catchError((_) => http.Response('', 500)),
        SafeHttpClient.get(Uri.parse(seriesUrl), headers: _defaultHeaders).catchError((_) => http.Response('', 500)),
      ]);

      final items = <Map<String, dynamic>>[];

      List<dynamic> parseData(dynamic response) {
        if (response == null || response.statusCode != 200) return [];
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is Map && decoded['data'] is List) {
            return decoded['data'] as List;
          }
        } catch (_) {}
        return [];
      }

      final moviesData = parseData(responses[0]);
      final seriesData = parseData(responses[1]);

      final maxLen = max(moviesData.length, seriesData.length);
      for (int i = 0; i < maxLen; i++) {
        if (i < moviesData.length) {
          final m = moviesData[i];
          if (m is Map) {
            final slug = (m['slug'] ?? '').toString().trim();
            final title = (m['title'] ?? 'Unknown').toString().trim();
            final posterPath = m['posterPath']?.toString();
            final cover = _formatTmdbImage(posterPath, size: 'w342');
            final releaseDate = m['releaseDate']?.toString() ?? '';
            final year = releaseDate.isNotEmpty ? releaseDate.split('-').first : '';

            items.add({
              'subjectId': 'idlix_movie_$slug',
              'subjectTitle': title,
              'title': title,
              'cover': cover,
              'coverUrl': cover,
              'poster_path': posterPath,
              'rating': m['voteAverage']?.toString() ?? '',
              'year': year,
              'releaseDate': releaseDate,
              'subjectType': 1,
              'media_type': 'movie',
              'provider': 'idlix',
              'slug': slug,
              'id': m['id']?.toString(),
            });
          }
        }
        if (i < seriesData.length) {
          final s = seriesData[i];
          if (s is Map) {
            final slug = (s['slug'] ?? '').toString().trim();
            final title = (s['title'] ?? 'Unknown').toString().trim();
            final posterPath = s['posterPath']?.toString();
            final cover = _formatTmdbImage(posterPath, size: 'w342');
            final releaseDate = (s['firstAirDate'] ?? s['releaseDate'] ?? '').toString();
            final year = releaseDate.isNotEmpty ? releaseDate.split('-').first : '';

            items.add({
              'subjectId': 'idlix_series_$slug',
              'subjectTitle': title,
              'title': title,
              'cover': cover,
              'coverUrl': cover,
              'poster_path': posterPath,
              'rating': s['voteAverage']?.toString() ?? '',
              'year': year,
              'releaseDate': releaseDate,
              'subjectType': 2,
              'media_type': 'tv',
              'provider': 'idlix',
              'slug': slug,
              'id': s['id']?.toString(),
            });
          }
        }
      }

      return {
        'code': 0,
        'list': items,
        'items': items,
        'data': {'list': items},
      };
    } catch (e) {
      debugPrint('IdlixApiService.getHomepage error: $e');
      return {'code': 0, 'list': [], 'items': []};
    }
  }

  /// Get Details of a Movie or Series
  Future<Map<String, dynamic>> getDetails({required String subjectId}) async {
    try {
      final isTv = subjectId.contains('series') || subjectId.startsWith('idlix_series_');
      var slug = subjectId.trim();
      if (slug.startsWith('idlix_series_')) {
        slug = slug.substring('idlix_series_'.length);
      } else if (slug.startsWith('idlix_movie_')) {
        slug = slug.substring('idlix_movie_'.length);
      } else if (slug.startsWith('idlix_')) {
        slug = slug.substring('idlix_'.length);
      }

      final endpoint = isTv ? '$_baseUrl/api/series/$slug' : '$_baseUrl/api/movies/$slug';
      final res = await SafeHttpClient.get(
        Uri.parse(endpoint),
        headers: _defaultHeaders,
      );

      if (res.statusCode != 200) {
        return {'subjectId': subjectId, 'title': 'Unknown', 'episodes': []};
      }

      final data = jsonDecode(res.body);
      if (data is! Map) {
        return {'subjectId': subjectId, 'title': 'Unknown', 'episodes': []};
      }

      final title = (data['title'] ?? data['name'] ?? 'Unknown').toString().trim();
      final overview = (data['overview'] ?? '').toString().trim();
      final posterPath = data['posterPath']?.toString();
      final backdropPath = data['backdropPath']?.toString();
      final cover = _formatTmdbImage(posterPath, size: 'w500');
      final backdrop = _formatTmdbImage(backdropPath, size: 'original');

      final releaseDate = (data['releaseDate'] ?? data['firstAirDate'] ?? '').toString();
      final year = releaseDate.isNotEmpty ? releaseDate.split('-').first : '';
      final rating = data['voteAverage']?.toString() ?? '';
      final id = data['id']?.toString() ?? '';

      final genresList = (data['genres'] as List?)
              ?.map((g) => g is Map ? g['name']?.toString() : null)
              .where((g) => g != null && g.isNotEmpty)
              .cast<String>()
              .toList() ??
          [];

      final castList = (data['casts'] as List?)
              ?.map((c) => c is Map ? c['name']?.toString() : null)
              .where((c) => c != null && c.isNotEmpty)
              .cast<String>()
              .toList() ??
          [];

      List<Map<String, dynamic>> seasons = [];
      List<Map<String, dynamic>> episodes = [];

      if (isTv) {
        final rawSeasons = data['seasons'] as List? ?? [];
        for (final s in rawSeasons) {
          if (s is! Map) continue;
          final sNum = (s['seasonNumber'] as num?)?.toInt() ?? 1;
          final epCount = (s['episodeCount'] as num?)?.toInt() ?? 0;
          seasons.add({
            'seasonNumber': sNum,
            'season_number': sNum,
            'se': sNum,
            'name': s['name'] ?? 'Season $sNum',
            'maxEp': epCount > 0 ? epCount : 1,
            'episode_count': epCount,
            'slug': slug,
          });
        }

        // If first season has embedded episodes
        final firstSeason = data['firstSeason'];
        if (firstSeason is Map && firstSeason['episodes'] is List) {
          for (final ep in firstSeason['episodes']) {
            if (ep is! Map) continue;
            final epNum = (ep['episodeNumber'] as num?)?.toInt() ?? 1;
            final epId = ep['id']?.toString() ?? '';
            episodes.add({
              'episodeId': '$slug|1|$epNum|$epId',
              'episodeNumber': epNum,
              'title': ep['name'] ?? 'Episode $epNum',
              'id': epId,
              'slug': slug,
              'seasonNumber': 1,
            });
          }
        }
      }

      return {
        'subjectId': subjectId,
        'subjectTitle': title,
        'title': title,
        'description': overview,
        'overview': overview,
        'cover': cover,
        'coverUrl': cover,
        'poster_path': posterPath,
        'backdrop_path': backdropPath,
        'backdrop': backdrop,
        'year': year,
        'releaseDate': releaseDate,
        'rating': rating,
        'genres': genresList,
        'actors': castList,
        'subjectType': isTv ? 2 : 1,
        'media_type': isTv ? 'tv' : 'movie',
        'provider': 'idlix',
        'slug': slug,
        'id': id,
        'isTv': isTv,
        'seasons': seasons,
        'episodes': episodes,
      };
    } catch (e) {
      debugPrint('IdlixApiService.getDetails error: $e');
      return {'subjectId': subjectId, 'title': 'Error', 'episodes': []};
    }
  }

  /// Get season info and episode lists for TV Series
  Future<Map<String, dynamic>> getSeasonInfo({required String subjectId}) async {
    try {
      final details = await getDetails(subjectId: subjectId);
      final slug = details['slug']?.toString() ?? '';
      final rawSeasons = details['seasons'] as List? ?? [];

      final seasonsList = <Map<String, dynamic>>[];

      for (final s in rawSeasons) {
        if (s is! Map) continue;
        final sNum = (s['seasonNumber'] as num?)?.toInt() ?? 1;

        // Fetch episode list for season
        final seasonEpisodes = await getSeasonEpisodes(slug: slug, seasonNumber: sNum);

        seasonsList.add({
          'seasonNumber': sNum,
          'season_number': sNum,
          'se': sNum,
          'name': s['name'] ?? 'Season $sNum',
          'maxEp': seasonEpisodes.isNotEmpty ? seasonEpisodes.length : (s['maxEp'] ?? 1),
          'episode_count': seasonEpisodes.isNotEmpty ? seasonEpisodes.length : (s['episode_count'] ?? 0),
          'episodes': seasonEpisodes,
        });
      }

      return {'seasons': seasonsList};
    } catch (e) {
      debugPrint('IdlixApiService.getSeasonInfo error: $e');
      return {'seasons': []};
    }
  }

  /// Fetch episodes for a specific season
  Future<List<Map<String, dynamic>>> getSeasonEpisodes({
    required String slug,
    required int seasonNumber,
  }) async {
    try {
      final url = '$_baseUrl/api/series/$slug/season/$seasonNumber';
      final res = await SafeHttpClient.get(
        Uri.parse(url),
        headers: _defaultHeaders,
      );

      if (res.statusCode != 200) return [];

      final data = jsonDecode(res.body);
      final seasonObj = (data is Map && data['season'] is Map) ? data['season'] : data;
      final rawEps = (seasonObj is Map && seasonObj['episodes'] is List)
          ? seasonObj['episodes'] as List
          : <dynamic>[];

      final episodes = <Map<String, dynamic>>[];

      for (final ep in rawEps) {
        if (ep is! Map) continue;
        final epNum = (ep['episodeNumber'] as num?)?.toInt() ?? 1;
        final epId = ep['id']?.toString() ?? '';
        final stillPath = ep['stillPath']?.toString();

        episodes.add({
          'episodeId': '$slug|$seasonNumber|$epNum|$epId',
          'episodeNumber': epNum,
          'title': ep['name'] ?? 'Episode $epNum',
          'id': epId,
          'stillPath': stillPath,
          'cover': _formatTmdbImage(stillPath, size: 'w300'),
          'slug': slug,
          'seasonNumber': seasonNumber,
        });
      }

      return episodes;
    } catch (e) {
      debugPrint('IdlixApiService.getSeasonEpisodes error: $e');
      return [];
    }
  }

  /// Extract streaming resources for playback
  Future<Map<String, dynamic>> getResources({
    required String subjectId,
    int se = 0,
    int ep = 0,
  }) async {
    try {
      final isTv = subjectId.contains('series') || subjectId.startsWith('idlix_series_') || se > 0 || ep > 0;
      var slug = subjectId.trim();
      if (slug.startsWith('idlix_series_')) {
        slug = slug.substring('idlix_series_'.length);
      } else if (slug.startsWith('idlix_movie_')) {
        slug = slug.substring('idlix_movie_'.length);
      } else if (slug.startsWith('idlix_')) {
        slug = slug.substring('idlix_'.length);
      }

      String targetId = '';
      String targetType = isTv ? 'episode' : 'movie';

      if (isTv) {
        // If subjectId encodes the episode info: slug|season|ep|uuid
        if (subjectId.contains('|')) {
          final parts = subjectId.split('|');
          if (parts.length >= 4) {
            targetId = parts[3];
          }
        }

        if (targetId.isEmpty) {
          final sNum = se > 0 ? se : 1;
          final epNum = ep > 0 ? ep : 1;
          final epList = await getSeasonEpisodes(slug: slug, seasonNumber: sNum);
          if (epList.isNotEmpty) {
            final matched = epList.firstWhere(
              (e) => (e['episodeNumber'] == epNum),
              orElse: () => epList.first,
            );
            targetId = matched['id']?.toString() ?? '';
          }
        }
      } else {
        // Movie: Get details to find movie UUID
        final details = await getDetails(subjectId: subjectId);
        targetId = details['id']?.toString() ?? '';
      }

      if (targetId.isEmpty) {
        debugPrint('IdlixApiService: target ID not found for $subjectId');
        return {'streams': []};
      }

      // Step 1: GET /api/watch/play-info/{type}/{id}
      final playInfoUrl = '$_baseUrl/api/watch/play-info/$targetType/$targetId';
      final infoHeaders = {
        'User-Agent': _defaultUserAgent,
        'Referer': '$_baseUrl/',
        'Origin': _baseUrl,
        'Accept': '*/*',
        'Content-Type': 'application/json',
      };

      final playInfoRes = await SafeHttpClient.get(
        Uri.parse(playInfoUrl),
        headers: infoHeaders,
      );

      if (playInfoRes.statusCode != 200) {
        debugPrint('IdlixApiService: play-info returned ${playInfoRes.statusCode}');
        return {'streams': []};
      }

      // Capture cookies (specifically 'did' cookie)
      String cookieHeader = '';
      final setCookie = playInfoRes.headers['set-cookie'];
      if (setCookie != null && setCookie.isNotEmpty) {
        final didMatch = RegExp(r'(did=[^;]+)').firstMatch(setCookie);
        if (didMatch != null) {
          cookieHeader = didMatch.group(1)!;
        }
      }

      final infoData = jsonDecode(playInfoRes.body);
      if (infoData is! Map) return {'streams': []};

      final gateToken = infoData['gateToken']?.toString() ?? '';
      final unlockAt = (infoData['unlockAt'] as num?)?.toInt() ?? 0;
      final serverNow = (infoData['serverNow'] as num?)?.toInt() ?? 0;

      if (gateToken.isEmpty) return {'streams': []};

      // Step 2: Wait gate countdown delay (clamped between 0 and 20 seconds)
      final waitMs = max(0, min(unlockAt - serverNow, 20000));
      if (waitMs > 0) {
        debugPrint('IdlixApiService: Waiting gate countdown ${waitMs}ms...');
        await Future.delayed(Duration(milliseconds: waitMs));
      }

      // Step 3: POST /api/watch/session/claim
      final claimUrl = '$_baseUrl/api/watch/session/claim';
      final claimHeaders = {
        'User-Agent': _defaultUserAgent,
        'Referer': '$_baseUrl/',
        'Origin': _baseUrl,
        'Accept': '*/*',
        'Content-Type': 'application/json',
      };
      if (cookieHeader.isNotEmpty) {
        claimHeaders['Cookie'] = cookieHeader;
      }

      final claimRes = await SafeHttpClient.post(
        Uri.parse(claimUrl),
        headers: claimHeaders,
        body: jsonEncode({'gateToken': gateToken}),
      );

      if (claimRes.statusCode != 200) {
        debugPrint('IdlixApiService: session claim returned ${claimRes.statusCode}: ${claimRes.body}');
        return {'streams': []};
      }

      final claimData = jsonDecode(claimRes.body);
      if (claimData is! Map) return {'streams': []};

      final claim = claimData['claim']?.toString() ?? '';
      final redeemUrl = claimData['redeemUrl']?.toString() ?? '';

      if (claim.isEmpty || redeemUrl.isEmpty) {
        debugPrint('IdlixApiService: redeemUrl or claim is empty');
        return {'streams': []};
      }

      // Step 4: POST {redeemUrl}
      final redeemRes = await SafeHttpClient.post(
        Uri.parse(redeemUrl),
        headers: claimHeaders,
        body: jsonEncode({'claim': claim}),
      );

      if (redeemRes.statusCode != 200) {
        debugPrint('IdlixApiService: redeem returned ${redeemRes.statusCode}: ${redeemRes.body}');
        return {'streams': []};
      }

      final redeemData = jsonDecode(redeemRes.body);
      if (redeemData is! Map) return {'streams': []};

      final videoUrl = redeemData['url']?.toString() ?? '';
      if (videoUrl.isEmpty) {
        debugPrint('IdlixApiService: video URL empty in redeem response');
        return {'streams': []};
      }

      // Subtitles processing
      final subtitles = <Map<String, dynamic>>[];
      if (redeemData['subtitles'] is List) {
        for (final sub in redeemData['subtitles']) {
          if (sub is! Map) continue;
          final path = sub['path']?.toString() ?? '';
          final label = sub['label']?.toString() ?? 'Subtitle';
          if (path.isEmpty) continue;

          subtitles.add({
            'url': path,
            'lang': label,
            'label': label,
            'format': path.endsWith('.vtt') ? 'vtt' : 'srt',
          });
        }
      }

      final streams = <Map<String, dynamic>>[
        {
          'url': videoUrl,
          'quality': '1080p (HLS)',
          'name': 'Idlix Player',
          'provider': 'idlix',
          'headers': {
            'User-Agent': _defaultUserAgent,
            'Referer': '$_baseUrl/',
            'Origin': _baseUrl,
          },
          'subtitles': subtitles,
        }
      ];

      return {'streams': streams};
    } catch (e) {
      debugPrint('IdlixApiService.getResources error: $e');
      return {'streams': []};
    }
  }
}
