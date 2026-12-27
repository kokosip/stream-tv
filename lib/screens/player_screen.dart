import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import '../widgets/tv_focusable_card.dart';
import '../widgets/subtitle_search_dialog.dart';
import '../widgets/subtitle_customization_dialog.dart';
import '../services/playback_progress_service.dart';
import '../services/app_language_service.dart';
import '../services/analytics_service.dart';
import '../services/performance_service.dart';
import 'package:firebase_performance/firebase_performance.dart';
import '../services/moviebox_api_service.dart';
import '../services/online_subtitle_service.dart';
import '../services/subtitle_settings_service.dart';

class PlayerSwitchAudioResult {
  final String streamUrl;
  final String audioName;
  final List<dynamic> captions;
  final List<dynamic> availableStreams;
  final Map<String, dynamic>? currentStream;

  PlayerSwitchAudioResult({
    required this.streamUrl,
    required this.audioName,
    this.captions = const [],
    this.availableStreams = const [],
    this.currentStream,
  });
}

class PlayerNextEpisodeData {
  final String streamUrl;
  final String title;
  final int season;
  final int episode;
  final List<dynamic> captions;
  final bool hasNextEpisode;
  final String? nextEpisodeLabel;
  final List<dynamic> availableStreams;
  final Map<String, dynamic>? currentStream;
  final String? currentAudioName;

  PlayerNextEpisodeData({
    required this.streamUrl,
    required this.title,
    required this.season,
    required this.episode,
    this.captions = const [],
    this.hasNextEpisode = false,
    this.nextEpisodeLabel,
    this.availableStreams = const [],
    this.currentStream,
    this.currentAudioName,
  });
}

class PlayerScreen extends StatefulWidget {
  final String streamUrl;
  final String title;
  final String subjectId;
  final int season;
  final int episode;
  final List<dynamic> captions;
  final String? coverUrl;
  final int? subjectType;
  final String provider;
  final int maxEpisodesInSeason;
  final bool hasNextEpisode;
  final String? nextEpisodeLabel;
  final List<dynamic> dubs;
  final String? currentAudioName;
  final List<dynamic> availableStreams;
  final Map<String, dynamic>? currentStream;
  final List<dynamic> seasons;
  final Future<PlayerSwitchAudioResult?> Function(dynamic dub)? onSwitchAudio;
  final Future<String?> Function(Map<String, dynamic> stream)? onSwitchQuality;
  final Future<PlayerNextEpisodeData?> Function(int season, int episode)? onSelectEpisode;
  final Future<PlayerNextEpisodeData?> Function()? onFetchNextEpisode;

