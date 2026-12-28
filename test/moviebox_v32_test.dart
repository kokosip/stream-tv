import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:MovieBox/services/moviebox_api_service.dart';
import 'package:MovieBox/services/fourkhdhub_api_service.dart';
import 'package:MovieBox/services/remote_config_service.dart';

void main() {
  group('MovieBox-TUI v0.1.28-v0.1.32 sync tests', () {
    final testCertHex =
        sha256.convert(utf8.encode('stock-certificate')).toString();

    test('buildTagForCert matches upstream published vectors', () {
      expect(
        MovieBoxApiService.buildTagForCert(1700000000123, 45, testCertHex),
        '170000000012300045.1a8f8b991f95799fba169a8a7f889ebc',
      );
      expect(
        MovieBoxApiService.buildTagForCert(1700000000007, 7, testCertHex),
        '17000000000070007.d1c4e3525f7a8bf894ffdb6fcda377b2',
      );
    });

    test('generateXClientBuild produces valid stamp.hash format', () {
      final tag = MovieBoxApiService.generateXClientBuild(1700000000123);
      final parts = tag.split('.');
      expect(parts.length, 2);
      expect(parts[0].length, inInclusiveRange(17, 19));
      expect(parts[0].startsWith('1700000000123'), isTrue);
      expect(parts[1].length, 32);
      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(parts[1]), isTrue);
    });

    test('clientInfoWithBuildTag inserts and replaces X-Client-Build', () {
      final tagged = MovieBoxApiService.clientInfoWithBuildTag(
        '{"device_id":"d1"}',
        'stamp.hash',
      );
      final parsed = jsonDecode(tagged) as Map<String, dynamic>;
      expect(parsed['device_id'], 'd1');
      expect(parsed['X-Client-Build'], 'stamp.hash');

      final replaced =
          MovieBoxApiService.clientInfoWithBuildTag(tagged, 'new.tag');
      final parsed2 = jsonDecode(replaced) as Map<String, dynamic>;
      expect(parsed2['X-Client-Build'], 'new.tag');

      expect(
        MovieBoxApiService.clientInfoWithBuildTag('not json', 'stamp.hash'),
        'not json',
      );
    });

    test('viewerAddressAttempts tries stock first with sticky fallback', () {
      expect(
        MovieBoxApiService.viewerAddressAttempts(false),
        [null, MovieBoxApiService.DEFAULT_VIEWER_ADDRESS],
      );
      expect(
        MovieBoxApiService.viewerAddressAttempts(true),
        [MovieBoxApiService.DEFAULT_VIEWER_ADDRESS, null],
      );
    });

    test('buildSignedHeaders includes x-client-build and optional viewer address', () {
      final svc = MovieBoxApiService();
      final stock = svc.buildSignedHeadersForTest(
        method: 'GET',
        url: 'https://api.example.com/path',
      );
      final tag = stock['x-client-build'];
      expect(tag, isNotNull);
      expect(stock.containsKey('cloudfront-viewer-address'), isFalse);

      final info = jsonDecode(stock['x-client-info']!) as Map<String, dynamic>;
      expect(info['X-Client-Build'], tag);

      final withheld = svc.buildSignedHeadersForTest(
        method: 'GET',
        url: 'https://api.example.com/path',
        viewerAddress: MovieBoxApiService.DEFAULT_VIEWER_ADDRESS,
      );
      expect(withheld['cloudfront-viewer-address'], '0.0.0.0:443');
    });

    test('resolutionFromSourceLink extracts resolution from source URLs', () {
      expect(
        MovieBoxApiService.resolutionFromSourceLink(
          'https://x/Inception-480P-h265',
        ),
        480,
      );
      expect(
        MovieBoxApiService.resolutionFromSourceLink(
          'https://x/movie_1080P-.html/season-0',
        ),
        1080,
      );
      expect(
        MovieBoxApiService.resolutionFromSourceLink('https://x/plain-page'),
        isNull,
      );
    });

    test('extractDetectorReleases parses signed files with User-Agent only', () {
      const notice =
          'https://macdn.aoneroom.com/other/2026/10/10/80da52722ee7de7a4303290af6783424.mp4';
      final details = <String, dynamic>{
        'title': 'Dune',
        'resourceDetectors': [
          {
            'downloadUrl': 'https://cdn.example.com/a.mp4?sign=x',
            'resolutionList': [
              {
                'resourceId': 'r480',
                'se': 0,
                'ep': 0,
                'resolution': 480,
                'size': '537628837',
                'uploadBy': 'up',
                'resourceLink': 'https://cdn.example.com/a.mp4?sign=x',
              },
              {
                'resourceId': 'r1080',
                'se': 0,
                'ep': 0,
                'resolution': 1080,
                'resourceLink': notice,
              },
              {
                'resourceId': 'rbad',
                'se': 0,
                'ep': 0,
                'resourceLink': 'ftp://cdn/x.mp4',
              },
            ],
          },
          {
            'downloadUrl': 'https://cdn.example.com/b.mp4?sign=y',
            'firstSize': '675055348',
            'resourceId': 'single',
            'codecName': 'hevc',
            'resourceLink': 'https://source.example/Inception-480P-h265',
          },
          {'type': 1, 'downloadUrl': '', 'resolutionList': []},
        ],
      };

      final releases = MovieBoxApiService.extractDetectorReleases(
        details: details,
        se: 0,
        ep: 0,
        userAgent: 'TestAgent',
      );
      expect(releases.length, 2);
      expect(releases[0]['resourceId'], 'r480');
      expect(releases[0]['size'], '537628837');
      expect(releases[1]['resourceId'], 'single');
      expect(releases[1]['resolution'], 480);
      expect(releases[1]['size'], '675055348');
      for (final rel in releases) {
        expect(rel['direct_file'], isTrue);
        expect(rel['headers'], {'User-Agent': 'TestAgent'});
      }

      expect(
        MovieBoxApiService.extractDetectorReleases(
          details: details,
          se: 1,
          ep: 1,
          userAgent: 'TestAgent',
        ),
        isEmpty,
      );
    });
    test('pushUniqueRelease prefers signed cookie headers over cookieless duplicates', () {
      const url = 'https://sbcdn7.hakunaymatata.com/low/480p/21508460/v1/377798/index.mpd';
      final releases = <Map<String, dynamic>>[];
      final seen = <String>{};

      MovieBoxApiService.pushUniqueRelease(releases, seen, {
        'resourceLink': url,
        'resolution': 480,
        'headers': {'User-Agent': 'TestAgent/1.0'},
      });
      MovieBoxApiService.pushUniqueRelease(releases, seen, {
        'resourceLink': url,
        'resolution': 480,
        'headers': {
          'User-Agent': 'TestAgent/1.0',
          'Referer': 'https://sportslive.wine',
          'Cookie': 'Edge-Cache-Cookie=urlprefix=abc:sign=xyz',
        },
      });

      expect(releases.length, 1);
      expect(MovieBoxApiService.hasCookieHeader(releases.first), isTrue);
      expect((releases.first['headers'] as Map)['Referer'], 'https://sportslive.wine');
    });
  });

  group('4KHDHub v0.1.32 sync tests', () {
    test('host pool starts with 4khdhub.lol and includes fallback domains', () {
      expect(RemoteConfigService.defaultFourKHdHubBaseUrl, 'https://4khdhub.lol/');
      expect(
        FourKHdHubApiService.hostPool,
        containsAll([
          'https://4khdhub.lol/',
          'https://4khdhub.fans/',
          'https://4khdhub.dad/',
          'https://4khdhub.one/',
        ]),
      );
    });

    test('unwrapWatchOnlineUrl supports pages.dev and hubcloud play4u', () {
      final target = 'https://cdn.example.com/movie.mkv';
      final b64NoPad = base64Url.encode(utf8.encode(target)).replaceAll('=', '');

      expect(
        FourKHdHubApiService.unwrapWatchOnlineUrl(
          'https://vdplay.pages.dev/?u=$b64NoPad',
        ),
        target,
      );
      expect(
        FourKHdHubApiService.unwrapWatchOnlineUrl(
          'https://hubcloud.lol/play4u?u=$b64NoPad',
        ),
        target,
      );
    });

    test('isNoiseResolverLink filters noise while keeping valid links', () {
      expect(
        FourKHdHubApiService.isNoiseResolverLink(
          'https://use.fontawesome.com/releases/v5.8.1/css/all.css',
          'css',
        ),
        isTrue,
      );
      expect(
        FourKHdHubApiService.isNoiseResolverLink(
          'https://hubcloud.mov/drive/admin',
          'Login',
        ),
        isTrue,
      );
      expect(
        FourKHdHubApiService.isNoiseResolverLink(
          'https://snvhost.com/promo',
          'snvhost',
        ),
        isTrue,
      );
      expect(
        FourKHdHubApiService.isNoiseResolverLink(
          'https://pixeldrain.com/api/file/abc?download',
          'Download [PixelDrain]',
        ),
        isFalse,
      );
    });
  });
}
