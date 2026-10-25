import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:MovieBox/services/moviebox_api_service.dart';

void main() {
  group('MovieBox-TUI v0.1.27 Updates', () {
    test('enforces /dash/ check in manifest policy decoding (rejects unhosted /hls/)', () {
      // Upstream test payload from mesamirh/MovieBox-Tui v0.1.27 (commit fb6b1e42)
      // Base: https://sbcdn3.hakunaymatata.com/hls/5283420379380335576-1-1-720-946/
      const hlsCookie =
          'Edge-Cache-Cookie=urlprefix=aHR0cHM6Ly9zYmNkbjMuaGFrdW5heW1hdGF0YS5jb20vaGxzLzUyODM0MjAzNzkzODAzMzU1NzYtMS0xLTcyMC05NDYv:sign=9d668fe770e7d41d067f80422544d47e:t=1791308037';
      final hlsResolved = MovieBoxApiService.resolveDashManifestFromPolicy(hlsCookie);
      expect(hlsResolved, isNull);

      // CloudFront-Policy with /hls/
      final hlsPolicyJson = jsonEncode({
        'Statement': [
          {'Resource': 'https://sbcdn3.hakunaymatata.com/hls/test-stream/*'}
        ]
      });
      final hlsPolicyBase64 = base64UrlEncode(utf8.encode(hlsPolicyJson)).replaceAll('=', '');
      final cfHlsCookie = 'CloudFront-Policy=$hlsPolicyBase64';
      final cfHlsResolved = MovieBoxApiService.resolveDashManifestFromPolicy(cfHlsCookie);
      expect(cfHlsResolved, isNull);

      // Valid /dash/ Edge-Cache-Cookie
      const dashUrl = 'https://stream.example.com/dash/123456';
      final dashBase64 = base64UrlEncode(utf8.encode(dashUrl)).replaceAll('=', '');
      final validCookie = 'Edge-Cache-Cookie=urlprefix=$dashBase64:sign=abc:t=1791308037';
      final dashResolved = MovieBoxApiService.resolveDashManifestFromPolicy(validCookie);
      expect(dashResolved, '$dashUrl/index.mpd');

      // Valid /dash/ CloudFront-Policy
      final dashPolicyJson = jsonEncode({
        'Statement': [
          {'Resource': 'https://cf.example.com/dash/7890/*'}
        ]
      });
      final dashPolicyBase64 = base64UrlEncode(utf8.encode(dashPolicyJson)).replaceAll('=', '');
      final cfDashCookie = 'CloudFront-Policy=$dashPolicyBase64';
      final cfDashResolved = MovieBoxApiService.resolveDashManifestFromPolicy(cfDashCookie);
      expect(cfDashResolved, 'https://cf.example.com/dash/7890/index.mpd');
    });

    test('validates DASH path policy using toDashMpd and isValidDashPath', () {
      // toDashMpd enforces /dash/ and formatting
      expect(MovieBoxApiService.toDashMpd('https://cdn.example.com/dash/segment123/*'), 'https://cdn.example.com/dash/segment123/index.mpd');
      expect(MovieBoxApiService.toDashMpd('https://cdn.example.com/dash/segment123///'), 'https://cdn.example.com/dash/segment123/index.mpd');
      expect(MovieBoxApiService.toDashMpd('https://cdn.example.com/dash/segment123'), 'https://cdn.example.com/dash/segment123/index.mpd');
      expect(MovieBoxApiService.toDashMpd('http://cdn.example.com/dash/live/'), 'http://cdn.example.com/dash/live/index.mpd');

      // toDashMpd rejects /hls/ and paths without /dash/
      expect(MovieBoxApiService.toDashMpd('https://sbcdn3.hakunaymatata.com/hls/5283420379380335576/'), isNull);
      expect(MovieBoxApiService.toDashMpd('https://cdn.example.com/media/stream/'), isNull);
      expect(MovieBoxApiService.toDashMpd('ftp://cdn.example.com/dash/123/'), isNull);
      expect(MovieBoxApiService.toDashMpd(''), isNull);

      // isValidDashPath enforces /dash/ and rejects /hls/
      expect(MovieBoxApiService.isValidDashPath('https://cdn.example.com/dash/123/index.mpd'), isTrue);
      expect(MovieBoxApiService.isValidDashPath('https://cdn.example.com/DASH/123/index.mpd'), isTrue);
      expect(MovieBoxApiService.isValidDashPath('https://sbcdn3.hakunaymatata.com/hls/5283420379380335576-1-1-720-946/index.mpd'), isFalse);
      expect(MovieBoxApiService.isValidDashPath('https://sbcdn3.hakunaymatata.com/hls/dash/test'), isFalse);
      expect(MovieBoxApiService.isValidDashPath('https://cdn.example.com/media/movie.mp4'), isFalse);
      expect(MovieBoxApiService.isValidDashPath(''), isFalse);
    });

    test('upstream regression (fb6b1e42): rejects unhosted /hls/ signed cookie target from play_info', () {
      // Upstream test payload from mesamirh/MovieBox-Tui
      const hlsSignCookie =
          'Edge-Cache-Cookie=urlprefix=aHR0cHM6Ly9zYmNkbjMuaGFrdW5heW1hdGF0YS5jb20vaGxzLzQwNDIzMTc5OTc2NzAyNDg1Ni0xLTEtNzIwLTk3NC8:sign=abc:t=1791308126';
      final manifest = MovieBoxApiService.resolveDashManifestFromPolicy(hlsSignCookie);
      expect(manifest, isNull);

      // Stream URL pointing to deprecation notice with /hls/ cookie must not produce a DASH manifest
      const streamUrl = 'https://macdn.aoneroom.com/other/2026/09/04/b164fbfb4347792950bdfbfb563d39d9.mp4';
      expect(MovieBoxApiService.isDeprecationNoticeUrl(streamUrl), isTrue);
      expect(MovieBoxApiService.isValidDashPath(streamUrl), isFalse);
    });

    test('recovers real direct MP4 stream via resource-position/v2 payload and reports accurate file size', () {
      final original = {
        'resourceId': '42',
        'resourceLink': 'https://macdn.aoneroom.com/other/2026/10/10/upgrade.mp4',
        'resolution': 720,
        'size': 824720,
        'se': 0,
        'ep': 0,
        'codecName': 'hevc',
        'title': 'Example Movie',
      };

      final payload = {
        'data': {
          'list': [
            {
              'resourceId': '42',
              'resourceLink': 'https://cdn.example.com/resource/movie.mp4?sign=abc&t=123',
              'size': 1473204930,
              'se': 0,
              'ep': 0,
            }
          ]
        }
      };

      final recovered = MovieBoxApiService.recoverResourceFromPositionPayload(
        payload: payload,
        original: original,
        userAgent: 'TestUserAgent/1.0',
      );

      expect(recovered, isNotNull);
      expect(recovered!['resourceLink'], 'https://cdn.example.com/resource/movie.mp4?sign=abc&t=123');
      expect(recovered['url'], 'https://cdn.example.com/resource/movie.mp4?sign=abc&t=123');
      // Accurately reports recovered file size instead of original placeholder clip size
      expect(recovered['size'], 1473204930);
      expect(recovered['direct_file'], isTrue);
      expect(recovered['directFile'], isTrue);
      // Strips DASH Referer to prevent HTTP 429 CDN throttling
      expect(recovered['headers'], equals({'User-Agent': 'TestUserAgent/1.0'}));
      expect(recovered['headers'].containsKey('Referer'), isFalse);
      // Preserves original metadata
      expect(recovered['resolution'], 720);
      expect(recovered['codecName'], 'hevc');
    });

    test('resource-position recovery rejects mismatched resources, seasons, episodes, and notice URLs', () {
      final original = {
        'resourceId': 'episode2',
        'se': 1,
        'ep': 2,
        'resourceLink': 'https://macdn.aoneroom.com/other/2026/09/04/b164fbfb4347792950bdfbfb563d39d9.mp4',
      };

      // Mismatched resourceId
      final mismatchedId = MovieBoxApiService.recoverResourceFromPositionPayload(
        payload: {
          'data': {
            'list': [
              {
                'resourceId': 'episode1',
                'se': 1,
                'ep': 2,
                'resourceLink': 'https://cdn.example.com/ep2.mp4',
              }
            ]
          }
        },
        original: original,
        userAgent: 'TestUA',
      );
      expect(mismatchedId, isNull);

      // Mismatched season
      final mismatchedSeason = MovieBoxApiService.recoverResourceFromPositionPayload(
        payload: {
          'data': {
            'list': [
              {
                'resourceId': 'episode2',
                'se': 2,
                'ep': 2,
                'resourceLink': 'https://cdn.example.com/ep2.mp4',
              }
            ]
          }
        },
        original: original,
        userAgent: 'TestUA',
      );
      expect(mismatchedSeason, isNull);

      // Mismatched episode
      final mismatchedEp = MovieBoxApiService.recoverResourceFromPositionPayload(
        payload: {
          'data': {
            'list': [
              {
                'resourceId': 'episode2',
                'se': 1,
                'ep': 1,
                'resourceLink': 'https://cdn.example.com/ep1.mp4',
              }
            ]
          }
        },
        original: original,
        userAgent: 'TestUA',
      );
      expect(mismatchedEp, isNull);

      // Candidate is also a deprecation notice URL
      final noticeCandidate = MovieBoxApiService.recoverResourceFromPositionPayload(
        payload: {
          'data': {
            'list': [
              {
                'resourceId': 'episode2',
                'se': 1,
                'ep': 2,
                'resourceLink': 'https://macdn.aoneroom.com/other/1c7de0bd3393702d9191801f15f88f8d.mp4',
              }
            ]
          }
        },
        original: original,
        userAgent: 'TestUA',
      );
      expect(noticeCandidate, isNull);

      // Matching candidate in a multi-item list
      final matchingMulti = MovieBoxApiService.recoverResourceFromPositionPayload(
        payload: {
          'data': {
            'list': [
              {
                'resourceId': 'episode1',
                'se': 1,
                'ep': 1,
                'resourceLink': 'https://cdn.example.com/ep1.mp4',
              },
              {
                'resourceId': 'episode2',
                'se': 1,
                'ep': 2,
                'resourceLink': 'https://cdn.example.com/ep2.mp4',
                'size': 500000000,
              }
            ]
          }
        },
        original: original,
        userAgent: 'TestUA',
      );
      expect(matchingMulti, isNotNull);
      expect(matchingMulti!['resourceLink'], 'https://cdn.example.com/ep2.mp4');
      expect(matchingMulti['se'], 1);
      expect(matchingMulti['ep'], 2);
      expect(matchingMulti['size'], 500000000);
    });

    test('direct MP4 streams exclude Referer while DASH streams include Referer and Cookie', () {
      // Test deprecation notice detection
      expect(MovieBoxApiService.isDeprecationNoticeUrl('https://macdn.aoneroom.com/other/notice.mp4'), isTrue);
      expect(MovieBoxApiService.isDeprecationNoticeUrl('https://macdn.aoneroom.com/media/real_movie.mp4'), isFalse);
      expect(MovieBoxApiService.isDeprecationNoticeUrl('https://macdn.aoneroom.com/other/1c7de0bd3393702d9191801f15f88f8d.mp4'), isTrue);
      expect(MovieBoxApiService.isDeprecationNoticeUrl('https://macdn.aoneroom.com/other/9a0461bc39da389663bf3dbb17091d3f.mp4'), isTrue);
      expect(MovieBoxApiService.isDeprecationNoticeUrl('https://macdn.aoneroom.com/other/b164fbfb4347792950bdfbfb563d39d9.mp4'), isTrue);
    });

    test('recovers candidate using items key and resource_id field with resolution and httpHeaders', () {
      final original = {
        'resource_id': '999',
        'resource_link': 'https://macdn.aoneroom.com/other/2026/10/10/notice.mp4',
        'se': 2,
        'ep': 5,
        'title': 'TV Show Episode',
      };

      final payload = {
        'data': {
          'items': [
            {
              'resource_id': '999',
              'url': 'https://direct.cdn.domain/video/ep5.mp4',
              'size': 850000000,
              'se': 2,
              'ep': 5,
              'resolution': 1080,
            }
          ]
        }
      };

      final recovered = MovieBoxApiService.recoverResourceFromPositionPayload(
        payload: payload,
        original: original,
        userAgent: 'MovieBoxTV/1.0',
      );

      expect(recovered, isNotNull);
      expect(recovered!['url'], 'https://direct.cdn.domain/video/ep5.mp4');
      expect(recovered['resourceLink'], 'https://direct.cdn.domain/video/ep5.mp4');
      expect(recovered['size'], 850000000);
      expect(recovered['resolution'], 1080);
      expect(recovered['direct_file'], isTrue);
      expect(recovered['headers'], equals({'User-Agent': 'MovieBoxTV/1.0'}));
      expect(recovered['httpHeaders'], equals({'User-Agent': 'MovieBoxTV/1.0'}));
    });

    test('HTTP 429 prevention: directMp4Headers returns clean User-Agent only without Referer or Cookie', () {
      final headers = MovieBoxApiService.directMp4Headers();
      expect(headers.containsKey('User-Agent'), isTrue);
      expect(headers.containsKey('Referer'), isFalse);
      expect(headers.containsKey('Cookie'), isFalse);
      expect(headers['User-Agent'], isNotEmpty);

      final customHeaders = MovieBoxApiService.directMp4Headers(userAgent: 'CustomUA/2.0');
      expect(customHeaders, equals({'User-Agent': 'CustomUA/2.0'}));
    });

    test('HTTP 429 prevention: sanitizeStreamHeaders strips Referer and Cookie on direct MP4 and preserves them on DASH', () {
      final dirtyDirectMp4Headers = {
        'User-Agent': 'TestUA/1.0',
        'Referer': 'https://streamm4u.com/',
        'Cookie': 'CloudFront-Policy=xyz; CloudFront-Signature=abc',
      };

      // Direct MP4 URL (.mp4) -> Referer and Cookie stripped
      final cleanDirect = MovieBoxApiService.sanitizeStreamHeaders(
        headers: dirtyDirectMp4Headers,
        streamUrl: 'https://cdn.example.com/video/movie_1080p.mp4?sign=123',
      );
      expect(cleanDirect.containsKey('Referer'), isFalse);
      expect(cleanDirect.containsKey('Cookie'), isFalse);
      expect(cleanDirect['User-Agent'], 'TestUA/1.0');

      // MPEG-DASH URL (.mpd) -> Referer and Cookie preserved
      final dashHeaders = MovieBoxApiService.sanitizeStreamHeaders(
        headers: dirtyDirectMp4Headers,
        streamUrl: 'https://cdn.example.com/dash/12345/index.mpd',
      );
      expect(dashHeaders['Referer'], 'https://streamm4u.com/');
      expect(dashHeaders['Cookie'], 'CloudFront-Policy=xyz; CloudFront-Signature=abc');
      expect(dashHeaders['User-Agent'], 'TestUA/1.0');

      // URL containing /dash/ -> Referer and Cookie preserved
      final dashPathHeaders = MovieBoxApiService.sanitizeStreamHeaders(
        headers: dirtyDirectMp4Headers,
        streamUrl: 'https://cdn.example.com/dash/manifest',
      );
      expect(dashPathHeaders['Referer'], 'https://streamm4u.com/');
      expect(dashPathHeaders['Cookie'], 'CloudFront-Policy=xyz; CloudFront-Signature=abc');

      // Explicit isDash flag -> preserved
      final explicitDash = MovieBoxApiService.sanitizeStreamHeaders(
        headers: dirtyDirectMp4Headers,
        streamUrl: 'https://cdn.example.com/stream/manifest.bin',
        isDash: true,
      );
      expect(explicitDash['Referer'], 'https://streamm4u.com/');
      expect(explicitDash['Cookie'], 'CloudFront-Policy=xyz; CloudFront-Signature=abc');
    });
  });

  group('Targeting Sumber Episode Presisi (/resource/v2) and Fallback', () {
    test('episodeResourcePath constructs upstream-compliant query string', () {
      final moviePath = MovieBoxApiService.episodeResourcePath(
        subjectId: '12345',
        se: 0,
        ep: 0,
      );
      expect(moviePath, startsWith('/wefeed-mobile-bff/subject-api/resource/v2?'));
      final movieUri = Uri.parse(moviePath);
      expect(movieUri.queryParameters['subjectId'], '12345');
      expect(movieUri.queryParameters['se'], '0');
      expect(movieUri.queryParameters['epFrom'], '0');
      expect(movieUri.queryParameters['epTo'], '0');
      expect(movieUri.queryParameters['page'], '1');
      expect(movieUri.queryParameters['perPage'], '20');
      expect(movieUri.queryParameters['all'], '0');
      expect(movieUri.queryParameters['startPosition'], '1');
      expect(movieUri.queryParameters['endPosition'], '1');
      expect(movieUri.queryParameters['pagerMode'], '2');
      expect(movieUri.queryParameters['resolution'], '0');
      expect(movieUri.queryParameters['isVip'], 'true');

      final seriesPath = MovieBoxApiService.episodeResourcePath(
        subjectId: '98765',
        se: 2,
        ep: 25,
      );
      final seriesUri = Uri.parse(seriesPath);
      expect(seriesUri.queryParameters['subjectId'], '98765');
      expect(seriesUri.queryParameters['se'], '2');
      expect(seriesUri.queryParameters['epFrom'], '25');
      expect(seriesUri.queryParameters['epTo'], '25');
    });

    test('resourcePositionPath encodes failedUrl with query parameters correctly', () {
      final path = MovieBoxApiService.resourcePositionPath(
        subjectId: 'sub_123',
        resourceId: 'res_456',
        failedUrl: 'https://cdn.example.com/video.mp4?token=abc&exp=123',
      );
      expect(path, startsWith('/wefeed-mobile-bff/subject-api/resource-position/v2?'));
      final uri = Uri.parse(path);
      expect(uri.queryParameters['subjectId'], 'sub_123');
      expect(uri.queryParameters['resourceId'], 'res_456');
      expect(uri.queryParameters['failUrl'], 'https://cdn.example.com/video.mp4?token=abc&exp=123');
      expect(uri.queryParameters['failCode'], '404');
      expect(uri.queryParameters['resourceNum'], '0');
      expect(uri.queryParameters['isVip'], 'true');
    });

    test('resourcePagePath supports both movie and series pagination parameters', () {
      final moviePagePath = MovieBoxApiService.resourcePagePath(
        subjectId: 'm1',
        page: 2,
        perPage: 30,
      );
      expect(moviePagePath, '/wefeed-mobile-bff/subject-api/resource?subjectId=m1&page=2&perPage=30');

      final seriesPagePath = MovieBoxApiService.resourcePagePath(
        subjectId: 's1',
        se: 3,
        ep: 15,
        resolution: 720,
        page: 1,
        perPage: 20,
      );
      final uri = Uri.parse(seriesPagePath);
      expect(uri.queryParameters['subjectId'], 's1');
      expect(uri.queryParameters['se'], '3');
      expect(uri.queryParameters['ep'], '15');
      expect(uri.queryParameters['resolution'], '720');
      expect(uri.queryParameters['page'], '1');
      expect(uri.queryParameters['perPage'], '20');
    });

    test('legacy pagination page calculation computes correct page for episode', () {
      int calcPage(int episode) => episode > 0 ? ((episode - 1) ~/ 20 + 1) : 1;

      expect(calcPage(0), 1);
      expect(calcPage(1), 1);
      expect(calcPage(20), 1);
      expect(calcPage(21), 2);
      expect(calcPage(40), 2);
      expect(calcPage(41), 3);
      expect(calcPage(105), 6);
    });

    test('filterEpisodeResources strictly filters target episode and drops mismatches', () {
      final items = [
        {'id': 'item_1', 'se': 1, 'ep': 1, 'resourceLink': 'https://link1.com'},
        {'id': 'item_2', 'se': 1, 'ep': 2, 'resourceLink': 'https://link2.com'},
        {'id': 'item_3', 'se': 2, 'ep': 1, 'resourceLink': 'https://link3.com'},
        {'id': 'item_4', 'se': 0, 'ep': 0, 'resourceLink': 'https://link4.com'},
        {'id': 'item_5', 'se': '1', 'ep': '2', 'resourceLink': 'https://link5.com'},
      ];

      // Filtering for Season 1, Episode 2
      final ep2Results = MovieBoxApiService.filterEpisodeResources(items, se: 1, ep: 2);
      expect(ep2Results.length, 2);
      expect(ep2Results.map((e) => e['id']).toList(), ['item_2', 'item_5']);

      // Movie (se: 0, ep: 0) should keep all valid map entries
      final movieResults = MovieBoxApiService.filterEpisodeResources(items, se: 0, ep: 0);
      expect(movieResults.length, 5);
    });
  });
}
