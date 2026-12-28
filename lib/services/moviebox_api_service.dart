import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'remote_config_service.dart';

class RateLimitException implements Exception {
  final String message;
  final Duration? retryAfter;
  RateLimitException(this.message, {this.retryAfter});
  @override
  String toString() => message;
}

class NetworkConnectionException implements Exception {
  final String message;
  NetworkConnectionException(this.message);
  @override
  String toString() => message;
}

class NoStreamAvailableException implements Exception {
  final String message;
  NoStreamAvailableException(this.message);
  @override
  String toString() => message;
}

class ApiException implements Exception {
  final String message;
  final int statusCode;
  ApiException(this.message, {required this.statusCode});
  @override
  String toString() => message;
}

class MovieBoxApiService {
  static final Random _rng = Random();

  static List<String> get hostPool => RemoteConfigService.instance.movieboxHostPool;
  static String get streamReferer => RemoteConfigService.instance.movieboxStreamReferer;

  static const List<String> DEFAULT_HOST_POOL = RemoteConfigService.defaultMovieBoxHostPool;
  static const List<String> HOST_POOL = DEFAULT_HOST_POOL;

  static const String DEFAULT_STREAM_REFERER = RemoteConfigService.defaultMovieBoxStreamReferer;
  static const String STREAM_REFERER = DEFAULT_STREAM_REFERER;

  static const String DEFAULT_USER_AGENT =
      'com.community.oneroom/50020118 (Linux; U; Android 12; en_US; Redmi 2201117TG; Build/S1B.220414.015; Cronet/135.0.7012.3)';

  /// MovieBox-TUI v0.1.27: Returns clean headers for a direct MP4 stream (User-Agent only, no Referer or Cookie)
  /// to prevent CDN HTTP 429 rate limiting.
  static Map<String, String> directMp4Headers({String? userAgent}) {
    return {
      'User-Agent': userAgent ?? DEFAULT_USER_AGENT,
    };
  }

  /// Sanitizes stream headers: strips Referer and Cookie if the stream is a direct MP4.
  /// MPEG-DASH streams require a valid DASH path (`/dash/` only).
  static Map<String, String> sanitizeStreamHeaders({
    required Map<String, String> headers,
    required String streamUrl,
    bool isDash = false,
  }) {
    final sanitized = Map<String, String>.from(headers);
    final dash = isDash || isValidDashPath(streamUrl);
    if (!dash) {
      sanitized.remove('Referer');
      sanitized.remove('referer');
      sanitized.remove('Cookie');
      sanitized.remove('cookie');
    }
    return sanitized;
  }

  static const String SECRET_KEY_DEFAULT = "76iRl07s0xSN9jqmEWAt79EBJZulIQIsV64FZr2O";
  static const String SECRET_KEY_ALT = "Xqn2nnO41/L92o1iuXhSLHTbXvY4Z5ZZ62m8mSLA";

  // MovieBox-TUI v0.1.29+: Official APK certificate stamp for X-Client-Build header
  static const String STOCK_CERT_SHA256 =
      "03d4b741632d136bc23e2de4c6adcdb7712f1980b619c183221801730bbd0410";
  static const String BUILD_TAG_SALT = "oneroom";
  static const String DEFAULT_VIEWER_ADDRESS = "0.0.0.0:443";

  static const String _sessionTokenKey = 'moviebox_session_token';
  static const String _sessionExpKey = 'moviebox_session_exp';
  static const String _sessionUidKey = 'moviebox_session_uid';
  static const String _sessionCreatedKey = 'moviebox_session_created';

  // Global in-memory token shared across instances
  static String? _globalRuntimeToken;

  // Active base host which we rotate on failure
  String _activeBase = RemoteConfigService.instance.movieboxHostPool.first;

  // MovieBox-TUI v0.1.32: Try stock requests first, fall back to withheld
  // cloudfront-viewer-address (0.0.0.0:443) on HTTP 403, and remember per client.
  bool _preferWithheldViewer = false;

  String? get _runtimeToken => _globalRuntimeToken;
  set _runtimeToken(String? val) => _globalRuntimeToken = val;
  Future<void>? _tokenFetchFuture;

  late final String _userAgent;
  late final String _clientInfo;
  late final String _spoofedIp;

  String get userAgent => _userAgent;
  String get clientInfo => _clientInfo;
  String get spoofedIp => _spoofedIp;

  MovieBoxApiService() {
    _initDeviceIdentity();
  }

  void _initDeviceIdentity() {
    const androidVersions = [
      ["9", "PQ3A.190605.03081104"],
      ["10", "QP1A.191005.007.A3"],
      ["11", "RP1A.200720.011"],
      ["12", "S1B.220414.015"],
      ["13", "TQ2A.230405.003"],
    ];
    const redmiDevices = [
      ["23078RKD5C", "Redmi"],
      ["2201117TY", "Redmi"],
      ["2201117TG", "Redmi"],
      ["22101316G", "Redmi"],
      ["21121210G", "Redmi"],
      ["M2012K11AG", "Redmi"],
      ["M2007J20CG", "Redmi"],
    ];
    const versionCodes = [50020117, 50020118, 50020119, 50020120, 50020121];
    const networkTypes = ["NETWORK_WIFI", "NETWORK_MOBILE"];
    const timezones = [
      "Asia/Kolkata",
      "Asia/Shanghai",
      "Asia/Tokyo",
      "America/New_York",
      "Europe/London",
    ];

    final android = androidVersions[_rng.nextInt(androidVersions.length)];
    final device = redmiDevices[_rng.nextInt(redmiDevices.length)];
    final versionCode = versionCodes[_rng.nextInt(versionCodes.length)];
    final network = networkTypes[_rng.nextInt(networkTypes.length)];
    final timezone = timezones[_rng.nextInt(timezones.length)];
    final gaid = _randomUuid();
    final deviceId = _randomHex(32);

    _userAgent =
        "com.community.oneroom/$versionCode (Linux; U; Android ${android[0]}; en_US; ${device[0]}; Build/${android[1]}; Cronet/135.0.7012.3)";

    _clientInfo =
        '{"package_name":"com.community.oneroom","version_name":"4.0.01.0813.03","version_code":$versionCode,"os":"android","os_version":"${android[0]}","install_ch":"ps","device_id":"$deviceId","install_store":"ps","gaid":"$gaid","brand":"${device[1]}","model":"${device[0]}","system_language":"en","net":"$network","region":"US","timezone":"$timezone","sp_code":"40401","X-Play-Mode":"2"}';

    const ipPrefixes = [
      "103.241", "49.36", "117.195", "106.198", "122.162", "157.32", "182.70", "103.58", "27.60", "59.90"
    ];
    final prefix = ipPrefixes[_rng.nextInt(ipPrefixes.length)];
    final c = 1 + _rng.nextInt(253);
    final d = 1 + _rng.nextInt(253);
    _spoofedIp = "$prefix.$c.$d";
  }

  static String _randomHex(int len) {
    const chars = '0123456789abcdef';
    final sb = StringBuffer();
    for (int i = 0; i < len; i++) {
      sb.write(chars[_rng.nextInt(16)]);
    }
    return sb.toString();
  }

  static String _randomUuid() {
    return "${_randomHex(8)}-${_randomHex(4)}-${_randomHex(4)}-${_randomHex(4)}-${_randomHex(12)}";
  }

  void _absorbXUser(Map<String, String> headers) {
    String xUser = "";
    headers.forEach((key, value) {
      if (key.toLowerCase() == 'x-user') {
        xUser = value;
      }
    });
    if (xUser.isEmpty) return;
    try {
      final payload = jsonDecode(xUser);
      final token = payload['token']?.toString() ?? "";
      if (token.isNotEmpty && token != _runtimeToken) {
        _runtimeToken = token;
        savePersistedSession(token, uid: payload['uid']?.toString() ?? payload['userId']?.toString());
        print("ABSORBED DART RUNTIME TOKEN: $_runtimeToken");
      }
    } catch (_) {}
  }

  /// Parse JWT claims (userId/uid, exp)
  static Map<String, dynamic> parseJwtClaims(String token) {
    try {
      final parts = token.split('.');
      if (parts.length < 2) return {};
      var payload = parts[1].trim();
      final pad = (4 - (payload.length % 4)) % 4;
      if (pad > 0) {
        payload += '=' * pad;
      }
      payload = payload.replaceAll('-', '+').replaceAll('_', '/');
      final decodedBytes = base64.decode(payload);
      final jsonStr = utf8.decode(decodedBytes);
      final map = jsonDecode(jsonStr);
      if (map is Map<String, dynamic>) {
        return map;
      }
    } catch (_) {}
    return {};
  }