  const PlayerScreen({
    super.key,
    required this.streamUrl,
    required this.title,
    required this.subjectId,
    this.provider = 'moviebox',
    this.season = 0,
    this.episode = 0,
    this.captions = const [],
    this.coverUrl,
    this.subjectType,
    this.maxEpisodesInSeason = 0,
    this.hasNextEpisode = false,
    this.nextEpisodeLabel,
    this.dubs = const [],
    this.currentAudioName,
    this.availableStreams = const [],
    this.currentStream,
    this.seasons = const [],
    this.onSwitchAudio,
    this.onSwitchQuality,
    this.onSelectEpisode,
    this.onFetchNextEpisode,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

enum _PlayerSettingsTab {
  main,
  quality,
  audio,
  subtitle,
  subtitleStyle,
  aspectRatio,
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final Player _player;
  late final VideoController _controller;
  final List<StreamSubscription> _subscriptions = [];
  final ValueNotifier<Duration> _positionNotifier = ValueNotifier(Duration.zero);
  
  bool _isInitialized = false;
  bool _showControls = true;
  Timer? _hideTimer;
  
  bool _isDragging = false;
  double _dragValue = 0.0;
  
  // ignore: unused_field
  Timer? _progressSaveTimer;
  String? _resumeMessage;
  
  // Dynamic episode & playback state
  late String _currentTitle;
  late int _currentSeason;
  late int _currentEpisode;
  late bool _hasNextEpisode;
  String? _nextEpisodeLabel;

  // Auto-next episode countdown state
  bool _showNextEpisodeOverlay = false;
  int _nextEpisodeCountdown = 8;
  Timer? _nextEpisodeTimer;
  bool _isSwitchingNextEpisode = false;
  bool _nextEpisodeDismissed = false;
  late FocusNode _playNextFocusNode;
  late FocusNode _cancelNextFocusNode;

  // In-player audio, quality, and episode state
  late List<dynamic> _dubs;
  String? _currentAudioName;
  late List<dynamic> _availableStreams;
  Map<String, dynamic>? _currentStream;
  late List<dynamic> _seasons;

  bool _isSwitchingAudio = false;
  bool _isSwitchingQuality = false;

  late FocusNode _episodesFocusNode;

  String? _selectedSubtitleUrl;
  List<dynamic> _availableSubtitles = [];
  List<SubtitleEntry> _subtitleEntries = [];
  int _subtitleResolutionToken = 0;
  static const MethodChannel _pipChannel = MethodChannel('com.koko.moviebox/pip');
  bool _isPipMode = false;
  bool _isErrorDialogShowing = false;
  Color _selectedSubtitleColor = SubtitleSettingsService.fontColor;
  double _selectedSubtitleFontSize = SubtitleSettingsService.fontSize;
  BoxFit _selectedFitMode = BoxFit.contain;

  final Map<String, Color> _subtitleColors = SubtitleSettingsService.supportedColors;

  final Map<String, BoxFit> _fitModes = {
    'Fit (Default)': BoxFit.contain,
    'Zoom (Fill Screen)': BoxFit.cover,
    'Stretch (Full)': BoxFit.fill,
  };

  // Screen Orientation state (defaults to Landscape, can be toggled to Portrait during playback)
  bool _isPortrait = false;

  // FocusNodes for Android TV Remote Navigation
  late FocusNode _backFocusNode;
  late FocusNode _settingsFocusNode;
  late FocusNode _rewindFocusNode;
  late FocusNode _playPauseFocusNode;
  late FocusNode _forwardFocusNode;
  late FocusNode _sliderFocusNode;

  Trace? _playbackTrace;
  Stopwatch? _playbackStopwatch;

  bool get _is4kHub {
    final prov = widget.provider.toLowerCase();
    if (prov == '4khdhub') return true;
    final curProv = (_currentStream?['provider'] ?? widget.currentStream?['provider'] ?? '').toString().toLowerCase();
    if (curProv == '4khdhub') return true;
    final url = (_currentStream?['url'] ?? widget.streamUrl).toString().toLowerCase();
    if (url.contains('hubcloud') || url.contains('pixeldrain') || url.contains('4khdhub')) return true;
    return false;
  }

  bool get _isAllMovieland {
    final prov = widget.provider.toLowerCase();
    if (prov == 'allmovieland') return true;
    final curProv = (_currentStream?['provider'] ?? widget.currentStream?['provider'] ?? '').toString().toLowerCase();
    if (curProv == 'allmovieland') return true;
    final url = (_currentStream?['url'] ?? widget.streamUrl).toString().toLowerCase();
    if (url.contains('slast430did.com') || url.contains('allmovieland')) return true;
    return false;
  }

  bool get _isPusatFilm {
    final prov = widget.provider.toLowerCase();
    if (prov == 'pusatfilm') return true;
    final curProv = (_currentStream?['provider'] ?? widget.currentStream?['provider'] ?? '').toString().toLowerCase();
    if (curProv == 'pusatfilm') return true;
    final url = (_currentStream?['url'] ?? widget.streamUrl).toString().toLowerCase();
    if (url.contains('kotakajaib') || url.contains('gdriveplayer') || url.contains('pusatfilm')) return true;
    return false;
  }

  bool get _isIdlix {
    final prov = widget.provider.toLowerCase();
    if (prov == 'idlix') return true;
    final curProv = (_currentStream?['provider'] ?? widget.currentStream?['provider'] ?? '').toString().toLowerCase();
    if (curProv == 'idlix') return true;
    final url = (_currentStream?['url'] ?? widget.streamUrl).toString().toLowerCase();
    if (url.contains('idlix') || url.contains('jeniusplay') || url.contains('dutafilm')) return true;
    return false;
  }

  bool get _hasInternalSubtitles =>
      _is4kHub ||
      _player.state.tracks.subtitle.any((t) => t.id != 'no' && t.id != 'auto');

  Future<void> _enableInternalSubtitleTrack() async {
    try {
      await _player.setSubtitleTrack(SubtitleTrack.auto());
      if (_player.platform is NativePlayer) {
        final platform = _player.platform as NativePlayer;
        await platform.setProperty('sub-visibility', 'yes');
        await platform.setProperty('sid', 'auto');
      }
    } catch (e) {
      debugPrint("Error enabling internal subtitle track: $e");
    }
  }

  Future<void> _disableInternalSubtitleTrack() async {
    try {
      await _player.setSubtitleTrack(SubtitleTrack.no());
      if (_player.platform is NativePlayer) {
        final platform = _player.platform as NativePlayer;
        await platform.setProperty('sid', 'no');
        await platform.setProperty('sub-visibility', 'no');
      }
    } catch (e) {
      debugPrint("Error disabling internal subtitle track: $e");
    }
  }

  Future<void> _syncSubtitleTracks() async {
    if (!mounted) return;
    try {
      if (_selectedSubtitleUrl == '__provider__') {
        await _enableInternalSubtitleTrack();
      } else if (_selectedSubtitleUrl == '__off__' || (_selectedSubtitleUrl != null && _selectedSubtitleUrl!.isNotEmpty)) {
        await _disableInternalSubtitleTrack();
      } else if (_is4kHub) {
        await _enableInternalSubtitleTrack();
      }
    } catch (e) {
      debugPrint("Error syncing subtitle tracks: $e");
    }
  }

  Map<String, String>? _extractStreamHeaders(Map<String, dynamic>? stream) {
    if (_is4kHub) {
      final Map<String, String> base4kHeaders = {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        'Referer': 'https://4khdhub.one/',
      };
      if (stream != null && stream['headers'] is Map) {
        final rawMap = stream['headers'] as Map;
        base4kHeaders.addAll(rawMap.map((k, v) => MapEntry(k.toString(), v.toString())));
      }
      return base4kHeaders;
    }

    if (_isAllMovieland) {
      final Map<String, String> baseAmlHeaders = {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        'Referer': 'https://allmovieland.fun/',
      };
      if (stream != null && stream['headers'] is Map) {
        final rawMap = stream['headers'] as Map;
        baseAmlHeaders.addAll(rawMap.map((k, v) => MapEntry(k.toString(), v.toString())));
      }
      return baseAmlHeaders;
    }

    if (_isPusatFilm) {
      final Map<String, String> basePfHeaders = {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        'Referer': 'https://gdriveplayer.to/',
      };
      if (stream != null && stream['headers'] is Map) {
        final rawMap = stream['headers'] as Map;
        basePfHeaders.addAll(rawMap.map((k, v) => MapEntry(k.toString(), v.toString())));
      }
      return basePfHeaders;
    }

    if (_isIdlix) {
      final Map<String, String> baseIdlixHeaders = {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
        'Referer': 'https://z2.idlixku.com/',
      };
      if (stream != null && stream['headers'] is Map) {
        final rawMap = stream['headers'] as Map;
        baseIdlixHeaders.addAll(rawMap.map((k, v) => MapEntry(k.toString(), v.toString())));
      }
      return baseIdlixHeaders;
    }

    if (stream == null) return null;

    final streamUrl = (stream['resourceLink'] ?? stream['resource_link'] ?? stream['url'] ?? widget.streamUrl).toString().toLowerCase();
    final isDash = MovieBoxApiService.isValidDashPath(streamUrl) ||
        ((stream['format'] ?? '').toString().toUpperCase() == 'DASH' && !streamUrl.contains('/hls/'));

    Map<String, String>? headers;
    if (stream['headers'] is Map) {
      final rawMap = stream['headers'] as Map;
      headers = rawMap.map((k, v) => MapEntry(k.toString(), v.toString()));
    } else {
      final signCookie = stream['signCookie']?.toString();
      if (isDash && signCookie != null && signCookie.isNotEmpty) {
        headers = {
          'User-Agent': 'com.community.oneroom/50020118 (Linux; U; Android 12; en_US; Redmi 2201117TG; Build/S1B.220414.015; Cronet/135.0.7012.3)',
          'Referer': 'https://sportslive.wine',
          'Cookie': signCookie.trim(),
        };
      } else {
        headers = {
          'User-Agent': 'com.community.oneroom/50020118 (Linux; U; Android 12; en_US; Redmi 2201117TG; Build/S1B.220414.015; Cronet/135.0.7012.3)',
        };
      }
    }

    // MovieBox-TUI v0.1.27: Direct MP4 CDNs reject requests with DASH Referer or Cookies
    // with HTTP 429 rate limiting. Strip Referer and Cookie completely on direct MP4s.
    if (!isDash && headers != null) {
      headers.remove('Referer');
      headers.remove('referer');
      headers.remove('Cookie');
      headers.remove('cookie');
    }

    return headers;
  }

  void _enterPipMode() async {
    try {
      await _pipChannel.invokeMethod('enterPip');
    } catch (e) {
      print("Failed to enter PiP mode: $e");
    }
  }

  void _toggleOrientation() {
    setState(() {
      _isPortrait = !_isPortrait;
    });
    if (_isPortrait) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
    } else {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
    _startHideTimer();
  }

  void _loadSubtitles(String url) async {
    if (url.isEmpty || url == '__off__' || url == '__provider__') {
      setState(() {
        _subtitleEntries = [];
      });
      if (url == '__provider__') {
        await _enableInternalSubtitleTrack();
      } else {
        await _disableInternalSubtitleTrack();
      }
      return;
    }

    // Always disable internal embedded subtitle tracks when custom subtitle is active
    await _disableInternalSubtitleTrack();

    final cachedSub = _availableSubtitles.firstWhere(
      (s) => s is Map && s['url'] == url && s['content'] != null,
      orElse: () => null,
    );
    if (cachedSub != null && cachedSub['content'] != null) {
      final entries = parseSrt(cachedSub['content'].toString());
      if (mounted) {
        setState(() {
          _subtitleEntries = entries;
        });
      }
      return;
    }

    setState(() {
      _subtitleEntries = [];
    });

    try {
      final decoded = await OnlineSubtitleService().downloadSubtitleContent(
        url,
        season: _currentSeason,
        episode: _currentEpisode,
      );
      if (decoded != null && decoded.isNotEmpty) {
        final entries = parseSrt(decoded);
        if (mounted) {
          setState(() {
            _subtitleEntries = entries;
          });
          await _disableInternalSubtitleTrack();
        }
      }
    } catch (e) {
      print("Failed to load subtitles: $e");
    }
  }

  Future<void> _openOnlineSubtitleSearch() async {
    _hideTimer?.cancel();
    final result = await SubtitleSearchDialog.show(
      context,
      initialTitle: _currentTitle,
      season: _currentSeason,
      episode: _currentEpisode,
    );

    if (result != null && mounted) {
      final entries = parseSrt(result.srtContent);
      if (entries.isNotEmpty) {
        final providerLabel = result.item.source;
        final authorTag = (result.item.author != null && result.item.author!.isNotEmpty)
            ? " [${result.item.author}]"
            : "";
        final customSubEntry = {
          'url': result.item.url,
          'normalizedLan': "${result.item.languageName} ($providerLabel$authorTag)",
          'lanName': result.item.languageName,
          'isOnline': true,
          'content': result.srtContent,
        };

        setState(() {
          _subtitleEntries = entries;
          _selectedSubtitleUrl = result.item.url;
          if (!_availableSubtitles.any((s) => s['url'] == result.item.url)) {
            _availableSubtitles.insert(0, customSubEntry);
          }
        });

        // Suppress 4KHDHub internal video subtitles when custom subtitle is selected
        await _disableInternalSubtitleTrack();

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLanguageService.tr(
                  en: "Applied subtitle: ${result.item.languageName} (${result.item.releaseName})",
                  id: "Subtitle diterapkan: ${result.item.languageName} (${result.item.releaseName})",
                ),
                style: GoogleFonts.outfit(color: Colors.white),
              ),
              backgroundColor: const Color(0xFF1E1E1E),
              duration: const Duration(seconds: 3),
            ),
          );
        }
      }
    }
    _startHideTimer();
  }

  @override
  void initState() {
    super.initState();
    
    // Default 4KHDHub to provider embedded subtitles
    if (_is4kHub) {
      _selectedSubtitleUrl = '__provider__';
    }

    // Force default landscape mode and immersive sticky mode upon entering player
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);

    // Initialize MediaKit Player and Controller with 32MB buffer size for TV streaming stability
    _player = Player(
      configuration: const PlayerConfiguration(
        bufferSize: 32 * 1024 * 1024,
      ),
    );
    _controller = VideoController(_player);

    // Initialize focus nodes
    _backFocusNode = FocusNode();
    _settingsFocusNode = FocusNode();
    _rewindFocusNode = FocusNode();
    _playPauseFocusNode = FocusNode();
    _forwardFocusNode = FocusNode();
    _sliderFocusNode = FocusNode();

    _selectedSubtitleColor = SubtitleSettingsService.fontColor;
    _selectedSubtitleFontSize = SubtitleSettingsService.fontSize;
    SubtitleSettingsService.fontSizeNotifier.addListener(_onSubtitleSettingsChanged);
    SubtitleSettingsService.fontColorNotifier.addListener(_onSubtitleSettingsChanged);
    SubtitleSettingsService.hasBackgroundNotifier.addListener(_onSubtitleSettingsChanged);

    // Listen for Picture-in-Picture mode changes from native Android
    _pipChannel.setMethodCallHandler((call) async {
      if (call.method == 'pipModeChanged') {
        final isInPip = call.arguments as bool? ?? false;
        if (mounted) {
          setState(() {
            _isPipMode = isInPip;
            if (isInPip) {
              _showControls = false;
            }
          });
        }
      }
    });

    // Notify native Android that video player is active for auto-PiP
    _pipChannel.invokeMethod('setPipEnabled', {'enabled': true});

    // Autofocus play/pause button on screen load
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _playPauseFocusNode.requestFocus();
    });

    // Track playback event in Analytics
    final String contentType = (widget.subjectType == 2 || widget.episode > 0) ? 'series' : 'movie';
    AnalyticsService.logPlayContent(
      title: widget.title,
      contentType: contentType,
      episode: widget.episode > 0 ? 'S${widget.season}E${widget.episode}' : null,
    );

    _currentTitle = widget.title;
    _currentSeason = widget.season;
    _currentEpisode = widget.episode;
    _hasNextEpisode = widget.hasNextEpisode;
    _nextEpisodeLabel = widget.nextEpisodeLabel;
    _playNextFocusNode = FocusNode();
    _cancelNextFocusNode = FocusNode();

    _dubs = List.from(widget.dubs);
    _currentAudioName = widget.currentAudioName;
    _availableStreams = List.from(widget.availableStreams);
    _currentStream = widget.currentStream;
    _cleanAndSortAvailableStreams();
    _seasons = List.from(widget.seasons);

    _episodesFocusNode = FocusNode();

    // Parse and clean captions list
    _setupSubtitles(widget.captions);

    _initializePlayer();
    _startHideTimer();
    
    // Save progress periodically every 5 seconds
    _progressSaveTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      _saveCurrentProgress();
    });
  }

  void _initializePlayer() async {
    try {
      // Enable hardware decoding and performance tweaks on Android TV
      if (_player.platform is NativePlayer) {
        final platform = _player.platform as NativePlayer;
        // 'auto-safe' tries safe mediacodec/mediacodec-copy methods compatible with TV texture rendering
        await platform.setProperty('hwdec', 'auto-safe');
        await platform.setProperty('hwdec-codecs', 'all');
        // Drop late frames at VO level instead of accumulating lag or stutter
        await platform.setProperty('framedrop', 'vo');
        // Fast decode and skip loop filter for non-reference frames to preserve CPU/GPU
        await platform.setProperty('vd-lavc-fast', 'yes');
        await platform.setProperty('vd-lavc-skiploopfilter', 'all');
        // Utilize 4 threads if software decoding fallback occurs on quad-core TV chipsets
        await platform.setProperty('vd-lavc-threads', '4');
        // Forcibly allow seeking on HTTP streams and enable fast keyframe seeking
        await platform.setProperty('force-seekable', 'yes');
        await platform.setProperty('hr-seek', 'yes');
        await platform.setProperty('hr-seek-framedrop', 'yes');

        // MovieBox TUI v0.1.24 High-Throughput Buffering & Anti-Rebuffering Loop:
        // Enforce cache, pause on re-buffering with an 8-second cushion to avoid 1-second stutter loops
        await platform.setProperty('cache', 'yes');
        await platform.setProperty('cache-pause', 'yes');
        await platform.setProperty('cache-pause-wait', '8');
        await platform.setProperty('cache-pause-initial', 'yes');

        // Expand demuxer cache to 128MB and 120s readahead to absorb long Wi-Fi / CDN network jitter
        await platform.setProperty('demuxer-max-bytes', '134217728'); // 128MB
        await platform.setProperty('demuxer-max-back-bytes', '52428800'); // 50MB
        await platform.setProperty('demuxer-readahead-secs', '120'); // 2 minutes readahead
        await platform.setProperty('demuxer-lavf-buffersize', '1048576'); // 1MB
        await platform.setProperty('stream-buffer-size', '524288'); // 512KB
        await platform.setProperty('demuxer-lavf-o', 'reconnect=1,reconnect_streamed=1,reconnect_delay_max=5,seekable=1');
        await platform.setProperty('stream-lavf-o', 'reconnect=1,reconnect_streamed=1,reconnect_delay_max=5');

        await _applyStreamQualityLimit(_currentStream ?? widget.currentStream);
      }

      // Check for saved progress
      final savedMs = await PlaybackProgressService.getProgress(
        widget.subjectId,
        widget.season,
        widget.episode,
      );
      bool didResume = false;

      // Listen to error stream
      _subscriptions.add(
        _player.stream.error.listen((error) {
          print("MediaKit Playback Error: $error");
          
          final errStr = error.toString().toLowerCase();
          
          // Ignore transient network, protocol, demuxer, and decoder warnings.
          // Libmpv and FFmpeg automatically retry and reconnect seamlessly under the hood.
          final isTransient = errStr.contains("tcp") ||
              errStr.contains("ffurl") ||
              errStr.contains("http") ||
              errStr.contains("tls") ||
              errStr.contains("timeout") ||
              errStr.contains("timed out") ||
              errStr.contains("reset") ||
              errStr.contains("pipe") ||
              errStr.contains("demuxer") ||
              errStr.contains("lavf") ||
              errStr.contains("hls") ||
              errStr.contains("eof") ||
              errStr.contains("codec") ||
              errStr.contains("decoder") ||
              errStr.contains("mediacodec") ||
              errStr.contains("0xffffff");

          // Never interrupt active or initialized playback with non-fatal / transient errors
          if (isTransient || _player.state.playing || _isInitialized) {
            return;
          }
          
          _showErrorDialog(error.toString());
        }),
      );

      // Listen to completed stream
      _subscriptions.add(
        _player.stream.completed.listen((completed) {
          if (completed) {
            if (_hasNextEpisode && !_isSwitchingNextEpisode && !_nextEpisodeDismissed) {
              _triggerNextEpisodeCountdown();
            } else {
              if (mounted) {
                Navigator.pop(context, {
                  'completed': true,
                  'season': _currentSeason,
                  'episode': _currentEpisode,
                });
              }
            }
          }
        }),
      );

      // Listen to position changes (updates notifier, avoids rebuilding the entire screen)
      _subscriptions.add(
        _player.stream.position.listen((pos) {
          _positionNotifier.value = pos;
          if (mounted) {
            final dur = _player.state.duration;
            if (dur != Duration.zero && !_isInitialized) {
              setState(() {
                _isInitialized = true;
              });

              if (_playbackTrace != null && _playbackStopwatch != null) {
                _playbackStopwatch!.stop();
                PerformanceService.instance.stopTrace(
                  _playbackTrace,
                  attributes: {
                    'provider': widget.provider,
                  },
                  metrics: {
                    'load_time_ms': _playbackStopwatch!.elapsedMilliseconds,
                  },
                );
                _playbackTrace = null;
                _playbackStopwatch = null;
              }
              
              if (savedMs > 0 && !didResume) {
                didResume = true;
                _player.seek(Duration(milliseconds: savedMs));
                _showResumeToast(savedMs);
              }
            }

            final durMs = dur.inMilliseconds;
            final posMs = pos.inMilliseconds;

            // Reset dismissed state if user rewinds back before the end credits zone
            if (durMs > 0 && posMs < durMs * 0.85) {
              _nextEpisodeDismissed = false;
            }

            // Check for Smart Next Episode overlay trigger (watched >= 90% or last 25s)
            if (_isInitialized && _hasNextEpisode && !_showNextEpisodeOverlay && !_isSwitchingNextEpisode && !_nextEpisodeDismissed) {
              if (durMs > 0 && (posMs >= durMs * 0.90 || (durMs - posMs) <= 25000)) {
                _triggerNextEpisodeCountdown();
              }
            }
          }
        }),
      );

      // Listen to duration changes
      _subscriptions.add(
        _player.stream.duration.listen((dur) {
          if (mounted) setState(() {});
        }),
      );

      // Listen to tracks stream to sync internal subtitle tracks with current user selection
      _subscriptions.add(
        _player.stream.tracks.listen((tracks) async {
          await _syncSubtitleTracks();
          if (mounted) setState(() {});
        }),
      );

      // Open media and start playback with performance tracking
      _playbackStopwatch = Stopwatch()..start();
      PerformanceService.instance.startTrace('video_playback_load').then((t) {
        _playbackTrace = t;
      });

      // MovieBox-TUI v0.1.27: Recover real signed stream if placeholder notice clip detected before playback
      String playUrl = widget.streamUrl;
      var curStream = _currentStream ?? widget.currentStream;
      if (MovieBoxApiService.isDeprecationNoticeUrl(playUrl) && curStream != null) {
        try {
          final recovered = await MovieBoxApiService().recoverNoticeStream(
            subjectId: widget.subjectId,
            stream: curStream,
          );
          if (recovered != null) {
            curStream = recovered;
            _currentStream = recovered;
            playUrl = (recovered['resourceLink'] ?? recovered['resource_link'] ?? recovered['url'] ?? playUrl).toString();
          }
        } catch (_) {}
      }

      final headers = _extractStreamHeaders(curStream);
      await _player.open(Media(playUrl, httpHeaders: headers));
      await _syncSubtitleTracks();
    } catch (e) {
      _showErrorDialog("Failed to initialize video player: $e");
    }
  }

  void _startHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        setState(() {
          _showControls = false;
        });
      }
    });
  }

  void _toggleControls() {
    setState(() {
      _showControls = !_showControls;
    });
    if (_showControls) {
      _startHideTimer();
    }
  }

  void _seekRelative(Duration offset) {
    if (!_isInitialized) return;
    final currentPosition = _player.state.position;
    final targetPosition = currentPosition + offset;
    _player.seek(targetPosition);
    _startHideTimer();
  }

  void _togglePlayPause() {
    if (!_isInitialized) return;
    setState(() {
      if (_player.state.playing) {
        _player.pause();
      } else {
        _player.play();
      }
    });
    _startHideTimer();
  }

  void _showErrorDialog(String msg) {
    if (!mounted || _isErrorDialogShowing) return;
    _isErrorDialogShowing = true;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: Text('Playback Error', style: GoogleFonts.outfit(color: Colors.white)),
        content: Text(msg, style: GoogleFonts.outfit(color: Colors.grey)),
        actions: [
          TextButton(
            onPressed: () {
              _isErrorDialogShowing = false;
              Navigator.pop(context); // Close dialog
              Navigator.pop(context); // Close player
            },
            child: Text('OK', style: GoogleFonts.outfit(color: Colors.redAccent)),
          )
        ],
      ),
    ).then((_) {
      _isErrorDialogShowing = false;
    });
  }

  void _showResumeToast(int ms) {
    final duration = Duration(milliseconds: ms);
    setState(() {
      _resumeMessage = "Resuming from ${_formatDuration(duration)}";
    });
    Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() {
          _resumeMessage = null;
        });
      }
    });
  }

  void _saveCurrentProgress() {
    if (!_isInitialized) return;
    final posMs = _player.state.position.inMilliseconds;
    final durMs = _player.state.duration.inMilliseconds;
    if (posMs > 0 && durMs > 0) {
      PlaybackProgressService.saveProgress(
        widget.subjectId,
        _currentSeason,
        _currentEpisode,
        posMs,
        durMs,
        title: _currentTitle,
        coverUrl: widget.coverUrl,
        subjectType: widget.subjectType,
        maxEpisodesInSeason: widget.maxEpisodesInSeason > 0 ? widget.maxEpisodesInSeason : null,
        provider: widget.provider,
      );
    }
  }

  @override
  void dispose() {
    if (_playbackTrace != null) {
      PerformanceService.instance.stopTrace(
        _playbackTrace,
        attributes: {'cancelled': 'true'},
      );
      _playbackTrace = null;
      _playbackStopwatch = null;
    }

    _pipChannel.invokeMethod('setPipEnabled', {'enabled': false});
    _hideTimer?.cancel();
    _nextEpisodeTimer?.cancel();
    _progressSaveTimer?.cancel();
    _saveCurrentProgress();

    for (final s in _subscriptions) {
      s.cancel();
    }
    _player.dispose();
    _positionNotifier.dispose();
    
    SubtitleSettingsService.fontSizeNotifier.removeListener(_onSubtitleSettingsChanged);
    SubtitleSettingsService.fontColorNotifier.removeListener(_onSubtitleSettingsChanged);
    SubtitleSettingsService.hasBackgroundNotifier.removeListener(_onSubtitleSettingsChanged);

    // Dispose focus nodes
    _backFocusNode.dispose();
    _settingsFocusNode.dispose();
    _rewindFocusNode.dispose();
    _playPauseFocusNode.dispose();
    _forwardFocusNode.dispose();
    _sliderFocusNode.dispose();
    _playNextFocusNode.dispose();
    _cancelNextFocusNode.dispose();
    _episodesFocusNode.dispose();
    
    // Restore default system UI modes when exiting fullscreen player
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: SystemUiOverlay.values);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    super.dispose();
  }

  void _onSubtitleSettingsChanged() {
    if (mounted) {
      setState(() {
        _selectedSubtitleColor = SubtitleSettingsService.fontColor;
        _selectedSubtitleFontSize = SubtitleSettingsService.fontSize;
      });
    }
  }

  String _getCurrentSubtitleLabel() {
    if (_selectedSubtitleUrl == '__provider__' || (_selectedSubtitleUrl == null && _is4kHub)) {
      return _is4kHub
          ? AppLanguageService.tr(en: "4KHDHub Subtitles (Default)", id: "Bawaan 4KHDHub (Default)")
          : AppLanguageService.tr(en: "Internal Video Subtitles", id: "Bawaan Video");
    }
    if (_selectedSubtitleUrl == '__off__' || (_selectedSubtitleUrl == null && !_is4kHub && _availableSubtitles.isEmpty)) {
      return AppLanguageService.tr(en: "Off", id: "Mati");
    }
    if (_selectedSubtitleUrl != null && _selectedSubtitleUrl!.isNotEmpty) {
      final match = _availableSubtitles.cast<dynamic>().firstWhere(
        (sub) {
          final subUrl = (sub['url'] ?? sub['link'] ?? sub['src'] ?? sub['path'] ?? '').toString();
          return subUrl == _selectedSubtitleUrl;
        },
        orElse: () => null,
      );
      if (match != null) {
        final label = match['normalizedLan'] ??
            match['lanName'] ??
            match['language'] ??
            match['lan'] ??
            match['lang'] ??
            "Subtitle";
        return label.toString();
      }
      return AppLanguageService.tr(en: "Custom Subtitle", id: "Subtitle Khusus");
    }
    return AppLanguageService.tr(en: "Off", id: "Mati");
  }

  String _getCurrentQualityLabel() {
    if (_currentStream != null) {
      return _formatStreamQualityLabel(_currentStream!);
    }
    if (_availableStreams.isNotEmpty) {
      final first = _availableStreams.first;
      if (first is Map) {
        return _formatStreamQualityLabel(Map<String, dynamic>.from(first));
      }
    }
    return "Auto";
  }

  String _getCurrentAudioLabel() {
    if (_currentAudioName != null && _currentAudioName!.isNotEmpty) {
      return _currentAudioName!;
    }
    if (_dubs.isNotEmpty) {
      return _formatDubLabel(_dubs.first);
    }
    return AppLanguageService.tr(en: "Default", id: "Bawaan");
  }

  String _getCurrentFitLabel() {
    for (final entry in _fitModes.entries) {
      if (entry.value == _selectedFitMode) {
        return entry.key;
      }
    }
    return 'Fit (Default)';
  }

  List<Widget> _buildTopBarActionButtons({required bool isPortrait}) {
    final List<Widget> buttons = [];
    final double iconSize = isPortrait ? 22 : 28;
    final EdgeInsets btnPadding = EdgeInsets.all(isPortrait ? 6.0 : 8.0);
    final double spacing = isPortrait ? 6 : 12;

    // Episodes Drawer Button (TV Series)
    if (_seasons.isNotEmpty || _currentSeason > 0) {
      buttons.add(
        TvFocusableCard(
          focusNode: _episodesFocusNode,
          borderRadius: BorderRadius.circular(24),
          onTap: _showEpisodeModal,
          child: Padding(
            padding: btnPadding,
            child: Icon(Icons.video_library, color: Colors.white, size: iconSize),
          ),
        ),
      );
      buttons.add(SizedBox(width: spacing));
    }

    // Unified Settings Button (Gear icon)
    buttons.add(
      TvFocusableCard(
        focusNode: _settingsFocusNode,
        borderRadius: BorderRadius.circular(24),
        onTap: () => _showPlayerSettingsModal(context),
        child: Padding(
          padding: btnPadding,
          child: Icon(Icons.settings, color: Colors.white, size: iconSize),
        ),
      ),
    );

    return buttons;
  }

  void _showPlayerSettingsModal(BuildContext context) {
    _hideTimer?.cancel();
    _PlayerSettingsTab currentTab = _PlayerSettingsTab.main;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext modalContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            void changeTab(_PlayerSettingsTab newTab) {
              setModalState(() {
                currentTab = newTab;
              });
            }

            return PopScope(
              canPop: currentTab == _PlayerSettingsTab.main,
              onPopInvokedWithResult: (didPop, result) {
                if (!didPop && currentTab != _PlayerSettingsTab.main) {
                  changeTab(_PlayerSettingsTab.main);
                }
              },
              child: SafeArea(
                child: Center(
                  child: Container(
                    constraints: BoxConstraints(
                      maxWidth: 580,
                      maxHeight: MediaQuery.of(context).size.height * 0.88,
                    ),
                    margin: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF141414),
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(20),
                        bottom: Radius.circular(20),
                      ),
                      border: Border.all(color: Colors.white12),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.6),
                          blurRadius: 24,
                          spreadRadius: 4,
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildSettingsHeader(
                          currentTab: currentTab,
                          onBack: () => changeTab(_PlayerSettingsTab.main),
                          onClose: () => Navigator.pop(modalContext),
                        ),
                        const Divider(color: Colors.white12, height: 1),
                        Flexible(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            child: _buildSettingsTabContent(
                              modalContext: modalContext,
                              currentTab: currentTab,
                              onSelectTab: changeTab,
                              setModalState: setModalState,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    ).then((_) {
      if (mounted) {
        _startHideTimer();
        _settingsFocusNode.requestFocus();
      }
    });
  }

  Widget _buildSettingsHeader({
    required _PlayerSettingsTab currentTab,
    required VoidCallback onBack,
    required VoidCallback onClose,
  }) {
    String title;
    IconData icon;

    switch (currentTab) {
      case _PlayerSettingsTab.main:
        title = AppLanguageService.tr(en: "Settings", id: "Pengaturan");
        icon = Icons.settings;
        break;
      case _PlayerSettingsTab.quality:
        title = AppLanguageService.tr(en: "Video Quality", id: "Kualitas Video");
        icon = Icons.high_quality;
        break;
      case _PlayerSettingsTab.audio:
        title = AppLanguageService.tr(en: "Audio Track", id: "Trek Audio");
        icon = Icons.audiotrack;
        break;
      case _PlayerSettingsTab.subtitle:
        title = AppLanguageService.tr(en: "Subtitles", id: "Subtitle");
        icon = Icons.subtitles;
        break;
      case _PlayerSettingsTab.subtitleStyle:
        title = AppLanguageService.tr(en: "Subtitle Style & Size", id: "Gaya & Ukuran Subtitle");
        icon = Icons.format_size_rounded;
        break;
      case _PlayerSettingsTab.aspectRatio:
        title = AppLanguageService.tr(en: "Aspect Ratio", id: "Rasio Layar");
        icon = Icons.aspect_ratio;
        break;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          if (currentTab != _PlayerSettingsTab.main)
            IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              onPressed: onBack,
              tooltip: "Back",
            )
          else
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Icon(icon, color: Colors.redAccent, size: 22),
            ),
          Expanded(
            child: Text(
              title,
              style: GoogleFonts.outfit(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, color: Colors.white70),
            onPressed: onClose,
            tooltip: "Close",
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsTile({
    required IconData icon,
    required String title,
    String? subtitle,
    Widget? trailing,
    required VoidCallback onTap,
    Color? iconColor,
    bool isSelected = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: TvFocusableCard(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: isSelected ? Colors.redAccent.withValues(alpha: 0.12) : const Color(0xFF1E1E1E),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? Colors.redAccent.withValues(alpha: 0.5) : Colors.white10,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, color: iconColor ?? (isSelected ? Colors.redAccent : Colors.white70), size: 22),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.outfit(
                        color: isSelected ? Colors.redAccent : Colors.white,
                        fontSize: 15,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                      ),
                    ),
                    if (subtitle != null && subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: GoogleFonts.outfit(
                          color: Colors.white54,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null)
                trailing
              else
                const Icon(Icons.chevron_right, color: Colors.white38, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSettingsTabContent({
    required BuildContext modalContext,
    required _PlayerSettingsTab currentTab,
    required void Function(_PlayerSettingsTab) onSelectTab,
    required StateSetter setModalState,
  }) {
    switch (currentTab) {
      case _PlayerSettingsTab.main:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_availableStreams.isNotEmpty)
              _buildSettingsTile(
                icon: Icons.high_quality,
                title: AppLanguageService.tr(en: "Quality", id: "Kualitas Video"),
                subtitle: _getCurrentQualityLabel(),
                onTap: () => onSelectTab(_PlayerSettingsTab.quality),
              ),
            if (_dubs.isNotEmpty && widget.onSwitchAudio != null)
              _buildSettingsTile(
                icon: Icons.audiotrack,
                title: AppLanguageService.tr(en: "Audio Track", id: "Trek Audio"),
                subtitle: _getCurrentAudioLabel(),
                onTap: () => onSelectTab(_PlayerSettingsTab.audio),
              ),
            _buildSettingsTile(
              icon: Icons.subtitles,
              title: AppLanguageService.tr(en: "Subtitles", id: "Subtitle"),
              subtitle: _getCurrentSubtitleLabel(),
              onTap: () => onSelectTab(_PlayerSettingsTab.subtitle),
            ),
            _buildSettingsTile(
              icon: Icons.format_size_rounded,
              title: AppLanguageService.tr(en: "Subtitle Style & Size", id: "Gaya & Ukuran Subtitle"),
              subtitle: "${_selectedSubtitleFontSize.toInt()} px • ${SubtitleSettingsService.getColorName(_selectedSubtitleColor)}",
              onTap: () => onSelectTab(_PlayerSettingsTab.subtitleStyle),
            ),
            _buildSettingsTile(
              icon: Icons.aspect_ratio,
              title: AppLanguageService.tr(en: "Aspect Ratio", id: "Rasio Layar"),
              subtitle: _getCurrentFitLabel(),
              onTap: () => onSelectTab(_PlayerSettingsTab.aspectRatio),
            ),
            _buildSettingsTile(
              icon: _isPortrait ? Icons.stay_current_landscape : Icons.stay_current_portrait,
              title: AppLanguageService.tr(en: "Screen Orientation", id: "Orientasi Layar"),
              subtitle: _isPortrait
                  ? AppLanguageService.tr(en: "Portrait", id: "Potret")
                  : AppLanguageService.tr(en: "Landscape", id: "Lanskap"),
              trailing: Icon(
                _isPortrait ? Icons.screen_lock_portrait : Icons.screen_lock_landscape,
                color: Colors.white54,
                size: 20,
              ),
              onTap: () {
                _toggleOrientation();
                setModalState(() {});
              },
            ),
            _buildSettingsTile(
              icon: Icons.picture_in_picture_alt,
              title: AppLanguageService.tr(en: "Picture-in-Picture", id: "Gambar-dalam-Gambar (PiP)"),
              subtitle: AppLanguageService.tr(en: "Watch in floating window", id: "Tonton di jendela melayang"),
              trailing: const Icon(Icons.open_in_new, color: Colors.white54, size: 20),
              onTap: () {
                Navigator.pop(modalContext);
                _enterPipMode();
              },
            ),
          ],
        );

      case _PlayerSettingsTab.quality:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: _availableStreams.map((s) {
            final mapStream = Map<String, dynamic>.from(s is Map ? s : {});
            final label = _formatStreamQualityLabel(mapStream);
            final isSelected = _isStreamSelected(mapStream);
            return _buildSettingsTile(
              icon: Icons.high_quality,
              title: label,
              isSelected: isSelected,
              trailing: isSelected ? const Icon(Icons.check, color: Colors.redAccent, size: 20) : null,
              onTap: () {
                _switchQuality(mapStream);
                Navigator.pop(modalContext);
              },
            );
          }).toList(),
        );

      case _PlayerSettingsTab.audio:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: _dubs.map((dub) {
            final label = _formatDubLabel(dub);
            final isSelected = label == _currentAudioName;
            return _buildSettingsTile(
              icon: Icons.audiotrack,
              title: label,
              isSelected: isSelected,
              trailing: isSelected ? const Icon(Icons.check, color: Colors.redAccent, size: 20) : null,
              onTap: () {
                _switchAudio(dub);
                Navigator.pop(modalContext);
              },
            );
          }).toList(),
        );

      case _PlayerSettingsTab.subtitle:
        final isProviderSelected = _selectedSubtitleUrl == '__provider__' ||
            (_selectedSubtitleUrl == null && _is4kHub);
        final isOffSelected = _selectedSubtitleUrl == '__off__' ||
            (_selectedSubtitleUrl == null && !_is4kHub && _availableSubtitles.isEmpty);

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildSettingsTile(
              icon: Icons.search,
              iconColor: Colors.redAccent,
              title: AppLanguageService.tr(
                en: "Search Online Subtitles...",
                id: "Cari Subtitle Online...",
              ),
              subtitle: AppLanguageService.tr(
                en: "OpenSubtitles & SubDL",
                id: "OpenSubtitles & SubDL",
              ),
              onTap: () {
                Navigator.pop(modalContext);
                _openOnlineSubtitleSearch();
              },
            ),
            const Divider(color: Colors.white12, height: 16),
            if (_hasInternalSubtitles) ...[
              _buildSettingsTile(
                icon: Icons.closed_caption,
                title: _is4kHub
                    ? AppLanguageService.tr(
                        en: "4KHDHub Subtitles (Default)",
                        id: "Bawaan 4KHDHub (Default)",
                      )
                    : AppLanguageService.tr(
                        en: "Internal Video Subtitles",
                        id: "Bawaan Video",
                      ),
                isSelected: isProviderSelected,
                trailing: isProviderSelected ? const Icon(Icons.check, color: Colors.redAccent, size: 20) : null,
                onTap: () async {
                  setState(() {
                    _selectedSubtitleUrl = "__provider__";
                    _subtitleEntries = [];
                  });
                  await _enableInternalSubtitleTrack();
                  setModalState(() {});
                },
              ),
            ],
            _buildSettingsTile(
              icon: Icons.subtitles_off,
              title: AppLanguageService.tr(en: "Off", id: "Mati"),
              isSelected: isOffSelected,
              trailing: isOffSelected ? const Icon(Icons.check, color: Colors.redAccent, size: 20) : null,
              onTap: () async {
                setState(() {
                  _selectedSubtitleUrl = "__off__";
                  _subtitleEntries = [];
                });
                await _disableInternalSubtitleTrack();
                setModalState(() {});
              },
            ),
            if (_availableSubtitles.isNotEmpty) ...[
              const Divider(color: Colors.white12, height: 16),
              ..._availableSubtitles.map((sub) {
                final label = sub['normalizedLan'] ??
                    sub['lanName'] ??
                    sub['language'] ??
                    sub['lan'] ??
                    sub['lang'] ??
                    "Subtitle";
                final subUrl = (sub['url'] ?? sub['link'] ?? sub['src'] ?? sub['path'] ?? '').toString();
                if (subUrl.isEmpty) return const SizedBox.shrink();

                final isSelected = _selectedSubtitleUrl == subUrl;
                return _buildSettingsTile(
                  icon: Icons.subtitles,
                  title: label.toString(),
                  isSelected: isSelected,
                  trailing: isSelected ? const Icon(Icons.check, color: Colors.redAccent, size: 20) : null,
                  onTap: () {
                    setState(() {
                      _selectedSubtitleUrl = subUrl;
                    });
                    _loadSubtitles(subUrl);
                    setModalState(() {});
                  },
                );
              }),
            ],
          ],
        );

      case _PlayerSettingsTab.subtitleStyle:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Preview card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              child: Center(
                child: Container(
                  padding: SubtitleSettingsService.hasBackground
                      ? const EdgeInsets.symmetric(horizontal: 10, vertical: 4)
                      : EdgeInsets.zero,
                  decoration: SubtitleSettingsService.hasBackground
                      ? BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(6),
                        )
                      : null,
                  child: Text(
                    AppLanguageService.tr(
                      en: "Sample Subtitle Text",
                      id: "Contoh Teks Subtitle",
                    ),
                    textAlign: TextAlign.center,
                    style: GoogleFonts.outfit(
                      fontSize: _selectedSubtitleFontSize,
                      color: _selectedSubtitleColor,
                      fontWeight: FontWeight.w600,
                      shadows: [
                        Shadow(
                          offset: const Offset(0, 1),
                          blurRadius: 4,
                          color: Colors.black.withValues(alpha: 0.9),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Stepper controls
            Row(
              children: [
                Expanded(
                  child: TvFocusableCard(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      SubtitleSettingsService.decreaseFontSize();
                      setModalState(() {});
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E1E1E),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white10),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.remove, color: Colors.white, size: 18),
                          const SizedBox(width: 6),
                          Text("-2 px", style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    "${_selectedSubtitleFontSize.toInt()} px",
                    style: GoogleFonts.outfit(color: Colors.redAccent, fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                Expanded(
                  child: TvFocusableCard(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      SubtitleSettingsService.increaseFontSize();
                      setModalState(() {});
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E1E1E),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white10),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.add, color: Colors.white, size: 18),
                          const SizedBox(width: 6),
                          Text("+2 px", style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Presets
            Text(
              AppLanguageService.tr(en: "Preset Sizes", id: "Ukuran Standar"),
              style: GoogleFonts.outfit(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: SubtitleSettingsService.sizePresets.map((preset) {
                final isSelected = (_selectedSubtitleFontSize - preset.size).abs() < 0.5;
                return TvFocusableCard(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    SubtitleSettingsService.setFontSize(preset.size);
                    setModalState(() {});
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: isSelected ? Colors.redAccent.withValues(alpha: 0.2) : const Color(0xFF1E1E1E),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSelected ? Colors.redAccent : Colors.white12,
                      ),
                    ),
                    child: Text(
                      preset.label,
                      style: GoogleFonts.outfit(
                        color: isSelected ? Colors.redAccent : Colors.white,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        fontSize: 13,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),

            // Colors
            Text(
              AppLanguageService.tr(en: "Subtitle Color", id: "Warna Subtitle"),
              style: GoogleFonts.outfit(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _subtitleColors.entries.map((entry) {
                final isSelected = _selectedSubtitleColor.toARGB32() == entry.value.toARGB32();
                final colorName = SubtitleSettingsService.getColorName(entry.value);
                return TvFocusableCard(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    SubtitleSettingsService.setFontColor(entry.value);
                    setModalState(() {});
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: isSelected ? Colors.redAccent.withValues(alpha: 0.15) : const Color(0xFF1E1E1E),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSelected ? Colors.redAccent : Colors.white12,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            color: entry.value,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white38),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          colorName,
                          style: GoogleFonts.outfit(
                            color: isSelected ? Colors.redAccent : Colors.white,
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),

            // Background switch
            TvFocusableCard(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                SubtitleSettingsService.setHasBackground(!SubtitleSettingsService.hasBackground);
                setModalState(() {});
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E1E1E),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white12),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.branding_watermark_outlined, color: Colors.white70, size: 20),
                        const SizedBox(width: 12),
                        Text(
                          AppLanguageService.tr(
                            en: "Semi-transparent Background",
                            id: "Latar Belakang Redup",
                          ),
                          style: GoogleFonts.outfit(color: Colors.white, fontSize: 13),
                        ),
                      ],
                    ),
                    Switch.adaptive(
                      value: SubtitleSettingsService.hasBackground,
                      activeColor: Colors.redAccent,
                      onChanged: (val) {
                        SubtitleSettingsService.setHasBackground(val);
                        setModalState(() {});
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Advanced Dialog trigger
            TvFocusableCard(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                SubtitleCustomizationDialog.show(context);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E1E1E),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white12),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.tune, color: Colors.redAccent, size: 20),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        AppLanguageService.tr(
                          en: "Full Subtitle Customization...",
                          id: "Pengaturan Lengkap Subtitle...",
                        ),
                        style: GoogleFonts.outfit(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: Colors.white38, size: 18),
                  ],
                ),
              ),
            ),
          ],
        );

      case _PlayerSettingsTab.aspectRatio:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: _fitModes.entries.map((entry) {
            final isSelected = _selectedFitMode == entry.value;
            return _buildSettingsTile(
              icon: Icons.aspect_ratio,
              title: entry.key,
              isSelected: isSelected,
              trailing: isSelected ? const Icon(Icons.check, color: Colors.redAccent, size: 20) : null,
              onTap: () {
                setState(() {
                  _selectedFitMode = entry.value;
                });
                Navigator.pop(modalContext);
              },
            );
          }).toList(),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Hide status bar inside player
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    final mediaQuery = MediaQuery.of(context);
    final isPortrait = mediaQuery.orientation == Orientation.portrait || _isPortrait;
    final topInset = mediaQuery.padding.top;
    final bottomInset = mediaQuery.padding.bottom;

    // Subtitle rendering and position tracking are now handled inside ValueListenableBuilders below
    // to prevent heavy UI rebuilds on every position change.

    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        autofocus: true,
        onKeyEvent: (FocusNode node, KeyEvent event) {
          if (event is KeyDownEvent) {
            // Show controls on any key press if they are hidden
            if (!_showControls) {
              setState(() {
                _showControls = true;
              });
              _startHideTimer();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                _playPauseFocusNode.requestFocus();
              });
              return KeyEventResult.handled;
            }
            
            // Restart hide timer on any key press
            _startHideTimer();

            // Handle back/escape to exit player
            if (event.logicalKey == LogicalKeyboardKey.escape ||
                event.logicalKey == LogicalKeyboardKey.backspace) {
              Navigator.pop(context, {
                'season': _currentSeason,
                'episode': _currentEpisode,
              });
              return KeyEventResult.handled;
            }
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          onTap: _toggleControls,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Video Player
              Center(
                child: Video(
                  controller: _controller,
                  controls: null,
                  fit: _selectedFitMode,
                ),
              ),

              // Loading spinner if not initialized yet
              if (!_isInitialized)
                const Center(
                  child: SpinKitRing(
                    color: Colors.redAccent,
                    size: 60.0,
                  ),
                ),

              // 2. Custom Subtitles Overlay
              if (_selectedSubtitleUrl != null &&
                  _selectedSubtitleUrl != '__provider__' &&
                  _selectedSubtitleUrl != '__off__' &&
                  _isInitialized &&
                  !_isPipMode)
                Positioned(
                  bottom: _showControls
                      ? (isPortrait ? (bottomInset > 0 ? bottomInset + 80 : 80) : 90)
                      : (isPortrait ? (bottomInset > 0 ? bottomInset + 30 : 30) : 30),
                  left: isPortrait ? 16 : 32,
                  right: isPortrait ? 16 : 32,
                  child: ValueListenableBuilder<Duration>(
                    valueListenable: _positionNotifier,
                    builder: (context, pos, child) {
                      final currentSubText = _getSubtitleAt(pos);
                      if (currentSubText.isEmpty) return const SizedBox.shrink();
                      final double activeFontSize = isPortrait
                          ? (_selectedSubtitleFontSize * 0.9)
                          : _selectedSubtitleFontSize;
                      final bool hasBg = SubtitleSettingsService.hasBackground;

                      return Center(
                        child: Container(
                          padding: hasBg
                              ? const EdgeInsets.symmetric(horizontal: 14, vertical: 6)
                              : EdgeInsets.zero,
                          decoration: hasBg
                              ? BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.75),
                                  borderRadius: BorderRadius.circular(8),
                                )
                              : null,
                          child: Text(
                            currentSubText,
                            textAlign: TextAlign.center,
                            style: GoogleFonts.outfit(
                              fontSize: activeFontSize,
                              color: _selectedSubtitleColor,
                              fontWeight: FontWeight.bold,
                              shadows: [
                                Shadow(
                                  offset: const Offset(-1.5, -1.5),
                                  color: Colors.black.withValues(alpha: 0.9),
                                ),
                                Shadow(
                                  offset: const Offset(1.5, -1.5),
                                  color: Colors.black.withValues(alpha: 0.9),
                                ),
                                Shadow(
                                  offset: const Offset(-1.5, 1.5),
                                  color: Colors.black.withValues(alpha: 0.9),
                                ),
                                Shadow(
                                  offset: const Offset(1.5, 1.5),
                                  color: Colors.black.withValues(alpha: 0.9),
                                ),
                                Shadow(
                                  offset: const Offset(0, 2),
                                  color: Colors.black.withValues(alpha: 0.8),
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),

              // 3. Player UI Overlays (Title, progress, and controls)
              if (!_isPipMode)
                AnimatedOpacity(
                  opacity: _showControls ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 300),
                  child: FocusScope(
                    canRequestFocus: _showControls,
                  child: IgnorePointer(
                    ignoring: !_showControls,
                    child: Container(
                      color: Colors.black.withOpacity(0.5),
                      child: Stack(
                        children: [
                          // Top Bar: Back, Title & Action Controls
                          if (isPortrait)
                            Positioned(
                              top: topInset > 0 ? topInset + 6 : 16,
                              left: 16,
                              right: 16,
                              child: Row(
                                children: [
                                  TvFocusableCard(
                                    focusNode: _backFocusNode,
                                    borderRadius: BorderRadius.circular(24),
                                    onTap: () => Navigator.pop(context, {
                                      'season': _currentSeason,
                                      'episode': _currentEpisode,
                                    }),
                                    child: const Padding(
                                      padding: EdgeInsets.all(6.0),
                                      child: Icon(Icons.arrow_back, color: Colors.white, size: 24),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      (_currentSeason > 0 || _currentEpisode > 0)
                                          ? "$_currentTitle • S$_currentSeason E$_currentEpisode"
                                          : _currentTitle,
                                      style: GoogleFonts.outfit(
                                        color: Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: _buildTopBarActionButtons(isPortrait: true),
                                  ),
                                ],
                              ),
                            )
                          else
                            Positioned(
                              top: 24,
                              left: 24,
                              right: 24,
                              child: Row(
                                children: [
                                  TvFocusableCard(
                                    focusNode: _backFocusNode,
                                    borderRadius: BorderRadius.circular(24),
                                    onTap: () => Navigator.pop(context, {
                                      'season': _currentSeason,
                                      'episode': _currentEpisode,
                                    }),
                                    child: const Padding(
                                      padding: EdgeInsets.all(8.0),
                                      child: Icon(Icons.arrow_back, color: Colors.white, size: 28),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      (_currentSeason > 0 || _currentEpisode > 0)
                                          ? "$_currentTitle • S$_currentSeason E$_currentEpisode"
                                          : _currentTitle,
                                      style: GoogleFonts.outfit(
                                        color: Colors.white,
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: _buildTopBarActionButtons(isPortrait: false),
                                  ),
                                ],
                              ),
                            ),

                          // Center Controls: Play/Pause, Rewind, Fast Forward
                          Align(
                            alignment: Alignment.center,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                TvFocusableCard(
                                  focusNode: _rewindFocusNode,
                                  borderRadius: BorderRadius.circular(32),
                                  onTap: () => _seekRelative(const Duration(seconds: -10)),
                                  child: Padding(
                                    padding: EdgeInsets.all(isPortrait ? 8.0 : 12.0),
                                    child: Icon(Icons.replay_10, color: Colors.white, size: isPortrait ? 40 : 48),
                                  ),
                                ),
                                SizedBox(width: isPortrait ? 28 : 48),
                                TvFocusableCard(
                                  focusNode: _playPauseFocusNode,
                                  borderRadius: BorderRadius.circular(40),
                                  onTap: _togglePlayPause,
                                  child: Padding(
                                    padding: EdgeInsets.all(isPortrait ? 8.0 : 12.0),
                                    child: Icon(
                                      _isInitialized && _player.state.playing
                                          ? Icons.pause_circle_filled
                                          : Icons.play_circle_filled,
                                      color: Colors.redAccent,
                                      size: isPortrait ? 60 : 72,
                                    ),
                                  ),
                                ),
                                SizedBox(width: isPortrait ? 28 : 48),
                                TvFocusableCard(
                                  focusNode: _forwardFocusNode,
                                  borderRadius: BorderRadius.circular(32),
                                  onTap: () => _seekRelative(const Duration(seconds: 10)),
                                  child: Padding(
                                    padding: EdgeInsets.all(isPortrait ? 8.0 : 12.0),
                                    child: Icon(Icons.forward_10, color: Colors.white, size: isPortrait ? 40 : 48),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Bottom Bar: Progress Bar & Timestamps
                          Positioned(
                            bottom: isPortrait ? (bottomInset > 0 ? bottomInset + 12 : 16) : 24,
                            left: isPortrait ? 16 : 24,
                            right: isPortrait ? 16 : 24,
                            child: ValueListenableBuilder<Duration>(
                              valueListenable: _positionNotifier,
                              builder: (context, pos, child) {
                                final dur = _player.state.duration;
                                final displayPos = _isDragging
                                    ? Duration(milliseconds: _dragValue.toInt())
                                    : pos;
                                return Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    // Progress slider
                                    if (_isInitialized)
                                      SliderTheme(
                                        data: SliderTheme.of(context).copyWith(
                                          trackHeight: 4.0,
                                          activeTrackColor: Colors.redAccent.shade700,
                                          inactiveTrackColor: Colors.white.withOpacity(0.1),
                                          thumbColor: Colors.redAccent,
                                          overlayColor: Colors.redAccent.withOpacity(0.2),
                                          thumbShape: const RoundSliderThumbShape(
                                            enabledThumbRadius: 6.0,
                                          ),
                                          overlayShape: const RoundSliderOverlayShape(overlayRadius: 14.0),
                                          trackShape: const CustomTrackShape(),
                                        ),
                                        child: Slider(
                                          value: (_isDragging ? _dragValue : pos.inMilliseconds.toDouble())
                                              .clamp(0.0, dur.inMilliseconds.toDouble() > 0 ? dur.inMilliseconds.toDouble() : 1.0),
                                          min: 0.0,
                                          max: dur.inMilliseconds.toDouble() > 0 ? dur.inMilliseconds.toDouble() : 1.0,
                                          focusNode: _sliderFocusNode,
                                          onChanged: (value) {
                                            setState(() {
                                              _isDragging = true;
                                              _dragValue = value;
                                            });
                                            _startHideTimer();
                                          },
                                          onChangeEnd: (value) {
                                            _player.seek(Duration(milliseconds: value.toInt())).then((_) {
                                              setState(() {
                                                _isDragging = false;
                                              });
                                            });
                                            _startHideTimer();
                                          },
                                        ),
                                      ),
                                    const SizedBox(height: 8),
                                    // Timestamps
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          _formatDuration(displayPos),
                                          style: GoogleFonts.outfit(color: Colors.white70, fontSize: 14),
                                        ),
                                        Text(
                                          _formatDuration(dur),
                                          style: GoogleFonts.outfit(color: Colors.white70, fontSize: 14),
                                        ),
                                      ],
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              
              // 4. Resume Toast Overlay
              if (_resumeMessage != null)
                Align(
                  alignment: Alignment.topCenter,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 80.0),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.8),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.redAccent.withOpacity(0.5), width: 1),
                        ),
                        child: Text(
                          _resumeMessage!,
                          style: GoogleFonts.outfit(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // 5. Smart Next Episode Floating Overlay
              if (_showNextEpisodeOverlay && _hasNextEpisode)
                _buildNextEpisodeOverlay(),

              // 6. Switching Next Episode Spinner
              if (_isSwitchingNextEpisode)
                _buildSwitchingNextOverlay(),

              // 7. Switching Audio / Quality Loading Overlay
              if (_isSwitchingAudio || _isSwitchingQuality)
                Container(
                  color: Colors.black.withValues(alpha: 0.7),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SpinKitRing(color: Colors.redAccent, size: 48.0),
                        const SizedBox(height: 16),
                        Text(
                          _isSwitchingAudio 
                              ? AppLanguageService.tr(en: "Switching audio...", id: "Mengganti audio...")
                              : AppLanguageService.tr(en: "Switching quality...", id: "Mengganti kualitas..."),
                          style: GoogleFonts.outfit(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _getSubtitleAt(Duration pos) {
    if (_subtitleEntries.isEmpty) return "";
    
    int low = 0;
    int high = _subtitleEntries.length - 1;
    while (low <= high) {
      int mid = (low + high) >> 1;
      final entry = _subtitleEntries[mid];
      if (pos >= entry.start && pos <= entry.end) {
        return entry.text;
      } else if (pos < entry.start) {
        high = mid - 1;
      } else {
        low = mid + 1;
      }
    }
    return "";
  }

  static String normalizeSubtitleLanguage(dynamic sub) {
    if (sub is! Map) return "Subtitle";
    final raw = (sub['lanName'] ?? 
                 sub['language'] ?? 
                 sub['lan'] ?? 
                 sub['lang'] ?? 
                 sub['name'] ?? 
                 sub['disName'] ?? 
                 sub['title'] ?? 
                 'Unknown').toString().trim();
                 
    final lower = raw.toLowerCase();
    if (lower == 'in' || lower == 'in_id' || lower == 'id' || lower == 'ina' || lower.contains('indonesia')) {
      return "Indonesian";
    }
    if (lower == 'en' || lower == 'eng' || lower.contains('english') || lower.contains('inggris')) {
      return "English";
    }
    if (lower == 'es' || lower == 'spa' || lower.contains('spanish') || lower.contains('spanyol') || lower.contains('espanol')) {
      return "Spanish";
    }
    if (lower == 'fr' || lower == 'fra' || lower == 'fre' || lower.contains('french') || lower.contains('prancis') || lower.contains('francais')) {
      return "French";
    }
    if (lower == 'de' || lower == 'deu' || lower == 'ger' || lower.contains('german') || lower.contains('jerman') || lower.contains('deutsch')) {
      return "German";
    }
    if (lower == 'ja' || lower == 'jpn' || lower.contains('japanese') || lower.contains('jepang')) {
      return "Japanese";
    }
    if (lower == 'ko' || lower == 'kor' || lower.contains('korean') || lower.contains('korea')) {
      return "Korean";
    }
    if (lower == 'zh' || lower == 'chi' || lower == 'zho' || lower.contains('chinese') || lower.contains('mandarin')) {
      return "Chinese";
    }
    if (lower == 'ar' || lower == 'ara' || lower.contains('arabic') || lower.contains('arab')) {
      return "Arabic";
    }
    if (lower == 'hi' || lower == 'hin' || lower.contains('hindi')) {
      return "Hindi";
    }
    if (lower == 'pt' || lower == 'por' || lower.contains('portuguese') || lower.contains('portugis')) {
      return "Portuguese";
    }
    if (lower == 'ru' || lower == 'rus' || lower.contains('russian') || lower.contains('rusia')) {
      return "Russian";
    }
    if (lower == 'th' || lower == 'tha' || lower.contains('thai')) {
      return "Thai";
    }
    if (lower == 'vi' || lower == 'vie' || lower.contains('vietnamese') || lower.contains('vietnam')) {
      return "Vietnamese";
    }
    if (lower == 'ms' || lower == 'msa' || lower == 'may' || lower.contains('malay') || lower.contains('melayu')) {
      return "Malay";
    }
    if (lower == 'tl' || lower == 'tgl' || lower == 'fil' || lower.contains('filipino') || lower.contains('tagalog')) {
      return "Filipino";
    }
    return raw.isNotEmpty ? raw : "Subtitle";
  }

  void _setupSubtitles(List<dynamic> rawCaptions) {
    final List<dynamic> cleanSubs = [];
    final Set<String> seenUrls = {};

    for (final sub in rawCaptions) {
      if (sub is! Map) continue;
      final url = (sub['url'] ?? sub['link'] ?? sub['src'] ?? sub['path'] ?? '').toString().trim();
      if (url.isEmpty || url.contains('aa348f2541d13ffe')) continue;

      final rawSize = sub['size'];
      int size = 0;
      if (rawSize is num) {
        size = rawSize.toInt();
      } else if (rawSize != null) {
        size = int.tryParse(rawSize.toString()) ?? 0;
      }
      // Filter dummy/empty 34-50 byte caption placeholder files
      if (size > 0 && size <= 50) continue;

      final normalizedLang = normalizeSubtitleLanguage(sub);
      if (normalizedLang == 'Indonesian' && size > 0 && size <= 100) continue;

      if (seenUrls.add(url)) {
        final entry = Map<String, dynamic>.from(sub);
        entry['normalizedLan'] = normalizedLang;
        cleanSubs.add(entry);
      }
    }

    _availableSubtitles = cleanSubs;

    if (_is4kHub) {
      // 4KHDHub streams come with embedded subtitles in the video stream.
      // Default to provider's built-in subtitles without overlay collision.
      _selectedSubtitleUrl = '__provider__';
      _subtitleEntries = [];
      _enableInternalSubtitleTrack();
    } else if (_availableSubtitles.isNotEmpty) {
      // Prioritize Indonesian if app language is 'id', else English, else first
      final isIdLang = AppLanguageService.currentLanguage.value == 'id';
      final preferred = _availableSubtitles.firstWhere(
        (sub) => sub['normalizedLan'] == (isIdLang ? 'Indonesian' : 'English'),
        orElse: () => _availableSubtitles.firstWhere(
          (sub) => sub['normalizedLan'] == (isIdLang ? 'English' : 'Indonesian'),
          orElse: () => _availableSubtitles[0],
        ),
      );
      _selectedSubtitleUrl = preferred['url'] ?? preferred['link'];
    } else {
      _selectedSubtitleUrl = null;
    }

    if (_selectedSubtitleUrl != null &&
        _selectedSubtitleUrl != '__provider__' &&
        _selectedSubtitleUrl != '__off__') {
      _loadSubtitles(_selectedSubtitleUrl!);
    }

    if (!_is4kHub) {
      _autoResolveMissingSubtitles();
    }
  }

  Future<void> _autoResolveMissingSubtitles() async {
    // 4KHDHub streams use embedded provider subtitles by default; user can manually search if needed.
    if (_is4kHub) return;

    final int currentToken = ++_subtitleResolutionToken;
    final isIdLang = AppLanguageService.currentLanguage.value == 'id';

    // 1. BUILT-IN MOVIEBOX SUBTITLES:
    // If _availableSubtitles has no MovieBox captions yet, try to load them!
    final bool hasMovieBoxSubs = _availableSubtitles.any((s) => s['isMovieBox'] == true || (s['isFallback'] != true && s['isOnline'] != true));

    if (!hasMovieBoxSubs || _availableSubtitles.isEmpty) {
      try {
        List<dynamic> movieBoxSubs = [];

        // A. If provider is moviebox, try direct getCleanExtCaptions with subjectId
        if (widget.provider == 'moviebox' && widget.subjectId.isNotEmpty) {
          final resId = (_currentStream?['resourceId'] ?? widget.currentStream?['resourceId'] ?? '').toString();
          movieBoxSubs = await MovieBoxApiService().getCleanExtCaptions(
            subjectId: widget.subjectId,
            resourceId: resId,
            se: _currentSeason,
            ep: _currentEpisode,
          );
        }

        // B. If still empty (e.g. 4KHDHub, TMDB, or unlinked MovieBox title), search MovieBox by title!
        if (movieBoxSubs.isEmpty && _currentTitle.isNotEmpty) {
          final cleanTitle = OnlineSubtitleService.cleanSearchQuery(_currentTitle);
          final searchRes = await MovieBoxApiService().search(query: cleanTitle);
          final items = searchRes['list'] ?? [];
          if (items is List && items.isNotEmpty) {
            final firstItem = items.first;
            final foundSubjectId = firstItem['subjectId']?.toString() ?? firstItem['id']?.toString() ?? '';
            if (foundSubjectId.isNotEmpty) {
              movieBoxSubs = await MovieBoxApiService().getCleanExtCaptions(
                subjectId: foundSubjectId,
                resourceId: '',
                se: _currentSeason,
                ep: _currentEpisode,
              );
            }
          }
        }

        if (currentToken != _subtitleResolutionToken || !mounted) return;

        if (movieBoxSubs.isNotEmpty) {
          bool addedAny = false;
          for (final sub in movieBoxSubs) {
            if (sub is! Map) continue;
            final url = (sub['url'] ?? sub['link'] ?? '').toString().trim();
            if (url.isEmpty) continue;
            final normalizedLang = normalizeSubtitleLanguage(sub);
            if (!_availableSubtitles.any((s) => s['url'] == url)) {
              final entry = Map<String, dynamic>.from(sub);
              entry['normalizedLan'] = normalizedLang;
              entry['isMovieBox'] = true;
              _availableSubtitles.add(entry);
              addedAny = true;
            }
          }

          if (addedAny) {
            // Auto-select if currently Off
            if (_selectedSubtitleUrl == null && _availableSubtitles.isNotEmpty) {
              final preferred = _availableSubtitles.firstWhere(
                (sub) => sub['normalizedLan'] == (isIdLang ? 'Indonesian' : 'English'),
                orElse: () => _availableSubtitles.firstWhere(
                  (sub) => sub['normalizedLan'] == (isIdLang ? 'English' : 'Indonesian'),
                  orElse: () => _availableSubtitles[0],
                ),
              );
              _selectedSubtitleUrl = preferred['url'] ?? preferred['link'];
              if (_selectedSubtitleUrl != null) {
                _loadSubtitles(_selectedSubtitleUrl!);
              }
            }
            if (mounted) setState(() {});
          }
        }
      } catch (e) {
        debugPrint("Error auto-resolving MovieBox subtitles: $e");
      }
    }

    if (currentToken != _subtitleResolutionToken || !mounted) return;

    // 2. OPENSUBTITLES BACKUP / FALLBACK ("cadangan"):
    // If MovieBox does NOT have subtitles for the preferred language (e.g. Indonesian when app is 'id', or English),
    // OR if subtitles are still completely empty:
    final hasPreferredLang = _availableSubtitles.any((s) =>
        (s['normalizedLan'] ?? '').toString().toLowerCase().contains(isIdLang ? 'indonesian' : 'english'));

    if (!hasPreferredLang || _availableSubtitles.isEmpty) {
      try {
        final onlineSubs = await OnlineSubtitleService().searchSubtitles(
          query: _currentTitle,
          season: _currentSeason,
          episode: _currentEpisode,
        );

        if (currentToken != _subtitleResolutionToken || !mounted) return;

        if (onlineSubs.isNotEmpty) {
          final Set<String> addedLangs = {};
          final List<Map<String, dynamic>> fallbackEntries = [];

          for (final item in onlineSubs) {
            final providerLabel = item.source;
            final authorTag = (item.author != null && item.author!.isNotEmpty)
                ? " [${item.author}]"
                : "";
            if (addedLangs.add("${item.languageName.toLowerCase()}_${item.source}")) {
              fallbackEntries.add({
                'url': item.url,
                'normalizedLan': "${item.languageName} ($providerLabel$authorTag)",
                'lanName': item.languageName,
                'isFallback': true,
                'release': item.releaseName,
              });
            }
          }

          bool addedAny = false;
          for (final entry in fallbackEntries) {
            if (!_availableSubtitles.any((s) => s['url'] == entry['url'])) {
              _availableSubtitles.add(entry);
              addedAny = true;
            }
          }

          if (addedAny) {
            final shouldAutoSelect = _selectedSubtitleUrl == null ||
                (isIdLang && !_availableSubtitles.any((s) =>
                    s['url'] == _selectedSubtitleUrl &&
                    (s['normalizedLan'] ?? '').toString().toLowerCase().contains('indonesian')));

            if (shouldAutoSelect) {
              final bestFallback = _availableSubtitles.firstWhere(
                (sub) => (sub['normalizedLan'] ?? '').toString().toLowerCase().contains(isIdLang ? 'indonesian' : 'english'),
                orElse: () => _availableSubtitles.first,
              );
              _selectedSubtitleUrl = bestFallback['url'];
              if (_selectedSubtitleUrl != null) {
                _loadSubtitles(_selectedSubtitleUrl!);
              }
            }
            if (mounted) setState(() {});
          }
        }
      } catch (e) {
        debugPrint("Error fetching fallback OpenSubtitles: $e");
      }
    }
  }

  String _formatDubLabel(dynamic dub) {
    if (dub is! Map) return "Original Audio";
    final lanName = (dub['lanName'] ?? dub['language'] ?? dub['title'] ?? 'Original').toString().trim();
    final lanCode = (dub['lanCode'] ?? '').toString().trim().toUpperCase();
    final isOriginal = dub['original'] == true || lanName.toLowerCase().contains('original');

    if (isOriginal) {
      if (!lanName.toLowerCase().contains('original')) {
        return lanCode.isNotEmpty ? "$lanName (Original · $lanCode)" : "$lanName (Original)";
      }
      return lanCode.isNotEmpty ? "$lanName ($lanCode)" : lanName;
    }
    
    if (!lanName.toLowerCase().contains('dub')) {
      return lanCode.isNotEmpty ? "$lanName Dub ($lanCode)" : "$lanName Dub";
    }
    return lanCode.isNotEmpty ? "$lanName ($lanCode)" : lanName;
  }

  String _formatStreamQualityLabel(dynamic stream) {
    if (stream is! Map) return "HD";
    if (stream['resolution'] != null && stream['resolution'] != 0) {
      final res = stream['resolution'];
      if (res >= 2160) return "4K UHD (2160p)";
      if (res >= 1080) return "FHD (1080p)";
      if (res >= 720) return "HD (720p)";
      return "${res}p";
    }
    final title = (stream['qualityTitle'] ?? stream['title'] ?? stream['quality'] ?? '').toString();
    if (title.isNotEmpty) return title;
    return "HD";
  }

  void _switchAudio(dynamic dub) async {
    if (widget.onSwitchAudio == null) return;
    final currentPos = _player.state.position;

    setState(() {
      _isSwitchingAudio = true;
    });

    try {
      final res = await widget.onSwitchAudio!(dub);
      if (res != null && mounted) {
        setState(() {
          _currentAudioName = res.audioName;
          if (res.availableStreams.isNotEmpty) {
            _availableStreams = res.availableStreams;
            _cleanAndSortAvailableStreams();
          }
          if (res.currentStream != null) {
            _currentStream = res.currentStream;
          }
        });
        _setupSubtitles(res.captions);
        await _applyStreamQualityLimit(res.currentStream ?? _currentStream);
        final headers = _extractStreamHeaders(res.currentStream ?? _currentStream);
        await _player.open(Media(res.streamUrl, httpHeaders: headers));
        await _player.seek(currentPos);
      }
    } catch (e) {
      print("Error switching audio: $e");
    } finally {
      if (mounted) {
        setState(() {
          _isSwitchingAudio = false;
        });
      }
    }
  }

  void _cleanAndSortAvailableStreams() {
    final Map<String, Map<String, dynamic>> resMap = {};

    for (final s in _availableStreams) {
      if (s is! Map) continue;
      final mapStream = Map<String, dynamic>.from(s);
      final res = (mapStream['resolution'] is num)
          ? (mapStream['resolution'] as num).toInt()
          : (int.tryParse(mapStream['resolution']?.toString() ?? '0') ?? 0);
      final label = _formatStreamQualityLabel(mapStream);

      // Key by resolution or label to eliminate duplicates
      final key = res > 0 ? "res_$res" : label;
      if (!resMap.containsKey(key)) {
        resMap[key] = mapStream;
      } else {
        final existing = resMap[key]!;
        final existingSize = int.tryParse(existing['size']?.toString() ?? '0') ?? 0;
        final mapSize = int.tryParse(mapStream['size']?.toString() ?? '0') ?? 0;
        if (mapSize > existingSize) {
          resMap[key] = mapStream;
        }
      }
    }

    final sortedStreams = resMap.values.toList()
      ..sort((a, b) {
        final resA = (a['resolution'] is num) ? (a['resolution'] as num).toInt() : (int.tryParse(a['resolution']?.toString() ?? '0') ?? 0);
        final resB = (b['resolution'] is num) ? (b['resolution'] as num).toInt() : (int.tryParse(b['resolution']?.toString() ?? '0') ?? 0);
        return resB.compareTo(resA); // Highest resolution first
      });

    _availableStreams = sortedStreams;

    // Ensure _currentStream points to the best (highest) resolution if not set or resolution mismatch
    if (_currentStream == null && _availableStreams.isNotEmpty) {
      _currentStream = Map<String, dynamic>.from(_availableStreams.first as Map);
    }
  }

  bool _isStreamSelected(Map<String, dynamic> mapStream) {
    if (_currentStream == null) return false;

    final curRes = (_currentStream!['resolution'] is num)
        ? (_currentStream!['resolution'] as num).toInt()
        : int.tryParse(_currentStream!['resolution']?.toString() ?? '0') ?? 0;
    final mapRes = (mapStream['resolution'] is num)
        ? (mapStream['resolution'] as num).toInt()
        : int.tryParse(mapStream['resolution']?.toString() ?? '0') ?? 0;

    // 1. Resolution comparison: if both have resolution defined, they MUST match
    if (curRes > 0 && mapRes > 0) {
      if (curRes != mapRes) return false;
      final curLink = (_currentStream!['url'] ?? _currentStream!['resourceLink'] ?? '').toString();
      final mapLink = (mapStream['url'] ?? mapStream['resourceLink'] ?? '').toString();
      if (curLink.isNotEmpty && mapLink.isNotEmpty && curLink != mapLink) {
        return false;
      }
      return true;
    }

    // 2. URL comparison
    final curLink = (_currentStream!['url'] ?? _currentStream!['resourceLink'] ?? '').toString();
    final mapLink = (mapStream['url'] ?? mapStream['resourceLink'] ?? '').toString();
    if (curLink.isNotEmpty && mapLink.isNotEmpty) {
      return curLink == mapLink;
    }

    // 3. Resource ID comparison
    final curId = (_currentStream!['resourceId'] ?? _currentStream!['id'] ?? '').toString();
    final mapId = (mapStream['resourceId'] ?? mapStream['id'] ?? '').toString();
    return curId.isNotEmpty && curId == mapId;
  }

  Future<void> _applyStreamQualityLimit(Map<String, dynamic>? stream) async {
    try {
      if (_player.platform is! NativePlayer) return;
      final platform = _player.platform as NativePlayer;
      final targetStream = stream ?? _currentStream ?? widget.currentStream;
      if (targetStream == null) return;

      final res = (targetStream['resolution'] is num)
          ? (targetStream['resolution'] as num).toInt()
          : (int.tryParse(targetStream['resolution']?.toString() ?? '0') ?? 0);

      final url = (targetStream['resourceLink'] ?? targetStream['resource_link'] ?? targetStream['url'] ?? '').toString();
      final isDash = url.endsWith('.mpd') || (targetStream['format'] ?? '').toString().toUpperCase() == 'DASH';

      // MovieBox TUI v0.1.24 adaptive stream bitrate capping:
      // Injects ytdl-format height limit so MPV demuxer selects matching DASH representation
      if (res > 0 && isDash) {
        await platform.setProperty(
          'ytdl-format',
          'bestvideo[height<=$res]+bestaudio/best[height<=$res]/bestvideo+bestaudio/best',
        );
      } else {
        await platform.setProperty('ytdl-format', 'bestvideo+bestaudio/best');
        await platform.setProperty('hls-bitrate', 'max');
      }
    } catch (e) {
      debugPrint("Error setting stream quality limit: $e");
    }
  }

  void _switchQuality(Map<String, dynamic> stream) async {
    final currentPos = _player.state.position;

    setState(() {
      _isSwitchingQuality = true;
      _currentStream = stream;
    });

    try {
      String? newUrl;
      if (widget.onSwitchQuality != null) {
        newUrl = await widget.onSwitchQuality!(stream);
      } else {
        newUrl = (stream['url'] ?? stream['link'] ?? stream['src'] ?? '').toString();
      }

      // MovieBox-TUI v0.1.27: Recover real signed stream if switched quality is a placeholder notice clip
      if (newUrl != null && MovieBoxApiService.isDeprecationNoticeUrl(newUrl)) {
        try {
          final recovered = await MovieBoxApiService().recoverNoticeStream(
            subjectId: widget.subjectId,
            stream: stream,
          );
          if (recovered != null) {
            stream.addAll(recovered);
            newUrl = (recovered['resourceLink'] ?? recovered['resource_link'] ?? recovered['url'] ?? newUrl).toString();
          }
        } catch (_) {}
      }

      if (newUrl != null && newUrl.isNotEmpty && mounted) {
        setState(() {
          _currentStream = stream;
        });
        await _applyStreamQualityLimit(stream);
        final headers = _extractStreamHeaders(stream);
        await _player.open(Media(newUrl, httpHeaders: headers));
        await _player.seek(currentPos);
      }
    } catch (e) {
      print("Error switching quality: $e");
    } finally {
      if (mounted) {
        setState(() {
          _isSwitchingQuality = false;
        });
      }
    }
  }

  void _selectEpisode(int season, int episode) async {
    if (widget.onSelectEpisode == null) return;

    _saveCurrentProgress();

    setState(() {
      _isSwitchingNextEpisode = true;
    });

    try {
      final nextData = await widget.onSelectEpisode!(season, episode);
      if (nextData != null && mounted) {
        setState(() {
          _currentTitle = nextData.title;
          _currentSeason = nextData.season;
          _currentEpisode = nextData.episode;
          _hasNextEpisode = nextData.hasNextEpisode;
          _nextEpisodeLabel = nextData.nextEpisodeLabel;
          if (nextData.availableStreams.isNotEmpty) {
            _availableStreams = nextData.availableStreams;
            _cleanAndSortAvailableStreams();
          }
          if (nextData.currentStream != null) {
            _currentStream = nextData.currentStream;
          }
          if (nextData.currentAudioName != null) {
            _currentAudioName = nextData.currentAudioName;
          }
          _isInitialized = false;
          _nextEpisodeDismissed = false;
        });

        _setupSubtitles(nextData.captions);
        await _applyStreamQualityLimit(nextData.currentStream ?? _currentStream);
        final headers = _extractStreamHeaders(nextData.currentStream ?? _currentStream);
        await _player.open(Media(nextData.streamUrl, httpHeaders: headers));
        _startHideTimer();
      }
    } catch (e) {
      print("Error selecting episode: $e");
    } finally {
      if (mounted) {
        setState(() {
          _isSwitchingNextEpisode = false;
        });
      }
    }
  }

  void _showEpisodeModal() {
    int selectedSeasonTab = _currentSeason > 0 ? _currentSeason : 1;
    Map<String, dynamic>? seasonData;
    for (final s in _seasons) {
      if (s is Map && (s['se'] ?? 1) == selectedSeasonTab) {
        seasonData = Map<String, dynamic>.from(s);
        break;
      }
    }
    if (seasonData == null) {
      if (_seasons.isNotEmpty && _seasons.first is Map) {
        seasonData = Map<String, dynamic>.from(_seasons.first as Map);
      } else {
        seasonData = {'se': 1, 'maxEp': widget.maxEpisodesInSeason};
      }
    }
    int epCount = (seasonData['maxEp'] ?? widget.maxEpisodesInSeason) as int;
    if (epCount <= 0) epCount = 1;

    const int pageSize = 50;
    int totalPages = (epCount / pageSize).ceil();
    int selectedPageIndex = ((_currentEpisode - 1) / pageSize).floor().clamp(0, totalPages > 0 ? totalPages - 1 : 0);

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xF2141414),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final int pageStart = selectedPageIndex * pageSize;
            final int pageEnd = ((selectedPageIndex + 1) * pageSize > epCount) ? epCount : (selectedPageIndex + 1) * pageSize;
            final int pageItemCount = pageEnd - pageStart;

            return Container(
              height: 380,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        AppLanguageService.tr(en: "Select Episode", id: "Pilih Episode"),
                        style: GoogleFonts.outfit(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.grey),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_seasons.length > 1) ...[
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: _seasons.map((s) {
                          final seNum = s['se'] ?? 1;
                          final isTabSelected = selectedSeasonTab == seNum;
                          return Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: TvFocusableCard(
                              onTap: () {
                                setModalState(() {
                                  selectedSeasonTab = seNum;
                                  epCount = (s['maxEp'] ?? 1) as int;
                                  if (epCount <= 0) epCount = 1;
                                  totalPages = (epCount / pageSize).ceil();
                                  selectedPageIndex = 0;
                                });
                              },
                              borderRadius: BorderRadius.circular(20),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                decoration: BoxDecoration(
                                  color: isTabSelected ? Colors.redAccent : const Color(0xFF222222),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  "Season $seNum",
                                  style: GoogleFonts.outfit(
                                    color: Colors.white,
                                    fontWeight: isTabSelected ? FontWeight.bold : FontWeight.normal,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  // Episode Range Pagination (when totalPages > 1)
                  if (totalPages > 1) ...[
                    SizedBox(
                      height: 34,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        itemCount: totalPages,
                        itemBuilder: (context, p) {
                          final int pStart = p * pageSize + 1;
                          final int pEnd = ((p + 1) * pageSize > epCount) ? epCount : (p + 1) * pageSize;
                          final String rangeLabel = pStart == pEnd ? "$pStart" : "$pStart-$pEnd";
                          final isPageSelected = p == selectedPageIndex;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: TvFocusableCard(
                              onTap: () {
                                setModalState(() {
                                  selectedPageIndex = p;
                                });
                              },
                              borderRadius: BorderRadius.circular(16),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                decoration: BoxDecoration(
                                  color: isPageSelected ? Colors.redAccent : const Color(0xFF222222),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: isPageSelected ? Colors.redAccent : const Color(0xFF333333),
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    rangeLabel,
                                    style: GoogleFonts.outfit(
                                      color: Colors.white,
                                      fontWeight: isPageSelected ? FontWeight.bold : FontWeight.normal,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Expanded(
                    child: GridView.builder(
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 5,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                        childAspectRatio: 2.2,
                      ),
                      itemCount: pageItemCount,
                      itemBuilder: (context, index) {
                        final epNum = pageStart + index + 1;
                        final isCurrentEp = _currentSeason == selectedSeasonTab && _currentEpisode == epNum;
                        return TvFocusableCard(
                          onTap: () {
                            Navigator.pop(context);
                            _selectEpisode(selectedSeasonTab, epNum);
                          },
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            decoration: BoxDecoration(
                              color: isCurrentEp ? Colors.redAccent.withValues(alpha: 0.3) : const Color(0xFF1E1E1E),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isCurrentEp ? Colors.redAccent : const Color(0xFF2E2E2E),
                                width: isCurrentEp ? 1.5 : 1.0,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (isCurrentEp) ...[
                                  const Icon(Icons.play_circle_fill, color: Colors.redAccent, size: 14),
                                  const SizedBox(width: 4),
                                ],
                                Text(
                                  "Ep $epNum",
                                  style: GoogleFonts.outfit(
                                    color: isCurrentEp ? Colors.redAccent : Colors.white,
                                    fontWeight: isCurrentEp ? FontWeight.bold : FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _triggerNextEpisodeCountdown() {
    if (_showNextEpisodeOverlay || _isSwitchingNextEpisode || !_hasNextEpisode || _nextEpisodeDismissed) return;
    setState(() {
      _showNextEpisodeOverlay = true;
      _nextEpisodeCountdown = 8;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _showNextEpisodeOverlay) {
        _playNextFocusNode.requestFocus();
      }
    });

    _nextEpisodeTimer?.cancel();
    _nextEpisodeTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_nextEpisodeCountdown <= 1) {
        timer.cancel();
        _playNextEpisode();
      } else {
        setState(() {
          _nextEpisodeCountdown--;
        });
      }
    });
  }

  void _playNextEpisode() async {
    _nextEpisodeTimer?.cancel();
    if (_isSwitchingNextEpisode) return;

    setState(() {
      _isSwitchingNextEpisode = true;
      _showNextEpisodeOverlay = false;
      _nextEpisodeDismissed = false;
    });

    // Save current episode progress as completed
    _saveCurrentProgress();

    if (widget.onFetchNextEpisode != null) {
      try {
        final nextData = await widget.onFetchNextEpisode!();
        if (nextData != null && mounted) {
          setState(() {
            _currentTitle = nextData.title;
            _currentSeason = nextData.season;
            _currentEpisode = nextData.episode;
            _hasNextEpisode = nextData.hasNextEpisode;
            _nextEpisodeLabel = nextData.nextEpisodeLabel;
            _isSwitchingNextEpisode = false;
            _isInitialized = false;
          });

          _setupSubtitles(nextData.captions);
          final headers = _extractStreamHeaders(nextData.currentStream ?? _currentStream);
          await _player.open(Media(nextData.streamUrl, httpHeaders: headers));
          _startHideTimer();
          return;
        }
      } catch (e) {
        print("Failed switching to next episode: $e");
      }
    }

    // If no seamless handler or fetch failed, exit back to DetailScreen with next cue
    if (mounted) {
      Navigator.pop(context, {
        'completed': true,
        'playNext': true,
        'season': _currentSeason,
        'episode': _currentEpisode,
      });
    }
  }

  Widget _buildNextEpisodeOverlay() {
    final label = _nextEpisodeLabel ?? "Next Episode";

    return Positioned(
      bottom: 76,
      right: 24,
      child: Material(
        color: Colors.transparent,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white.withValues(alpha: 0.18), width: 1),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.4),
                    blurRadius: 14,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Next Episode Info & Timer
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            AppLanguageService.tr(en: "NEXT IN", id: "LANJUT DALAM"),
                            style: GoogleFonts.outfit(
                              color: Colors.redAccent,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: Colors.redAccent.withValues(alpha: 0.3),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              "${_nextEpisodeCountdown}s",
                              style: GoogleFonts.outfit(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 150),
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.outfit(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 14),
                  // Netflix style White Play Button
                  TvFocusableCard(
                    focusNode: _playNextFocusNode,
                    onTap: _playNextEpisode,
                    borderRadius: BorderRadius.circular(6),
                    scaleFactor: 1.05,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.play_arrow, color: Colors.black, size: 16),
                          const SizedBox(width: 3),
                          Text(
                            AppLanguageService.tr(en: "Play", id: "Putar"),
                            style: GoogleFonts.outfit(
                              color: Colors.black,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Compact Close Button
                  TvFocusableCard(
                    focusNode: _cancelNextFocusNode,
                    onTap: () {
                      _nextEpisodeTimer?.cancel();
                      setState(() {
                        _showNextEpisodeOverlay = false;
                        _nextEpisodeDismissed = true;
                      });
                      _playPauseFocusNode.requestFocus();
                    },
                    borderRadius: BorderRadius.circular(6),
                    scaleFactor: 1.05,
                    child: Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.1), width: 0.8),
                      ),
                      child: const Icon(Icons.close, color: Colors.white, size: 16),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSwitchingNextOverlay() {
    return Container(
      color: Colors.black.withOpacity(0.75),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SpinKitRing(color: Colors.redAccent, size: 48.0),
            const SizedBox(height: 16),
            Text(
              AppLanguageService.tr(
                en: "Loading next episode...",
                id: "Memuat episode berikutnya...",
              ),
              style: GoogleFonts.outfit(color: Colors.white, fontSize: 16),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDuration(Duration duration) {
    String twoDigits(int n) => n.toString().padLeft(2, "0");
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);
    if (duration.inHours > 0) {
      return "${duration.inHours}:${twoDigits(minutes)}:${twoDigits(seconds)}";
    }
    return "${twoDigits(minutes)}:${twoDigits(seconds)}";
  }
}

class CustomTrackShape extends RoundedRectSliderTrackShape {
  const CustomTrackShape();
  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final double trackHeight = sliderTheme.trackHeight ?? 4.0;
    final double trackLeft = offset.dx;
    final double trackTop = offset.dy + (parentBox.size.height - trackHeight) / 2;
    final double trackWidth = parentBox.size.width;
    return Rect.fromLTWH(trackLeft, trackTop, trackWidth, trackHeight);
  }
}

class SubtitleEntry {
  final Duration start;
  final Duration end;
  final String text;
  SubtitleEntry({required this.start, required this.end, required this.text});
}

List<SubtitleEntry> parseSrt(String srtContent) {
  final List<SubtitleEntry> entries = [];
  final blocks = srtContent.replaceAll('\r\n', '\n').split('\n\n');

  for (final block in blocks) {
    final lines = block.trim().split('\n');
    if (lines.length < 2) continue;

    int timeLineIndex = -1;
    for (int i = 0; i < lines.length; i++) {
      if (lines[i].contains(' --> ')) {
        timeLineIndex = i;
        break;
      }
    }
    if (timeLineIndex == -1) continue;

    try {
      final times = lines[timeLineIndex].split(' --> ');
      final start = _parseSrtTime(times[0]);
      final end = _parseSrtTime(times[1]);
      
      final text = lines.sublist(timeLineIndex + 1).join('\n').replaceAll(RegExp(r'<[^>]*>'), '');

      entries.add(SubtitleEntry(start: start, end: end, text: text));
    } catch (_) {
      // Ignore malformed blocks
    }
  }
  return entries;
}

Duration _parseSrtTime(String timeStr) {
  final cleanStr = timeStr.trim().replaceAll(',', '.');
  final parts = cleanStr.split(':');
  
  if (parts.length == 2) {
    // MM:SS.mmm
    final minutes = int.parse(parts[0]);
    final secondsParts = parts[1].split('.');
    final seconds = int.parse(secondsParts[0]);
    final milliseconds = int.parse(secondsParts[1]);
    return Duration(minutes: minutes, seconds: seconds, milliseconds: milliseconds);
  } else if (parts.length == 3) {
    // HH:MM:SS.mmm
    final hours = int.parse(parts[0]);
    final minutes = int.parse(parts[1]);
    final secondsParts = parts[2].split('.');
    final seconds = int.parse(secondsParts[0]);
    final milliseconds = int.parse(secondsParts[1]);
    return Duration(hours: hours, minutes: minutes, seconds: seconds, milliseconds: milliseconds);
  }
  throw FormatException("Invalid time format: $timeStr");
}