  /// Check if a cached token is still valid (at least 60 seconds buffer before expiration)
  static bool isSessionValid({required String token, int? expiresAt, int? createdAt}) {
    if (token.trim().isEmpty) return false;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (expiresAt != null && expiresAt > 0) {
      return (nowSec + 60) < expiresAt;
    }
    if (createdAt != null && createdAt > 0) {
      return nowSec < (createdAt + (7 * 24 * 3600));
    }
    return false;
  }

  /// Save token session to SharedPreferences
  static Future<void> savePersistedSession(String token, {String? uid}) async {
    try {
      final claims = parseJwtClaims(token);
      final exp = int.tryParse(claims['exp']?.toString() ?? '');
      final userId = uid ?? claims['userId']?.toString() ?? claims['uid']?.toString();
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sessionTokenKey, token);
      if (exp != null) await prefs.setInt(_sessionExpKey, exp);
      if (userId != null) await prefs.setString(_sessionUidKey, userId);
      await prefs.setInt(_sessionCreatedKey, nowSec);
    } catch (_) {}
  }

  /// Load persisted session token if still valid
  static Future<String?> loadPersistedSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString(_sessionTokenKey);
      if (token == null || token.isEmpty) return null;
      final exp = prefs.getInt(_sessionExpKey);
      final created = prefs.getInt(_sessionCreatedKey);

      if (isSessionValid(token: token, expiresAt: exp, createdAt: created)) {
        return token;
      }
    } catch (_) {}
    return null;
  }

  /// Invalidate / clear persisted session
  static Future<void> clearPersistedSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_sessionTokenKey);
      await prefs.remove(_sessionExpKey);
      await prefs.remove(_sessionUidKey);
      await prefs.remove(_sessionCreatedKey);
    } catch (_) {}
  }

  /// MD5 Helper
  static String _md5Hex(String data) {
    return md5.convert(utf8.encode(data)).toString().toLowerCase();
  }

  /// Generate X-Client-Token: ts,md5(reverse(ts))
  static String _generateXClientToken(int timestampMs) {
    final tsStr = timestampMs.toString();
    final reversedTs = tsStr.split('').reversed.join('');
    final hash = _md5Hex(reversedTs);
    return "$tsStr,$hash";
  }

  /// MovieBox-TUI v0.1.32: Returns viewer address attempts order.
  /// Tries stock (null) first unless withheld fallback previously succeeded.
  static List<String?> viewerAddressAttempts(bool preferWithheld) {
    return preferWithheld
        ? const [DEFAULT_VIEWER_ADDRESS, null]
        : const [null, DEFAULT_VIEWER_ADDRESS];
  }

  /// MovieBox-TUI v0.1.29: Builds the stamp portion of X-Client-Build.
  static String buildTagStamp(int tsMs, int randPart) {
    final sec = tsMs ~/ 1000;
    final ms = (tsMs % 1000).toString().padLeft(3, '0');
    return "${sec}${ms}000$randPart";
  }

  /// MovieBox-TUI v0.1.29: Builds the full X-Client-Build tag for a certificate SHA-256 hex digest.
  static String buildTagForCert(int tsMs, int randPart, String certSha256Hex) {
    final stamp = buildTagStamp(tsMs, randPart);
    final hash = _md5Hex("$certSha256Hex$BUILD_TAG_SALT$stamp");
    return "$stamp.$hash";
  }

  /// MovieBox-TUI v0.1.29: Generates a fresh X-Client-Build tag for the stock APK cert.
  static String generateXClientBuild(int tsMs) {
    return buildTagForCert(tsMs, _rng.nextInt(1000), STOCK_CERT_SHA256);
  }

  /// MovieBox-TUI v0.1.29: Inserts or replaces X-Client-Build inside x-client-info JSON.
  static String clientInfoWithBuildTag(String clientInfo, String tag) {
    try {
      final decoded = jsonDecode(clientInfo);
      if (decoded is Map<String, dynamic>) {
        decoded['X-Client-Build'] = tag;
        return jsonEncode(decoded);
      }
    } catch (_) {}
    return clientInfo;
  }

  /// Helper to sort query parameters key-alphabetically without encoding values
  static String _sortedQueryString(String url) {
    final uri = Uri.parse(url);
    if (uri.queryParameters.isEmpty) return "";
    
    // Sort keys
    final sortedKeys = uri.queryParametersAll.keys.toList()..sort();
    final List<String> parts = [];
    for (final key in sortedKeys) {
      for (final value in uri.queryParametersAll[key]!) {
        parts.add("$key=$value");
      }
    }
    return parts.join("&");
  }

  /// Build canonical signature string
  static String _buildCanonicalString({
    required String method,
    required String? accept,
    required String? contentType,
    required String url,
    required String? body,
    required int timestampMs,
  }) {
    final uri = Uri.parse(url);
    final path = uri.path;
    final query = _sortedQueryString(url);
    final canonicalUrl = query.isNotEmpty ? "$path?$query" : path;

    String bodyHash = "";
    String bodyLength = "";

    if (body != null) {
      final bodyBytes = utf8.encode(body);
      final truncated = bodyBytes.sublist(
        0,
        bodyBytes.length > 102400 ? 102400 : bodyBytes.length,
      );
      bodyHash = md5.convert(truncated).toString().toLowerCase();
      bodyLength = bodyBytes.length.toString();
    }

    return "${method.toUpperCase()}\n"
        "${accept ?? ''}\n"
        "${contentType ?? ''}\n"
        "$bodyLength\n"
        "$timestampMs\n"
        "$bodyHash\n"
        "$canonicalUrl";
  }

  /// Generate x-tr-signature: ts|2|b64(hmac-md5(canonical, secret))
  static String _generateXTrSignature({
    required String method,
    required String? accept,
    required String? contentType,
    required String url,
    required String? body,
    required int timestampMs,
    bool useAltKey = false,
  }) {
    final canonical = _buildCanonicalString(
      method: method,
      accept: accept,
      contentType: contentType,
      url: url,
      body: body,
      timestampMs: timestampMs,
    );
    
    print("DART CANONICAL:\n$canonical\n--------------");

    final secretB64 = useAltKey ? SECRET_KEY_ALT : SECRET_KEY_DEFAULT;
    final secretBytes = base64.decode(secretB64);
    
    final hmac = Hmac(md5, secretBytes);
    final digest = hmac.convert(utf8.encode(canonical));
    final sigB64 = base64.encode(digest.bytes);

    return "$timestampMs|2|$sigB64";
  }

  /// Assemble final request headers
  Map<String, String> _buildSignedHeaders({
    required String method,
    required String url,
    String accept = "application/json",
    String contentType = "application/json",
    String? body,
    String? authToken,
    String? viewerAddress,
  }) {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final clientToken = _generateXClientToken(ts);
    final signature = _generateXTrSignature(
      method: method,
      accept: accept,
      contentType: contentType,
      url: url,
      body: body,
      timestampMs: ts,
    );
    final buildTag = generateXClientBuild(ts);
    final taggedClientInfo = clientInfoWithBuildTag(_clientInfo, buildTag);

    final Map<String, String> headers = {
      "User-Agent": _userAgent,
      "Accept": accept,
      "Content-Type": contentType,
      "Connection": "keep-alive",
      "X-Client-Token": clientToken,
      "x-tr-signature": signature,
      "x-client-build": buildTag,
      "X-Client-Info": taggedClientInfo,
      "x-client-info": taggedClientInfo,
      "X-Client-Status": "0",
      "x-client-status": "0",
      "x-forwarded-for": _spoofedIp,
      "X-Forwarded-For": _spoofedIp,
      "Accept-Language": "en-US,en;q=0.9,id;q=0.8,*;q=0.5",
      "X-Language": "en",
      "x-language": "en",
      "X-Locale": "en-US",
      "x-locale": "en-US",
      "X-Region": "US",
      "X-Country": "US",
    };

    if (viewerAddress != null) {
      headers["cloudfront-viewer-address"] = viewerAddress;
    }

    if (authToken != null) {
      headers["Authorization"] = "Bearer $authToken";
    }

    return headers;
  }

  /// Public helper for unit tests verifying signed headers.
  Map<String, String> buildSignedHeadersForTest({
    required String method,
    required String url,
    String? body,
    String? authToken,
    String? viewerAddress,
  }) =>
      _buildSignedHeaders(
        method: method,
        url: url,
        body: body,
        authToken: authToken,
        viewerAddress: viewerAddress,
      );

  Future<void> _ensureToken() async {
    if (_runtimeToken != null) return;
    if (_tokenFetchFuture != null) {
      return _tokenFetchFuture;
    }
    
    _tokenFetchFuture = () async {
      // 1. Check persisted session in SharedPreferences
      final cachedToken = await loadPersistedSession();
      if (cachedToken != null) {
        _runtimeToken = cachedToken;
        print("Reusing valid persisted MovieBox token session");
        return;
      }

      print("No valid persisted token found. Fetching token via visitor-login...");

      // 2. Try visitor-login first (official guest session endpoint)
      try {
        final res = await _request(
          "POST",
          "/wefeed-mobile-bff/user-api/visitor-login",
          body: {},
        );
        final data = res['data'] is Map ? res['data'] : res;
        final token = data['token']?.toString();
        if (token != null && token.isNotEmpty) {
          _runtimeToken = token;
          await savePersistedSession(token, uid: data['uid']?.toString() ?? data['userId']?.toString());
          print("Obtained runtime token via visitor-login: $_runtimeToken");
          return;
        }
      } catch (e) {
        print("visitor-login error: $e, falling back to getHomepage");
      }

      // 3. Fallback: getHomepage to absorb from x-user
      try {
        await getHomepage(page: 1, tabId: 0);
        print("Token fetched successfully via getHomepage: $_runtimeToken");
      } catch (e) {
        print("Failed to fetch token: $e");
      }
    }().whenComplete(() {
      _tokenFetchFuture = null;
    });
    return _tokenFetchFuture;
  }

  /// Generic request handler with pool fallback and sticky withheld viewer-address fallback
  Future<Map<String, dynamic>> _request(
    String method,
    String pathAndQuery, {
    Map<String, dynamic>? body,
    bool isRetryAfterRefresh = false,
  }) async {
    final isAuthExempt = pathAndQuery.contains("tab-operating") || pathAndQuery.contains("visitor-login");
    if (_runtimeToken == null && !isAuthExempt) {
      await _ensureToken();
    }

    final attempts = viewerAddressAttempts(_preferWithheldViewer);
    ApiException? last403;

    for (final viewerAddress in attempts) {
      try {
        final result = await _requestHosts(
          method,
          pathAndQuery,
          body: body,
          isAuthExempt: isAuthExempt,
          isRetryAfterRefresh: isRetryAfterRefresh,
          viewerAddress: viewerAddress,
        );
        final usedWithheld = viewerAddress != null;
        if (usedWithheld != _preferWithheldViewer) {
          _preferWithheldViewer = usedWithheld;
        }
        return result;
      } on ApiException catch (e) {
        if (e.statusCode == 403) {
          last403 = e;
          continue;
        }
        rethrow;
      }
    }

    // Both viewer address strategies returned 403; refresh token once if not auth-exempt.
    if (!isAuthExempt && _runtimeToken != null) {
      _runtimeToken = null;
      await clearPersistedSession();
      await _ensureToken();
      if (_runtimeToken != null) {
        return _requestHosts(
          method,
          pathAndQuery,
          body: body,
          isAuthExempt: true,
          isRetryAfterRefresh: isRetryAfterRefresh,
          viewerAddress: _preferWithheldViewer ? DEFAULT_VIEWER_ADDRESS : null,
        );
      }
    }

    throw last403 ?? ApiException("Akses ditolak (HTTP 403)", statusCode: 403);
  }

  Future<Map<String, dynamic>> _requestHosts(
    String method,
    String pathAndQuery, {
    Map<String, dynamic>? body,
    required bool isAuthExempt,
    bool isRetryAfterRefresh = false,
    String? viewerAddress,
  }) async {
    Object? lastError;

    // Order hosts starting with the active base
    final pool = hostPool;
    final orderedHosts = [
      _activeBase,
      ...pool.where((element) => element != _activeBase)
    ];

    for (final base in orderedHosts) {
      final url = "$base$pathAndQuery";
      final bodyStr = body != null ? jsonEncode(body) : null;
      final contentType = method == "POST" ? "application/json; charset=utf-8" : "application/json";
      final headers = _buildSignedHeaders(
        method: method,
        url: url,
        contentType: contentType,
        body: bodyStr,
        authToken: _runtimeToken,
        viewerAddress: viewerAddress,
      );

      try {
        final http.Response response;
        if (method == "GET") {
          response = await http.get(Uri.parse(url), headers: headers)
              .timeout(const Duration(seconds: 8));
        } else {
          response = await http.post(
            Uri.parse(url),
            headers: headers,
            body: bodyStr,
          ).timeout(const Duration(seconds: 8));
        }

        // Always try to absorb token if present in response headers
        _absorbXUser(response.headers);

        if (response.statusCode == 200) {
          final resData = jsonDecode(response.body);
          _activeBase = base; // Lock in successful base

          if (resData is Map && resData.containsKey("data")) {
            return Map<String, dynamic>.from(resData["data"]);
          }
          return Map<String, dynamic>.from(resData);
        } else if (response.statusCode == 429) {
          int retryAfterSec = 2;
          final retryHeader = response.headers['retry-after'];
          if (retryHeader != null) {
            retryAfterSec = int.tryParse(retryHeader) ?? 2;
          }
          print("Rate limited (429) on $url. Waiting ${retryAfterSec}s before retrying...");
          await Future.delayed(Duration(seconds: retryAfterSec));

          final retryHeaders = _buildSignedHeaders(
            method: method,
            url: url,
            contentType: contentType,
            body: bodyStr,
            authToken: _runtimeToken,
            viewerAddress: viewerAddress,
          );
          final http.Response retryResponse;
          if (method == "GET") {
            retryResponse = await http.get(Uri.parse(url), headers: retryHeaders)
                .timeout(const Duration(seconds: 8));
          } else {
            retryResponse = await http.post(
              Uri.parse(url),
              headers: retryHeaders,
              body: bodyStr,
            ).timeout(const Duration(seconds: 8));
          }

          _absorbXUser(retryResponse.headers);

          if (retryResponse.statusCode == 200) {
            final resData = jsonDecode(retryResponse.body);
            _activeBase = base;
            if (resData is Map && resData.containsKey("data")) {
              return Map<String, dynamic>.from(resData["data"]);
            }
            return Map<String, dynamic>.from(resData);
          } else {
            lastError = RateLimitException(
              "Server membatasi akses (Rate Limited oleh server). Silakan tunggu beberapa saat.",
              retryAfter: Duration(seconds: retryAfterSec),
            );
            continue;
          }
        } else if (response.statusCode == 403) {
          // Let caller try withheld cloudfront-viewer-address fallback before invalidating session.
          throw ApiException(
            "Server mengembalikan kode 403 untuk $url",
            statusCode: 403,
          );
        } else {
          if (response.statusCode == 401 || response.statusCode == 441) {
            _runtimeToken = null; // Clear token to force refresh
            clearPersistedSession();
            if (!isAuthExempt) {
              print("Auth failed with ${response.statusCode}. Retrying with a new token...");
              await _ensureToken();
              if (_runtimeToken != null) {
                final retryHeaders = _buildSignedHeaders(
                  method: method,
                  url: url,
                  contentType: contentType,
                  body: bodyStr,
                  authToken: _runtimeToken,
                  viewerAddress: viewerAddress,
                );
                final http.Response retryResponse;
                if (method == "GET") {
                  retryResponse = await http.get(Uri.parse(url), headers: retryHeaders)
                      .timeout(const Duration(seconds: 8));
                } else {
                  retryResponse = await http.post(
                    Uri.parse(url),
                    headers: retryHeaders,
                    body: bodyStr,
                  ).timeout(const Duration(seconds: 8));
                }

                _absorbXUser(retryResponse.headers);

                if (retryResponse.statusCode == 200) {
                  final resData = jsonDecode(retryResponse.body);
                  _activeBase = base; // Lock in successful base
                  if (resData is Map && resData.containsKey("data")) {
                    return Map<String, dynamic>.from(resData["data"]);
                  }
                  return Map<String, dynamic>.from(resData);
                } else {
                  lastError = ApiException(
                    "Server mengembalikan kode ${retryResponse.statusCode} untuk $url",
                    statusCode: retryResponse.statusCode,
                  );
                  continue; // Try next host
                }
              }
            }
          }
          lastError = ApiException(
            "Server mengembalikan kode ${response.statusCode} untuk $url",
            statusCode: response.statusCode,
          );
        }
      } catch (e) {
        if (e is ApiException && e.statusCode == 403) {
          rethrow;
        }
        if (e is RateLimitException || e is ApiException) {
          lastError = e;
        } else {
          lastError = NetworkConnectionException(
            "Koneksi jaringan gagal ke $url. Periksa koneksi internet Anda.",
          );
        }
      }
    }
    // If all hosts in the pool failed and we haven't retried yet,
    // trigger on-demand Remote Config refresh to get updated host pool
    if (!isRetryAfterRefresh) {
      final refreshed = await RemoteConfigService.instance
          .refreshConfigOnFailure(reason: 'moviebox_hosts_exhausted');
      if (refreshed) {
        final newPool = hostPool;
        if (newPool.isNotEmpty) {
          _activeBase = newPool.first;
          return _requestHosts(
            method,
            pathAndQuery,
            body: body,
            isAuthExempt: isAuthExempt,
            isRetryAfterRefresh: true,
            viewerAddress: viewerAddress,
          );
        }
      }
    }

    throw lastError ?? NetworkConnectionException("Semua host server gagal merespons. Periksa koneksi internet Anda.");
  }

  // --- API Endpoints ---

  /// Get Homepage items
  Future<Map<String, dynamic>> getHomepage({int page = 1, int tabId = 0}) async {
    return _request(
      "GET",
      "/wefeed-mobile-bff/tab-operating?page=$page&tabId=$tabId&version=",
    );
  }

  /// Validates a base resource URL and formats it as MPEG-DASH manifest index.mpd.
  /// MovieBox-TUI v0.1.27: strictly enforces that the path must contain `/dash/`,
  /// rejecting legacy or unhosted `/hls/` signed targets which return HTTP 404.
  static String? toDashMpd(String urlStr) {
    var base = urlStr.trim();
    while (base.endsWith('*') || base.endsWith('/')) {
      base = base.substring(0, base.length - 1).trim();
    }
    if (base.isNotEmpty &&
        (base.startsWith('http://') || base.startsWith('https://')) &&
        base.contains('/dash/')) {
      return '$base/index.mpd';
    }
    return null;
  }

  /// Checks whether a URL or path is a valid DASH manifest path (`/dash/` only, not `/hls/`).
  static bool isValidDashPath(String url) {
    if (url.isEmpty) return false;
    final lower = url.toLowerCase();
    if (lower.contains('/hls/')) return false;
    return lower.contains('/dash/');
  }

  /// Decode CloudFront-Policy or Edge-Cache-Cookie from signed cookie string to obtain MPEG-DASH manifest URL
  /// MovieBox-TUI v0.1.27: strictly enforces `/dash/` in the decoded path policy and drops unhosted `/hls/` targets.
  static String? resolveDashManifestFromPolicy(String signCookie) {
    if (signCookie.isEmpty) return null;
    for (final part in signCookie.split(';')) {
      final trimmed = part.trim();

      // MovieBox-TUI v0.1.22: Edge-Cache-Cookie urlprefix decoding
      if (trimmed.contains('urlprefix=')) {
        final idx = trimmed.indexOf('urlprefix=');
        final prefixPart = trimmed.substring(idx + 'urlprefix='.length);
        final b64Token = prefixPart.split(':').first.trim();
        var normalized = b64Token
            .replaceAll('-', '+')
            .replaceAll('_', '/');
        final pad = (4 - (normalized.length % 4)) % 4;
        if (pad > 0 && pad < 4) {
          normalized += '=' * pad;
        }
        try {
          final decodedBytes = base64.decode(normalized);
          final urlStr = utf8.decode(decodedBytes);
          final mpd = toDashMpd(urlStr);
          if (mpd != null) return mpd;
        } catch (_) {}
      }

      // CloudFront-Policy decoding
      if (trimmed.startsWith('CloudFront-Policy=')) {
        final raw = trimmed.substring('CloudFront-Policy='.length).trim();
        String normalized = raw
            .replaceAll('-', '+')
            .replaceAll('_', '=')
            .replaceAll('~', '/');
        final pad = (4 - (normalized.length % 4)) % 4;
        if (pad > 0 && pad < 4) {
          normalized += '=' * pad;
        }
        try {
          final decodedBytes = base64.decode(normalized);
          final jsonStr = utf8.decode(decodedBytes);
          final data = jsonDecode(jsonStr);
          final statements = data['Statement'] as List?;
          if (statements != null && statements.isNotEmpty) {
            final resource = statements[0]['Resource']?.toString() ?? '';
            final mpd = toDashMpd(resource);
            if (mpd != null) return mpd;
          }
        } catch (_) {}
      }
    }
    return null;
  }

  /// Check whether a given URL points to the deprecated version notification MP4 video
  static bool isDeprecationNoticeUrl(String url) {
    if (url.isEmpty) return false;
    final lower = url.toLowerCase();
    return lower.contains("1c7de0bd3393702d9191801f15f88f8d") ||
           lower.contains("9a0461bc39da389663bf3dbb17091d3f") ||
           lower.contains("b164fbfb4347792950bdfbfb563d39d9") ||
           lower.contains("/notice.mp4") ||
           (lower.contains("macdn.aoneroom.com") && lower.contains("/other/"));
  }

  /// Clean titles by removing tags, season prefixes, resolution tags, brackets
  static String cleanMovieBoxTitle(String rawTitle) {
    var title = rawTitle.trim();
    if (title.isEmpty) return "";

    while (title.startsWith('[')) {
      final closePos = title.indexOf(']');
      if (closePos != -1) {
        final remainder = title.substring(closePos + 1).trim();
        if (remainder.isNotEmpty) {
          title = remainder;
        } else {
          break;
        }
      } else {
        break;
      }
    }

    final openBracket = title.indexOf('[');
    if (openBracket > 0) {
      title = title.substring(0, openBracket).trim();
    }

    final openParen = title.indexOf('(');
    if (openParen > 0) {
      final inside = title.substring(openParen + 1);
      final insideContent = inside.split(')').first.trim();
      final year = int.tryParse(insideContent);
      final isYear = insideContent.length == 4 && year != null && year >= 1900 && year <= 2099;
      if (!isYear) {
        title = title.substring(0, openParen).trim();
      }
    }

    final dashPos = title.lastIndexOf(" - ");
    if (dashPos != -1) {
      final suffix = title.substring(dashPos + 3).toLowerCase();
      const tags = [
        "hindi", "tamil", "telugu", "kannada", "malayalam", "bengali",
        "marathi", "punjabi", "gujarati", "urdu", "english", "spanish",
        "french", "german", "italian", "japanese", "korean", "chinese",
        "russian", "portuguese", "turkish", "arabic", "dub", "audio",
        "multi", "season"
      ];
      if (tags.any((t) => suffix.contains(t))) {
        title = title.substring(0, dashPos).trim();
      }
    }

    return title.trim();
  }

  /// MovieBox-TUI v0.1.28: Reads resolution from a source page link such as
  /// `.../Inception-480P-h265` or `.../movie_1080P-.html/season-0`.
  static int? resolutionFromSourceLink(String source) {
    if (source.isEmpty) return null;
    final match = RegExp(r'[-_](\d{3,4})[pP](?=[-_./?#]|$)').firstMatch(source);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  /// MovieBox-TUI v0.1.28: Parses signed CDN files listed under
  /// `resourceDetectors` in subject details, which still point at real media
  /// while `play-info` and `resource` may only return the upgrade placeholder clip.
  static List<Map<String, dynamic>> extractDetectorReleases({
    required Map<String, dynamic> details,
    int se = 0,
    int ep = 0,
    required String userAgent,
  }) {
    final data = details['data'] is Map
        ? Map<String, dynamic>.from(details['data'] as Map)
        : details;
    final detectors = data['resourceDetectors'];
    if (detectors is! List || detectors.isEmpty) return [];

    final title = (data['title'] ?? 'MovieBox Stream').toString();
    final List<Map<String, dynamic>> items = [];

    for (final detector in detectors) {
      if (detector is! Map) continue;
      final resList = detector['resolutionList'];
      if (resList is List && resList.isNotEmpty) {
        for (final entry in resList) {
          if (entry is Map) {
            items.add(Map<String, dynamic>.from(entry));
          }
        }
        continue;
      }

      // Single-file detector without a resolutionList.
      final downloadUrl = detector['downloadUrl']?.toString() ?? '';
      if (downloadUrl.isEmpty) continue;
      final source = detector['resourceLink']?.toString() ?? '';
      final item = <String, dynamic>{
        'title': title,
        'resourceLink': downloadUrl,
        'se': 0,
        'ep': 0,
      };
      if (detector['firstSize'] != null) item['size'] = detector['firstSize'];
      if (detector['codecName'] != null) item['codecName'] = detector['codecName'];
      if (detector['resourceId'] != null) item['resourceId'] = detector['resourceId'];
      if (detector['uploadBy'] != null) item['uploadBy'] = detector['uploadBy'];
      final resFromSource = resolutionFromSourceLink(source);
      if (resFromSource != null) {
        item['resolution'] = resFromSource;
      }
      items.add(item);
    }

    final headers = directMp4Headers(userAgent: userAgent);
    final List<Map<String, dynamic>> releases = [];

    for (final item in items) {
      final itemSe = int.tryParse(item['se']?.toString() ?? '') ?? 0;
      final itemEp = int.tryParse(item['ep']?.toString() ?? '') ?? 0;
      if (itemSe != se || itemEp != ep) continue;

      final link = (item['resourceLink'] ?? item['resource_link'] ?? item['url'] ?? '').toString().trim();
      if (link.isEmpty || isDeprecationNoticeUrl(link)) continue;
      final uri = Uri.tryParse(link);
      if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) continue;

      final release = Map<String, dynamic>.from(item);
      release['resourceLink'] = link;
      release['resource_link'] = link;
      release['url'] = link;
      release['direct_file'] = true;
      release['directFile'] = true;
      release['format'] = 'MP4';
      release['signCookie'] = '';
      release['headers'] = headers;
      release['httpHeaders'] = headers;

      final resVal = int.tryParse(release['resolution']?.toString() ?? '') ?? 0;
      final codec = (release['codecName'] ?? release['codec_name'] ?? 'hevc').toString();
      release['fileName'] ??= resVal > 0
          ? "${cleanMovieBoxTitle(title)} ${resVal}p $codec"
          : cleanMovieBoxTitle(title);

      releases.add(release);
    }

    return releases;
  }

  /// MovieBox-TUI v0.1.27: Recovers a direct MP4 stream from resource-position/v2 payload when encountering a deprecation notice URL.
  /// Matches on resourceId, season, episode, verifies http/https URL, updates file size,
  /// sets direct_file to true, and strips Referer header (direct MP4 CDN rejects DASH Referer with 429).
  static Map<String, dynamic>? recoverResourceFromPositionPayload({
    required Map<String, dynamic> payload,
    required Map<String, dynamic> original,
    required String userAgent,
  }) {
    final originalResourceId = (original['resourceId'] ?? original['resource_id'] ?? original['id'])?.toString();
    if (originalResourceId == null || originalResourceId.isEmpty) return null;

    final origSe = int.tryParse(original['se']?.toString() ?? '') ?? 0;
    final origEp = int.tryParse(original['ep']?.toString() ?? '') ?? 0;

    final data = (payload['data'] is Map) ? payload['data'] as Map : payload;
    final items = data['list'] ?? data['items'] ?? (payload['list'] ?? payload['items']);
    if (items is! List) return null;

    for (final item in items) {
      if (item is! Map) continue;
      final candidateId = (item['resourceId'] ?? item['resource_id'] ?? item['id'])?.toString();
      if (candidateId != originalResourceId) continue;

      final candSe = int.tryParse(item['se']?.toString() ?? '') ?? 0;
      final candEp = int.tryParse(item['ep']?.toString() ?? '') ?? 0;
      if (candSe != origSe || candEp != origEp) continue;

      final candUrl = (item['resourceLink'] ?? item['resource_link'] ?? item['url'] ?? '').toString();
      if (candUrl.isEmpty || isDeprecationNoticeUrl(candUrl)) continue;

      final uri = Uri.tryParse(candUrl);
      if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) continue;

      final recovered = Map<String, dynamic>.from(original);
      recovered['resourceLink'] = candUrl;
      recovered['resource_link'] = candUrl;
      recovered['url'] = candUrl;
      recovered['direct_file'] = true;
      recovered['directFile'] = true;
      recovered['format'] = 'MP4';
      recovered['signCookie'] = '';

      // The original size belongs to the placeholder clip, not the recovered file.
      final candSize = int.tryParse(item['size']?.toString() ?? '') ?? 0;
      if (candSize > 0) {
        recovered['size'] = candSize;
      }

      final candRes = int.tryParse(item['resolution']?.toString() ?? '');
      if (candRes != null && candRes > 0) {
        recovered['resolution'] ??= candRes;
      }

      // Direct MP4s reject the DASH Referer with HTTP 429: send only User-Agent
      final directHeaders = directMp4Headers(userAgent: userAgent);
      recovered['headers'] = directHeaders;
      recovered['httpHeaders'] = directHeaders;

      return recovered;
    }
    return null;
  }

  /// Recovers a stream if its URL points to a deprecation notice placeholder video.
  Future<Map<String, dynamic>?> recoverNoticeStream({
    required String subjectId,
    required Map<String, dynamic> stream,
  }) async {
    final link = (stream['resourceLink'] ?? stream['resource_link'] ?? stream['url'] ?? '').toString();
    if (!isDeprecationNoticeUrl(link)) return stream;

    final resourceId = (stream['resourceId'] ?? stream['resource_id'] ?? stream['id'])?.toString();
    if (resourceId == null || resourceId.isEmpty) return null;

    try {
      final posPayload = await getResourcePosition(
        subjectId: subjectId,
        resourceId: resourceId,
        failedUrl: link,
      );
      return recoverResourceFromPositionPayload(
        payload: posPayload,
        original: stream,
        userAgent: _userAgent,
      );
    } catch (_) {
      return null;
    }
  }

  /// Search movies & TV shows
  Future<Map<String, dynamic>> search({
    required String query,
    int page = 1,
    int perPage = 20,
    int subjectType = 0, // 0 = ALL, 1 = MOVIES, 2 = TV_SERIES
  }) async {
    final payload = {
      "keyword": query,
      "page": page,
      "perPage": perPage,
      "subjectType": subjectType,
    };
    Map<String, dynamic> res;
    try {
      res = await _request(
        "POST",
        "/wefeed-mobile-bff/subject-api/search/v2",
        body: payload,
      );
    } catch (_) {
      res = await _request(
        "POST",
        "/wefeed-mobile-bff/subject-api/search",
        body: payload,
      );
    }

    // Normalize subjects across API schema variations
    // v2: { results: [ { subjects: [ ... ] } ] }
    // v1: { list: [ ... ] } or { items: [ ... ] }
    List<dynamic> subjects = [];
    if (res['results'] is List && (res['results'] as List).isNotEmpty) {
      final firstGroup = (res['results'] as List).first;
      if (firstGroup is Map && firstGroup['subjects'] is List) {
        subjects = List<dynamic>.from(firstGroup['subjects'] as List);
      }
    }
    if (subjects.isEmpty && res['items'] is List) {
      subjects = List<dynamic>.from(res['items'] as List);
    }
    if (subjects.isEmpty && res['list'] is List) {
      subjects = List<dynamic>.from(res['list'] as List);
    }

    return {
      ...res,
      'items': subjects,
      'list': subjects,
    };
  }

  /// Get Details of a Movie/TV show
  Future<Map<String, dynamic>> getDetails({required String subjectId}) async {
    return _request(
      "GET",
      "/wefeed-mobile-bff/subject-api/get?subjectId=$subjectId",
    );
  }

  /// Get Season details for a TV show
  Future<Map<String, dynamic>> getSeasonInfo({required String subjectId}) async {
    return _request(
      "GET",
      "/wefeed-mobile-bff/subject-api/season-info?subjectId=$subjectId",
    );
  }

  /// Get Playback Info (v2 API for MPEG-DASH streams with CloudFront signed cookies)
  Future<Map<String, dynamic>> getPlayInfo({
    required String subjectId,
    int se = 0,
    int ep = 0,
  }) async {
    final path = (se > 0 || ep > 0)
        ? "/wefeed-mobile-bff/subject-api/play-info/v2?subjectId=$subjectId&se=$se&ep=$ep"
        : "/wefeed-mobile-bff/subject-api/play-info/v2?subjectId=$subjectId";
    return _request("GET", path);
  }

  /// MovieBox-TUI v0.1.27: Generates the query path for targeting exact episode resources via `/resource/v2`.
  /// The legacy resource listing ignores se/ep and paginates the entire series.
  static String episodeResourcePath({
    required String subjectId,
    int se = 0,
    int ep = 0,
    int page = 1,
    int perPage = 20,
    int resolution = 0,
  }) {
    return "/wefeed-mobile-bff/subject-api/resource/v2?subjectId=$subjectId&page=$page&perPage=$perPage&all=0&startPosition=1&endPosition=1&pagerMode=2&resolution=$resolution&se=$se&epFrom=$ep&epTo=$ep&isVip=true";
  }

  /// MovieBox-TUI v0.1.27: Generates the failover query path to recover real signed MP4 from deprecation notice clip.
  static String resourcePositionPath({
    required String subjectId,
    required String resourceId,
    required String failedUrl,
  }) {
    return "/wefeed-mobile-bff/subject-api/resource-position/v2?subjectId=$subjectId&resourceId=$resourceId&failUrl=${Uri.encodeComponent(failedUrl)}&failCode=404&resourceNum=0&isVip=true";
  }

  /// Generates the legacy resource listing path with pagination.
  static String resourcePagePath({
    required String subjectId,
    int se = 0,
    int ep = 0,
    int resolution = 0,
    int page = 1,
    int perPage = 20,
  }) {
    final resParam = resolution > 0 ? '&resolution=$resolution' : '';
    if (se == 0 && ep == 0) {
      return "/wefeed-mobile-bff/subject-api/resource?subjectId=$subjectId&page=$page&perPage=$perPage$resParam";
    } else {
      return "/wefeed-mobile-bff/subject-api/resource?subjectId=$subjectId&se=$se&ep=$ep&page=$page&perPage=$perPage$resParam";
    }
  }

  /// MovieBox-TUI v0.1.27: Filters a list of raw resource items strictly matching the requested season and episode.
  /// If [se] == 0 and [ep] == 0 (e.g. movie), returns all items.
  static List<Map<String, dynamic>> filterEpisodeResources(
    List<dynamic> items, {
    int se = 0,
    int ep = 0,
  }) {
    final List<Map<String, dynamic>> matched = [];
    for (final item in items) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final itemSe = int.tryParse(map['se']?.toString() ?? '') ?? 0;
      final itemEp = int.tryParse(map['ep']?.toString() ?? '') ?? 0;
      if (se == 0 && ep == 0) {
        matched.add(map);
      } else if (itemSe == se && itemEp == ep) {
        matched.add(map);
      }
    }
    return matched;
  }

  /// MovieBox-TUI v0.1.27: Episode resource endpoint using /resource/v2 targeting exact seasons & episodes.
  /// The legacy resource listing ignores se/ep and paginates the entire series.
  Future<Map<String, dynamic>> getEpisodeResources({
    required String subjectId,
    int se = 0,
    int ep = 0,
    int resolution = 0,
    int page = 1,
    int perPage = 20,
  }) async {
    return _request(
      "GET",
      episodeResourcePath(
        subjectId: subjectId,
        se: se,
        ep: ep,
        page: page,
        perPage: perPage,
        resolution: resolution,
      ),
    );
  }

  /// MovieBox-TUI v0.1.27: Failover endpoint to recover original direct stream from deprecation notice MP4.
  Future<Map<String, dynamic>> getResourcePosition({
    required String subjectId,
    required String resourceId,
    required String failedUrl,
  }) async {
    return _request(
      "GET",
      resourcePositionPath(
        subjectId: subjectId,
        resourceId: resourceId,
        failedUrl: failedUrl,
      ),
    );
  }

  /// Legacy raw resource endpoint (M3U8 / MP4 files)
  Future<Map<String, dynamic>> _getRawResources({
    required String subjectId,
    int se = 0,
    int ep = 0,
    int resolution = 1080,
    int page = 1,
  }) async {
    return _request(
      "GET",
      resourcePagePath(
        subjectId: subjectId,
        se: se,
        ep: ep,
        resolution: resolution,
        page: page,
      ),
    );
  }

  /// MovieBox-TUI v0.1.31 (f7d6400): Checks whether a release carries a Cookie header.
  static bool hasCookieHeader(Map<String, dynamic> release) {
    final headers = release['headers'] ?? release['httpHeaders'];
    if (headers is Map) {
      for (final entry in headers.entries) {
        if (entry.key.toString().toLowerCase() == 'cookie' &&
            entry.value.toString().trim().isNotEmpty) {
          return true;
        }
      }
    }
    return false;
  }

  /// MovieBox-TUI v0.1.31 (f7d6400): Deduplicates releases by base URL + resolution,
  /// ensuring entries with signed Cookie headers always replace cookieless duplicates.
  static void pushUniqueRelease(
    List<Map<String, dynamic>> releases,
    Set<String> seenKeys,
    Map<String, dynamic> rel,
  ) {
    final link = (rel['resourceLink'] ?? rel['resource_link'] ?? rel['url'] ?? '').toString();
    final base = link.split('?').first.trim();
    final res = rel['resolution']?.toString() ?? '';
    final dedupKey = "${base}_$res";
    if (base.isNotEmpty && !seenKeys.add(dedupKey)) {
      if (hasCookieHeader(rel)) {
        final existingIdx = releases.indexWhere((r) {
          if (hasCookieHeader(r)) return false;
          final rLink = (r['resourceLink'] ?? r['resource_link'] ?? r['url'] ?? '').toString();
          final rBase = rLink.split('?').first.trim();
          final rRes = r['resolution']?.toString() ?? '';
          return rBase == base && rRes == res;
        });
        if (existingIdx != -1) {
          releases[existingIdx] = rel;
        }
      }
      return;
    }
    releases.add(rel);
  }

  /// Get Streaming video resources (MPEG-DASH / MP4 files)
  /// Prioritizes play-info/v2 DASH streams, decodes CloudFront signed policy,
  /// attaches authentication headers, links resourceId for captions,
  /// and automatically filters out deprecation notice videos.
  Future<Map<String, dynamic>> getResources({
    required String subjectId,
    int se = 0,
    int ep = 0,
    int resolution = 1080,
  }) async {
    // 1. Fetch subject details (for resourceDetectors), play-info/v2, and exact
    // episode resource/v2 in parallel (MovieBox-TUI v0.1.27 / v0.1.28).
    Object? playInfoError;
    final detailsFuture = getDetails(subjectId: subjectId)
        .catchError((_) => <String, dynamic>{});
    final playInfoFuture = getPlayInfo(subjectId: subjectId, se: se, ep: ep)
        .catchError((e) {
      playInfoError = e;
      return <String, dynamic>{};
    });
    final episodeResourceFuture = getEpisodeResources(
      subjectId: subjectId,
      se: se,
      ep: ep,
      resolution: 0,
    ).catchError((_) => <String, dynamic>{});

    final results = await Future.wait([
      detailsFuture,
      playInfoFuture,
      episodeResourceFuture,
    ]);
    final details = results[0];
    final playInfo = results[1];
    var rawRes = results[2];

    final detectorReleases = extractDetectorReleases(
      details: details,
      se: se,
      ep: ep,
      userAgent: _userAgent,
    );

    int placeholderCount = 0;

    var rawList = (rawRes['list'] ?? (rawRes['data'] is Map ? rawRes['data']['list'] : null) ?? []) as List<dynamic>;

    // Fallback to legacy raw resources if /resource/v2 returned empty or failed.
    // Upstream calculates the page based on episode: (ep - 1) ~/ 20 + 1
    // because legacy resource listing paginates the entire series.
    if (rawList.isEmpty) {
      try {
        final legacyPage = ep > 0 ? ((ep - 1) ~/ 20 + 1) : 1;
        rawRes = await _getRawResources(
          subjectId: subjectId,
          se: se,
          ep: ep,
          resolution: resolution,
          page: legacyPage,
        ).catchError((_) => <String, dynamic>{});
        rawList = (rawRes['list'] ?? (rawRes['data'] is Map ? rawRes['data']['list'] : null) ?? []) as List<dynamic>;
      } catch (_) {}
    }

    // Grab raw resources list to extract matching resourceId (needed for captions)
    String? matchedResourceId;
    final matchedItems = filterEpisodeResources(rawList, se: se, ep: ep);
    if (matchedItems.isNotEmpty) {
      matchedResourceId = matchedItems.first['resourceId']?.toString() ?? matchedItems.first['id']?.toString();
    } else if (rawList.isNotEmpty && rawList.first is Map) {
      matchedResourceId = rawList.first['resourceId']?.toString() ?? rawList.first['id']?.toString();
    }

    final playData = playInfo['data'] is Map ? playInfo['data'] as Map<String, dynamic> : playInfo;
    final rawStreams = (playData['streams'] as List<dynamic>?) ?? [];
    final List<Map<String, dynamic>> adaptedStreams = [];

    for (final st in rawStreams) {
      if (st is! Map) continue;
      final signCookie = (st['signCookie'] ?? '').toString();
      final streamUrl = (st['url'] ?? '').toString();

      // Attempt DASH manifest extraction from signCookie
      String? playableUrl = resolveDashManifestFromPolicy(signCookie);

      // If no DASH manifest, check if streamUrl is a deprecation notice URL and attempt recovery
      if (playableUrl == null) {
        if (isDeprecationNoticeUrl(streamUrl)) {
          final streamId = st['id']?.toString() ?? matchedResourceId;
          if (streamId != null && streamId.isNotEmpty) {
            final mockItem = {
              'resourceId': streamId,
              'se': se,
              'ep': ep,
              'size': int.tryParse(st['size']?.toString() ?? '') ?? 0,
              'url': streamUrl,
              'resourceLink': streamUrl,
            };
            final recovered = await recoverNoticeStream(
              subjectId: subjectId,
              stream: mockItem,
            );
            if (recovered != null) {
              playableUrl = (recovered['resourceLink'] ?? recovered['url'])?.toString();
            } else {
              placeholderCount++;
            }
          } else {
            placeholderCount++;
          }
        } else if (streamUrl.startsWith('http')) {
          final isStreamMpd = streamUrl.toLowerCase().contains('.mpd');
          final isStreamDashFormat = (st['format'] ?? '').toString().toUpperCase() == 'DASH';
          final lowerUrl = streamUrl.toLowerCase();
          final isPreviewDash = (isStreamMpd || isStreamDashFormat) &&
              lowerUrl.contains('/preview/') &&
              !lowerUrl.contains('/hls/');
          if ((isStreamMpd || isStreamDashFormat) && !isValidDashPath(streamUrl) && !isPreviewDash) {
            // Drop unhosted /hls/ DASH manifests to prevent HTTP 404
            playableUrl = null;
          } else {
            playableUrl = streamUrl;
          }
        }
      }

      if (playableUrl == null) continue;

      final isPreview = playableUrl.toLowerCase().contains('/preview/');
      final isDash = ((playableUrl.endsWith('.mpd') ||
                  (st['format'] ?? '').toString().toUpperCase() == 'DASH') &&
              (isValidDashPath(playableUrl) || (isPreview && !playableUrl.toLowerCase().contains('/hls/'))));
      final resStr = (st['resolutions'] ?? playData['displayResolutions'] ?? '1080,720,480').toString();
      final resList = resStr
          .split(',')
          .map((s) => int.tryParse(s.trim()))
          .whereType<int>()
          .toList();
      resList.sort((a, b) => b.compareTo(a)); // Descending resolution sorting
      final maxRes = resList.isNotEmpty ? resList.first : 1080;

      // MovieBox-TUI v0.1.27: Direct MP4s reject the DASH Referer with HTTP 429 throttling.
      // Strip Referer and Cookie headers when not MPEG-DASH.
      final headers = <String, String>{
        "User-Agent": _userAgent,
      };
      if (isDash) {
        headers["Referer"] = streamReferer;
        final cleanCookie = signCookie
            .split(';')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .join('; ');
        if (cleanCookie.isNotEmpty) {
          headers["Cookie"] = cleanCookie;
        }
      }

      final streamId = st['id']?.toString() ?? matchedResourceId ?? '';
      final codec = (st['codecName'] ?? st['codec'] ?? 'hevc').toString();
      final rawTitle = (playData['title'] ?? 'MovieBox Stream').toString();
      final title = cleanMovieBoxTitle(rawTitle);

      final highestRes = resList.isNotEmpty ? resList.first : 1080;
      final rawSize = int.tryParse(st['size']?.toString() ?? '0') ?? 0;
      final rawDurSec = int.tryParse(st['duration']?.toString() ?? '0') ?? 0;
      final previewSuffix = isPreview
          ? (rawDurSec >= 60 ? " [Preview ${rawDurSec ~/ 60}m]" : " [Preview]")
          : "";

      if (isDash && resList.length > 1) {
        for (final r in resList) {
          // MovieBox TUI v0.1.24: Scale size dynamically based on resolution ratio
          int scaledSize = rawSize;
          if (rawSize > 0 && highestRes > 0 && r < highestRes) {
            final scale = pow(r / highestRes, 1.6).clamp(0.15, 1.0);
            scaledSize = (rawSize * scale).toInt();
          }

          adaptedStreams.add({
            'resourceId': streamId,
            'resourceLink': playableUrl,
            'resource_link': playableUrl,
            'url': playableUrl,
            'resolution': r,
            'codecName': codec,
            'codec_name': codec,
            'format': 'DASH',
            'size': scaledSize,
            'fileName': (se > 0 && ep > 0
                ? "$title S${se.toString().padLeft(2, '0')}E${ep.toString().padLeft(2, '0')} ${r}p $codec"
                : "$title ${r}p $codec") + previewSuffix,
            'headers': headers,
            'signCookie': signCookie,
            'se': se,
            'ep': ep,
            if (isPreview) 'isPreview': true,
          });
        }
      } else {
        adaptedStreams.add({
          'resourceId': streamId,
          'resourceLink': playableUrl,
          'resource_link': playableUrl,
          'url': playableUrl,
          'resolution': maxRes,
          'codecName': codec,
          'codec_name': codec,
          'format': isDash ? 'DASH' : 'MP4',
          'size': rawSize,
          'fileName': (se > 0 && ep > 0
              ? "$title S${se.toString().padLeft(2, '0')}E${ep.toString().padLeft(2, '0')} ${maxRes}p $codec"
              : "$title ${maxRes}p $codec") + previewSuffix,
          'headers': headers,
          'signCookie': isDash ? signCookie : '',
          'se': se,
          'ep': ep,
          if (isPreview) 'isPreview': true,
          if (!isDash) 'direct_file': true,
          if (!isDash) 'directFile': true,
        });
      }
    }

    // MovieBox-TUI v0.1.31 (f7d6400): Process play-info BEFORE detector and
    // resource entries so signed Edge-Cache-Cookie headers aren't dropped on
    // duplicate URLs.
    final Set<String> seenBaseUrls = {};
    final List<Map<String, dynamic>> combinedReleases = [];

    for (final st in adaptedStreams) {
      pushUniqueRelease(combinedReleases, seenBaseUrls, st);
    }

    for (final st in detectorReleases) {
      pushUniqueRelease(combinedReleases, seenBaseUrls, st);
    }

    for (var rawMap in filterEpisodeResources(rawList, se: se, ep: ep)) {
      String link = (rawMap['resourceLink'] ?? rawMap['resource_link'] ?? rawMap['url'] ?? '').toString();
      final resId = (rawMap['resourceId'] ?? rawMap['id'])?.toString();

      // MovieBox-TUI v0.1.27: Recover real signed MP4 via resource-position/v2 if placeholder clip returned
      if (isDeprecationNoticeUrl(link)) {
        final recovered = await recoverNoticeStream(
          subjectId: subjectId,
          stream: rawMap,
        );
        if (recovered != null) {
          rawMap = recovered;
          link = (rawMap['resourceLink'] ?? rawMap['resource_link'] ?? rawMap['url'] ?? '').toString();
        } else {
          placeholderCount++;
        }
      }

      if (link.isEmpty || isDeprecationNoticeUrl(link)) continue;

      final base = link.split('?').first.trim();
      final res = rawMap['resolution']?.toString() ?? '';
      final dedupKey = "${base}_$res";
      if (base.isNotEmpty && seenBaseUrls.contains(dedupKey)) continue;
      if (base.isNotEmpty) seenBaseUrls.add(dedupKey);

      // Ensure standard keys
      rawMap['resourceLink'] ??= link;
      rawMap['resource_link'] ??= link;
      rawMap['url'] ??= link;
      rawMap['direct_file'] = true;
      rawMap['directFile'] = true;
      rawMap['format'] = 'MP4';
      rawMap['signCookie'] = '';
      // MovieBox-TUI v0.1.27: Direct MP4s reject DASH Referer and signed cookies with HTTP 429
      rawMap['headers'] = directMp4Headers(userAgent: _userAgent);

      combinedReleases.add(rawMap);
    }

    // Sort by resolution descending (numeric), then size descending
    combinedReleases.sort((a, b) {
      final resA = int.tryParse(a['resolution']?.toString() ?? '') ?? 0;
      final resB = int.tryParse(b['resolution']?.toString() ?? '') ?? 0;
      if (resB != resA) return resB.compareTo(resA);
      final sizeA = int.tryParse(a['size']?.toString() ?? '') ?? 0;
      final sizeB = int.tryParse(b['size']?.toString() ?? '') ?? 0;
      return sizeB.compareTo(sizeA);
    });

    String message = 'ok';
    if (combinedReleases.isEmpty) {
      if (placeholderCount > 0) {
        message = 'MovieBox is serving a placeholder clip instead of this title';
        print("MovieBox warning: $message ($placeholderCount placeholder clips skipped)");
      } else if (playInfoError != null) {
        message = 'MovieBox play-info failed: $playInfoError';
        print("MovieBox warning: $message");
      }
    }

    return {
      'code': 0,
      'message': message,
      'placeholderCount': placeholderCount,
      'list': combinedReleases,
      'data': {'list': combinedReleases},
    };
  }

  /// Get Subtitles (external captions) for a selected resource
  Future<Map<String, dynamic>> getExtCaptions({
    required String subjectId,
    required String resourceId,
  }) async {
    return _request(
      "GET",
      "/wefeed-mobile-bff/subject-api/get-ext-captions?subjectId=$subjectId&resourceId=$resourceId",
    );
  }

  /// Get clean, valid external captions with cross-dub aggregation and filtering.
  /// Filters dummy/corrupted placeholder files (size <= 50 bytes or placeholder hashes)
  /// and normalizes Indonesian/other language tags.
  Future<List<dynamic>> getCleanExtCaptions({
    required String subjectId,
    required String resourceId,
    List<String> siblingSubjectIds = const [],
    int se = 0,
    int ep = 0,
  }) async {
    final List<dynamic> allCaptions = [];
    final Set<String> seenUrls = {};

    void appendCaptions(dynamic rawList) {
      if (rawList is! List) return;
      for (final cap in rawList) {
        if (cap is! Map) continue;
        final url = (cap['url'] ?? '').toString();
        if (url.isEmpty || url.contains('aa348f2541d13ffe')) continue;

        final rawSize = cap['size'];
        int size = 0;
        if (rawSize is num) {
          size = rawSize.toInt();
        } else if (rawSize != null) {
          size = int.tryParse(rawSize.toString()) ?? 0;
        }

        // Filter out dummy/empty 34-50 byte caption placeholder files
        if (size > 0 && size <= 50) continue;

        String lanName = (cap['lanName'] ?? cap['lan'] ?? cap['language'] ?? 'Unknown').toString().trim();
        if (lanName.isEmpty) lanName = 'Unknown';

        // Normalize Indonesian language naming
        final lanLower = lanName.toLowerCase();
        if (lanLower == 'in' || lanLower == 'in_id' || lanLower == 'id' || lanLower == 'ina') {
          if (size > 0 && size <= 100) continue; // Filter corrupted in captions
          lanName = 'Indonesian';
        } else if (lanLower == 'en' || lanLower == 'eng') {
          lanName = 'English';
        }

        if (seenUrls.add(url)) {
          final cleanCap = Map<String, dynamic>.from(cap);
          cleanCap['lanName'] = lanName;
          cleanCap['url'] = url;
          allCaptions.add(cleanCap);
        }
      }
    }

    // 1. Fetch from active stream's resourceId & subjectId
    try {
      if (resourceId.isNotEmpty) {
        final res = await getExtCaptions(subjectId: subjectId, resourceId: resourceId);
        final list = res['extCaptions'] ?? (res['data'] is Map ? res['data']['extCaptions'] : null);
        appendCaptions(list);
      }
    } catch (e) {
      print("Primary caption fetch error: $e");
    }

    // 1b. If primary resource had no captions, query other resources of the same subject
    if (allCaptions.isEmpty && subjectId.isNotEmpty) {
      try {
        final resList = await getResources(subjectId: subjectId, se: se, ep: ep, resolution: 1080);
        final files = resList['list'] ?? (resList['data'] is Map ? resList['data']['list'] : null) ?? [];
        if (files is List && files.isNotEmpty) {
          for (final f in files) {
            if (f is Map) {
              final rid = f['resourceId']?.toString() ?? f['id']?.toString() ?? '';
              if (rid.isNotEmpty && rid != resourceId) {
                final extRes = await getExtCaptions(subjectId: subjectId, resourceId: rid);
                final list = extRes['extCaptions'] ?? (extRes['data'] is Map ? extRes['data']['extCaptions'] : null);
                appendCaptions(list);
                if (allCaptions.isNotEmpty) break;
              }
            }
          }
        }
      } catch (_) {}
    }

    // 2. Cross-dub fallback: If active dub has few/no captions (< 5), query sibling dubs
    if (allCaptions.length < 5 && siblingSubjectIds.isNotEmpty) {
      final validSiblings = siblingSubjectIds
          .where((id) => id.isNotEmpty && id != subjectId)
          .take(3)
          .toList();

      if (validSiblings.isNotEmpty) {
        // MovieBox TUI v0.1.24: Bound parallel sibling caption queries with an 8-second timeout to prevent stalls
        final siblingResults = await Future.wait(validSiblings.map((sibId) async {
          try {
            return await () async {
              final resList = await getResources(subjectId: sibId, se: se, ep: ep, resolution: 1080);
              final files = resList['list'] ?? (resList['data'] is Map ? resList['data']['list'] : null) ?? [];
              if (files is List && files.isNotEmpty) {
                // Find matching episode or fallback to first
                dynamic matchItem;
                for (final f in files) {
                  if (f is Map) {
                    final fSe = int.tryParse(f['se']?.toString() ?? '') ?? 0;
                    final fEp = int.tryParse(f['ep']?.toString() ?? '') ?? 0;
                    if (se == 0 && ep == 0) {
                      matchItem = f;
                      break;
                    }
                    if (fSe == se && fEp == ep) {
                      matchItem = f;
                      break;
                    }
                  }
                }
                matchItem ??= files[0];
                if (matchItem is Map) {
                  final sibRid = matchItem['resourceId']?.toString() ?? matchItem['id']?.toString() ?? '';
                  if (sibRid.isNotEmpty) {
                    final sibSubs = await getExtCaptions(subjectId: sibId, resourceId: sibRid);
                    return sibSubs['extCaptions'] ?? (sibSubs['data'] is Map ? sibSubs['data']['extCaptions'] : null);
                  }
                }
              }
              return null;
            }().timeout(const Duration(seconds: 8));
          } catch (_) {
            return null;
          }
        }));

        for (final sList in siblingResults) {
          if (sList != null) {
            appendCaptions(sList);
          }
        }
      }
    }

    // Deduplicate by language name so user doesn't see duplicate tracks for the same language
    final List<dynamic> deduplicated = [];
    final Set<String> seenLanguages = {};
    for (final cap in allCaptions) {
      final lang = (cap['lanName'] ?? '').toString().toLowerCase();
      if (seenLanguages.add(lang)) {
        deduplicated.add(cap);
      }
    }

    return deduplicated;
  }
}
