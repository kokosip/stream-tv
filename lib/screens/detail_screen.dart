import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import '../services/moviebox_api_service.dart';
import '../services/fourkhdhub_service.dart';
import '../services/tmdb_service.dart';
import '../services/dramachi_api_service.dart';
import '../services/allmovieland_api_service.dart';
import '../services/pusatfilm_api_service.dart';
import '../services/juraganfilm_api_service.dart';
import '../services/samehadaku_api_service.dart';
import '../services/otakudesu_api_service.dart';
import '../services/anichin_api_service.dart';
import '../services/dracinsi_api_service.dart';
import '../services/drakorkita_api_service.dart';
import '../services/sorastream_api_service.dart';
import '../services/idlix_api_service.dart';
import '../services/media_provider_service.dart';
import '../services/kisskh_api_service.dart';
import '../services/dramacool_api_service.dart';
import '../services/hdrezka_api_service.dart';
import '../services/favorites_service.dart';
import '../services/app_language_service.dart';
import '../services/playback_progress_service.dart';
import '../services/tvmaze_service.dart';
import '../widgets/tv_focusable_card.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../services/download_service.dart';
import '../services/remote_config_service.dart';
import 'player_screen.dart';
import 'search_screen.dart';
import 'cast_screen.dart';

class DetailScreen extends StatefulWidget {
  final String subjectId;
  final String provider;
  final int? initialSeason;
  final int? initialEpisode;
  final Map<String, dynamic>? tmdbData;

  const DetailScreen({
    super.key,
    required this.subjectId,
    this.provider = 'moviebox',
    this.initialSeason,
    this.initialEpisode,
    this.tmdbData,
  });

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  final MovieBoxApiService _api = MovieBoxApiService();
  final FourKHdHubService _fourkApi = FourKHdHubService();
  final TmdbService _tmdbApi = TmdbService();
  final DramachiApiService _dramachiApi = DramachiApiService();
  final AllMovielandApiService _allmovielandApi = AllMovielandApiService();
  final PusatfilmApiService _pusatfilmApi = PusatfilmApiService();
  final JuraganfilmApiService _juraganfilmApi = JuraganfilmApiService();
  final SamehadakuApiService _samehadakuApi = SamehadakuApiService();
  final OtakudesuApiService _otakudesuApi = OtakudesuApiService();
  final AnichinApiService _anichinApi = AnichinApiService();
  final DracinSiApiService _dracinsiApi = DracinSiApiService();
  final DrakorkitaApiService _drakorkitaApi = DrakorkitaApiService();
  final SorastreamApiService _sorastreamApi = SorastreamApiService();
  final IdlixApiService _idlixApi = IdlixApiService();
  final MediaProviderService _mediaProvider = MediaProviderService();
  final DownloadService _downloadService = DownloadService.instance;
  
  late String _activeProvider;
  bool get _is4kHub => _activeProvider.toLowerCase() == '4khdhub';
  bool get _isAllMovieland => _activeProvider.toLowerCase() == 'allmovieland';
  bool get _isKissKh => _activeProvider.toLowerCase() == 'kisskh';
  bool get _isDramacool => _activeProvider.toLowerCase() == 'dramacool';
  bool get _isHdrezka => _activeProvider.toLowerCase() == 'hdrezka';
  bool get _isPusatFilm =>
      _activeProvider.toLowerCase() == 'pusatfilm' ||
      widget.subjectId.startsWith('pusatfilm_');
  bool get _isJuraganFilm =>
      _activeProvider.toLowerCase() == 'juraganfilm' ||
      widget.subjectId.startsWith('juraganfilm_');
  bool get _isSamehadaku =>
      _activeProvider.toLowerCase() == 'samehadaku' ||
      widget.subjectId.startsWith('samehadaku_');
  bool get _isOtakudesu =>
      _activeProvider.toLowerCase() == 'otakudesu' ||
      widget.subjectId.startsWith('otakudesu_');
  bool get _isAnichin =>
      _activeProvider.toLowerCase() == 'anichin' ||
      widget.subjectId.startsWith('anichin_');
  bool get _isDracinSi =>
      _activeProvider.toLowerCase() == 'dracinsi' ||
      widget.subjectId.startsWith('dracinsi_');
  bool get _isDrakorKita =>
      _activeProvider.toLowerCase() == 'drakorkita' ||
      widget.subjectId.startsWith('drakorkita_');
  bool get _isSoraStream =>
      _activeProvider.toLowerCase() == 'sorastream' ||
      widget.subjectId.startsWith('sorastream_');
  bool get _isIdlix =>
      _activeProvider.toLowerCase() == 'idlix' ||
      widget.subjectId.startsWith('idlix_');
  bool get _isTmdb {
    if (widget.provider.toLowerCase() == 'tmdb') return true;
    if (widget.subjectId.startsWith('tmdb_')) return true;
    if (_activeProvider.toLowerCase() != 'tmdb') return false;
    final parsed = int.tryParse(widget.subjectId);
    if (parsed != null && parsed > 20000000) return false;
    return true;
  }
  bool get _isDramachi =>
      _activeProvider.toLowerCase() == 'dramachi' ||
      widget.subjectId.startsWith('dramachi_') ||
      widget.subjectId.contains('::');

  bool _isResolvingSources = false;
  List<Map<String, dynamic>> _resolvedSources = [];
  bool _noStreamingSourcesFound = false;
  
  Map<String, dynamic>? _details;
  List<dynamic> _dubs = [];
  List<dynamic> _seasons = [];
  List<dynamic> _streams = [];
  
  String _selectedSubjectId = "";
  String _selectedAudioName = "Original";
  int _selectedSeasonNumber = 1;
  int _selectedEpisodeNumber = 1;
  int? _expandedEpisodeNumber;
  int _episodesCount = 0;
  int _selectedEpisodePageIndex = 0;
  int? _lastSyncedSeasonNumber;
  int? _lastSyncedEpisodeNumber;
  
  bool _isLoadingDetails = true;
  String _errorMessage = "";
  bool _isFavorite = false;
  int _savedProgressMs = 0;
  Map<int, EpisodeProgress> _episodesProgress = {};
  Map<String, TvMazeEpisode> _tvMazeEpisodes = {};
  List<Map<String, dynamic>> _castList = [];
  bool _isLoadingCast = false;

  bool get _isTvShow {
    final type = _details?['subjectType'] ?? _details?['subject_type'];
    return type == 2 || type?.toString() == '2' || type?.toString().toLowerCase() == 'tv';
  }

  @override
  void initState() {
    super.initState();
    String initialProv = widget.provider.isNotEmpty ? widget.provider : '';
    final sId = widget.subjectId.trim();
    final parsedNum = int.tryParse(sId);

    // Auto-heal: If provider was passed as 'tmdb' but ID is a MovieBox 64-bit subject ID (> 20M)
    if (initialProv.toLowerCase() == 'tmdb' && !sId.startsWith('tmdb_') && (parsedNum != null && parsedNum > 20000000)) {
      initialProv = 'moviebox';
    }

    if (initialProv.isEmpty) {
      if (sId.startsWith('tmdb_')) {
        initialProv = 'tmdb';
      } else if (sId.startsWith('pusatfilm_')) {
        initialProv = 'pusatfilm';
      } else if (sId.startsWith('juraganfilm_')) {
        initialProv = 'juraganfilm';
      } else if (sId.startsWith('samehadaku_')) {
        initialProv = 'samehadaku';
      } else if (sId.startsWith('otakudesu_')) {
        initialProv = 'otakudesu';
      } else if (sId.startsWith('anichin_')) {
        initialProv = 'anichin';
      } else if (sId.startsWith('dracinsi_')) {
        initialProv = 'dracinsi';
      } else if (sId.startsWith('drakorkita_')) {
        initialProv = 'drakorkita';
      } else if (sId.startsWith('sorastream_')) {
        initialProv = 'sorastream';
      } else if (sId.startsWith('idlix_')) {
        initialProv = 'idlix';
      } else if (sId.startsWith('dramachi_') || sId.contains('::')) {
        initialProv = 'dramachi';
      } else if (sId.startsWith('/') || sId.contains('-movie-') || sId.contains('-series-')) {
        initialProv = '4khdhub';
      } else {
        initialProv = 'moviebox';
      }
    }

    _activeProvider = sId.startsWith('tmdb_') ? 'tmdb' : initialProv;
    _selectedSubjectId = widget.subjectId;
    _loadDetails();
    _checkFavorite();
    _checkProgress();
  }

  @override
  void dispose() {
    ScaffoldMessenger.of(context).clearSnackBars();
    super.dispose();
  }

  void _checkProgress() async {
    final pos = await PlaybackProgressService.getProgress(
      widget.subjectId,
      _isTvShow ? _selectedSeasonNumber : 0,
      _isTvShow ? _selectedEpisodeNumber : 0,
    );
    if (mounted) {
      setState(() {
        _savedProgressMs = pos;
      });
      if (_isTvShow) {
        _loadEpisodesProgress();
      }
    }
  }

  void _loadEpisodesProgress() async {
    final type = _details?['subjectType'] ?? _details?['subject_type'];
    final isTv = type == 2 ||
        type?.toString() == '2' ||
        type?.toString().toLowerCase() == 'tv' ||
        _seasons.isNotEmpty ||
        widget.initialSeason != null ||
        widget.subjectId.contains('-series-');
    if (!isTv) return;

    List<int> epNums = [];
    for (final s in _seasons) {
      if (s is Map && (s['se'] ?? 1) == _selectedSeasonNumber) {
        final episodes = s['episodes'] as List? ?? [];
        if (episodes.isNotEmpty) {
          for (int i = 0; i < episodes.length; i++) {
            final ep = episodes[i];
            final n = ep is Map ? (ep['ep'] ?? (i + 1)) : (i + 1);
            if (n is int) epNums.add(n);
          }
        } else {
          final maxEp = int.tryParse(s['maxEp']?.toString() ?? '') ?? _episodesCount;
          for (int i = 1; i <= maxEp; i++) {
            epNums.add(i);
          }
        }
        break;
      }
    }

    if (epNums.isEmpty && _episodesCount > 0) {
      epNums = List.generate(_episodesCount, (i) => i + 1);
    }

    final progressMap = await PlaybackProgressService.getSeasonProgress(
      widget.subjectId,
      _selectedSeasonNumber,
      epNums,
    );

    if (mounted) {
      setState(() {
        _episodesProgress = progressMap;
      });
    }
  }

  String _formatDurationMs(int ms) {
    final d = Duration(milliseconds: ms);
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60);
    final seconds = d.inSeconds.remainder(60);
    if (hours > 0) {
      return "${hours}h ${minutes}m";
    }
    return "${minutes}m ${seconds}s";
  }

  void _checkFavorite() async {
    final fav = await FavoritesService.isFavorite(widget.subjectId);
    if (mounted) {
      setState(() {
        _isFavorite = fav;
      });
    }
  }

  void _toggleFavorite() async {
    if (_details == null) return;
    if (_isFavorite) {
      await FavoritesService.removeFavorite(widget.subjectId);
    } else {
      final favData = Map<String, dynamic>.from(_details!);
      favData['provider'] = widget.provider;
      favData['subjectId'] = widget.subjectId;
      if (_isTmdb) {
        favData['tmdbData'] = _details;
      }
      await FavoritesService.addFavorite(favData);
    }
    _checkFavorite();
  }

  String _formatDubLabel(dynamic dub) {
    if (dub is! Map) return "Original Audio";
    var lanName = (dub['lanName'] ?? dub['language'] ?? dub['title'] ?? 'Original').toString().trim();
    if (lanName.toLowerCase() == 'dub') {
      lanName = 'English Dub';
    }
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

  void _loadDetails() async {
    setState(() {
      _isLoadingDetails = true;
      _errorMessage = "";
      _isResolvingSources = false;
      _noStreamingSourcesFound = false;
    });

    if (_isTmdb) {
      _loadTmdbDetails();
      return;
    }

    if (_isDramachi) {
      try {
        final detailsRes = await _dramachiApi.getDetails(subjectId: _selectedSubjectId);
        final isTvShow = detailsRes['subjectType'] == 2;
        final rawSeasons = detailsRes['seasons'] as List? ?? [];
        final List<Map<String, dynamic>> seasonsList = rawSeasons
            .map((s) => s is Map ? Map<String, dynamic>.from(s) : <String, dynamic>{})
            .where((m) => m.isNotEmpty)
            .toList();

        final rawDubs = detailsRes['dubs'] as List? ?? [];
        final List<Map<String, dynamic>> dubsList = rawDubs
            .map((d) => d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{})
            .where((m) => m.isNotEmpty)
            .toList();

        int initialEpisodesCount = 0;
        int targetSeason = widget.initialSeason ?? 1;
        int targetEpisode = widget.initialEpisode ?? 1;

        if (widget.initialSeason == null || widget.initialEpisode == null) {
          final recentPlay = await PlaybackProgressService.getRecentPlay(widget.subjectId);
          if (recentPlay != null) {
            final recSeason = recentPlay['season'] as int? ?? 1;
            final recEpisode = recentPlay['episode'] as int? ?? 1;
            if (recSeason > 0) targetSeason = recSeason;
            if (recEpisode > 0) targetEpisode = recEpisode;
          }
        }

        if (isTvShow && seasonsList.isNotEmpty) {
          dynamic matchingSeason;
          for (final s in seasonsList) {
            if ((s['se'] ?? 1) == targetSeason) {
              matchingSeason = s;
              break;
            }
          }
          matchingSeason ??= seasonsList.first;
          _selectedSeasonNumber = int.tryParse(matchingSeason['se']?.toString() ?? '') ?? 1;
          initialEpisodesCount = int.tryParse(matchingSeason['maxEp']?.toString() ?? '') ?? 1;
          _selectedEpisodeNumber = targetEpisode.clamp(1, initialEpisodesCount > 0 ? initialEpisodesCount : 1);
        }

        final defaultDub = dubsList.isNotEmpty ? dubsList.first : null;

        setState(() {
          _details = detailsRes;
          _dubs = dubsList;
          _selectedAudioName = defaultDub != null ? (defaultDub['label'] ?? defaultDub['lanName'] ?? "Original Audio") : "Original Audio";
          _selectedSubjectId = defaultDub != null ? (defaultDub['subjectId'] ?? widget.subjectId) : widget.subjectId;
          _seasons = seasonsList;
          _episodesCount = initialEpisodesCount;
          _isLoadingDetails = false;
        });

        _checkProgress();
        _loadStreams();
        _loadCastForDetails(
          title: (detailsRes['title'] ?? detailsRes['subjectTitle'] ?? '').toString(),
          year: int.tryParse((detailsRes['year'] ?? '').toString()),
          isTv: isTvShow,
        );
      } catch (e) {
        setState(() {
          _errorMessage = "Gagal memuat detail Dramachi: $e";
          _isLoadingDetails = false;
        });
      }
      return;
    }

    if (_is4kHub) {
      try {
        final detailsRes = await _fourkApi.getDetails(widget.subjectId);
        final isTvShow = detailsRes['subjectType'] == 2;
        final rawSeasons = detailsRes['seasons'] as List? ?? [];
        final List<Map<String, dynamic>> seasonsList = rawSeasons
            .map((s) => s is Map ? Map<String, dynamic>.from(s) : <String, dynamic>{})
            .where((m) => m.isNotEmpty)
            .toList();
        int initialEpisodesCount = 0;
        int targetSeason = widget.initialSeason ?? 1;
        int targetEpisode = widget.initialEpisode ?? 1;

        if (widget.initialSeason == null || widget.initialEpisode == null) {
          final recentPlay = await PlaybackProgressService.getRecentPlay(widget.subjectId);
          if (recentPlay != null) {
            final recSeason = recentPlay['season'] as int? ?? 1;
            final recEpisode = recentPlay['episode'] as int? ?? 1;
            if (recSeason > 0) targetSeason = recSeason;
            if (recEpisode > 0) targetEpisode = recEpisode;
          }
        }

        if (isTvShow && seasonsList.isNotEmpty) {
          dynamic matchingSeason;
          for (final s in seasonsList) {
            if ((s['se'] ?? 1) == targetSeason) {
              matchingSeason = s;
              break;
            }
          }
          matchingSeason ??= seasonsList.first;
          _selectedSeasonNumber = int.tryParse(matchingSeason['se']?.toString() ?? '') ?? 1;
          initialEpisodesCount = int.tryParse(matchingSeason['maxEp']?.toString() ?? '') ?? 1;
          _selectedEpisodeNumber = targetEpisode.clamp(1, initialEpisodesCount > 0 ? initialEpisodesCount : 1);
        }

        setState(() {
          _details = detailsRes;
          _dubs = [];
          _selectedAudioName = detailsRes['audios'] ?? "Original Audio";
          _selectedSubjectId = widget.subjectId;
          _seasons = seasonsList;
          _episodesCount = initialEpisodesCount;
          _isLoadingDetails = false;
        });

        _checkProgress();
        _loadStreams();
        _loadCastForDetails(
          title: (detailsRes['title'] ?? detailsRes['subjectTitle'] ?? '').toString(),
          year: int.tryParse((detailsRes['year'] ?? '').toString()),
          isTv: isTvShow,
        );
      } catch (e) {
        setState(() {
          _errorMessage = "Gagal memuat detail 4KHDHub: $e";
          _isLoadingDetails = false;
        });
      }
      return;
    }

    if (_isAllMovieland || widget.subjectId.startsWith('tt')) {
      try {
        final imdbId = widget.subjectId.startsWith('tt') ? widget.subjectId : _selectedSubjectId;
        final seasons = await _allmovielandApi.getSeasons(imdbId);
        final isTvShow = seasons.isNotEmpty;
        final detailsMap = {
          'id': imdbId,
          'imdb_id': imdbId,
          'subjectId': imdbId,
          'title': widget.tmdbData?['title'] ?? widget.tmdbData?['name'] ?? imdbId,
          'subjectTitle': widget.tmdbData?['title'] ?? widget.tmdbData?['name'] ?? imdbId,
          'subjectType': isTvShow ? 2 : 1,
          'cover': {'url': widget.tmdbData?['coverUrl'] ?? widget.tmdbData?['poster_path'] ?? ''},
          'coverUrl': widget.tmdbData?['coverUrl'] ?? widget.tmdbData?['poster_path'] ?? '',
          'description': widget.tmdbData?['description'] ?? widget.tmdbData?['overview'] ?? '',
        };

        int initialEpisodesCount = 0;
        int targetSeason = widget.initialSeason ?? 1;
        int targetEpisode = widget.initialEpisode ?? 1;

        if (widget.initialSeason == null || widget.initialEpisode == null) {
          final recentPlay = await PlaybackProgressService.getRecentPlay(widget.subjectId);
          if (recentPlay != null) {
            final recSeason = recentPlay['season'] as int? ?? 1;
            final recEpisode = recentPlay['episode'] as int? ?? 1;
            if (recSeason > 0) targetSeason = recSeason;
            if (recEpisode > 0) targetEpisode = recEpisode;
          }
        }

        if (isTvShow && seasons.isNotEmpty) {
          dynamic matchingSeason;
          for (final s in seasons) {
            if ((s['se'] ?? 1) == targetSeason) {
              matchingSeason = s;
              break;
            }
          }
          matchingSeason ??= seasons.first;
          _selectedSeasonNumber = (matchingSeason['se'] ?? 1) as int;
          initialEpisodesCount = (matchingSeason['maxEp'] ?? 1) as int;
          _selectedEpisodeNumber = targetEpisode.clamp(1, initialEpisodesCount > 0 ? initialEpisodesCount : 1);
        }

        setState(() {
          _details = detailsMap;
          _seasons = seasons;
          _dubs = [];
          _selectedAudioName = "Original Audio";
          _selectedSubjectId = imdbId;
          _episodesCount = initialEpisodesCount;
          _isLoadingDetails = false;
        });

        _checkProgress();
        _loadStreams();
      } catch (e) {
        setState(() {
          _errorMessage = "Gagal memuat detail AllMovieLand: $e";
          _isLoadingDetails = false;
        });
      }
      return;
    }

    if (_isKissKh) {
      try {
        await _loadKissKhProvider(widget.subjectId);
        setState(() {
          _isLoadingDetails = false;
        });
      } catch (e) {
        setState(() {
          _errorMessage = "Gagal memuat detail KissKH: $e";
          _isLoadingDetails = false;
        });
      }
      return;
    }

    if (_isDramacool) {
      try {
        await _loadDramacoolProvider(widget.subjectId);
        setState(() {
          _isLoadingDetails = false;
        });
      } catch (e) {
        setState(() {
          _errorMessage = "Gagal memuat detail DramaCool: $e";
          _isLoadingDetails = false;
        });
      }
      return;
    }

    if (_isHdrezka) {
      try {
        await _loadHdrezkaProvider(widget.subjectId);
        setState(() {
          _isLoadingDetails = false;
        });
      } catch (e) {
        setState(() {
          _errorMessage = "Gagal memuat detail HDRezka: $e";
          _isLoadingDetails = false;
        });
      }
      return;
    }

    if (_isPusatFilm) {
      try {
        await _loadPusatfilmProvider(widget.subjectId);
        setState(() {
          _isLoadingDetails = false;
        });
      } catch (e) {
        setState(() {
          _errorMessage = "Gagal memuat detail PusatFilm: $e";
          _isLoadingDetails = false;
        });
      }
      return;
    }

    if (_isJuraganFilm) {
      try {
        await _loadCustomProvider(
          provider: 'juraganfilm',
          label: 'Indo Sub (JuraganFilm)',
          sId: widget.subjectId,
        );
        setState(() {
          _isLoadingDetails = false;
        });
      } catch (e) {
        setState(() {
          _errorMessage = "Gagal memuat detail JuraganFilm: $e";
          _isLoadingDetails = false;
        });
      }
      return;
    }

    if (_isSamehadaku) {
      try {
        await _loadCustomProvider(
          provider: 'samehadaku',
          label: 'Anime Indo (Samehadaku)',
          sId: widget.subjectId,
        );
        setState(() {
          _isLoadingDetails = false;
        });
      } catch (e) {
        setState(() {
          _errorMessage = "Gagal memuat detail Samehadaku: $e";
          _isLoadingDetails = false;
        });
      }
      return;
    }

    if (_isOtakudesu) {
      try {
        await _loadCustomProvider(
          provider: 'otakudesu',
          label: 'Anime Indo (Otakudesu)',
          sId: widget.subjectId,
        );
        setState(() {
          _isLoadingDetails = false;
        });
      } catch (e) {
        setState(() {
          _errorMessage = "Gagal memuat detail Otakudesu: $e";
          _isLoadingDetails = false;
        });
      }
      return;
    }

    if (_isAnichin) {
      try {
        await _loadCustomProvider(
          provider: 'anichin',
          label: 'Donghua Indo (Anichin)',
          sId: widget.subjectId,
        );
        setState(() {
          _isLoadingDetails = false;
        });
      } catch (e) {
        setState(() {
          _errorMessage = "Gagal memuat detail Anichin: $e";
          _isLoadingDetails = false;
        });
      }
      return;
    }

    if (_isDracinSi) {
      try {
        await _loadCustomProvider(
          provider: 'dracinsi',
          label: 'Dracin Indo (DracinSI)',
          sId: widget.subjectId,
        );
        setState(() {
          _isLoadingDetails = false;
        });
      } catch (e) {
        setState(() {
          _errorMessage = "Gagal memuat detail DracinSI: $e";
          _isLoadingDetails = false;
        });
      }
      return;
    }

    if (_isDrakorKita) {
      try {
        await _loadCustomProvider(
          provider: 'drakorkita',
          label: 'Drakor Indo (DrakorKita)',
          sId: widget.subjectId,
        );
        setState(() {
          _isLoadingDetails = false;
        });
      } catch (e) {
        setState(() {
          _errorMessage = "Gagal memuat detail DrakorKita: $e";
          _isLoadingDetails = false;
        });
      }
      return;
    }

    if (_isSoraStream) {
      try {
        await _loadCustomProvider(
          provider: 'sorastream',
          label: 'SoraStream (Multi-Server)',
          sId: widget.subjectId,
        );
        setState(() {
          _isLoadingDetails = false;
        });
      } catch (e) {
        setState(() {
          _errorMessage = "Gagal memuat detail SoraStream: $e";
          _isLoadingDetails = false;
        });
      }
      return;
    }

    if (_isIdlix) {
      try {
        await _loadCustomProvider(
          provider: 'idlix',
          label: 'Idlix (Indo Sub)',
          sId: widget.subjectId,
        );
        setState(() {
          _isLoadingDetails = false;
        });
      } catch (e) {
        setState(() {
          _errorMessage = "Gagal memuat detail Idlix: $e";
          _isLoadingDetails = false;
        });
      }
      return;
    }

    try {
      final effectiveSubjectId = _selectedSubjectId.isNotEmpty
          ? _selectedSubjectId
          : widget.subjectId.replaceFirst('tmdb_', '').trim();
      final detailsRes = await _api.getDetails(subjectId: effectiveSubjectId);
      final type = detailsRes['subjectType'] ?? detailsRes['subject_type'];
      final isTvShow = type == 2 || type?.toString() == '2' || type?.toString().toLowerCase() == 'tv';
      
      // Extract dubs list (support both direct and nested subject['dubs'])
      List<dynamic> rawDubs = detailsRes['dubs'] ?? 
          (detailsRes['subject'] is Map ? detailsRes['subject']['dubs'] : null) ?? [];
      
      List<dynamic> dubsList = [];
      for (final d in rawDubs) {
        if (d is Map) {
          dubsList.add(Map<String, dynamic>.from(d));
        }
      }

      String selectedAudioName = "Original Audio";
      String selectedSubId = widget.subjectId;

      if (dubsList.isEmpty) {
        dubsList = [
          {"lanName": "Original Audio", "subjectId": widget.subjectId, "original": true}
        ];
      } else {
        // Ensure "Original" is in the list
        bool hasOriginal = dubsList.any((d) => 
            d['original'] == true || 
            (d['lanName'] ?? '').toString().toLowerCase().contains('original'));
            
        if (!hasOriginal) {
          dubsList = [
            {"lanName": "Original Audio", "subjectId": widget.subjectId, "original": true},
            ...dubsList
          ];
        }

        // Always prioritize Original Audio track first
        final selectedDub = dubsList.firstWhere(
          (d) => d['original'] == true || (d['lanName'] ?? '').toString().toLowerCase().contains('original'),
          orElse: () => dubsList.first,
        );
        selectedAudioName = _formatDubLabel(selectedDub);
        selectedSubId = selectedDub['subjectId']?.toString() ?? widget.subjectId;
      }

      List<dynamic> seasonsList = [];
      int initialEpisodesCount = 0;

      if (isTvShow) {
        try {
          var seasonsRes = await _api.getSeasonInfo(subjectId: selectedSubId);
          seasonsList = seasonsRes['seasons'] ?? [];
          if (seasonsList.isEmpty && selectedSubId != effectiveSubjectId) {
            seasonsRes = await _api.getSeasonInfo(subjectId: effectiveSubjectId);
            seasonsList = seasonsRes['seasons'] ?? [];
          }
        } catch (e) {
          print("Failed to load seasons info: $e");
        }

        // Fallback if seasons list is empty but it's a TV show
        if (seasonsList.isEmpty) {
          final totalEp = detailsRes['episode'] ?? detailsRes['maxEp'] ?? 1;
          seasonsList = [
            {"se": 1, "maxEp": totalEp}
          ];
        }

        // Determine target season and episode based on initial parameters or recent progress
        int targetSeason = 1;
        int targetEpisode = 1;

        if (widget.initialSeason != null && widget.initialEpisode != null) {
          targetSeason = widget.initialSeason!;
          targetEpisode = widget.initialEpisode!;
        } else {
          final recentPlay = await PlaybackProgressService.getRecentPlay(widget.subjectId);
          if (recentPlay != null) {
            final recSeason = int.tryParse(recentPlay['season']?.toString() ?? '') ?? 1;
            final recEpisode = int.tryParse(recentPlay['episode']?.toString() ?? '') ?? 1;
            if (recSeason > 0) targetSeason = recSeason;
            if (recEpisode > 0) targetEpisode = recEpisode;
          }
        }

        dynamic matchingSeason;
        for (final s in seasonsList) {
          if (s is Map && (int.tryParse(s['se']?.toString() ?? '') ?? 1) == targetSeason) {
            matchingSeason = s;
            break;
          }
        }
        matchingSeason ??= seasonsList.isNotEmpty ? seasonsList.first : null;

        if (matchingSeason is Map) {
          _selectedSeasonNumber = int.tryParse(matchingSeason['se']?.toString() ?? '') ?? 1;
          initialEpisodesCount = int.tryParse(matchingSeason['maxEp']?.toString() ?? '') ?? 1;
        } else {
          _selectedSeasonNumber = targetSeason;
          initialEpisodesCount = int.tryParse(detailsRes['episode']?.toString() ?? '') ??
              int.tryParse(detailsRes['maxEp']?.toString() ?? '') ?? 1;
        }
        _selectedEpisodeNumber = targetEpisode.clamp(1, initialEpisodesCount > 0 ? initialEpisodesCount : 1);
      }

      setState(() {
        _details = detailsRes;
        _dubs = dubsList;
        _selectedAudioName = selectedAudioName;
        _selectedSubjectId = selectedSubId;
        _seasons = seasonsList;
        _episodesCount = initialEpisodesCount;
        _isLoadingDetails = false;
      });

      _checkProgress();

      if (_isTvShow) {
        final seriesTitle = (detailsRes['title'] ?? detailsRes['subjectTitle'] ?? detailsRes['name'] ?? '').toString();
        _fetchTvMazeEpisodes(seriesTitle);
      }

      // Load available streams for the initial selection
      _loadStreams();

      final relDate = (detailsRes['releaseDate'] ?? detailsRes['release_date'] ?? '').toString();
      int? relYear;
      if (relDate.isNotEmpty) {
        final parts = relDate.split('-');
        if (parts.isNotEmpty) relYear = int.tryParse(parts[0]);
      }
      _loadCastForDetails(
        title: (detailsRes['title'] ?? detailsRes['subjectTitle'] ?? detailsRes['name'] ?? '').toString(),
        year: relYear,
        isTv: isTvShow,
      );

    } catch (e) {
      // If subjectId is a TMDB ID, directly load TMDB details
      if (widget.subjectId.startsWith('tmdb_')) {
        final parsedTmdbId = int.tryParse(widget.subjectId.replaceFirst('tmdb_', ''));
        if (parsedTmdbId != null && parsedTmdbId > 0) {
          _activeProvider = 'tmdb';
          _loadTmdbDetails(overrideTmdbId: parsedTmdbId);
          return;
        }
      }

      // Automatic fallback: If MovieBox API fails due to network or DNS block, attempt TMDB resolution
      final fallbackTitle = (widget.tmdbData?['title'] ?? 
                             widget.tmdbData?['subjectTitle'] ?? 
                             widget.tmdbData?['name'] ?? '').toString().trim();
      if (fallbackTitle.isNotEmpty) {
        try {
          final resolvedTmdbId = await _tmdbApi.findTmdbId(title: fallbackTitle, isTv: _isTvShow);
          if (resolvedTmdbId != null && resolvedTmdbId > 0) {
            _activeProvider = 'tmdb';
            _loadTmdbDetails(overrideTmdbId: resolvedTmdbId);
            return;
          }
        } catch (_) {}
      }

      setState(() {
        _errorMessage = e is RateLimitException 
            ? "Server membatasi request (Rate Limited). Silakan tekan Coba Lagi."
            : e is NetworkConnectionException 
                ? "Gagal terhubung ke jaringan. Periksa koneksi internet Anda."
                : "Gagal memuat detail: $e";
        _isLoadingDetails = false;
      });
    }
  }

  void _loadTmdbDetails({int? overrideTmdbId}) async {
    try {
      Map<String, dynamic>? initialMap = widget.tmdbData != null
          ? Map<String, dynamic>.from(widget.tmdbData!)
          : null;

      final rawIdStr = widget.subjectId.replaceFirst('tmdb_', '').trim();
      final int tmdbId = overrideTmdbId ?? int.tryParse(rawIdStr) ?? 0;

      // Auto-heal: If ID is a MovieBox 64-bit ID (> 20M), never query TMDB
      if (tmdbId > 20000000) {
        debugPrint("ID $tmdbId is a MovieBox subject ID (> 20M), auto-switching to MovieBox...");
        if (mounted) {
          setState(() {
            _activeProvider = 'moviebox';
            _selectedSubjectId = rawIdStr;
          });
          _loadDetails();
        }
        return;
      }

      final rawTmdb = initialMap?['rawTmdb'] is Map ? (initialMap!['rawTmdb'] as Map) : null;
      final typeVal = initialMap?['subjectType'] ?? initialMap?['subject_type'] ?? rawTmdb?['subjectType'] ?? rawTmdb?['subject_type'];
      final mediaTypeStr = (initialMap?['media_type'] ?? rawTmdb?['media_type'] ?? '').toString().toLowerCase();

      bool isTvInitial = typeVal == 2 ||
          typeVal?.toString() == '2' ||
          typeVal?.toString().toLowerCase() == 'tv' ||
          mediaTypeStr == 'tv' ||
          initialMap?['first_air_date'] != null ||
          rawTmdb?['first_air_date'] != null ||
          (initialMap?['name'] != null && initialMap?['title'] == null) ||
          (rawTmdb?['name'] != null && rawTmdb?['title'] == null) ||
          widget.initialSeason != null;

      if (tmdbId > 0 && (initialMap == null || (initialMap['description'] ?? '').isEmpty)) {
        if (initialMap == null && !isTvInitial) {
          // If no hint is available, probe TV first then fallback to movie
          final tvProbe = await _tmdbApi.getTvDetails(tmdbId);
          if (tvProbe != null && tvProbe['name'] != null) {
            isTvInitial = true;
            initialMap = _tmdbApi.normalizeItem(tvProbe, mediaType: 'tv');
          } else {
            final movieProbe = await _tmdbApi.getMovieDetails(tmdbId);
            if (movieProbe != null) {
              isTvInitial = false;
              initialMap = _tmdbApi.normalizeItem(movieProbe, mediaType: 'movie');
            }
          }
        } else {
          final tmdbFull = isTvInitial
              ? await _tmdbApi.getTvDetails(tmdbId)
              : await _tmdbApi.getMovieDetails(tmdbId);
          if (tmdbFull != null) {
            initialMap = _tmdbApi.normalizeItem(tmdbFull, mediaType: isTvInitial ? 'tv' : 'movie');
          } else if (!isTvInitial) {
            // Safety fallback: if movie returned null, try TV
            final tvFallback = await _tmdbApi.getTvDetails(tmdbId);
            if (tvFallback != null) {
              isTvInitial = true;
              initialMap = _tmdbApi.normalizeItem(tvFallback, mediaType: 'tv');
            }
          }
        }
      }

      if (initialMap == null) {
        final parsed = int.tryParse(widget.subjectId.replaceFirst('tmdb_', ''));
        if (parsed != null && parsed > 20000000) {
          debugPrint("TMDB details empty for MovieBox subjectId ${widget.subjectId}, switching to MovieBox...");
          if (mounted) {
            setState(() {
              _activeProvider = 'moviebox';
              _selectedSubjectId = widget.subjectId.replaceFirst('tmdb_', '');
            });
            _loadDetails();
          }
          return;
        }

        if (mounted) {
          setState(() {
            _errorMessage = "Gagal memuat detail TMDB";
            _isLoadingDetails = false;
          });
        }
        return;
      }

      // Ensure item is normalized with proper subjectType if it arrived in raw format
      if (initialMap['subjectType'] == null || initialMap['description'] == null) {
        initialMap = _tmdbApi.normalizeItem(initialMap, mediaType: isTvInitial ? 'tv' : 'movie');
      }

      if (mounted) {
        setState(() {
          _details = initialMap;
          _isLoadingDetails = false;
        });
        _loadCastForDetails(
          tmdbId: tmdbId > 0 ? tmdbId : null,
          title: (initialMap['title'] ?? initialMap['name'] ?? '').toString(),
          isTv: isTvInitial,
        );
      }

      await _resolveStreamingSources();
    } catch (e) {
      print("TMDB Details Error: $e");
      final rawId = widget.subjectId.replaceFirst('tmdb_', '');
      final parsed = int.tryParse(rawId);
      // Auto-fallback: If TMDB request failed with 404 on a non-TMDB or large numeric ID, fallback to MovieBox
      if ((e.toString().contains('404') || e.toString().contains('TMDB API Error')) && (parsed != null && parsed > 20000000)) {
        debugPrint("TMDB returned 404 for MovieBox subjectId $rawId, auto-switching to MovieBox...");
        if (mounted) {
          setState(() {
            _activeProvider = 'moviebox';
            _selectedSubjectId = rawId;
          });
          _loadDetails();
        }
        return;
      }

      if (mounted) {
        setState(() {
          _errorMessage = "Gagal memuat detail TMDB: $e";
          _isLoadingDetails = false;
        });
      }
    }
  }

  Future<void> _resolveStreamingSources() async {
    if (!mounted) return;
    setState(() {
      _isResolvingSources = true;
      _noStreamingSourcesFound = false;
    });

    final title = (_details?['title'] ?? _details?['name'] ?? _details?['subjectTitle'] ?? '').toString().trim();
    if (title.isEmpty) {
      setState(() {
        _isResolvingSources = false;
        _noStreamingSourcesFound = true;
      });
      return;
    }

    final isTv = _isTvShow;

    try {
      String? imdbId = _details?['imdb_id']?.toString();
      if (imdbId == null || imdbId.isEmpty || !imdbId.startsWith('tt')) {
        final tmdbId = int.tryParse((_details?['id'] ?? _details?['tmdbId'] ?? widget.subjectId.replaceFirst('tmdb_', '')).toString());
        final year = int.tryParse((_details?['year'] ?? _details?['releaseDate'] ?? '').toString().split('-').first);
        imdbId = await _tmdbApi.getImdbId(
          tmdbId: tmdbId,
          title: title,
          year: year,
          isTv: isTv,
        );
      }

      final searchResults = await Future.wait([
        _api.search(query: title, subjectType: isTv ? 2 : 1, page: 1, perPage: 5).catchError((_) => <String, dynamic>{}),
        _fourkApi.search(title).catchError((_) => <Map<String, dynamic>>[]),
        _dramachiApi.search(title).catchError((_) => <Map<String, dynamic>>[]),
        (imdbId != null && imdbId.isNotEmpty)
            ? _allmovielandApi.checkAvailability(imdbId).catchError((_) => false)
            : Future.value(false),
        KissKhApiService.search(title).catchError((_) => <KissKhDramaResult>[]),
        DramacoolApiService.search(title).catchError((_) => <DramacoolDramaResult>[]),
        HdrezkaApiService.search(title).catchError((_) => <HdrezkaSearchResult>[]),
        _pusatfilmApi.search(title).catchError((_) => <Map<String, dynamic>>[]),
        _juraganfilmApi.search(title).catchError((_) => <Map<String, dynamic>>[]),
        _samehadakuApi.search(title).catchError((_) => <Map<String, dynamic>>[]),
        _otakudesuApi.search(title).catchError((_) => <Map<String, dynamic>>[]),
        _anichinApi.search(title).catchError((_) => <Map<String, dynamic>>[]),
        _dracinsiApi.search(title).catchError((_) => <Map<String, dynamic>>[]),
        _drakorkitaApi.search(title).catchError((_) => <Map<String, dynamic>>[]),
        _sorastreamApi.search(title).catchError((_) => <Map<String, dynamic>>[]),
        _idlixApi.search(title).catchError((_) => <Map<String, dynamic>>[]),
      ]);

      final mbRes = searchResults[0] as Map<String, dynamic>;
      final fkRes = searchResults[1] as List<Map<String, dynamic>>;
      final dmRes = searchResults[2] as List<Map<String, dynamic>>;
      final bool amlAvailable = searchResults[3] as bool;
      final kissRes = searchResults[4] as List<KissKhDramaResult>;
      final dcRes = searchResults[5] as List<DramacoolDramaResult>;
      final rezkaRes = searchResults[6] as List<HdrezkaSearchResult>;
      final pfRes = searchResults[7] as List<Map<String, dynamic>>;
      final jfRes = searchResults[8] as List<Map<String, dynamic>>;
      final sameRes = searchResults[9] as List<Map<String, dynamic>>;
      final otakuRes = searchResults[10] as List<Map<String, dynamic>>;
      final aniRes = searchResults[11] as List<Map<String, dynamic>>;
      final dracinRes = searchResults[12] as List<Map<String, dynamic>>;
      final dkRes = searchResults[13] as List<Map<String, dynamic>>;
      final soraRes = searchResults[14] as List<Map<String, dynamic>>;
      final idlixRes = searchResults[15] as List<Map<String, dynamic>>;

      final List<Map<String, dynamic>> foundSources = [];

      // 1. Check MovieBox (Primary Priority)
      final mbItems = (mbRes['items'] as List?) ??
          (mbRes['list'] as List?) ??
          ((mbRes['results'] as List?)?.firstOrNull?['subjects'] as List?) ??
          [];
      if (mbItems.isNotEmpty) {
        final bestMb = mbItems.first;
        final subId = (bestMb['subjectId'] ?? bestMb['id']).toString();
        foundSources.add({
          'provider': 'moviebox',
          'label': 'MovieBox (Multi-Audio)',
          'badge': 'Multi-Audio',
          'subjectId': subId,
          'item': bestMb,
        });
      }

      // 2. Check KissKH (Asian Drama & Multi-Sub)
      if (kissRes.isNotEmpty) {
        final bestKiss = kissRes.first;
        foundSources.add({
          'provider': 'kisskh',
          'label': 'KissKH (Asian Drama / Multi-Sub)',
          'badge': 'KissKH',
          'subjectId': bestKiss.id.toString(),
          'item': {
            'id': bestKiss.id,
            'title': bestKiss.title,
            'thumbnail': bestKiss.thumbnail,
            'totalEpisodes': bestKiss.totalEpisodes,
          },
        });
      }

      // 3. Check DramaCool (Asian Drama Backup)
      if (dcRes.isNotEmpty) {
        final bestDc = dcRes.first;
        foundSources.add({
          'provider': 'dramacool',
          'label': 'DramaCool (Asian Drama)',
          'badge': 'DramaCool',
          'subjectId': bestDc.url,
          'item': {
            'url': bestDc.url,
            'title': bestDc.title,
            'thumbnail': bestDc.thumbnail,
          },
        });
      }

      // 4. Check 4KHDHub (High-Resolution Alternate Option)
      if (fkRes.isNotEmpty) {
        final bestFk = fkRes.first;
        foundSources.add({
          'provider': '4khdhub',
          'label': '4KHDHub (4K / 1080p)',
          'badge': '4K UHD',
          'subjectId': bestFk['subjectId'],
          'item': bestFk,
        });
      }

      // 5. Check AllMovieLand (Direct HLS Fast Stream via IMDb)
      if (amlAvailable && imdbId != null && imdbId.isNotEmpty) {
        foundSources.add({
          'provider': 'allmovieland',
          'label': 'AllMovieLand (Direct HLS)',
          'badge': 'HLS Fast',
          'subjectId': imdbId,
          'item': {'imdb_id': imdbId, 'title': title},
        });
      }

      // 6. Check HDRezka (Multi-Quality CDN)
      if (rezkaRes.isNotEmpty) {
        final bestRezka = rezkaRes.first;
        foundSources.add({
          'provider': 'hdrezka',
          'label': 'HDRezka (Multi-Quality CDN)',
          'badge': 'HDRezka',
          'subjectId': bestRezka.url,
          'item': {
            'url': bestRezka.url,
            'id': bestRezka.id,
            'title': bestRezka.title,
            'isSeries': bestRezka.isSeries,
          },
        });
      }

      // 7. Check Dramachi (Native Asian Drama & Anime)
      if (dmRes.isNotEmpty) {
        final bestDm = dmRes.first;
        foundSources.add({
          'provider': 'dramachi',
          'label': 'Dramachi (Asian Drama & Anime)',
          'badge': 'Dramachi',
          'subjectId': bestDm['subjectId'],
          'item': bestDm,
        });
      }

      // 8. Check PusatFilm (Indonesian Subtitles)
      if (pfRes.isNotEmpty) {
        final bestPf = pfRes.first;
        final subId = (bestPf['subjectId'] ?? bestPf['id'] ?? '').toString();
        if (subId.isNotEmpty) {
          foundSources.add({
            'provider': 'pusatfilm',
            'label': 'PusatFilm (Indo Sub)',
            'badge': 'Indo Sub',
            'subjectId': subId,
            'item': bestPf,
          });
        }
      }

      // 9. Check JuraganFilm (Indonesian Subtitles)
      if (jfRes.isNotEmpty) {
        final bestJf = jfRes.first;
        final subId = (bestJf['subjectId'] ?? bestJf['id'] ?? '').toString();
        if (subId.isNotEmpty) {
          foundSources.add({
            'provider': 'juraganfilm',
            'label': 'JuraganFilm (Indo Sub)',
            'badge': 'JuraganFilm',
            'subjectId': subId,
            'item': bestJf,
          });
        }
      }

      // 10. Check Samehadaku (Anime Indo)
      if (sameRes.isNotEmpty) {
        final bestSame = sameRes.first;
        final subId = (bestSame['subjectId'] ?? bestSame['id'] ?? '').toString();
        if (subId.isNotEmpty) {
          foundSources.add({
            'provider': 'samehadaku',
            'label': 'Samehadaku (Anime Indo)',
            'badge': 'Samehadaku',
            'subjectId': subId,
            'item': bestSame,
          });
        }
      }

      // 11. Check Otakudesu (Anime Indo)
      if (otakuRes.isNotEmpty) {
        final bestOtaku = otakuRes.first;
        final subId = (bestOtaku['subjectId'] ?? bestOtaku['id'] ?? '').toString();
        if (subId.isNotEmpty) {
          foundSources.add({
            'provider': 'otakudesu',
            'label': 'Otakudesu (Anime Indo)',
            'badge': 'Otakudesu',
            'subjectId': subId,
            'item': bestOtaku,
          });
        }
      }

      // 12. Check Anichin (Donghua Indo)
      if (aniRes.isNotEmpty) {
        final bestAni = aniRes.first;
        final subId = (bestAni['subjectId'] ?? bestAni['id'] ?? '').toString();
        if (subId.isNotEmpty) {
          foundSources.add({
            'provider': 'anichin',
            'label': 'Anichin (Donghua Indo)',
            'badge': 'Anichin',
            'subjectId': subId,
            'item': bestAni,
          });
        }
      }

      // 13. Check DracinSI (Chinese Drama Indo)
      if (dracinRes.isNotEmpty) {
        final bestDracin = dracinRes.first;
        final subId = (bestDracin['subjectId'] ?? bestDracin['id'] ?? '').toString();
        if (subId.isNotEmpty) {
          foundSources.add({
            'provider': 'dracinsi',
            'label': 'DracinSI (Dracin Indo)',
            'badge': 'DracinSI',
            'subjectId': subId,
            'item': bestDracin,
          });
        }
      }

      // 14. Check DrakorKita (Korean Drama Indo)
      if (dkRes.isNotEmpty) {
        final bestDk = dkRes.first;
        final subId = (bestDk['subjectId'] ?? bestDk['id'] ?? '').toString();
        if (subId.isNotEmpty) {
          foundSources.add({
            'provider': 'drakorkita',
            'label': 'DrakorKita (Drakor Indo)',
            'badge': 'DrakorKita',
            'subjectId': subId,
            'item': bestDk,
          });
        }
      }

      // 15. Check SoraStream (Multi-Server Aggregator)
      if (soraRes.isNotEmpty) {
        final bestSora = soraRes.first;
        final subId = (bestSora['subjectId'] ?? bestSora['id'] ?? '').toString();
        if (subId.isNotEmpty) {
          foundSources.add({
            'provider': 'sorastream',
            'label': 'SoraStream (Multi-Server)',
            'badge': 'SoraStream',
            'subjectId': subId,
            'item': bestSora,
          });
        }
      }

      // 16. Check Idlix (Indo Sub)
      if (idlixRes.isNotEmpty) {
        final bestIdlix = idlixRes.first;
        final subId = (bestIdlix['subjectId'] ?? bestIdlix['id'] ?? '').toString();
        if (subId.isNotEmpty) {
          foundSources.add({
            'provider': 'idlix',
            'label': 'Idlix (Indo Sub)',
            'badge': 'Idlix',
            'subjectId': subId,
            'item': bestIdlix,
          });
        }
      }

      if (!mounted) return;

      if (foundSources.isEmpty) {
        setState(() {
          _isResolvingSources = false;
          _noStreamingSourcesFound = true;
        });
        return;
      }

      setState(() {
        _resolvedSources = foundSources;
        _isResolvingSources = false;
        _noStreamingSourcesFound = false;
      });

      // Prioritize MovieBox if available, otherwise KissKH, AllMovieLand, Dramachi or 4KHDHub
      final defaultSource = foundSources.firstWhere(
        (s) => s['provider'] == 'moviebox',
        orElse: () => foundSources.first,
      );
      await _activateResolvedSource(defaultSource);
    } catch (e) {
      print("Resolve sources error: $e");
      if (mounted) {
        setState(() {
          _isResolvingSources = false;
          _noStreamingSourcesFound = true;
        });
      }
    }
  }

  Future<void> _activateResolvedSource(Map<String, dynamic> source) async {
    final prov = source['provider'] as String;
    final sId = source['subjectId'] as String;
    final item = source['item'] as Map<String, dynamic>?;

    setState(() {
      _activeProvider = prov;
      _selectedSubjectId = sId;
      _streams = [];
    });

    if (prov == '4khdhub') {
      await _load4kHubProvider(sId);
    } else if (prov == 'pusatfilm') {
      await _loadPusatfilmProvider(sId, item);
    } else if (prov == 'juraganfilm') {
      await _loadCustomProvider(
        provider: 'juraganfilm',
        label: 'Indo Sub (JuraganFilm)',
        sId: sId,
        item: item,
      );
    } else if (prov == 'samehadaku') {
      await _loadCustomProvider(
        provider: 'samehadaku',
        label: 'Anime Indo (Samehadaku)',
        sId: sId,
        item: item,
      );
    } else if (prov == 'otakudesu') {
      await _loadCustomProvider(
        provider: 'otakudesu',
        label: 'Anime Indo (Otakudesu)',
        sId: sId,
        item: item,
      );
    } else if (prov == 'anichin') {
      await _loadCustomProvider(
        provider: 'anichin',
        label: 'Donghua Indo (Anichin)',
        sId: sId,
        item: item,
      );
    } else if (prov == 'dracinsi') {
      await _loadCustomProvider(
        provider: 'dracinsi',
        label: 'Dracin Indo (DracinSI)',
        sId: sId,
        item: item,
      );
    } else if (prov == 'drakorkita') {
      await _loadCustomProvider(
        provider: 'drakorkita',
        label: 'Drakor Indo (DrakorKita)',
        sId: sId,
        item: item,
      );
    } else if (prov == 'sorastream') {
      await _loadCustomProvider(
        provider: 'sorastream',
        label: 'SoraStream (Multi-Server)',
        sId: sId,
        item: item,
      );
    } else if (prov == 'idlix') {
      await _loadCustomProvider(
        provider: 'idlix',
        label: 'Idlix (Indo Sub)',
        sId: sId,
        item: item,
      );
    } else if (prov == 'dramachi') {
      await _loadDramachiProvider(sId);
    } else if (prov == 'allmovieland') {
      await _loadAllmovielandProvider(sId);
    } else if (prov == 'kisskh') {
      await _loadKissKhProvider(sId, item);
    } else if (prov == 'dramacool') {
      await _loadDramacoolProvider(sId, item);
    } else if (prov == 'hdrezka') {
      await _loadHdrezkaProvider(sId, item);
    } else {
      await _loadMovieBoxProvider(sId);
    }
  }

  Future<void> _loadCustomProvider({
    required String provider,
    required String label,
    required String sId,
    Map<String, dynamic>? item,
  }) async {
    try {
      Map<String, dynamic>? details;
      try {
        details = await _mediaProvider.getDetails(subjectId: sId);
      } catch (e) {
        debugPrint("Error fetching $provider details: $e");
      }

      final isTv = details?['isTv'] == true ||
          details?['subjectType'] == 2 ||
          sId.contains('_tv_') ||
          _isTvShow;
      List<Map<String, dynamic>> seasonsList = [];
      int initialEpisodesCount = 0;
      int targetSeason = widget.initialSeason ?? 1;
      int targetEpisode = widget.initialEpisode ?? 1;

      if (widget.initialSeason == null || widget.initialEpisode == null) {
        final recentPlay = await PlaybackProgressService.getRecentPlay(widget.subjectId);
        if (recentPlay != null) {
          final recSeason = recentPlay['season'] as int? ?? 1;
          final recEpisode = recentPlay['episode'] as int? ?? 1;
          if (recSeason > 0) targetSeason = recSeason;
          if (recEpisode > 0) targetEpisode = recEpisode;
        }
      }

      if (isTv) {
        List<dynamic> rawSeasons = details?['seasons'] as List? ?? [];
        if (rawSeasons.isEmpty) {
          try {
            final sInfo = await _mediaProvider.getSeasonInfo(subjectId: sId);
            rawSeasons = sInfo['seasons'] as List? ?? [];
          } catch (e) {
            debugPrint("Failed to fetch season info for $provider: $e");
          }
        }
        seasonsList = rawSeasons
            .map((s) => s is Map ? Map<String, dynamic>.from(s) : <String, dynamic>{})
            .where((m) => m.isNotEmpty)
            .toList();

        if (seasonsList.isNotEmpty) {
          dynamic matchingSeason;
          for (final s in seasonsList) {
            if ((s['se'] ?? 1) == targetSeason) {
              matchingSeason = s;
              break;
            }
          }
          matchingSeason ??= seasonsList.first;
          _selectedSeasonNumber = (matchingSeason['se'] ?? 1) as int;
          initialEpisodesCount = (matchingSeason['maxEp'] ?? 1) as int;
          _selectedEpisodeNumber = targetEpisode.clamp(1, initialEpisodesCount > 0 ? initialEpisodesCount : 1);
        }
      }

      if (mounted) {
        setState(() {
          if (details != null && (_details == null || _details!.isEmpty)) {
            _details = details;
          }
          _seasons = seasonsList;
          _dubs = [];
          _selectedAudioName = label;
          _selectedSubjectId = sId;
          _episodesCount = initialEpisodesCount;
        });
        _loadStreams();
      }
    } catch (e) {
      debugPrint("Failed loading $provider provider details: $e");
    }
  }

  Future<void> _loadPusatfilmProvider(String sId, [Map<String, dynamic>? item]) async {
    try {
      Map<String, dynamic>? pfDetails;
      try {
        pfDetails = await _pusatfilmApi.getDetails(subjectId: sId);
      } catch (e) {
        debugPrint("Error fetching Pusatfilm details: $e");
      }

      final isTv = pfDetails?['isTv'] == true || sId.startsWith('pusatfilm_tv_') || _isTvShow;
      List<Map<String, dynamic>> seasonsList = [];
      int initialEpisodesCount = 0;
      int targetSeason = widget.initialSeason ?? 1;
      int targetEpisode = widget.initialEpisode ?? 1;

      if (widget.initialSeason == null || widget.initialEpisode == null) {
        final recentPlay = await PlaybackProgressService.getRecentPlay(widget.subjectId);
        if (recentPlay != null) {
          final recSeason = recentPlay['season'] as int? ?? 1;
          final recEpisode = recentPlay['episode'] as int? ?? 1;
          if (recSeason > 0) targetSeason = recSeason;
          if (recEpisode > 0) targetEpisode = recEpisode;
        }
      }

      if (isTv) {
        final rawSeasons = pfDetails?['seasons'] as List? ?? await _pusatfilmApi.getSeasons(sId);
        seasonsList = rawSeasons
            .map((s) => s is Map ? Map<String, dynamic>.from(s) : <String, dynamic>{})
            .where((m) => m.isNotEmpty)
            .toList();

        if (seasonsList.isNotEmpty) {
          dynamic matchingSeason;
          for (final s in seasonsList) {
            if ((s['se'] ?? 1) == targetSeason) {
              matchingSeason = s;
              break;
            }
          }
          matchingSeason ??= seasonsList.first;
          _selectedSeasonNumber = (matchingSeason['se'] ?? 1) as int;
          initialEpisodesCount = (matchingSeason['maxEp'] ?? 1) as int;
          _selectedEpisodeNumber = targetEpisode.clamp(1, initialEpisodesCount > 0 ? initialEpisodesCount : 1);
        }
      }

      if (mounted) {
        setState(() {
          if (pfDetails != null && (_details == null || _details!.isEmpty)) {
            _details = pfDetails;
          }
          _seasons = seasonsList;
          _dubs = [];
          _selectedAudioName = "Indo Sub (PusatFilm)";
          _selectedSubjectId = sId;
          _episodesCount = initialEpisodesCount;
        });
        _loadStreams();
      }
    } catch (e) {
      debugPrint("Failed loading PusatFilm provider details: $e");
    }
  }

  Future<void> _loadAllmovielandProvider(String imdbId) async {
    try {
      final isTv = _isTvShow;
      List<Map<String, dynamic>> seasonsList = [];
      int initialEpisodesCount = 0;
      int targetSeason = widget.initialSeason ?? 1;
      int targetEpisode = widget.initialEpisode ?? 1;

      if (widget.initialSeason == null || widget.initialEpisode == null) {
        final recentPlay = await PlaybackProgressService.getRecentPlay(widget.subjectId);
        if (recentPlay != null) {
          final recSeason = recentPlay['season'] as int? ?? 1;
          final recEpisode = recentPlay['episode'] as int? ?? 1;
          if (recSeason > 0) targetSeason = recSeason;
          if (recEpisode > 0) targetEpisode = recEpisode;
        }
      }

      if (isTv) {
        seasonsList = await _allmovielandApi.getSeasons(imdbId);
        if (seasonsList.isNotEmpty) {
          dynamic matchingSeason;
          for (final s in seasonsList) {
            if ((s['se'] ?? 1) == targetSeason) {
              matchingSeason = s;
              break;
            }
          }
          matchingSeason ??= seasonsList.first;
          _selectedSeasonNumber = (matchingSeason['se'] ?? 1) as int;
          initialEpisodesCount = (matchingSeason['maxEp'] ?? 1) as int;
          _selectedEpisodeNumber = targetEpisode.clamp(1, initialEpisodesCount > 0 ? initialEpisodesCount : 1);
        }
      }

      if (mounted) {
        setState(() {
          _seasons = seasonsList;
          _dubs = [];
          _selectedAudioName = "Original Audio";
          _selectedSubjectId = imdbId;
          _episodesCount = initialEpisodesCount;
        });
        _loadStreams();
      }
    } catch (e) {
      debugPrint("Failed loading AllMovieLand provider details: $e");
    }
  }

  Future<void> _loadKissKhProvider(String sId, [Map<String, dynamic>? item]) async {
    try {
      int dramaId = int.tryParse(item?['dramaId']?.toString() ?? sId) ?? 0;
      if (dramaId == 0) {
        final title = (_details?['title'] ?? _details?['subjectTitle'] ?? widget.subjectId).toString();
        final searchRes = await KissKhApiService.search(title);
        if (searchRes.isNotEmpty) {
          dramaId = searchRes.first.id;
        }
      }

      if (dramaId == 0) return;

      final episodes = await KissKhApiService.getEpisodes(dramaId);
      final epCount = episodes.isNotEmpty ? episodes.length : 1;

      int targetEpisode = widget.initialEpisode ?? 1;
      if (widget.initialEpisode == null) {
        final recentPlay = await PlaybackProgressService.getRecentPlay(widget.subjectId);
        if (recentPlay != null) {
          final recEpisode = recentPlay['episode'] as int? ?? 1;
          if (recEpisode > 0) targetEpisode = recEpisode;
        }
      }

      final episodesList = episodes.map((e) => {
        'ep': e.number,
        'id': e.id,
        'sub': e.sub,
      }).toList();

      final seasonsList = [
        {
          'se': 1,
          'season_number': 1,
          'name': 'Season 1',
          'maxEp': epCount,
          'episodes': episodesList,
        }
      ];

      _selectedSeasonNumber = 1;
      _selectedEpisodeNumber = targetEpisode.clamp(1, epCount > 0 ? epCount : 1);

      if (mounted) {
        setState(() {
          _seasons = seasonsList;
          _dubs = [];
          _selectedAudioName = "Original (Sub)";
          _selectedSubjectId = dramaId.toString();
          _episodesCount = epCount;
        });
        _loadStreams();
      }
    } catch (e) {
      debugPrint("Failed loading KissKH provider details: $e");
    }
  }

  Future<void> _loadDramacoolProvider(String sId, [Map<String, dynamic>? item]) async {
    try {
      String dramaUrl = item?['dramaUrl']?.toString() ?? sId;
      if (!dramaUrl.startsWith('http')) {
        final title = (_details?['title'] ?? _details?['subjectTitle'] ?? widget.subjectId).toString();
        final searchRes = await DramacoolApiService.search(title);
        if (searchRes.isNotEmpty) {
          dramaUrl = searchRes.first.url;
        }
      }

      if (dramaUrl.isEmpty) return;

      final episodes = await DramacoolApiService.getEpisodes(dramaUrl);
      final epCount = episodes.isNotEmpty ? episodes.length : 1;

      int targetEpisode = widget.initialEpisode ?? 1;
      if (widget.initialEpisode == null) {
        final recentPlay = await PlaybackProgressService.getRecentPlay(widget.subjectId);
        if (recentPlay != null) {
          final recEpisode = recentPlay['episode'] as int? ?? 1;
          if (recEpisode > 0) targetEpisode = recEpisode;
        }
      }

      final episodesList = episodes.map((e) => {
        'ep': e.episodeNumber,
        'url': e.url,
      }).toList();

      final seasonsList = [
        {
          'se': 1,
          'season_number': 1,
          'name': 'Season 1',
          'maxEp': epCount,
          'episodes': episodesList,
        }
      ];

      _selectedSeasonNumber = 1;
      _selectedEpisodeNumber = targetEpisode.clamp(1, epCount > 0 ? epCount : 1);

      if (mounted) {
        setState(() {
          _seasons = seasonsList;
          _dubs = [];
          _selectedAudioName = "Original (Sub)";
          _selectedSubjectId = dramaUrl;
          _episodesCount = epCount;
        });
        _loadStreams();
      }
    } catch (e) {
      debugPrint("Failed loading DramaCool provider details: $e");
    }
  }

  Future<void> _loadHdrezkaProvider(String sId, [Map<String, dynamic>? item]) async {
    try {
      String rezkaId = item?['subjectId']?.toString() ?? sId;
      if (rezkaId.isEmpty) {
        final title = (_details?['title'] ?? _details?['subjectTitle'] ?? widget.subjectId).toString();
        final searchRes = await HdrezkaApiService.search(title);
        if (searchRes.isNotEmpty) {
          rezkaId = searchRes.first.id;
        }
      }

      int targetSeason = widget.initialSeason ?? 1;
      int targetEpisode = widget.initialEpisode ?? 1;
      if (widget.initialSeason == null || widget.initialEpisode == null) {
        final recentPlay = await PlaybackProgressService.getRecentPlay(widget.subjectId);
        if (recentPlay != null) {
          final recSeason = recentPlay['season'] as int? ?? 1;
          final recEpisode = recentPlay['episode'] as int? ?? 1;
          if (recSeason > 0) targetSeason = recSeason;
          if (recEpisode > 0) targetEpisode = recEpisode;
        }
      }

      final isTv = _isTvShow;
      _selectedSeasonNumber = isTv ? targetSeason : 0;
      _selectedEpisodeNumber = isTv ? targetEpisode : 0;

      if (mounted) {
        setState(() {
          _dubs = [];
          _selectedAudioName = "Original Audio";
          _selectedSubjectId = rezkaId;
        });
        _loadStreams();
      }
    } catch (e) {
      debugPrint("Failed loading HDRezka provider details: $e");
    }
  }

  Future<void> _loadDramachiProvider(String sId) async {
    try {
      final detailsRes = await _dramachiApi.getDetails(subjectId: sId);
      final isTv = _isTvShow;
      final rawSeasons = detailsRes['seasons'] as List? ?? [];
      final List<Map<String, dynamic>> seasonsList = rawSeasons
          .map((s) => s is Map ? Map<String, dynamic>.from(s) : <String, dynamic>{})
          .where((m) => m.isNotEmpty)
          .toList();
      final rawDubs = detailsRes['dubs'] as List? ?? [];
      final List<Map<String, dynamic>> dubsList = rawDubs
          .map((d) => d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{})
          .where((m) => m.isNotEmpty)
          .toList();

      int initialEpisodesCount = 0;
      int targetSeason = widget.initialSeason ?? 1;
      int targetEpisode = widget.initialEpisode ?? 1;

      if (widget.initialSeason == null || widget.initialEpisode == null) {
        final recentPlay = await PlaybackProgressService.getRecentPlay(widget.subjectId);
        if (recentPlay != null) {
          final recSeason = recentPlay['season'] as int? ?? 1;
          final recEpisode = recentPlay['episode'] as int? ?? 1;
          if (recSeason > 0) targetSeason = recSeason;
          if (recEpisode > 0) targetEpisode = recEpisode;
        }
      }

      if (isTv && seasonsList.isNotEmpty) {
        dynamic matchingSeason;
        for (final s in seasonsList) {
          if ((s['se'] ?? 1) == targetSeason) {
            matchingSeason = s;
            break;
          }
        }
        matchingSeason ??= seasonsList.first;
        _selectedSeasonNumber = matchingSeason['se'] ?? 1;
        initialEpisodesCount = (matchingSeason['maxEp'] ?? 1) as int;
        _selectedEpisodeNumber = targetEpisode.clamp(1, initialEpisodesCount > 0 ? initialEpisodesCount : 1);
      }

      final defaultDub = dubsList.isNotEmpty ? dubsList.first : null;

      if (mounted) {
        setState(() {
          _seasons = seasonsList;
          _dubs = dubsList;
          _selectedAudioName = defaultDub != null ? (defaultDub['label'] ?? defaultDub['lanName'] ?? "Original Audio") : "Original Audio";
          _selectedSubjectId = defaultDub != null ? (defaultDub['subjectId'] ?? sId) : sId;
          _episodesCount = initialEpisodesCount;
        });
        _loadStreams();
      }
    } catch (e) {
      print("Failed loading Dramachi provider details: $e");
    }
  }

  Future<void> _load4kHubProvider(String sId) async {
    try {
      final detailsRes = await _fourkApi.getDetails(sId);
      final isTvShow = detailsRes['subjectType'] == 2;
      List<dynamic> seasonsList = detailsRes['seasons'] ?? [];
      int initialEpisodesCount = 0;
      int targetSeason = widget.initialSeason ?? 1;
      int targetEpisode = widget.initialEpisode ?? 1;

      if (widget.initialSeason == null || widget.initialEpisode == null) {
        final recentPlay = await PlaybackProgressService.getRecentPlay(widget.subjectId);
        if (recentPlay != null) {
          final recSeason = recentPlay['season'] as int? ?? 1;
          final recEpisode = recentPlay['episode'] as int? ?? 1;
          if (recSeason > 0) targetSeason = recSeason;
          if (recEpisode > 0) targetEpisode = recEpisode;
        }
      }

      if (isTvShow && seasonsList.isNotEmpty) {
        dynamic matchingSeason;
        for (final s in seasonsList) {
          if (s is Map && (s['se'] ?? 1) == targetSeason) {
            matchingSeason = s;
            break;
          }
        }
        matchingSeason ??= seasonsList.first;
        _selectedSeasonNumber = (matchingSeason is Map ? matchingSeason['se'] : null) ?? 1;
        initialEpisodesCount = (matchingSeason is Map ? (matchingSeason['maxEp'] ?? 1) : 1) as int;
        _selectedEpisodeNumber = targetEpisode.clamp(1, initialEpisodesCount > 0 ? initialEpisodesCount : 1);
      }

      if (mounted) {
        setState(() {
          _details = {
            ...?_details,
            'rawHtml': detailsRes['rawHtml'],
            'audios': detailsRes['audios'],
          };
          _dubs = [];
          _selectedAudioName = detailsRes['audios'] ?? "Original Audio";
          _seasons = seasonsList;
          _episodesCount = initialEpisodesCount;
        });
        _checkProgress();
      }

      _loadStreams();
    } catch (e) {
      print("Failed loading 4kHub resolved provider: $e");
    }
  }

  Future<void> _loadMovieBoxProvider(String sId) async {
    try {
      final detailsRes = await _api.getDetails(subjectId: sId);
      final type = detailsRes['subjectType'] ?? detailsRes['subject_type'];
      final isTvShow = type == 2 || type?.toString() == '2' || type?.toString().toLowerCase() == 'tv';

      List<dynamic> rawDubs = detailsRes['dubs'] ?? 
          (detailsRes['subject'] is Map ? detailsRes['subject']['dubs'] : null) ?? [];

      List<dynamic> dubsList = [];
      for (final d in rawDubs) {
        if (d is Map) {
          dubsList.add(Map<String, dynamic>.from(d));
        }
      }

      String selectedAudioName = "Original Audio";
      String selectedSubId = sId;

      if (dubsList.isEmpty) {
        dubsList = [
          {"lanName": "Original Audio", "subjectId": sId, "original": true}
        ];
      } else {
        bool hasOriginal = dubsList.any((d) => 
            d['original'] == true || 
            (d['lanName'] ?? '').toString().toLowerCase().contains('original'));
            
        if (!hasOriginal) {
          dubsList = [
            {"lanName": "Original Audio", "subjectId": sId, "original": true},
            ...dubsList
          ];
        }
        final defaultDub = dubsList.firstWhere(
          (d) => d['original'] == true || (d['lanName'] ?? '').toString().toLowerCase().contains('original'),
          orElse: () => dubsList.first,
        );
        selectedAudioName = (defaultDub['lanName'] ?? defaultDub['language'] ?? 'Original Audio').toString();
        selectedSubId = (defaultDub['subjectId'] ?? sId).toString();
      }

      List<dynamic> seasonsList = [];
      int initialEpisodesCount = 0;
      int targetSeason = widget.initialSeason ?? 1;
      int targetEpisode = widget.initialEpisode ?? 1;

      if (isTvShow) {
        try {
          final seasonInfoRes = await _api.getSeasonInfo(subjectId: sId);
          seasonsList = seasonInfoRes['seasons'] ?? [];
          
          if (widget.initialSeason == null || widget.initialEpisode == null) {
            final recentPlay = await PlaybackProgressService.getRecentPlay(widget.subjectId);
            if (recentPlay != null) {
              final recSeason = recentPlay['season'] as int? ?? 1;
              final recEpisode = recentPlay['episode'] as int? ?? 1;
              if (recSeason > 0) targetSeason = recSeason;
              if (recEpisode > 0) targetEpisode = recEpisode;
            }
          }

          if (seasonsList.isNotEmpty) {
            dynamic matchingSeason;
            for (final s in seasonsList) {
              if (s is Map && (s['se'] ?? 1) == targetSeason) {
                matchingSeason = s;
                break;
              }
            }
            matchingSeason ??= seasonsList.first;
            _selectedSeasonNumber = (matchingSeason is Map ? int.tryParse(matchingSeason['se']?.toString() ?? '') : null) ?? 1;
            initialEpisodesCount = (matchingSeason is Map ? int.tryParse(matchingSeason['maxEp']?.toString() ?? '') : null) ?? 1;
            _selectedEpisodeNumber = targetEpisode.clamp(1, initialEpisodesCount > 0 ? initialEpisodesCount : 1);
          }
        } catch (_) {}
      }

      if (mounted) {
        setState(() {
          _details = {
            ...?_details,
            'dubs': dubsList,
          };
          _dubs = dubsList;
          _selectedAudioName = selectedAudioName;
          _selectedSubjectId = selectedSubId;
          _seasons = seasonsList;
          _episodesCount = initialEpisodesCount;
        });
        _checkProgress();
      }

      if (_isTvShow) {
        final seriesTitle = (_details?['title'] ?? _details?['name'] ?? _details?['subjectTitle'] ?? '').toString();
        _fetchTvMazeEpisodes(seriesTitle);
      }

      _loadStreams();
    } catch (e) {
      print("Failed loading MovieBox resolved provider: $e");
    }
  }

  void _showUnavailableDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.movie_filter_rounded, color: Colors.amberAccent, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                AppLanguageService.tr(en: "Streaming Unavailable", id: "Belum Tersedia di Streaming"),
                style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ),
          ],
        ),
        content: Text(
          AppLanguageService.tr(
            en: "This title is currently exclusive to cinema theaters and has not been uploaded to streaming servers yet. Please check back soon!",
            id: "Film ini masih tayang eksklusif di bioskop dan belum tersedia di server streaming (MovieBox / 4KHDHub). Silakan periksa kembali setelah rilis digital tersedia!",
          ),
          style: GoogleFonts.outfit(color: Colors.grey.shade300, fontSize: 14, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(AppLanguageService.tr(en: "Understood", id: "Mengerti"), style: GoogleFonts.outfit(color: Colors.redAccent)),
          ),
        ],
      ),
    );
  }

  void _fetchTvMazeEpisodes(String title) async {
    if (title.trim().isEmpty) return;
    try {
      final epMap = await TvMazeService.instance.getEpisodesMap(title);
      if (mounted && epMap.isNotEmpty) {
        setState(() {
          _tvMazeEpisodes = epMap;
        });
      }
    } catch (_) {}
  }

  void _loadCastForDetails({
    int? tmdbId,
    String? title,
    int? year,
    required bool isTv,
  }) async {
    // 1. Check if rawTmdb credits cast already exists in _details
    final rawTmdb = _details?['rawTmdb'] is Map ? (_details!['rawTmdb'] as Map) : null;
    final rawCast = (rawTmdb?['credits'] is Map ? rawTmdb!['credits']['cast'] : null) ??
        (_details?['credits'] is Map ? _details!['credits']['cast'] : null);

    if (rawCast is List && rawCast.isNotEmpty) {
      final parsed = <Map<String, dynamic>>[];
      for (final item in rawCast) {
        if (item is Map) {
          final profilePath = item['profile_path'];
          String profileUrl = "";
          if (profilePath != null && profilePath.toString().isNotEmpty) {
            final p = profilePath.toString();
            profileUrl = p.startsWith('http') ? p : "${TmdbService.imageBaseW500}$p";
          }
          parsed.add({
            'id': item['id'],
            'name': item['name'] ?? item['original_name'] ?? 'Unknown',
            'character': item['character'] ?? '',
            'profileUrl': profileUrl,
            'order': item['order'] ?? 999,
          });
        }
      }
      if (parsed.isNotEmpty) {
        parsed.sort((a, b) => (a['order'] as int).compareTo(b['order'] as int));
        if (mounted) {
          setState(() {
            _castList = parsed;
            _isLoadingCast = false;
          });
        }
        return;
      }
    }

    if (!mounted) return;
    setState(() {
      _isLoadingCast = true;
    });

    try {
      final cast = await _tmdbApi.getCredits(
        tmdbId: tmdbId,
        title: title,
        year: year,
        isTv: isTv,
      );
      if (mounted) {
        setState(() {
          _castList = cast;
          _isLoadingCast = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingCast = false;
        });
      }
    }
  }

  void _showCastDetailDialog(Map<String, dynamic> cast) {
    final name = (cast['name'] ?? 'Unknown').toString();
    final character = (cast['character'] ?? '').toString();
    final profileUrl = (cast['profileUrl'] ?? '').toString();

    showDialog(
      context: context,
      builder: (ctx) {
        final size = MediaQuery.of(ctx).size;
        final isTv = size.width > 800;

        return AlertDialog(
          backgroundColor: const Color(0xFF181818),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          contentPadding: EdgeInsets.all(isTv ? 28 : 20),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  width: isTv ? 140 : 110,
                  height: isTv ? 180 : 145,
                  color: const Color(0xFF262626),
                  child: profileUrl.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: profileUrl,
                          fit: BoxFit.cover,
                          placeholder: (_, _) => const Center(
                            child: Icon(Icons.person, color: Colors.white24, size: 50),
                          ),
                          errorWidget: (_, _, _) => const Center(
                            child: Icon(Icons.person, color: Colors.white24, size: 50),
                          ),
                        )
                      : const Center(
                          child: Icon(Icons.person, color: Colors.white24, size: 50),
                        ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                name,
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(
                  color: Colors.white,
                  fontSize: isTv ? 20 : 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (character.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  AppLanguageService.tr(
                    en: "as $character",
                    id: "sebagai $character",
                  ),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(
                    color: Colors.amberAccent,
                    fontSize: isTv ? 15 : 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
              const SizedBox(height: 24),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (cast['id'] != null)
                    TvFocusableCard(
                      onTap: () {
                        Navigator.pop(ctx);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => CastScreen(
                              personId: cast['id'] is int ? cast['id'] : int.tryParse(cast['id'].toString()) ?? 0,
                              personName: name,
                              profileUrl: profileUrl,
                            ),
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFE50914), Color(0xFFB81D24)],
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.movie_filter_rounded, color: Colors.white, size: 18),
                            const SizedBox(width: 8),
                            Text(
                              AppLanguageService.tr(
                                en: "View Filmography",
                                id: "Lihat Semua Film & Series",
                              ),
                              style: GoogleFonts.outfit(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: isTv ? 14 : 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  TvFocusableCard(
                    onTap: () {
                      Navigator.pop(ctx);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => SearchScreen(initialQuery: name),
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF262626),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.search_rounded, color: Colors.white70, size: 18),
                          const SizedBox(width: 8),
                          Text(
                            AppLanguageService.tr(
                              en: "Search",
                              id: "Cari",
                            ),
                            style: GoogleFonts.outfit(
                              color: Colors.white70,
                              fontWeight: FontWeight.bold,
                              fontSize: isTv ? 14 : 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  TvFocusableCard(
                    onTap: () => Navigator.pop(ctx),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E1E1E),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        AppLanguageService.tr(en: "Close", id: "Tutup"),
                        style: GoogleFonts.outfit(
                          color: Colors.grey.shade400,
                          fontWeight: FontWeight.w600,
                          fontSize: isTv ? 14 : 12,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCastSection({required bool isTv}) {
    if (_castList.isEmpty && !_isLoadingCast) {
      return const SizedBox.shrink();
    }

    final horizontalPadding = isTv ? 32.0 : 20.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          child: Row(
            children: [
              Container(
                width: 4,
                height: isTv ? 22 : 18,
                decoration: BoxDecoration(
                  color: Colors.amberAccent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                AppLanguageService.tr(en: "Top Cast", id: "Pemeran Utama"),
                style: GoogleFonts.outfit(
                  fontSize: isTv ? 22 : 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              if (_isLoadingCast) ...[
                const SizedBox(width: 12),
                const SpinKitRing(color: Colors.amberAccent, size: 14),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (_castList.isEmpty && _isLoadingCast)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: horizontalPadding, vertical: 16),
            child: Row(
              children: [
                const SpinKitThreeBounce(color: Colors.amberAccent, size: 18),
                const SizedBox(width: 12),
                Text(
                  AppLanguageService.tr(
                    en: "Loading cast information...",
                    id: "Memuat informasi pemeran...",
                  ),
                  style: GoogleFonts.outfit(color: Colors.grey.shade400, fontSize: 13),
                ),
              ],
            ),
          )
        else
          SizedBox(
            height: isTv ? 210 : 180,
            child: ListView.separated(
              padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
              scrollDirection: Axis.horizontal,
              itemCount: _castList.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final cast = _castList[index];
                final name = (cast['name'] ?? 'Unknown').toString();
                final character = (cast['character'] ?? '').toString();
                final profileUrl = (cast['profileUrl'] ?? '').toString();

                final cardWidth = isTv ? 115.0 : 95.0;
                final imageSize = isTv ? 85.0 : 70.0;

                return TvFocusableCard(
                  onTap: () {
                    final pId = cast['id'] is int ? cast['id'] as int : int.tryParse(cast['id']?.toString() ?? '');
                    if (pId != null && pId > 0) {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => CastScreen(
                            personId: pId,
                            personName: name,
                            profileUrl: profileUrl,
                          ),
                        ),
                      );
                    } else {
                      _showCastDetailDialog(cast);
                    }
                  },
                  borderRadius: BorderRadius.circular(12),
                  scaleFactor: 1.06,
                  child: Container(
                    width: cardWidth,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF161616),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Profile Photo
                        ClipOval(
                          child: Container(
                            width: imageSize,
                            height: imageSize,
                            color: const Color(0xFF242424),
                            child: profileUrl.isNotEmpty
                                ? CachedNetworkImage(
                                    imageUrl: profileUrl,
                                    fit: BoxFit.cover,
                                    placeholder: (_, _) => const Center(
                                      child: Icon(Icons.person, color: Colors.white24, size: 32),
                                    ),
                                    errorWidget: (_, _, _) => const Center(
                                      child: Icon(Icons.person, color: Colors.white24, size: 32),
                                    ),
                                  )
                                : const Center(
                                    child: Icon(Icons.person, color: Colors.white24, size: 32),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        // Actor Name
                        Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.outfit(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: isTv ? 12 : 11,
                            height: 1.2,
                          ),
                        ),
                        if (character.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          // Character Role
                          Text(
                            character,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: GoogleFonts.outfit(
                              color: Colors.grey.shade400,
                              fontSize: isTv ? 11 : 10,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  void _loadStreams() async {
    setState(() {
      _streams = [];
    });

    if (_isAllMovieland) {
      try {
        final streams = await _allmovielandApi.getStreams(
          imdbId: _selectedSubjectId,
          season: _isTvShow ? _selectedSeasonNumber : 0,
          episode: _isTvShow ? _selectedEpisodeNumber : 0,
        );

        final List<Map<String, dynamic>> dubsList = [];
        for (final s in streams) {
          final audio = s['audioName']?.toString() ?? 'Original Audio';
          if (!dubsList.any((d) => (d['label'] ?? d['lanName']) == audio)) {
            dubsList.add({
              'label': audio,
              'lanName': audio,
              'subjectId': _selectedSubjectId,
            });
          }
        }

        if (mounted) {
          setState(() {
            _streams = streams;
            _dubs = dubsList;
            if (streams.isNotEmpty &&
                (_selectedAudioName == "Original Audio" ||
                    !dubsList.any((d) => (d['label'] ?? d['lanName']) == _selectedAudioName))) {
              _selectedAudioName = streams.first['audioName']?.toString() ?? 'Original Audio';
            }
          });
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Gagal memuat rilis AllMovieLand: $e")),
          );
        }
      }
      return;
    }

    if (_isKissKh) {
      try {
        final dramaId = int.tryParse(_selectedSubjectId);
        final epNum = _isTvShow ? _selectedEpisodeNumber : 1;
        final title = (_details?['title'] ?? _details?['subjectTitle'] ?? '').toString();
        final streamResult = await KissKhApiService.resolveStream(
          title: title,
          dramaId: dramaId,
          episodeNumber: epNum,
        );

        if (streamResult != null) {
          final captionsList = streamResult.subtitles.map((sub) => {
            'label': sub.label,
            'language': sub.language ?? sub.label,
            'url': sub.url,
          }).toList();

          final streamMap = {
            'resourceId': 'kisskh_${dramaId}_$epNum',
            'resourceLink': streamResult.streamUrl,
            'resource_link': streamResult.streamUrl,
            'url': streamResult.streamUrl,
            'resolution': 1080,
            'quality': streamResult.quality ?? '1080p (HLS)',
            'audio': 'Original (Sub)',
            'audioName': 'Original (Sub)',
            'provider': 'kisskh',
            'captions': captionsList,
            'headers': streamResult.headers,
            'httpHeaders': streamResult.headers,
          };

          if (mounted) {
            setState(() {
              _streams = [streamMap];
            });
          }
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Gagal memuat stream KissKH: $e")),
          );
        }
      }
      return;
    }

    if (_isDramacool) {
      try {
        final title = (_details?['title'] ?? _details?['subjectTitle'] ?? '').toString();
        final epNum = _isTvShow ? _selectedEpisodeNumber : 1;
        final streamResult = await DramacoolApiService.resolveStream(
          title: title,
          episodeNumber: epNum,
        );

        if (streamResult != null) {
          final captionsList = streamResult.subtitles.map((sub) => {
            'label': sub.label,
            'language': sub.language ?? sub.label,
            'url': sub.url,
          }).toList();

          final streamMap = {
            'resourceId': 'dramacool_$epNum',
            'resourceLink': streamResult.streamUrl,
            'resource_link': streamResult.streamUrl,
            'url': streamResult.streamUrl,
            'resolution': 1080,
            'quality': streamResult.quality ?? '1080p (HLS)',
            'audio': 'Original (Sub)',
            'audioName': 'Original (Sub)',
            'provider': 'dramacool',
            'captions': captionsList,
            'headers': streamResult.headers,
            'httpHeaders': streamResult.headers,
          };

          if (mounted) {
            setState(() {
              _streams = [streamMap];
            });
          }
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Gagal memuat stream DramaCool: $e")),
          );
        }
      }
      return;
    }

    if (_isHdrezka) {
      try {
        final title = (_details?['title'] ?? _details?['subjectTitle'] ?? '').toString();
        final streamResult = await HdrezkaApiService.resolveStream(
          title: title,
          season: _isTvShow ? _selectedSeasonNumber : 1,
          episode: _isTvShow ? _selectedEpisodeNumber : 1,
          isMovie: !_isTvShow,
        );

        if (streamResult != null) {
          final captionsList = streamResult.subtitles.map((sub) => {
            'label': sub.language,
            'language': sub.language,
            'url': sub.url,
          }).toList();

          final List<Map<String, dynamic>> streamList = [];
          streamResult.qualities.forEach((q, url) {
            streamList.add({
              'resourceId': 'hdrezka_$q',
              'resourceLink': url,
              'resource_link': url,
              'url': url,
              'resolution': int.tryParse(q.replaceAll(RegExp(r'[^0-9]'), '')) ?? 1080,
              'quality': q,
              'audio': 'Original Audio',
              'audioName': 'Original Audio',
              'provider': 'hdrezka',
              'captions': captionsList,
              'headers': streamResult.headers,
              'httpHeaders': streamResult.headers,
            });
          });

          if (streamList.isEmpty) {
            streamList.add({
              'resourceId': 'hdrezka_default',
              'resourceLink': streamResult.streamUrl,
              'resource_link': streamResult.streamUrl,
              'url': streamResult.streamUrl,
              'resolution': 1080,
              'quality': streamResult.quality,
              'audio': 'Original Audio',
              'audioName': 'Original Audio',
              'provider': 'hdrezka',
              'captions': captionsList,
              'headers': streamResult.headers,
              'httpHeaders': streamResult.headers,
            });
          }

          if (mounted) {
            setState(() {
              _streams = streamList;
            });
          }
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Gagal memuat stream HDRezka: $e")),
          );
        }
      }
      return;
    }

    if (_isPusatFilm || _isJuraganFilm || _isSamehadaku || _isOtakudesu || _isAnichin || _isDracinSi || _isDrakorKita || _isSoraStream || _isIdlix) {
      try {
        final res = await _mediaProvider.getResources(
          subjectId: _selectedSubjectId,
          se: _isTvShow ? _selectedSeasonNumber : 0,
          ep: _isTvShow ? _selectedEpisodeNumber : 0,
        );
        final list = (res['list'] as List? ?? res['streams'] as List? ?? []);
        if (mounted) {
          setState(() {
            _streams = list;
          });
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Gagal memuat rilis $_activeProvider: $e")),
          );
        }
      }
      return;
    }

    if (_isDramachi) {
      try {
        final res = await _dramachiApi.getResources(
          subjectId: _selectedSubjectId,
          se: _isTvShow ? _selectedSeasonNumber : 0,
          ep: _isTvShow ? _selectedEpisodeNumber : 0,
        );
        final list = (res['list'] as List? ?? []);
        setState(() {
          _streams = list;
        });
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Gagal memuat rilis Dramachi: $e")),
          );
        }
      }
      return;
    }

    if (_is4kHub) {
      try {
        final targetId = _isTmdb ? _selectedSubjectId : widget.subjectId;
        final releases = await _fourkApi.getReleases(
          targetId,
          rawHtml: _details?['rawHtml'],
          season: _isTvShow ? _selectedSeasonNumber : 0,
          episode: _isTvShow ? _selectedEpisodeNumber : 0,
        );

        setState(() {
          _streams = releases;
        });
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Gagal memuat rilis 4KHDHub: $e")),
          );
        }
      }
      return;
    }

    try {
      final isTvShow = _isTvShow;
      final seNum = isTvShow ? _selectedSeasonNumber : 0;
      final epNum = isTvShow ? _selectedEpisodeNumber : 0;

      // Target resolutions to fetch with concurrency control (batch 2 requests at a time to prevent HTTP 429)
      final List<int> targetResolutions = [1080, 720, 480, 360];
      final List<dynamic> combinedList = [];

      for (int i = 0; i < targetResolutions.length; i += 2) {
        final batch = targetResolutions.sublist(
          i, 
          i + 2 > targetResolutions.length ? targetResolutions.length : i + 2,
        );

        final batchResults = await Future.wait(batch.map((res) {
          return _api.getResources(
            subjectId: _selectedSubjectId,
            se: seNum,
            ep: epNum,
            resolution: res,
          ).catchError((e) {
            print("Failed fetching resolution $res: $e");
            return <String, dynamic>{};
          });
        }));

        for (final resData in batchResults) {
          final List<dynamic> fileList = resData['list'] ?? [];
          combinedList.addAll(fileList);
        }
      }

      // Filter by season and episode on the client side if it is a TV show
      List<dynamic> filteredList = combinedList;
      if (isTvShow) {
        filteredList = combinedList.where((item) {
          final itemSe = int.tryParse(item['se']?.toString() ?? '') ?? 0;
          final itemEp = int.tryParse(item['ep']?.toString() ?? '') ?? 0;
          return itemSe == _selectedSeasonNumber && itemEp == _selectedEpisodeNumber;
        }).toList();
      }

      // Deduplicate streams by unique key (resourceId/link + resolution + codec)
      final Map<String, dynamic> uniqueStreams = {};
      for (final item in filteredList) {
        final id = item['resourceId']?.toString() ?? item['resource_id']?.toString() ?? '';
        final res = item['resolution']?.toString() ?? '';
        final codec = item['codecName']?.toString() ?? item['codec_name']?.toString() ?? '';
        final link = item['resourceLink']?.toString() ?? item['resource_link']?.toString() ?? '';
        final key = id.isNotEmpty ? "${id}_${res}_$codec" : "${link}_${res}_$codec";
        uniqueStreams[key] = item;
      }
      final List<dynamic> finalStreams = uniqueStreams.values.toList();

      // Sort streams: Prioritize H.264/AVC, then descending by resolution, then descending by size
      finalStreams.sort((a, b) {
        final codecA = (a['codecName'] ?? a['codec_name'] ?? "").toString().toLowerCase();
        final codecB = (b['codecName'] ?? b['codec_name'] ?? "").toString().toLowerCase();
        
        final isHevcA = codecA.contains('hevc') || codecA.contains('h265') || codecA.contains('h.265');
        final isHevcB = codecB.contains('hevc') || codecB.contains('h265') || codecB.contains('h.265');
        
        // Prioritize non-HEVC (e.g. H264)
        if (isHevcA && !isHevcB) return 1;
        if (!isHevcA && isHevcB) return -1;

        final resComp = (b['resolution'] ?? 0).compareTo(a['resolution'] ?? 0);
        if (resComp != 0) return resComp;
        
        final sizeA = int.tryParse(a['size']?.toString() ?? '0') ?? 0;
        final sizeB = int.tryParse(b['size']?.toString() ?? '0') ?? 0;
        return sizeB.compareTo(sizeA);
      });

      setState(() {
        _streams = finalStreams;
      });
    } catch (e) {
      if (mounted) {
        final msg = e is RateLimitException 
            ? "Batas request server tercapai. Silakan tunggu sebentar."
            : "Gagal memuat stream: $e";
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg)),
        );
      }
    }
  }

  Future<PlayerSwitchAudioResult?> _handleSwitchAudioInPlayer(dynamic dub) async {
    final subId = dub['subjectId']?.toString() ?? widget.subjectId;
    final dubLabel = _formatDubLabel(dub);

    if (_isAllMovieland) {
      try {
        final matchingStream = _streams.firstWhere(
          (s) => (s['audioName'] ?? '').toString().toLowerCase() == dubLabel.toLowerCase(),
          orElse: () => _streams.first,
        );
        final streamUrl = (matchingStream['resourceLink'] ?? matchingStream['url'] ?? '').toString();
        if (streamUrl.isEmpty) return null;

        if (mounted) {
          setState(() {
            _selectedAudioName = dubLabel;
          });
        }

        return PlayerSwitchAudioResult(
          streamUrl: streamUrl,
          audioName: dubLabel,
          captions: const [],
          availableStreams: _streams.map((e) => Map<String, dynamic>.from(e as Map)).toList(),
          currentStream: Map<String, dynamic>.from(matchingStream as Map),
        );
      } catch (e) {
        print("Error switching audio on AllMovieLand: $e");
        return null;
      }
    }

    if (_isKissKh || _isDramacool || _isHdrezka || _isPusatFilm || _isJuraganFilm || _isSamehadaku || _isOtakudesu || _isAnichin || _isDracinSi || _isDrakorKita || _isSoraStream || _isIdlix) {
      if (_streams.isNotEmpty) {
        final stream = _streams.first;
        final captions = (stream['captions'] as List<dynamic>?) ?? const [];
        return PlayerSwitchAudioResult(
          streamUrl: (stream['resourceLink'] ?? stream['url'] ?? '').toString(),
          audioName: dubLabel,
          captions: captions,
          availableStreams: _streams.map((e) => Map<String, dynamic>.from(e as Map)).toList(),
          currentStream: Map<String, dynamic>.from(stream as Map),
        );
      }
      return null;
    }

    if (_isDramachi) {
      try {
        final res = await _dramachiApi.getResources(
          subjectId: subId,
          se: _isTvShow ? _selectedSeasonNumber : 0,
          ep: _isTvShow ? _selectedEpisodeNumber : 0,
        );
        final list = (res['list'] as List? ?? []);
        if (list.isEmpty) return null;
        final best = Map<String, dynamic>.from(list.first as Map);
        final streamUrl = (best['resourceLink'] ?? best['url'] ?? '').toString();
        if (streamUrl.isEmpty) return null;

        if (mounted) {
          setState(() {
            _selectedAudioName = dubLabel;
            _selectedSubjectId = subId;
            _streams = list;
          });
        }

        return PlayerSwitchAudioResult(
          streamUrl: streamUrl,
          audioName: dubLabel,
          captions: [],
          availableStreams: list.map((e) => Map<String, dynamic>.from(e as Map)).toList(),
          currentStream: best,
        );
      } catch (e) {
        print("Error switching audio on Dramachi: $e");
        return null;
      }
    }

    try {
      final isTvShow = _isTvShow;
      final seNum = isTvShow ? _selectedSeasonNumber : 0;
      final epNum = isTvShow ? _selectedEpisodeNumber : 0;

      final List<int> targetResolutions = [1080, 720, 480, 360];
      final List<dynamic> combinedList = [];

      for (int i = 0; i < targetResolutions.length; i += 2) {
        final batch = targetResolutions.sublist(
          i,
          i + 2 > targetResolutions.length ? targetResolutions.length : i + 2,
        );

        final batchResults = await Future.wait(batch.map((res) {
          return _api.getResources(
            subjectId: subId,
            se: seNum,
            ep: epNum,
            resolution: res,
          ).catchError((e) => <String, dynamic>{});
        }));

        for (final resData in batchResults) {
          final List<dynamic> fileList = resData['list'] ?? [];
          combinedList.addAll(fileList);
        }
      }

      List<dynamic> filteredList = combinedList;
      if (isTvShow) {
        filteredList = combinedList.where((item) {
          final itemSe = int.tryParse(item['se']?.toString() ?? '') ?? 0;
          final itemEp = int.tryParse(item['ep']?.toString() ?? '') ?? 0;
          return itemSe == _selectedSeasonNumber && itemEp == _selectedEpisodeNumber;
        }).toList();
      }

      final Map<String, dynamic> uniqueStreams = {};
      for (final item in filteredList) {
        final id = item['resourceId']?.toString() ?? item['resource_id']?.toString() ?? '';
        final res = item['resolution']?.toString() ?? '';
        final codec = item['codecName']?.toString() ?? item['codec_name']?.toString() ?? '';
        final link = item['resourceLink']?.toString() ?? item['resource_link']?.toString() ?? '';
        final key = id.isNotEmpty ? "${id}_${res}_$codec" : "${link}_${res}_$codec";
        uniqueStreams[key] = item;
      }
      final List<dynamic> finalStreams = uniqueStreams.values.toList();

      finalStreams.sort((a, b) {
        final resA = (a['resolution'] is num) ? (a['resolution'] as num).toInt() : (int.tryParse(a['resolution']?.toString() ?? '0') ?? 0);
        final resB = (b['resolution'] is num) ? (b['resolution'] as num).toInt() : (int.tryParse(b['resolution']?.toString() ?? '0') ?? 0);
        final resComp = resB.compareTo(resA);
        if (resComp != 0) return resComp;

        final codecA = (a['codecName'] ?? a['codec_name'] ?? "").toString().toLowerCase();
        final codecB = (b['codecName'] ?? b['codec_name'] ?? "").toString().toLowerCase();
        final isHevcA = codecA.contains('hevc') || codecA.contains('h265') || codecA.contains('h.265');
        final isHevcB = codecB.contains('hevc') || codecB.contains('h265') || codecB.contains('h.265');
        if (isHevcA && !isHevcB) return -1;
        if (!isHevcA && isHevcB) return 1;

        final sizeA = int.tryParse(a['size']?.toString() ?? '0') ?? 0;
        final sizeB = int.tryParse(b['size']?.toString() ?? '0') ?? 0;
        return sizeB.compareTo(sizeA);
      });

      if (finalStreams.isEmpty) return null;

      final bestStream = finalStreams.first;
      final String streamUrl = bestStream['resourceLink'] ?? bestStream['resource_link'] ?? '';
      final String resourceId = bestStream['resourceId']?.toString() ?? bestStream['resource_id']?.toString() ?? '';
      if (streamUrl.isEmpty) return null;

      final List<String> siblingIds = [widget.subjectId];
      for (final d in _dubs) {
        final sId = d['subjectId']?.toString() ?? '';
        if (sId.isNotEmpty && !siblingIds.contains(sId)) {
          siblingIds.add(sId);
        }
      }

      List<dynamic> captions = [];
      if (resourceId.isNotEmpty) {
        try {
          captions = await _api.getCleanExtCaptions(
            subjectId: subId,
            resourceId: resourceId,
            siblingSubjectIds: siblingIds,
            se: seNum,
            ep: epNum,
          );
        } catch (e) {
          print("Failed loading captions for new audio: $e");
        }
      }

      if (mounted) {
        setState(() {
          _selectedAudioName = dubLabel;
          _selectedSubjectId = subId;
          _streams = finalStreams;
        });
      }

      return PlayerSwitchAudioResult(
        streamUrl: streamUrl,
        audioName: dubLabel,
        captions: captions,
        availableStreams: finalStreams,
        currentStream: bestStream,
      );
    } catch (e) {
      print("Error switching audio in player: $e");
      return null;
    }
  }

  Future<String?> _handleSwitchQualityInPlayer(Map<String, dynamic> stream) async {
    if (_is4kHub) {
      try {
        final resolvedUrl = await _fourkApi.resolveReleaseStream(stream);
        return resolvedUrl;
      } catch (e) {
        print("Error resolving 4KHDHub stream quality: $e");
        return null;
      }
    } else {
      var url = (stream['resourceLink'] ?? stream['resource_link'] ?? stream['url'])?.toString();
      if (url != null && MovieBoxApiService.isDeprecationNoticeUrl(url)) {
        try {
          final recovered = await _api.recoverNoticeStream(
            subjectId: _selectedSubjectId,
            stream: stream,
          );
          if (recovered != null) {
            stream.addAll(recovered);
            url = (stream['resourceLink'] ?? stream['resource_link'] ?? stream['url'])?.toString();
          }
        } catch (_) {}
      }
      return url;
    }
  }

  Future<PlayerNextEpisodeData?> _handleSelectEpisodeInPlayer(int season, int episode) async {
    if (_isAllMovieland) {
      try {
        final streams = await _allmovielandApi.getStreams(
          imdbId: _selectedSubjectId,
          season: season,
          episode: episode,
        );
        if (streams.isEmpty) return null;

        final bestStream = streams.first;
        final streamUrl = (bestStream['resourceLink'] ?? bestStream['url'] ?? '').toString();
        if (streamUrl.isEmpty) return null;
        bestStream['provider'] = 'allmovieland';

        int nextNextSeason = season;
        int nextNextEpisode = episode + 1;
        bool hasNextNext = false;
        int maxEpOfSeason = 0;
        for (final s in _seasons) {
          if ((s['se'] ?? 0) == season) {
            maxEpOfSeason = int.tryParse(s['maxEp']?.toString() ?? '') ?? 0;
            break;
          }
        }

        if (nextNextEpisode <= maxEpOfSeason) {
          hasNextNext = true;
        } else {
          final followingSeason = _seasons.any((s) => (s['se'] ?? 0) == season + 1);
          if (followingSeason) {
            nextNextSeason = season + 1;
            nextNextEpisode = 1;
            hasNextNext = true;
          }
        }

        if (mounted) {
          setState(() {
            _selectedSeasonNumber = season;
            _selectedEpisodeNumber = episode;
            _streams = streams;
            if (maxEpOfSeason > 0) _episodesCount = maxEpOfSeason;
          });
        }

        return PlayerNextEpisodeData(
          streamUrl: streamUrl,
          title: _details?['title'] ?? _details?['subjectTitle'] ?? "Play Video",
          season: season,
          episode: episode,
          captions: const [],
          hasNextEpisode: hasNextNext,
          nextEpisodeLabel: hasNextNext ? "S$nextNextSeason:E$nextNextEpisode" : null,
          availableStreams: streams,
          currentStream: bestStream,
          currentAudioName: bestStream['audioName'] ?? _selectedAudioName,
        );
      } catch (e) {
        print("Error selecting episode in AllMovieLand player: $e");
        return null;
      }
    }

    if (_isKissKh) {
      try {
        final dramaId = int.tryParse(_selectedSubjectId);
        final title = (_details?['title'] ?? _details?['subjectTitle'] ?? '').toString();
        final streamResult = await KissKhApiService.resolveStream(
          title: title,
          dramaId: dramaId,
          episodeNumber: episode,
        );
        if (streamResult == null) return null;

        final captionsList = streamResult.subtitles.map((sub) => {
          'label': sub.label,
          'language': sub.language ?? sub.label,
          'url': sub.url,
        }).toList();

        final bestStream = {
          'resourceId': 'kisskh_${dramaId}_$episode',
          'resourceLink': streamResult.streamUrl,
          'resource_link': streamResult.streamUrl,
          'url': streamResult.streamUrl,
          'resolution': 1080,
          'quality': streamResult.quality ?? '1080p (HLS)',
          'audio': 'Original (Sub)',
          'audioName': 'Original (Sub)',
          'provider': 'kisskh',
          'captions': captionsList,
          'headers': streamResult.headers,
          'httpHeaders': streamResult.headers,
        };

        int nextNextEpisode = episode + 1;
        bool hasNextNext = nextNextEpisode <= _episodesCount;

        if (mounted) {
          setState(() {
            _selectedSeasonNumber = 1;
            _selectedEpisodeNumber = episode;
            _streams = [bestStream];
          });
        }

        return PlayerNextEpisodeData(
          streamUrl: streamResult.streamUrl,
          title: _details?['title'] ?? _details?['subjectTitle'] ?? "Play Video",
          season: 1,
          episode: episode,
          captions: captionsList,
          hasNextEpisode: hasNextNext,
          nextEpisodeLabel: hasNextNext ? "EP $nextNextEpisode" : null,
          availableStreams: [bestStream],
          currentStream: bestStream,
          currentAudioName: 'Original (Sub)',
        );
      } catch (e) {
        debugPrint("Error selecting episode in KissKH player: $e");
        return null;
      }
    }

    if (_isDramacool) {
      try {
        final title = (_details?['title'] ?? _details?['subjectTitle'] ?? '').toString();
        final streamResult = await DramacoolApiService.resolveStream(
          title: title,
          episodeNumber: episode,
        );
        if (streamResult == null) return null;

        final captionsList = streamResult.subtitles.map((sub) => {
          'label': sub.label,
          'language': sub.language ?? sub.label,
          'url': sub.url,
        }).toList();

        final bestStream = {
          'resourceId': 'dramacool_$episode',
          'resourceLink': streamResult.streamUrl,
          'resource_link': streamResult.streamUrl,
          'url': streamResult.streamUrl,
          'resolution': 1080,
          'quality': streamResult.quality ?? '1080p (HLS)',
          'audio': 'Original (Sub)',
          'audioName': 'Original (Sub)',
          'provider': 'dramacool',
          'captions': captionsList,
          'headers': streamResult.headers,
          'httpHeaders': streamResult.headers,
        };

        int nextNextEpisode = episode + 1;
        bool hasNextNext = nextNextEpisode <= _episodesCount;

        if (mounted) {
          setState(() {
            _selectedSeasonNumber = 1;
            _selectedEpisodeNumber = episode;
            _streams = [bestStream];
          });
        }

        return PlayerNextEpisodeData(
          streamUrl: streamResult.streamUrl,
          title: _details?['title'] ?? _details?['subjectTitle'] ?? "Play Video",
          season: 1,
          episode: episode,
          captions: captionsList,
          hasNextEpisode: hasNextNext,
          nextEpisodeLabel: hasNextNext ? "EP $nextNextEpisode" : null,
          availableStreams: [bestStream],
          currentStream: bestStream,
          currentAudioName: 'Original (Sub)',
        );
      } catch (e) {
        debugPrint("Error selecting episode in DramaCool player: $e");
        return null;
      }
    }

    if (_isHdrezka) {
      try {
        final title = (_details?['title'] ?? _details?['subjectTitle'] ?? '').toString();
        final streamResult = await HdrezkaApiService.resolveStream(
          title: title,
          season: season,
          episode: episode,
          isMovie: !_isTvShow,
        );
        if (streamResult == null) return null;

        final captionsList = streamResult.subtitles.map((sub) => {
          'label': sub.language,
          'language': sub.language,
          'url': sub.url,
        }).toList();

        final bestStream = {
          'resourceId': 'hdrezka_${streamResult.quality}',
          'resourceLink': streamResult.streamUrl,
          'resource_link': streamResult.streamUrl,
          'url': streamResult.streamUrl,
          'resolution': 1080,
          'quality': streamResult.quality,
          'audio': 'Original Audio',
          'audioName': 'Original Audio',
          'provider': 'hdrezka',
          'captions': captionsList,
          'headers': streamResult.headers,
          'httpHeaders': streamResult.headers,
        };

        int nextNextEpisode = episode + 1;
        bool hasNextNext = _isTvShow && nextNextEpisode <= _episodesCount;

        if (mounted) {
          setState(() {
            _selectedSeasonNumber = season;
            _selectedEpisodeNumber = episode;
            _streams = [bestStream];
          });
        }

        return PlayerNextEpisodeData(
          streamUrl: streamResult.streamUrl,
          title: _details?['title'] ?? _details?['subjectTitle'] ?? "Play Video",
          season: season,
          episode: episode,
          captions: captionsList,
          hasNextEpisode: hasNextNext,
          nextEpisodeLabel: hasNextNext ? "S$season:E$nextNextEpisode" : null,
          availableStreams: [bestStream],
          currentStream: bestStream,
          currentAudioName: 'Original Audio',
        );
      } catch (e) {
        debugPrint("Error selecting episode in HDRezka player: $e");
        return null;
      }
    }

    if (_isPusatFilm || _isJuraganFilm || _isSamehadaku || _isOtakudesu || _isAnichin || _isDracinSi || _isDrakorKita || _isSoraStream || _isIdlix) {
      try {
        final res = await _mediaProvider.getResources(
          subjectId: _selectedSubjectId,
          se: season,
          ep: episode,
        );
        final streamList = (res['list'] as List? ?? []);
        if (streamList.isEmpty) return null;

        final bestStream = Map<String, dynamic>.from(streamList.first as Map);
        final streamUrl = (bestStream['resourceLink'] ?? bestStream['url'] ?? '').toString();
        if (streamUrl.isEmpty) return null;
        bestStream['provider'] = _activeProvider;

        final captionsList = (bestStream['captions'] as List? ?? [])
            .map((c) => Map<String, dynamic>.from(c as Map))
            .toList();

        int nextNextSeason = season;
        int nextNextEpisode = episode + 1;
        bool hasNextNext = false;
        int maxEpOfSeason = 0;
        for (final s in _seasons) {
          if ((s['se'] ?? 0) == season) {
            maxEpOfSeason = int.tryParse(s['maxEp']?.toString() ?? '') ?? 0;
            break;
          }
        }

        if (nextNextEpisode <= maxEpOfSeason) {
          hasNextNext = true;
        } else {
          final followingSeason = _seasons.any((s) => (s['se'] ?? 0) == season + 1);
          if (followingSeason) {
            nextNextSeason = season + 1;
            nextNextEpisode = 1;
            hasNextNext = true;
          }
        }

        if (mounted) {
          setState(() {
            _selectedSeasonNumber = season;
            _selectedEpisodeNumber = episode;
            _streams = streamList;
            if (maxEpOfSeason > 0) _episodesCount = maxEpOfSeason;
          });
        }

        return PlayerNextEpisodeData(
          streamUrl: streamUrl,
          title: _details?['title'] ?? _details?['subjectTitle'] ?? "Play Video",
          season: season,
          episode: episode,
          captions: captionsList,
          hasNextEpisode: hasNextNext,
          nextEpisodeLabel: hasNextNext ? "S$nextNextSeason:E$nextNextEpisode" : null,
          availableStreams: streamList.map((e) => Map<String, dynamic>.from(e as Map)).toList(),
          currentStream: bestStream,
          currentAudioName: bestStream['audioName'] ?? _selectedAudioName,
        );
      } catch (e) {
        debugPrint("Error selecting episode in $_activeProvider player: $e");
        return null;
      }
    }

    if (_isDramachi) {
      try {
        final res = await _dramachiApi.getResources(
          subjectId: _selectedSubjectId,
          se: season,
          ep: episode,
        );
        final releases = (res['list'] as List? ?? []);
        if (releases.isEmpty) return null;

        final bestRelease = Map<String, dynamic>.from(releases.first as Map);
        final streamUrl = (bestRelease['resourceLink'] ?? bestRelease['url'] ?? '').toString();
        if (streamUrl.isEmpty) return null;
        bestRelease['provider'] = 'dramachi';

        int nextNextSeason = season;
        int nextNextEpisode = episode + 1;
        bool hasNextNext = false;
        int maxEpOfSeason = 0;
        for (final s in _seasons) {
          if ((s['se'] ?? 0) == season) {
            maxEpOfSeason = int.tryParse(s['maxEp']?.toString() ?? '') ?? 0;
            break;
          }
        }

        if (nextNextEpisode <= maxEpOfSeason) {
          hasNextNext = true;
        } else {
          final followingSeason = _seasons.any((s) => (s['se'] ?? 0) == season + 1);
          if (followingSeason) {
            nextNextSeason = season + 1;
            nextNextEpisode = 1;
            hasNextNext = true;
          }
        }

        return PlayerNextEpisodeData(
          streamUrl: streamUrl,
          title: _details?['title'] ?? _details?['subjectTitle'] ?? "Play Video",
          season: season,
          episode: episode,
          captions: const [],
          availableStreams: releases.map((e) => Map<String, dynamic>.from(e as Map)).toList(),
          currentStream: bestRelease,
          hasNextEpisode: hasNextNext,
          nextEpisodeLabel: hasNextNext ? "S$nextNextSeason:E$nextNextEpisode" : null,
          currentAudioName: _selectedAudioName,
        );
      } catch (e) {
        print("Error getting Dramachi next episode: $e");
        return null;
      }
    }

    if (_is4kHub) {
      try {
        final targetId = _isTmdb ? _selectedSubjectId : widget.subjectId;
        final releases = await _fourkApi.getReleases(
          targetId,
          rawHtml: _details?['rawHtml'],
          season: season,
          episode: episode,
        );
        if (releases.isEmpty) return null;

        final bestRelease = releases.first;
        final streamUrl = await _fourkApi.resolveReleaseStream(bestRelease);
        if (streamUrl == null || streamUrl.isEmpty) return null;
        bestRelease['provider'] = '4khdhub';
        bestRelease['headers'] = {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
          'Referer': 'https://4khdhub.one/',
        };

        int nextNextSeason = season;
        int nextNextEpisode = episode + 1;
        bool hasNextNext = false;
        int maxEpOfSeason = 0;
        for (final s in _seasons) {
          if ((s['se'] ?? 0) == season) {
            maxEpOfSeason = int.tryParse(s['maxEp']?.toString() ?? '') ?? 0;
            break;
          }
        }

        if (nextNextEpisode <= maxEpOfSeason) {
          hasNextNext = true;
        } else {
          final followingSeason = _seasons.any((s) => (s['se'] ?? 0) == season + 1);
          if (followingSeason) {
            nextNextSeason = season + 1;
            nextNextEpisode = 1;
            hasNextNext = true;
          }
        }

        if (mounted) {
          setState(() {
            _selectedSeasonNumber = season;
            _selectedEpisodeNumber = episode;
            _streams = releases;
            if (maxEpOfSeason > 0) _episodesCount = maxEpOfSeason;
          });
        }

        return PlayerNextEpisodeData(
          streamUrl: streamUrl,
          title: _details?['title'] ?? _details?['subjectTitle'] ?? "Play Video",
          season: season,
          episode: episode,
          captions: const [],
          hasNextEpisode: hasNextNext,
          nextEpisodeLabel: hasNextNext ? "S$nextNextSeason:E$nextNextEpisode" : null,
          availableStreams: releases,
          currentStream: bestRelease,
          currentAudioName: _selectedAudioName,
        );
      } catch (e) {
        print("Error selecting episode in 4khdhub player: $e");
        return null;
      }
    }

    try {
      final List<int> targetResolutions = [1080, 720, 480, 360];
      final List<dynamic> combinedList = [];

      for (int i = 0; i < targetResolutions.length; i += 2) {
        final batch = targetResolutions.sublist(
          i,
          i + 2 > targetResolutions.length ? targetResolutions.length : i + 2,
        );

        final batchResults = await Future.wait(batch.map((res) {
          return _api.getResources(
            subjectId: _selectedSubjectId,
            se: season,
            ep: episode,
            resolution: res,
          ).catchError((e) => <String, dynamic>{});
        }));

        for (final resData in batchResults) {
          final List<dynamic> fileList = resData['list'] ?? [];
          combinedList.addAll(fileList);
        }
      }

      final filteredList = combinedList.where((item) {
        final itemSe = int.tryParse(item['se']?.toString() ?? '') ?? 0;
        final itemEp = int.tryParse(item['ep']?.toString() ?? '') ?? 0;
        return itemSe == season && itemEp == episode;
      }).toList();

      if (filteredList.isEmpty) return null;

      filteredList.sort((a, b) {
        final resA = (a['resolution'] is num) ? (a['resolution'] as num).toInt() : (int.tryParse(a['resolution']?.toString() ?? '0') ?? 0);
        final resB = (b['resolution'] is num) ? (b['resolution'] as num).toInt() : (int.tryParse(b['resolution']?.toString() ?? '0') ?? 0);
        final resComp = resB.compareTo(resA);
        if (resComp != 0) return resComp;

        final codecA = (a['codecName'] ?? a['codec_name'] ?? "").toString().toLowerCase();
        final codecB = (b['codecName'] ?? b['codec_name'] ?? "").toString().toLowerCase();
        final isHevcA = codecA.contains('hevc') || codecA.contains('h265') || codecA.contains('h.265');
        final isHevcB = codecB.contains('hevc') || codecB.contains('h265') || codecB.contains('h.265');
        if (isHevcA && !isHevcB) return -1;
        if (!isHevcA && isHevcB) return 1;

        final sizeA = int.tryParse(a['size']?.toString() ?? '0') ?? 0;
        final sizeB = int.tryParse(b['size']?.toString() ?? '0') ?? 0;
        return sizeB.compareTo(sizeA);
      });

      final bestStream = filteredList.first;
      var nextStreamUrl = (bestStream['resourceLink'] ?? bestStream['resource_link'] ?? bestStream['url'] ?? '').toString();
      var nextResourceId = bestStream['resourceId']?.toString() ?? bestStream['resource_id']?.toString() ?? '';

      // MovieBox-TUI v0.1.27: Recover notice placeholder clip if needed
      if (MovieBoxApiService.isDeprecationNoticeUrl(nextStreamUrl)) {
        try {
          final recovered = await _api.recoverNoticeStream(
            subjectId: _selectedSubjectId,
            stream: bestStream,
          );
          if (recovered != null) {
            bestStream.addAll(recovered);
            nextStreamUrl = (bestStream['resourceLink'] ?? bestStream['resource_link'] ?? bestStream['url'] ?? '').toString();
            nextResourceId = bestStream['resourceId']?.toString() ?? bestStream['resource_id']?.toString() ?? nextResourceId;
          }
        } catch (_) {}
      }

      if (nextStreamUrl.isEmpty) return null;

      final List<String> siblingIds = [widget.subjectId];
      for (final d in _dubs) {
        final sId = d['subjectId']?.toString() ?? '';
        if (sId.isNotEmpty && !siblingIds.contains(sId)) {
          siblingIds.add(sId);
        }
      }

      List<dynamic> nextCaptions = [];
      if (nextResourceId.isNotEmpty) {
        try {
          nextCaptions = await _api.getCleanExtCaptions(
            subjectId: _selectedSubjectId,
            resourceId: nextResourceId,
            siblingSubjectIds: siblingIds,
            se: season,
            ep: episode,
          );
        } catch (e) {
          print("Failed loading episode captions: $e");
        }
      }

      int nextNextSeason = season;
      int nextNextEpisode = episode + 1;
      bool hasNextNext = false;
      int maxEpOfSeason = 0;
      for (final s in _seasons) {
        if ((s['se'] ?? 0) == season) {
          maxEpOfSeason = int.tryParse(s['maxEp']?.toString() ?? '') ?? 0;
          break;
        }
      }

      if (nextNextEpisode <= maxEpOfSeason) {
        hasNextNext = true;
      } else {
        final followingSeason = _seasons.any((s) => (s['se'] ?? 0) == season + 1);
        if (followingSeason) {
          nextNextSeason = season + 1;
          nextNextEpisode = 1;
          hasNextNext = true;
        }
      }

      if (mounted) {
        setState(() {
          _selectedSeasonNumber = season;
          _selectedEpisodeNumber = episode;
          _streams = filteredList;
          if (maxEpOfSeason > 0) _episodesCount = maxEpOfSeason;
        });
      }

      return PlayerNextEpisodeData(
        streamUrl: nextStreamUrl,
        title: _details?['title'] ?? _details?['subjectTitle'] ?? "Play Video",
        season: season,
        episode: episode,
        captions: nextCaptions,
        hasNextEpisode: hasNextNext,
        nextEpisodeLabel: hasNextNext ? "S$nextNextSeason:E$nextNextEpisode" : null,
        availableStreams: filteredList,
        currentStream: bestStream,
        currentAudioName: _selectedAudioName,
      );
    } catch (e) {
      print("Error selecting episode in player: $e");
      return null;
    }
  }

  Future<PlayerNextEpisodeData?> _fetchNextEpisodeStream(int nextSeason, int nextEpisode) async {
    return _handleSelectEpisodeInPlayer(nextSeason, nextEpisode);
  }

  void _playEpisode(int seasonNum, int episodeNum) async {
    if (_noStreamingSourcesFound) {
      _showUnavailableDialog();
      return;
    }

    final isTv = _isTvShow;
    final targetSeason = isTv ? seasonNum : 0;
    final targetEpisode = isTv ? episodeNum : 0;

    setState(() {
      _selectedSeasonNumber = seasonNum;
      _selectedEpisodeNumber = episodeNum;
    });
    _checkProgress();

    // If streams are already loaded for this target episode or movie, play directly or show quality dialog
    if (_streams.isNotEmpty) {
      final firstStream = _streams.first;
      final stSe = int.tryParse(firstStream['se']?.toString() ?? '') ?? 0;
      final stEp = int.tryParse(firstStream['ep']?.toString() ?? '') ?? 0;
      if (!isTv || (stSe == seasonNum && stEp == episodeNum)) {
        if (_is4kHub) {
          _show4kQualitySelectionDialog(_streams);
          return;
        }
        _playStream(firstStream);
        return;
      }
    }

    if (_isAllMovieland) {
      _showCompactLoadingDialog(
        AppLanguageService.tr(
          en: "Loading AllMovieLand stream...",
          id: "Memuat stream AllMovieLand...",
        ),
      );

      try {
        final streams = await _allmovielandApi.getStreams(
          imdbId: _selectedSubjectId,
          season: targetSeason,
          episode: targetEpisode,
        );
        if (mounted) Navigator.pop(context);

        if (streams.isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(AppLanguageService.tr(
                  en: "No stream available for this episode.",
                  id: "Tidak ada stream tersedia untuk episode ini.",
                )),
              ),
            );
          }
          return;
        }

        if (mounted) {
          setState(() {
            _streams = streams;
          });
          _playStream(streams.first);
        }
      } catch (e) {
        if (mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Gagal memuat rilis AllMovieLand: $e")),
          );
        }
      }
      return;
    }

    if (_isKissKh) {
      _showCompactLoadingDialog(
        AppLanguageService.tr(
          en: "Loading KissKH stream...",
          id: "Memuat stream KissKH...",
        ),
      );

      try {
        final dramaId = int.tryParse(_selectedSubjectId);
        final title = (_details?['title'] ?? _details?['subjectTitle'] ?? '').toString();
        final streamResult = await KissKhApiService.resolveStream(
          title: title,
          dramaId: dramaId,
          episodeNumber: targetEpisode,
        );
        if (mounted) Navigator.pop(context);

        if (streamResult == null) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(AppLanguageService.tr(
                  en: "No stream available for this episode.",
                  id: "Tidak ada stream tersedia untuk episode ini.",
                )),
              ),
            );
          }
          return;
        }

        final captionsList = streamResult.subtitles.map((sub) => {
          'label': sub.label,
          'language': sub.language ?? sub.label,
          'url': sub.url,
        }).toList();

        final bestStream = {
          'resourceId': 'kisskh_${dramaId}_$targetEpisode',
          'resourceLink': streamResult.streamUrl,
          'resource_link': streamResult.streamUrl,
          'url': streamResult.streamUrl,
          'resolution': 1080,
          'quality': streamResult.quality ?? '1080p (HLS)',
          'audio': 'Original (Sub)',
          'audioName': 'Original (Sub)',
          'provider': 'kisskh',
          'captions': captionsList,
          'headers': streamResult.headers,
          'httpHeaders': streamResult.headers,
        };

        if (mounted) {
          setState(() {
            _streams = [bestStream];
          });
          _playStream(bestStream);
        }
      } catch (e) {
        if (mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Gagal memuat stream KissKH: $e")),
          );
        }
      }
      return;
    }

    if (_isDramacool) {
      _showCompactLoadingDialog(
        AppLanguageService.tr(
          en: "Loading DramaCool stream...",
          id: "Memuat stream DramaCool...",
        ),
      );

      try {
        final title = (_details?['title'] ?? _details?['subjectTitle'] ?? '').toString();
        final streamResult = await DramacoolApiService.resolveStream(
          title: title,
          episodeNumber: targetEpisode,
        );
        if (mounted) Navigator.pop(context);

        if (streamResult == null) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(AppLanguageService.tr(
                  en: "No stream available for this episode.",
                  id: "Tidak ada stream tersedia untuk episode ini.",
                )),
              ),
            );
          }
          return;
        }

        final captionsList = streamResult.subtitles.map((sub) => {
          'label': sub.label,
          'language': sub.language ?? sub.label,
          'url': sub.url,
        }).toList();

        final bestStream = {
          'resourceId': 'dramacool_$targetEpisode',
          'resourceLink': streamResult.streamUrl,
          'resource_link': streamResult.streamUrl,
          'url': streamResult.streamUrl,
          'resolution': 1080,
          'quality': streamResult.quality ?? '1080p (HLS)',
          'audio': 'Original (Sub)',
          'audioName': 'Original (Sub)',
          'provider': 'dramacool',
          'captions': captionsList,
          'headers': streamResult.headers,
          'httpHeaders': streamResult.headers,
        };

        if (mounted) {
          setState(() {
            _streams = [bestStream];
          });
          _playStream(bestStream);
        }
      } catch (e) {
        if (mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Gagal memuat stream DramaCool: $e")),
          );
        }
      }
      return;
    }

    if (_isHdrezka) {
      _showCompactLoadingDialog(
        AppLanguageService.tr(
          en: "Loading HDRezka stream...",
          id: "Memuat stream HDRezka...",
        ),
      );

      try {
        final title = (_details?['title'] ?? _details?['subjectTitle'] ?? '').toString();
        final streamResult = await HdrezkaApiService.resolveStream(
          title: title,
          season: targetSeason,
          episode: targetEpisode,
          isMovie: !isTv,
        );
        if (mounted) Navigator.pop(context);

        if (streamResult == null) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(AppLanguageService.tr(
                  en: "No stream available for this episode.",
                  id: "Tidak ada stream tersedia untuk episode ini.",
                )),
              ),
            );
          }
          return;
        }

        final captionsList = streamResult.subtitles.map((sub) => {
          'label': sub.language,
          'language': sub.language,
          'url': sub.url,
        }).toList();

        final bestStream = {
          'resourceId': 'hdrezka_${streamResult.quality}',
          'resourceLink': streamResult.streamUrl,
          'resource_link': streamResult.streamUrl,
          'url': streamResult.streamUrl,
          'resolution': 1080,
          'quality': streamResult.quality,
          'audio': 'Original Audio',
          'audioName': 'Original Audio',
          'provider': 'hdrezka',
          'captions': captionsList,
          'headers': streamResult.headers,
          'httpHeaders': streamResult.headers,
        };

        if (mounted) {
          setState(() {
            _streams = [bestStream];
          });
          _playStream(bestStream);
        }
      } catch (e) {
        if (mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Gagal memuat stream HDRezka: $e")),
          );
        }
      }
      return;
    }

    if (_isPusatFilm || _isJuraganFilm || _isSamehadaku || _isOtakudesu || _isAnichin || _isDracinSi || _isDrakorKita || _isSoraStream || _isIdlix) {
      _showCompactLoadingDialog(
        AppLanguageService.tr(
          en: "Loading stream...",
          id: "Memuat stream...",
        ),
      );

      try {
        final res = await _mediaProvider.getResources(
          subjectId: _selectedSubjectId,
          se: targetSeason,
          ep: targetEpisode,
        );
        if (mounted) Navigator.pop(context);

        final streamList = (res['list'] as List? ?? []);
        if (streamList.isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(AppLanguageService.tr(
                  en: "No stream available for this episode.",
                  id: "Tidak ada stream tersedia untuk episode ini.",
                )),
              ),
            );
          }
          return;
        }

        final bestStream = Map<String, dynamic>.from(streamList.first as Map);
        bestStream['provider'] = _activeProvider;

        if (mounted) {
          setState(() {
            _streams = streamList;
          });
          _playStream(bestStream);
        }
      } catch (e) {
        if (mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Gagal memuat stream $_activeProvider: $e")),
          );
        }
      }
      return;
    }

    if (_is4kHub) {
      _showCompactLoadingDialog(
        AppLanguageService.tr(
          en: "Loading 4KHDHub releases...",
          id: "Memuat daftar rilis 4KHDHub...",
        ),
      );

      try {
        final targetId = _isTmdb ? _selectedSubjectId : widget.subjectId;
        final releases = await _fourkApi.getReleases(
          targetId,
          rawHtml: _details?['rawHtml'],
          season: targetSeason,
          episode: targetEpisode,
        );
        if (mounted) Navigator.pop(context);

        if (releases.isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(AppLanguageService.tr(
                  en: "No releases available for this episode.",
                  id: "Tidak ada rilis tersedia untuk episode ini.",
                )),
              ),
            );
          }
          return;
        }

        if (mounted) {
          setState(() {
            _streams = releases;
          });
          _show4kQualitySelectionDialog(releases);
        }
      } catch (e) {
        if (mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Gagal memuat rilis 4KHDHub: $e")),
          );
        }
      }
      return;
    }

    // MovieBox:
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(
        child: SpinKitRing(color: Colors.redAccent, size: 48.0),
      ),
    );

    try {
      final List<int> targetResolutions = [1080, 720, 480, 360];
      final List<dynamic> combinedList = [];

      for (int i = 0; i < targetResolutions.length; i += 2) {
        final batch = targetResolutions.sublist(
          i,
          i + 2 > targetResolutions.length ? targetResolutions.length : i + 2,
        );

        final batchResults = await Future.wait(batch.map((res) {
          return _api.getResources(
            subjectId: _selectedSubjectId,
            se: targetSeason,
            ep: targetEpisode,
            resolution: res,
          ).catchError((e) => <String, dynamic>{});
        }));

        for (final resData in batchResults) {
          final List<dynamic> fileList = resData['list'] ?? [];
          combinedList.addAll(fileList);
        }
      }

      List<dynamic> filteredList = combinedList;
      if (isTv) {
        filteredList = combinedList.where((item) {
          final itemSe = int.tryParse(item['se']?.toString() ?? '') ?? 0;
          final itemEp = int.tryParse(item['ep']?.toString() ?? '') ?? 0;
          return itemSe == seasonNum && itemEp == episodeNum;
        }).toList();
      }

      final Map<String, dynamic> uniqueStreams = {};
      for (final item in filteredList) {
        if (item is! Map) continue;
        final res = (item['resolution'] is num)
            ? (item['resolution'] as num).toInt()
            : (int.tryParse(item['resolution']?.toString() ?? '0') ?? 0);
        final format = (item['format'] ?? '').toString().toUpperCase();
        final isDash = format == 'DASH';

        final key = res > 0 ? "res_$res" : (item['resourceLink'] ?? item['url'] ?? item['resourceId'] ?? item.hashCode).toString();
        if (!uniqueStreams.containsKey(key)) {
          uniqueStreams[key] = item;
        } else {
          final existing = uniqueStreams[key]!;
          final existingIsDash = (existing['format'] ?? '').toString().toUpperCase() == 'DASH';
          if (!existingIsDash && isDash) {
            uniqueStreams[key] = item;
          } else {
            final existingSize = int.tryParse(existing['size']?.toString() ?? '0') ?? 0;
            final itemSize = int.tryParse(item['size']?.toString() ?? '0') ?? 0;
            if (itemSize > existingSize) {
              uniqueStreams[key] = item;
            }
          }
        }
      }
      final List<dynamic> finalStreams = uniqueStreams.values.toList();
      finalStreams.sort((a, b) {
        final resA = (a['resolution'] is num) ? (a['resolution'] as num).toInt() : (int.tryParse(a['resolution']?.toString() ?? '0') ?? 0);
        final resB = (b['resolution'] is num) ? (b['resolution'] as num).toInt() : (int.tryParse(b['resolution']?.toString() ?? '0') ?? 0);
        final resComp = resB.compareTo(resA);
        if (resComp != 0) return resComp;

        final codecA = (a['codecName'] ?? a['codec_name'] ?? "").toString().toLowerCase();
        final codecB = (b['codecName'] ?? b['codec_name'] ?? "").toString().toLowerCase();
        final isHevcA = codecA.contains('hevc') || codecA.contains('h265') || codecA.contains('h.265');
        final isHevcB = codecB.contains('hevc') || codecB.contains('h265') || codecB.contains('h.265');
        if (isHevcA && !isHevcB) return -1;
        if (!isHevcA && isHevcB) return 1;

        final sizeA = int.tryParse(a['size']?.toString() ?? '0') ?? 0;
        final sizeB = int.tryParse(b['size']?.toString() ?? '0') ?? 0;
        return sizeB.compareTo(sizeA);
      });

      if (mounted) Navigator.pop(context);

      if (finalStreams.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Tidak ada stream tersedia untuk pilihan ini.")),
          );
        }
        return;
      }

      if (mounted) {
        setState(() {
          _streams = finalStreams;
        });
        _playStream(finalStreams.first);
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Gagal memuat stream: $e")),
        );
      }
    }
  }

  void _open4kQualitySelector() async {
    if (mounted) ScaffoldMessenger.of(context).clearSnackBars();
    if (_streams.isNotEmpty) {
      _show4kQualitySelectionDialog(_streams);
      return;
    }

    _showCompactLoadingDialog(
      AppLanguageService.tr(
        en: "Loading 4KHDHub releases...",
        id: "Memuat daftar rilis 4KHDHub...",
      ),
    );

    try {
      final targetId = _isTmdb ? _selectedSubjectId : widget.subjectId;
      final releases = await _fourkApi.getReleases(
        targetId,
        rawHtml: _details?['rawHtml'],
        season: _isTvShow ? _selectedSeasonNumber : 0,
        episode: _isTvShow ? _selectedEpisodeNumber : 0,
      );
      if (mounted) Navigator.pop(context);

      if (releases.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLanguageService.tr(
                en: "No releases found for this title.",
                id: "Tidak ada rilis ditemukan untuk judul ini.",
              )),
            ),
          );
        }
        return;
      }

      if (mounted) {
        setState(() {
          _streams = releases;
        });
        _show4kQualitySelectionDialog(releases);
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Gagal memuat rilis 4KHDHub: $e")),
        );
      }
    }
  }

  Future<void> _show4kQualitySelectionDialog(List<dynamic> releases) async {
    if (!mounted || releases.isEmpty) return;
    ScaffoldMessenger.of(context).clearSnackBars();

    await showDialog(
      context: context,
      builder: (dialogContext) {
        final screenWidth = MediaQuery.of(dialogContext).size.width;
        final isTv = screenWidth > 800;

        return Dialog(
          backgroundColor: const Color(0xFF141414),
          insetPadding: EdgeInsets.symmetric(
            horizontal: isTv ? screenWidth * 0.22 : 16,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: Colors.cyanAccent.withValues(alpha: 0.3), width: 1.2),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 560, maxWidth: 640),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Dialog Header
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.cyan.shade900.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.cyanAccent.withValues(alpha: 0.4)),
                        ),
                        child: const Icon(Icons.hd_rounded, color: Colors.cyanAccent, size: 24),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppLanguageService.tr(
                                en: "Select Video Quality & Release",
                                id: "Pilih Kualitas & Rilis Video",
                              ),
                              style: GoogleFonts.outfit(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              AppLanguageService.tr(
                                en: "Choose resolution according to your internet speed & device",
                                id: "Pilih resolusi & ukuran sesuai kecepatan internet Anda",
                              ),
                              style: GoogleFonts.outfit(
                                color: Colors.grey.shade400,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: Colors.grey, size: 20),
                        onPressed: () => Navigator.pop(dialogContext),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Divider(color: Color(0xFF282828), height: 1),
                  const SizedBox(height: 12),

                  // Releases List
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      physics: const BouncingScrollPhysics(),
                      itemCount: releases.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final rel = releases[index];
                        final quality = rel['quality']?.toString() ?? "HD";
                        final res = rel['resolution'] as int? ?? 1080;
                        final size = rel['size']?.toString() ?? "";
                        final codec = rel['codecName']?.toString() ?? "";
                        final filename = rel['filename']?.toString() ?? "";

                        final bool is4k = res >= 2160;
                        final bool is1080 = res == 1080;

                        final Color badgeColor = is4k
                            ? Colors.cyanAccent
                            : is1080
                                ? Colors.amberAccent
                                : Colors.greenAccent;
                        final Color badgeBg = is4k
                            ? Colors.cyan.shade900.withValues(alpha: 0.3)
                            : is1080
                                ? Colors.amber.shade900.withValues(alpha: 0.3)
                                : Colors.green.shade900.withValues(alpha: 0.3);

                        // Recommended label for reasonable sizes (e.g. 1080p or lightweight 4K)
                        final bool isRecommended = is1080 || (is4k && size.contains("GB") && (double.tryParse(size.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0) < 10);

                        return TvFocusableCard(
                          onTap: () {
                            Navigator.pop(dialogContext);
                            _playStream(rel);
                          },
                          borderRadius: BorderRadius.circular(12),
                          scaleFactor: 1.02,
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1C1C1C),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isRecommended
                                    ? Colors.cyanAccent.withValues(alpha: 0.4)
                                    : const Color(0xFF2C2C2C),
                                width: isRecommended ? 1.4 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                // Quality Indicator
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: badgeBg,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: badgeColor.withValues(alpha: 0.5)),
                                  ),
                                  child: Text(
                                    is4k ? "4K UHD" : is1080 ? "1080p" : "720p",
                                    style: GoogleFonts.outfit(
                                      color: badgeColor,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        spacing: 8,
                                        runSpacing: 4,
                                        children: [
                                          Text(
                                            quality,
                                            style: GoogleFonts.outfit(
                                              color: Colors.white,
                                              fontSize: 14,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          if (isRecommended)
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: Colors.teal.shade900.withValues(alpha: 0.7),
                                                borderRadius: BorderRadius.circular(4),
                                                border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.5), width: 0.8),
                                              ),
                                              child: Text(
                                                AppLanguageService.tr(en: "Recommended", id: "Direkomendasikan"),
                                                style: GoogleFonts.outfit(
                                                  color: Colors.tealAccent,
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        children: [
                                          if (size.isNotEmpty) ...[
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF282828),
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const Icon(Icons.sd_storage_outlined, size: 11, color: Colors.grey),
                                                  const SizedBox(width: 3),
                                                  Text(
                                                    size,
                                                    style: GoogleFonts.outfit(
                                                      color: Colors.grey.shade300,
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                          ],
                                          if (codec.isNotEmpty) ...[
                                            Text(
                                              codec,
                                              style: GoogleFonts.outfit(
                                                color: Colors.grey.shade400,
                                                fontSize: 11,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      if (filename.isNotEmpty) ...[
                                        const SizedBox(height: 3),
                                        Text(
                                          filename,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.outfit(
                                            color: Colors.grey.shade600,
                                            fontSize: 10,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Icon(Icons.play_circle_fill_rounded, color: Colors.cyanAccent, size: 28),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _showCompactLoadingDialog(String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 320),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            decoration: BoxDecoration(
              color: const Color(0xFF1C1C1E),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white12),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.6),
                  blurRadius: 20,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SpinKitRing(color: Colors.cyanAccent, size: 28.0, lineWidth: 2.8),
                const SizedBox(width: 16),
                Flexible(
                  child: Text(
                    message,
                    style: GoogleFonts.outfit(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _playStream(Map<String, dynamic> stream) async {
    if (_isAllMovieland || _isKissKh || _isDramacool || _isHdrezka || _isPusatFilm || _isJuraganFilm || _isSamehadaku || _isOtakudesu || _isAnichin || _isDracinSi || _isDrakorKita || _isSoraStream || _isIdlix) {
      final String streamUrl = (stream['resourceLink'] ?? stream['url'] ?? '').toString();
      if (streamUrl.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Stream URL is empty.')),
          );
        }
        return;
      }

      int nextSeason = _selectedSeasonNumber;
      int nextEpisode = _selectedEpisodeNumber + 1;
      bool hasNext = false;
      if (_isTvShow) {
        if (nextEpisode <= _episodesCount) {
          hasNext = true;
        } else {
          final nextSeasonIndex = _seasons.indexWhere((s) => (s['se'] ?? 0) == _selectedSeasonNumber + 1);
          if (nextSeasonIndex != -1) {
            nextSeason = _selectedSeasonNumber + 1;
            nextEpisode = 1;
            hasNext = true;
          }
        }
      }

      final captions = (stream['captions'] as List<dynamic>?) ?? const [];

      if (mounted) {
        final result = await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => PlayerScreen(
              streamUrl: streamUrl,
              title: _details?['title'] ?? _details?['subjectTitle'] ?? "Play Video",
              subjectId: _isTmdb ? widget.subjectId : _selectedSubjectId,
              provider: _isTmdb ? 'tmdb' : _activeProvider,
              season: _isTvShow ? _selectedSeasonNumber : 0,
              episode: _isTvShow ? _selectedEpisodeNumber : 0,
              captions: captions,
              coverUrl: _details?['cover']?['url'] ?? _details?['coverUrl'] ?? "",
              subjectType: _details?['subjectType'] ?? _details?['subject_type'] ?? 1,
              maxEpisodesInSeason: _episodesCount,
              hasNextEpisode: hasNext,
              nextEpisodeLabel: hasNext ? "S$nextSeason:E$nextEpisode" : null,
              onFetchNextEpisode: hasNext ? () => _fetchNextEpisodeStream(nextSeason, nextEpisode) : null,
              dubs: _dubs,
              currentAudioName: _selectedAudioName,
              availableStreams: _streams,
              currentStream: stream,
              seasons: _seasons,
              onSwitchAudio: _handleSwitchAudioInPlayer,
              onSwitchQuality: _handleSwitchQualityInPlayer,
              onSelectEpisode: _handleSelectEpisodeInPlayer,
            ),
          ),
        );

        if (mounted) {
          if (result is Map) {
            if (result['season'] != null && result['episode'] != null) {
              final s = result['season'] as int;
              final e = result['episode'] as int;
              if (s > 0 && e > 0 && (s != _selectedSeasonNumber || e != _selectedEpisodeNumber)) {
                setState(() {
                  _selectedSeasonNumber = s;
                  _selectedEpisodeNumber = e;
                });
              }
            }
            if (result['completed'] == true && _isTvShow && hasNext) {
              setState(() {
                _selectedSeasonNumber = nextSeason;
                _selectedEpisodeNumber = nextEpisode;
              });
            }
          }
          _checkProgress();
          _loadStreams();
        }
      }
      return;
    }

    if (_is4kHub) {
      _showCompactLoadingDialog(
        AppLanguageService.tr(
          en: "Resolving 4KHDHub CDN mirror...",
          id: "Menghubungkan ke mirror 4KHDHub...",
        ),
      );

      String? streamUrl;
      try {
        streamUrl = await _fourkApi.resolveReleaseStream(stream);
        if (streamUrl != null && streamUrl.isNotEmpty) {
          stream['provider'] = '4khdhub';
          stream['headers'] = {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
            'Referer': 'https://4khdhub.one/',
          };
        }
      } catch (e) {
        print("Error resolving stream: $e");
      }

      if (mounted) {
        Navigator.pop(context);
      }

      if (streamUrl == null || streamUrl.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLanguageService.tr(
                  en: "Mirror is dead or expired. Please try another quality/release.",
                  id: "Mirror tidak aktif / kadaluarsa. Silakan pilih rilis/kualitas lain.",
                ),
                style: GoogleFonts.outfit(color: Colors.white, fontSize: 13),
              ),
              duration: const Duration(seconds: 3),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              showCloseIcon: true,
              closeIconColor: Colors.white70,
              action: SnackBarAction(
                label: AppLanguageService.tr(en: "Close", id: "Tutup"),
                textColor: Colors.cyanAccent,
                onPressed: () {
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                },
              ),
            ),
          );

          // Re-open quality selector dialog after clearing snackbar so it doesn't linger
          Future.delayed(const Duration(milliseconds: 300), () {
            if (mounted) {
              ScaffoldMessenger.of(context).clearSnackBars();
              if (_streams.isNotEmpty) {
                _show4kQualitySelectionDialog(_streams);
              } else {
                _open4kQualitySelector();
              }
            }
          });
        }
        return;
      }

      int nextSeason = _selectedSeasonNumber;
      int nextEpisode = _selectedEpisodeNumber + 1;
      bool hasNext = false;
      if (_isTvShow) {
        if (nextEpisode <= _episodesCount) {
          hasNext = true;
        } else {
          final nextSeasonIndex = _seasons.indexWhere((s) => (s['se'] ?? 0) == _selectedSeasonNumber + 1);
          if (nextSeasonIndex != -1) {
            nextSeason = _selectedSeasonNumber + 1;
            nextEpisode = 1;
            hasNext = true;
          }
        }
      }

      final resolvedUrl = streamUrl;
      if (mounted) {
        final result = await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => PlayerScreen(
              streamUrl: resolvedUrl,
              title: _details?['title'] ?? _details?['subjectTitle'] ?? "Play Video",
              subjectId: _isTmdb ? widget.subjectId : _selectedSubjectId,
              provider: _isTmdb ? 'tmdb' : _activeProvider,
              season: _isTvShow ? _selectedSeasonNumber : 0,
              episode: _isTvShow ? _selectedEpisodeNumber : 0,
              captions: const [],
              coverUrl: _details?['cover']?['url'] ?? _details?['coverUrl'] ?? "",
              subjectType: _details?['subjectType'] ?? _details?['subject_type'] ?? 1,
              maxEpisodesInSeason: _episodesCount,
              hasNextEpisode: hasNext,
              nextEpisodeLabel: hasNext ? "S$nextSeason:E$nextEpisode" : null,
              onFetchNextEpisode: hasNext ? () => _fetchNextEpisodeStream(nextSeason, nextEpisode) : null,
              dubs: _dubs,
              currentAudioName: _selectedAudioName,
              availableStreams: _streams,
              currentStream: stream,
              seasons: _seasons,
              onSwitchAudio: _handleSwitchAudioInPlayer,
              onSwitchQuality: _handleSwitchQualityInPlayer,
              onSelectEpisode: _handleSelectEpisodeInPlayer,
            ),
          ),
        );

        if (mounted) {
          if (result is Map) {
            if (result['season'] != null && result['episode'] != null) {
              final s = result['season'] as int;
              final e = result['episode'] as int;
              if (s > 0 && e > 0 && (s != _selectedSeasonNumber || e != _selectedEpisodeNumber)) {
                setState(() {
                  _selectedSeasonNumber = s;
                  _selectedEpisodeNumber = e;
                });
              }
            }
            if (result['completed'] == true && _isTvShow && hasNext) {
              setState(() {
                _selectedSeasonNumber = nextSeason;
                _selectedEpisodeNumber = nextEpisode;
              });
            }
          }
          _loadStreams();
        }
      }
      return;
    }

    var streamUrl = (stream['resourceLink'] ?? stream['resource_link'] ?? stream['url'] ?? "").toString();
    var resourceId = stream['resourceId']?.toString() ?? stream['resource_id']?.toString() ?? "";

    if (streamUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Stream URL is empty.')),
      );
      return;
    }

    // MovieBox-TUI v0.1.27: Recover real signed stream if placeholder notice clip detected
    if (MovieBoxApiService.isDeprecationNoticeUrl(streamUrl)) {
      try {
        final recovered = await _api.recoverNoticeStream(
          subjectId: _selectedSubjectId,
          stream: stream,
        );
        if (recovered != null) {
          stream.addAll(recovered);
          streamUrl = (stream['resourceLink'] ?? stream['resource_link'] ?? stream['url'] ?? "").toString();
          resourceId = stream['resourceId']?.toString() ?? stream['resource_id']?.toString() ?? resourceId;
        }
      } catch (e) {
        debugPrint("Error recovering deprecation notice stream in _playStream: $e");
      }
    }

    // Show loading spinner while fetching subtitles
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(
        child: SpinKitRing(color: Colors.redAccent, size: 50.0),
      ),
    );

    // Collect all sibling subject IDs for cross-dub subtitle resolution
    final List<String> siblingIds = [widget.subjectId];
    for (final d in _dubs) {
      final sId = d['subjectId']?.toString() ?? '';
      if (sId.isNotEmpty && !siblingIds.contains(sId)) {
        siblingIds.add(sId);
      }
    }

    List<dynamic> captions = [];
    try {
      if (resourceId.isNotEmpty) {
        captions = await _api.getCleanExtCaptions(
          subjectId: _selectedSubjectId,
          resourceId: resourceId,
          siblingSubjectIds: siblingIds,
          se: _isTvShow ? _selectedSeasonNumber : 0,
          ep: _isTvShow ? _selectedEpisodeNumber : 0,
        );
      }
    } catch (e) {
      print("Failed to load subtitles: $e");
    }

    // Dismiss spinner
    if (mounted) {
      Navigator.pop(context);
    }

    // Compute next episode availability
    int nextSeason = _selectedSeasonNumber;
    int nextEpisode = _selectedEpisodeNumber + 1;
    bool hasNext = false;

    if (_isTvShow) {
      if (nextEpisode <= _episodesCount) {
        hasNext = true;
      } else {
        final nextSeasonIndex = _seasons.indexWhere((s) => (s['se'] ?? 0) == _selectedSeasonNumber + 1);
        if (nextSeasonIndex != -1) {
          nextSeason = _selectedSeasonNumber + 1;
          nextEpisode = 1;
          hasNext = true;
        }
      }
    }

    if (mounted) {
      final result = await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => PlayerScreen(
            streamUrl: streamUrl,
            title: _details?['title'] ?? _details?['subjectTitle'] ?? "Play Video",
            subjectId: _isTmdb ? widget.subjectId : _selectedSubjectId,
            provider: _isTmdb ? 'tmdb' : _activeProvider,
            season: _isTvShow ? _selectedSeasonNumber : 0,
            episode: _isTvShow ? _selectedEpisodeNumber : 0,
            captions: captions,
            coverUrl: _details?['cover']?['url'] ?? _details?['coverUrl'] ?? "",
            subjectType: _details?['subjectType'] ?? _details?['subject_type'] ?? 1,
            maxEpisodesInSeason: _episodesCount,
            hasNextEpisode: hasNext,
            nextEpisodeLabel: hasNext ? "S$nextSeason:E$nextEpisode" : null,
            onFetchNextEpisode: hasNext ? () => _fetchNextEpisodeStream(nextSeason, nextEpisode) : null,
            dubs: _dubs,
            currentAudioName: _selectedAudioName,
            availableStreams: _streams,
            currentStream: stream,
            seasons: _seasons,
            onSwitchAudio: _handleSwitchAudioInPlayer,
            onSwitchQuality: _handleSwitchQualityInPlayer,
            onSelectEpisode: _handleSelectEpisodeInPlayer,
          ),
        ),
      );

      if (mounted) {
        if (result is Map) {
          if (result['season'] != null && result['episode'] != null) {
            final s = result['season'] as int;
            final e = result['episode'] as int;
            if (s > 0 && e > 0 && (s != _selectedSeasonNumber || e != _selectedEpisodeNumber)) {
              setState(() {
                _selectedSeasonNumber = s;
                _selectedEpisodeNumber = e;
              });
            }
          }
          if (result['completed'] == true && _isTvShow && hasNext) {
            setState(() {
              _selectedSeasonNumber = nextSeason;
              _selectedEpisodeNumber = nextEpisode;
            });
          }
        }
        _checkProgress();
        _loadStreams();
      }
    }
  }

  String _getDownloadId({int? season, int? episode}) {
    final sId = _isTmdb ? _selectedSubjectId : widget.subjectId;
    final se = season ?? (_isTvShow ? _selectedSeasonNumber : 0);
    final ep = episode ?? (_isTvShow ? _selectedEpisodeNumber : 0);
    if (se > 0 || ep > 0) {
      return "${sId}_s${se}_e$ep";
    }
    return sId;
  }

  void _handleDownloadAction({int? season, int? episode}) {
    final dId = _getDownloadId(season: season, episode: episode);
    final item = _downloadService.getItem(dId);

    if (item != null && item.status == DownloadStatus.completed) {
      // Offline play
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => PlayerScreen(
            streamUrl: item.filePath,
            title: item.title,
            subjectId: widget.subjectId,
            provider: widget.provider,
            season: item.season,
            episode: item.episode,
            coverUrl: item.coverUrl,
          ),
        ),
      );
      return;
    }

    if (item != null && item.status == DownloadStatus.downloading) {
      showDialog(
        context: context,
        builder: (dialogCtx) => AlertDialog(
          backgroundColor: const Color(0xFF1C1C1C),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.downloading_rounded, color: Colors.cyanAccent, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  AppLanguageService.tr(en: "Download in Progress", id: "Sedang Mengunduh"),
                  style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "${item.title} (${item.quality})",
                style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
              ),
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: item.progress > 0 ? item.progress : null,
                minHeight: 6,
                backgroundColor: const Color(0xFF333333),
                valueColor: const AlwaysStoppedAnimation<Color>(Colors.redAccent),
              ),
              const SizedBox(height: 8),
              Text(
                "${(item.progress * 100).toStringAsFixed(1)}% • ${DownloadService.formatBytes(item.downloadedBytes)} / ${item.totalBytes > 0 ? DownloadService.formatBytes(item.totalBytes) : '...'}",
                style: GoogleFonts.outfit(color: Colors.grey.shade400, fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogCtx);
                _downloadService.pauseDownload(item.id);
              },
              child: Text(
                AppLanguageService.tr(en: "Pause", id: "Jeda"),
                style: GoogleFonts.outfit(color: Colors.amberAccent),
              ),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(dialogCtx);
                _downloadService.cancelDownload(item.id);
              },
              child: Text(
                AppLanguageService.tr(en: "Cancel Download", id: "Batalkan Unduhan"),
                style: GoogleFonts.outfit(color: Colors.redAccent),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent.shade700,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () => Navigator.pop(dialogCtx),
              child: Text(
                AppLanguageService.tr(en: "Close", id: "Tutup"),
                style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      );
      return;
    }

    if (item != null && item.status == DownloadStatus.paused) {
      _downloadService.resumeDownload(item.id);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLanguageService.tr(en: "Resuming download...", id: "Melanjutkan unduhan..."),
            style: GoogleFonts.outfit(),
          ),
          backgroundColor: const Color(0xFF222222),
        ),
      );
      return;
    }

    _openDownloadQualityDialog(season: season, episode: episode);
  }

  Future<void> _openDownloadQualityDialog({int? season, int? episode}) async {
    final isTv = _isTvShow;
    final se = season ?? (isTv ? _selectedSeasonNumber : 0);
    final ep = episode ?? (isTv ? _selectedEpisodeNumber : 0);
    final dId = _getDownloadId(season: se, episode: ep);

    final movieTitle = _details?['title'] ?? _details?['subjectTitle'] ?? "Movie";
    final itemTitle = isTv ? "$movieTitle - S${se}E$ep" : movieTitle;
    final coverUrl = _details?['cover']?['url'] ?? _details?['coverUrl'] ?? "";

    if (_is4kHub) {
      List<dynamic> releases = [];
      if (_streams.isNotEmpty && (!isTv || (_selectedSeasonNumber == se && _selectedEpisodeNumber == ep))) {
        releases = _streams;
      } else {
        _showCompactLoadingDialog(
          AppLanguageService.tr(
            en: "Fetching download links...",
            id: "Mengambil daftar link unduhan...",
          ),
        );

        try {
          final targetId = _isTmdb ? _selectedSubjectId : widget.subjectId;
          releases = await _fourkApi.getReleases(
            targetId,
            rawHtml: _details?['rawHtml'],
            season: se,
            episode: ep,
          );
        } catch (_) {}

        if (mounted) Navigator.pop(context);
      }

      if (releases.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLanguageService.tr(
                  en: "No download links available for this title.",
                  id: "Tidak ada link unduhan tersedia untuk judul ini.",
                ),
              ),
            ),
          );
        }
        return;
      }

      if (!mounted) return;

      showDialog(
        context: context,
        builder: (dialogContext) {
          return Dialog(
            backgroundColor: const Color(0xFF141414),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: Colors.cyanAccent.withValues(alpha: 0.3), width: 1.2),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 520, maxWidth: 600),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.cyan.shade900.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.cyanAccent.withValues(alpha: 0.4)),
                          ),
                          child: const Icon(Icons.download_rounded, color: Colors.cyanAccent, size: 24),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                AppLanguageService.tr(en: "Download Offline Video", id: "Unduh Video Offline"),
                                style: GoogleFonts.outfit(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                              ),
                              Text(
                                itemTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.outfit(color: Colors.grey.shade400, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.grey),
                          onPressed: () => Navigator.pop(dialogContext),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Expanded(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: releases.length,
                        itemBuilder: (ctx, i) {
                          final rel = releases[i];
                          final quality = rel['quality'] ?? "HD";
                          final size = rel['size'] ?? "";
                          final filename = rel['filename'] ?? "";

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10.0),
                            child: TvFocusableCard(
                              onTap: () async {
                                Navigator.pop(dialogContext);

                                _showCompactLoadingDialog(
                                  AppLanguageService.tr(
                                    en: "Connecting to 4KHDHub download mirror...",
                                    id: "Menghubungkan ke mirror download 4KHDHub...",
                                  ),
                                );

                                String? resolvedUrl;
                                try {
                                  resolvedUrl = await _fourkApi.resolveReleaseStream(rel);
                                } catch (_) {}

                                if (mounted) Navigator.pop(context);

                                if (resolvedUrl != null && resolvedUrl.isNotEmpty) {
                                  await _downloadService.startDownload(
                                    id: dId,
                                    title: itemTitle,
                                    coverUrl: coverUrl,
                                    streamUrl: resolvedUrl,
                                    quality: quality,
                                    provider: '4khdhub',
                                    season: se,
                                    episode: ep,
                                  );

                                  if (mounted) {
                                    ScaffoldMessenger.of(context).hideCurrentSnackBar();
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          AppLanguageService.tr(
                                            en: "Download started! Track progress in Downloads tab.",
                                            id: "Unduhan dimulai! Pantau progres di tab Unduhan.",
                                          ),
                                          style: GoogleFonts.outfit(),
                                        ),
                                        backgroundColor: const Color(0xFF1E1E1E),
                                        behavior: SnackBarBehavior.floating,
                                        duration: const Duration(seconds: 2),
                                      ),
                                    );
                                  }
                                } else {
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          AppLanguageService.tr(
                                            en: "Download link expired or unavailable. Try another quality.",
                                            id: "Link unduhan tidak tersedia / kadaluarsa. Coba kualitas lain.",
                                          ),
                                        ),
                                      ),
                                    );
                                  }
                                }
                              },
                              borderRadius: BorderRadius.circular(12),
                              scaleFactor: 1.02,
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF1E1E1E),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFF333333)),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: Colors.cyan.shade900.withValues(alpha: 0.6),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        quality,
                                        style: GoogleFonts.outfit(color: Colors.cyanAccent, fontWeight: FontWeight.bold, fontSize: 13),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            filename.isNotEmpty ? filename : itemTitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.outfit(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                                          ),
                                          if (size.isNotEmpty) ...[
                                            const SizedBox(height: 3),
                                            Text(
                                              "Ukuran: $size",
                                              style: GoogleFonts.outfit(color: Colors.grey.shade400, fontSize: 11),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const Icon(Icons.download_rounded, color: Colors.cyanAccent, size: 24),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
      return;
    }

    // MovieBox: Fetch streams for target resolutions
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(
        child: SpinKitRing(color: Colors.redAccent, size: 48.0),
      ),
    );

    List<dynamic> targetStreams = [];
    try {
      final List<int> targetResolutions = [1080, 720, 480, 360];
      final List<dynamic> combinedList = [];

      for (int i = 0; i < targetResolutions.length; i += 2) {
        final batch = targetResolutions.sublist(
          i,
          i + 2 > targetResolutions.length ? targetResolutions.length : i + 2,
        );

        final batchResults = await Future.wait(batch.map((res) {
          return _api.getResources(
            subjectId: _selectedSubjectId,
            se: se,
            ep: ep,
            resolution: res,
          ).catchError((e) => <String, dynamic>{});
        }));

        for (final resData in batchResults) {
          final List<dynamic> fileList = resData['list'] ?? [];
          combinedList.addAll(fileList);
        }
      }

      List<dynamic> filteredList = combinedList;
      if (isTv) {
        filteredList = combinedList.where((item) {
          final itemSe = int.tryParse(item['se']?.toString() ?? '') ?? 0;
          final itemEp = int.tryParse(item['ep']?.toString() ?? '') ?? 0;
          return itemSe == se && itemEp == ep;
        }).toList();
      }

      final Map<String, dynamic> uniqueStreams = {};
      for (final item in filteredList) {
        final id = item['resourceId']?.toString() ?? item['resource_id']?.toString() ?? '';
        final res = item['resolution']?.toString() ?? '';
        final codec = item['codecName']?.toString() ?? item['codec_name']?.toString() ?? '';
        final link = item['resourceLink']?.toString() ?? item['resource_link']?.toString() ?? '';
        final key = id.isNotEmpty ? "${id}_${res}_$codec" : "${link}_${res}_$codec";
        uniqueStreams[key] = item;
      }
      targetStreams = uniqueStreams.values.toList();
    } catch (_) {}

    if (mounted) Navigator.pop(context);

    if (targetStreams.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLanguageService.tr(
                en: "No download streams found for this selection.",
                id: "Tidak ada stream unduhan ditemukan untuk pilihan ini.",
              ),
            ),
          ),
        );
      }
      return;
    }

    final Map<int, dynamic> bestPerRes = {};
    for (final st in targetStreams) {
      final res = int.tryParse(st['resolution']?.toString() ?? '') ?? 0;
      if (res > 0) {
        final existing = bestPerRes[res];
        if (existing == null) {
          bestPerRes[res] = st;
        } else {
          final codecA = (st['codecName'] ?? st['codec_name'] ?? "").toString().toLowerCase();
          final isHevcA = codecA.contains('hevc') || codecA.contains('h265');
          if (!isHevcA) {
            bestPerRes[res] = st;
          }
        }
      }
    }

    final sortedResolutions = bestPerRes.keys.toList()..sort((a, b) => b.compareTo(a));

    if (!mounted) return;

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return Dialog(
          backgroundColor: const Color(0xFF141414),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: Colors.redAccent.withValues(alpha: 0.3), width: 1.2),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 480, maxWidth: 540),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.red.shade900.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.redAccent.withValues(alpha: 0.4)),
                        ),
                        child: const Icon(Icons.download_rounded, color: Colors.redAccent, size: 24),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppLanguageService.tr(en: "Download Movie / Episode", id: "Pilih Resolusi Unduhan"),
                              style: GoogleFonts.outfit(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                            ),
                            Text(
                              itemTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.outfit(color: Colors.grey.shade400, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.grey),
                        onPressed: () => Navigator.pop(dialogCtx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Flexible(
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: sortedResolutions.map((res) {
                          final streamData = bestPerRes[res];
                          final rawSize = int.tryParse(streamData['size']?.toString() ?? '0') ?? 0;
                          final sizeFormatted = rawSize > 0 ? DownloadService.formatBytes(rawSize) : "";
                          final isRecommended = res == 720;
                          final label = res >= 1080 ? "Full HD" : (res == 720 ? "HD" : "SD");

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10.0),
                            child: TvFocusableCard(
                              onTap: () async {
                                Navigator.pop(dialogCtx);
                                final streamUrl = streamData['resourceLink'] ?? streamData['resource_link'] ?? "";
                                if (streamUrl.isEmpty) return;

                                Map<String, String>? streamHeaders;
                                final streamLower = streamUrl.toLowerCase();
                                final isDash = MovieBoxApiService.isValidDashPath(streamLower) ||
                                    ((streamData['format'] ?? '').toString().toUpperCase() == 'DASH' && !streamLower.contains('/hls/'));
                                if (streamData['headers'] is Map) {
                                  streamHeaders = Map<String, String>.from(streamData['headers']);
                                } else {
                                  final signCookie = streamData['signCookie']?.toString();
                                  if (isDash && signCookie != null && signCookie.isNotEmpty) {
                                    streamHeaders = {
                                      'User-Agent': 'ExoPlayer/2.18.1 (Linux; Android 11)',
                                      'Referer': RemoteConfigService.instance.movieboxStreamReferer,
                                      'Cookie': signCookie.trim(),
                                    };
                                  } else {
                                    streamHeaders = {
                                      'User-Agent': 'ExoPlayer/2.18.1 (Linux; Android 11)',
                                    };
                                  }
                                }

                                // MovieBox-TUI v0.1.27: Direct MP4 CDNs reject requests with DASH Referer or Cookies
                                // with HTTP 429 rate limiting. Strip Referer and Cookie completely on direct MP4s.
                                if (!isDash && streamHeaders != null) {
                                  streamHeaders.remove('Referer');
                                  streamHeaders.remove('referer');
                                  streamHeaders.remove('Cookie');
                                  streamHeaders.remove('cookie');
                                }

                                await _downloadService.startDownload(
                                  id: dId,
                                  title: itemTitle,
                                  coverUrl: coverUrl,
                                  streamUrl: streamUrl,
                                  quality: "${res}p",
                                  provider: 'moviebox',
                                  season: se,
                                  episode: ep,
                                  headers: streamHeaders,
                                );

                                if (mounted) {
                                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        AppLanguageService.tr(
                                          en: "Download started (${res}p)! Track progress in Downloads tab.",
                                          id: "Unduhan dimulai (${res}p)! Cek progres di tab Unduhan.",
                                        ),
                                        style: GoogleFonts.outfit(),
                                      ),
                                      backgroundColor: const Color(0xFF1E1E1E),
                                      behavior: SnackBarBehavior.floating,
                                      duration: const Duration(seconds: 2),
                                    ),
                                  );
                                }
                              },
                              borderRadius: BorderRadius.circular(12),
                              scaleFactor: 1.02,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF1E1E1E),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isRecommended ? Colors.tealAccent.withValues(alpha: 0.6) : const Color(0xFF333333),
                                    width: isRecommended ? 1.5 : 1.0,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: res >= 1080
                                            ? Colors.blue.shade900.withValues(alpha: 0.6)
                                            : (res == 720
                                                ? Colors.teal.shade900.withValues(alpha: 0.6)
                                                : Colors.grey.shade800),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        "${res}p",
                                        style: GoogleFonts.outfit(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Wrap(
                                            crossAxisAlignment: WrapCrossAlignment.center,
                                            spacing: 8,
                                            runSpacing: 4,
                                            children: [
                                              Text(
                                                "${res}p $label",
                                                style: GoogleFonts.outfit(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                                              ),
                                              if (isRecommended)
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: Colors.teal.shade900.withValues(alpha: 0.7),
                                                    borderRadius: BorderRadius.circular(4),
                                                  ),
                                                  child: Text(
                                                    AppLanguageService.tr(en: "Best for TV", id: "Hemat Memori TV"),
                                                    style: GoogleFonts.outfit(color: Colors.tealAccent, fontSize: 9, fontWeight: FontWeight.bold),
                                                  ),
                                                ),
                                            ],
                                          ),
                                          if (sizeFormatted.isNotEmpty) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              "Ukuran file: ~$sizeFormatted",
                                              style: GoogleFonts.outfit(color: Colors.grey.shade400, fontSize: 11),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const Icon(Icons.download_rounded, color: Colors.redAccent, size: 24),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeroDownloadButton(bool isTv, {bool isMobile = false}) {
    return ValueListenableBuilder<List<DownloadItem>>(
      valueListenable: _downloadService.downloadsNotifier,
      builder: (context, downloadItems, _) {
        final dId = _getDownloadId();
        final item = _downloadService.getItem(dId);

        final isCompleted = item?.status == DownloadStatus.completed;
        final isDownloading = item?.status == DownloadStatus.downloading;

        String btnLabel = AppLanguageService.tr(en: "Download", id: "Unduh");
        IconData btnIcon = Icons.download_rounded;
        Color btnBorderColor = Colors.white24;
        Color btnIconColor = Colors.white;

        if (isCompleted) {
          btnLabel = AppLanguageService.tr(en: "Watch Offline", id: "Putar Offline");
          btnIcon = Icons.offline_pin_rounded;
          btnBorderColor = Colors.tealAccent;
          btnIconColor = Colors.tealAccent;
        } else if (isDownloading) {
          final pct = (item!.progress * 100).toInt();
          btnLabel = "$pct% Unduh";
          btnIcon = Icons.hourglass_top_rounded;
          btnBorderColor = Colors.amberAccent;
          btnIconColor = Colors.amberAccent;
        }

        return TvFocusableCard(
          onTap: () => _handleDownloadAction(),
          borderRadius: BorderRadius.circular(isMobile ? 12 : 14),
          scaleFactor: 1.05,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: isMobile ? 14 : 24,
              vertical: isMobile ? 14 : 16,
            ),
            decoration: BoxDecoration(
              color: isCompleted ? Colors.teal.shade900.withValues(alpha: 0.6) : const Color(0xFF1A1A1A),
              borderRadius: BorderRadius.circular(isMobile ? 12 : 14),
              border: Border.all(color: btnBorderColor, width: 1.5),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isDownloading)
                  SizedBox(
                    width: isMobile ? 18 : 22,
                    height: isMobile ? 18 : 22,
                    child: SpinKitRing(color: Colors.amberAccent, size: isMobile ? 16 : 18),
                  )
                else
                  Icon(btnIcon, color: btnIconColor, size: isMobile ? 20 : 24),
                const SizedBox(width: 8),
                Text(
                  btnLabel,
                  style: GoogleFonts.outfit(
                    color: Colors.white,
                    fontSize: isMobile ? 13 : 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildEpisodeDownloadButton(int epNum, bool isTv) {
    return ValueListenableBuilder<List<DownloadItem>>(
      valueListenable: _downloadService.downloadsNotifier,
      builder: (context, downloadItems, _) {
        final dId = _getDownloadId(episode: epNum);
        final item = _downloadService.getItem(dId);

        final isCompleted = item?.status == DownloadStatus.completed;
        final isDownloading = item?.status == DownloadStatus.downloading;

        return TvFocusableCard(
          onTap: () => _handleDownloadAction(episode: epNum),
          borderRadius: BorderRadius.circular(8),
          scaleFactor: 1.1,
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: isCompleted
                  ? Colors.teal.shade900.withValues(alpha: 0.5)
                  : const Color(0xFF222222),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isCompleted ? Colors.tealAccent : const Color(0xFF333333),
              ),
            ),
            child: isDownloading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: SpinKitRing(color: Colors.amberAccent, size: 16),
                  )
                : Icon(
                    isCompleted ? Icons.check_circle_rounded : Icons.download_rounded,
                    color: isCompleted ? Colors.tealAccent : Colors.white70,
                    size: 18,
                  ),
          ),
        );
      },
    );
  }

  Widget _buildEpisodePlayButton(int epNum, bool isTv, bool isSelected) {
    return TvFocusableCard(
      onTap: () => _playEpisode(_selectedSeasonNumber, epNum),
      borderRadius: BorderRadius.circular(8),
      scaleFactor: 1.1,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: isSelected ? Colors.redAccent : const Color(0xFF222222),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? Colors.redAccent : const Color(0xFF333333),
          ),
        ),
        child: Icon(
          Icons.play_arrow_rounded,
          color: isSelected ? Colors.white : Colors.white70,
          size: 18,
        ),
      ),
    );
  }

  Widget _buildBadge(String label, Color color, {required bool isTv}) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isTv ? 12 : 8,
        vertical: isTv ? 4 : 2,
      ),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        border: Border.all(color: color, width: 1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: GoogleFonts.outfit(
          fontSize: isTv ? 14 : 12,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    );
  }
  Color _getProviderColor(String prov) {
    switch (prov) {
      case 'pusatfilm':
        return Colors.deepOrangeAccent;
      case 'juraganfilm':
        return Colors.indigoAccent;
      case 'samehadaku':
        return Colors.orangeAccent;
      case 'otakudesu':
        return Colors.redAccent;
      case 'anichin':
        return Colors.tealAccent;
      case 'dracinsi':
        return Colors.lightBlueAccent;
      case 'drakorkita':
        return Colors.purpleAccent;
      case 'sorastream':
        return Colors.cyanAccent;
      case '4khdhub':
        return Colors.cyanAccent;
      case 'allmovieland':
        return Colors.amberAccent;
      case 'kisskh':
        return Colors.purpleAccent;
      case 'dramacool':
        return Colors.tealAccent;
      case 'hdrezka':
        return Colors.orangeAccent;
      case 'dramachi':
        return Colors.pinkAccent;
      case 'moviebox':
      default:
        return Colors.redAccent;
    }
  }

  IconData _getProviderIcon(String prov) {
    switch (prov) {
      case 'pusatfilm':
        return Icons.subtitles_rounded;
      case 'juraganfilm':
        return Icons.movie_filter_rounded;
      case 'samehadaku':
        return Icons.animation_rounded;
      case 'otakudesu':
        return Icons.live_tv_rounded;
      case 'anichin':
        return Icons.play_circle_outline_rounded;
      case 'dracinsi':
        return Icons.tv_rounded;
      case 'drakorkita':
        return Icons.favorite_rounded;
      case 'sorastream':
        return Icons.cloud_download_rounded;
      case '4khdhub':
        return Icons.hd_outlined;
      case 'allmovieland':
        return Icons.stream_outlined;
      case 'kisskh':
        return Icons.stars_rounded;
      case 'dramacool':
        return Icons.local_play_rounded;
      case 'hdrezka':
        return Icons.ondemand_video_rounded;
      case 'dramachi':
        return Icons.video_library_outlined;
      case 'moviebox':
      default:
        return Icons.movie_outlined;
    }
  }

  Widget _buildSourceDropdown({required bool isTv}) {
    if (!_isTmdb || _resolvedSources.isEmpty) return const SizedBox.shrink();

    final activeColor = _getProviderColor(_activeProvider);
    final activeIcon = _getProviderIcon(_activeProvider);
    final hasActive = _resolvedSources.any((s) => s['provider'] == _activeProvider);
    final selectedValue = hasActive
        ? _activeProvider
        : (_resolvedSources.isNotEmpty ? _resolvedSources.first['provider'] as String : null);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isTv ? 14 : 10,
        vertical: isTv ? 4 : 2,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFF181818),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: activeColor.withValues(alpha: 0.5),
          width: 1.2,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(activeIcon, color: activeColor, size: isTv ? 18 : 15),
          const SizedBox(width: 8),
          Text(
            AppLanguageService.tr(en: "Source: ", id: "Sumber: "),
            style: GoogleFonts.outfit(
              color: Colors.grey.shade400,
              fontSize: isTv ? 13 : 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          Theme(
            data: Theme.of(context).copyWith(
              canvasColor: const Color(0xFF1E1E1E),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: selectedValue,
                isDense: true,
                dropdownColor: const Color(0xFF1C1C1E),
                borderRadius: BorderRadius.circular(12),
                icon: const Icon(Icons.arrow_drop_down, color: Colors.white70, size: 20),
                style: GoogleFonts.outfit(
                  color: Colors.white,
                  fontSize: isTv ? 13 : 12,
                  fontWeight: FontWeight.bold,
                ),
                items: _resolvedSources.map((source) {
                  final prov = source['provider'] as String;
                  final label = source['label'] as String;
                  final color = _getProviderColor(prov);
                  final icon = _getProviderIcon(prov);
                  return DropdownMenuItem<String>(
                    value: prov,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, color: color, size: isTv ? 16 : 14),
                        const SizedBox(width: 8),
                        Text(
                          label,
                          style: GoogleFonts.outfit(
                            color: Colors.white,
                            fontSize: isTv ? 13 : 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
                onChanged: (newProv) {
                  if (newProv == null || newProv == _activeProvider) return;
                  final selected = _resolvedSources.firstWhere(
                    (s) => s['provider'] == newProv,
                    orElse: () => _resolvedSources.first,
                  );
                  _activateResolvedSource(selected);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderSection({required bool isTv}) {
    final title = _details?['title'] ?? _details?['subjectTitle'] ?? "Untitled";
    final desc = _details?['description'] ?? "No description available.";
    final releaseDate = _details?['releaseDate'] ?? _details?['release_date'] ?? "-";
    final rating = _details?['imdbRatingValue'] ?? _details?['imdbRate'] ?? "-";
    final coverUrl = _details?['cover']?['url'] ?? _details?['coverUrl'] ?? "";

    final isWatched = _savedProgressMs > 5000;
    final resumeText = _formatDurationMs(_savedProgressMs);

    final playBtnText = _noStreamingSourcesFound
        ? AppLanguageService.tr(
            en: "In Theaters · Streaming Unavailable",
            id: "Tayang di Bioskop · Belum Tersedia",
          )
        : (_isTvShow
            ? (isWatched
                ? AppLanguageService.tr(
                    en: "Resume S$_selectedSeasonNumber:E$_selectedEpisodeNumber ($resumeText)",
                    id: "Lanjutkan S$_selectedSeasonNumber:E$_selectedEpisodeNumber ($resumeText)",
                  )
                : AppLanguageService.tr(
                    en: "Play S$_selectedSeasonNumber:E$_selectedEpisodeNumber",
                    id: "Putar S$_selectedSeasonNumber:E$_selectedEpisodeNumber",
                  ))
            : (isWatched
                ? AppLanguageService.tr(
                    en: "Resume Movie ($resumeText)",
                    id: "Lanjutkan Menonton ($resumeText)",
                  )
                : AppLanguageService.tr(
                    en: "Play Movie",
                    id: "Putar Film",
                  )));

    return Container(
      padding: EdgeInsets.symmetric(horizontal: isTv ? 32 : 20, vertical: 20),
      child: isTv
          // TV 2-Column Hero Layout
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Left: Poster Card
                if (coverUrl.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      width: 200,
                      height: 300,
                      color: const Color(0xFF1E1E1E),
                      child: Image.network(
                        coverUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (ctx, err, stack) => const Icon(Icons.movie, size: 60, color: Colors.white24),
                      ),
                    ),
                  ),
                const SizedBox(width: 32),
                // Right: Details & Play Action
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.outfit(
                          fontSize: 34,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 12),
                      // Badges
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (_isTmdb)
                            _buildBadge("TMDB · Trending", Colors.amberAccent, isTv: isTv)
                          else if (_is4kHub)
                            _buildBadge("4KHDHub · 4K UHD", Colors.cyanAccent, isTv: isTv),
                          if (_is4kHub && _details?['imdbRating'] != null && _details!['imdbRating'].isNotEmpty)
                            _buildBadge("★ ${_details!['imdbRating']}", Colors.amber, isTv: isTv)
                          else if (!_is4kHub && rating != "-")
                            _buildBadge("★ IMDb $rating", Colors.amber, isTv: isTv),
                          _buildBadge(_isTvShow ? "TV Series" : "Movie", Colors.redAccent, isTv: isTv),
                          if (_details?['year'] != null)
                            _buildBadge("${_details!['year']}", Colors.grey, isTv: isTv)
                          else
                            _buildBadge(releaseDate.toString().split('-')[0], Colors.grey, isTv: isTv),
                          if (_isTvShow && _seasons.isNotEmpty)
                            _buildBadge("${_seasons.length} Seasons", Colors.white70, isTv: isTv),
                        ],
                      ),
                      const SizedBox(height: 16),
                      // Description
                      Text(
                        desc,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.outfit(
                          color: Colors.grey.shade300,
                          fontSize: 15,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 20),
                      // TMDB Resolving Indicator
                      if (_isTmdb && _isResolvingSources) ...[
                        Row(
                          children: [
                            const SpinKitRing(color: Colors.redAccent, size: 16),
                            const SizedBox(width: 10),
                            Text(
                              AppLanguageService.tr(
                                en: "Searching streaming sources (MovieBox & 4KHDHub)...",
                                id: "Mencari sumber streaming (MovieBox & 4KHDHub)...",
                              ),
                              style: GoogleFonts.outfit(color: Colors.grey.shade400, fontSize: 13),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                      ],
                      // TMDB Resolved Sources Dropdown
                      if (_isTmdb && _resolvedSources.isNotEmpty) ...[
                        _buildSourceDropdown(isTv: isTv),
                        const SizedBox(height: 16),
                      ],
                      // Main Hero Play Button Row
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TvFocusableCard(
                              onTap: () {
                                if (_noStreamingSourcesFound) {
                                  _showUnavailableDialog();
                                  return;
                                }
                                _playEpisode(_selectedSeasonNumber, _selectedEpisodeNumber);
                              },
                              borderRadius: BorderRadius.circular(14),
                              scaleFactor: 1.05,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                                decoration: BoxDecoration(
                                  gradient: _noStreamingSourcesFound
                                      ? const LinearGradient(
                                          colors: [Color(0xFF333333), Color(0xFF222222)],
                                        )
                                      : const LinearGradient(
                                          colors: [Color(0xFFE50914), Color(0xFFB81D24)],
                                        ),
                                  borderRadius: BorderRadius.circular(14),
                                  boxShadow: _noStreamingSourcesFound
                                      ? null
                                      : [
                                          BoxShadow(
                                            color: Colors.redAccent.withValues(alpha: 0.4),
                                            blurRadius: 16,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _noStreamingSourcesFound ? Icons.schedule_rounded : Icons.play_arrow_rounded,
                                      color: Colors.white,
                                      size: 32,
                                    ),
                                    const SizedBox(width: 12),
                                    Flexible(
                                      child: Text(
                                        playBtnText,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.outfit(
                                          color: Colors.white,
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (_is4kHub) ...[
                              const SizedBox(width: 16),
                              TvFocusableCard(
                                onTap: () => _open4kQualitySelector(),
                                borderRadius: BorderRadius.circular(14),
                                scaleFactor: 1.05,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF1A1A1A),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: Colors.cyanAccent.withValues(alpha: 0.5), width: 1.5),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.tune_rounded, color: Colors.cyanAccent, size: 26),
                                      const SizedBox(width: 10),
                                      Text(
                                        AppLanguageService.tr(en: "Select Quality", id: "Pilih Kualitas"),
                                        style: GoogleFonts.outfit(
                                          color: Colors.white,
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(width: 16),
                            _buildHeroDownloadButton(isTv),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            )
          // Mobile Layout
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (coverUrl.isNotEmpty)
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        width: 150,
                        height: 220,
                        child: Image.network(
                          coverUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (ctx, err, stack) => const Icon(Icons.movie, size: 50, color: Colors.white24),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                Text(
                  title,
                  style: GoogleFonts.outfit(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (_isTmdb)
                      _buildBadge("TMDB · Trending", Colors.amberAccent, isTv: isTv)
                    else if (_is4kHub)
                      _buildBadge("4KHDHub · 4K UHD", Colors.cyanAccent, isTv: isTv),
                    if (_is4kHub && _details?['imdbRating'] != null && _details!['imdbRating'].isNotEmpty)
                      _buildBadge("★ ${_details!['imdbRating']}", Colors.amber, isTv: isTv)
                    else if (!_is4kHub && rating != "-")
                      _buildBadge("★ IMDb $rating", Colors.amber, isTv: isTv),
                    _buildBadge(_isTvShow ? "TV Series" : "Movie", Colors.redAccent, isTv: isTv),
                    if (_details?['year'] != null)
                      _buildBadge("${_details!['year']}", Colors.grey, isTv: isTv)
                    else
                      _buildBadge(releaseDate.toString().split('-')[0], Colors.grey, isTv: isTv),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  desc,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.outfit(
                    color: Colors.grey.shade400,
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 16),
                // TMDB Resolving Indicator (Mobile)
                if (_isTmdb && _isResolvingSources) ...[
                  Row(
                    children: [
                      const SpinKitRing(color: Colors.redAccent, size: 14),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          AppLanguageService.tr(
                            en: "Searching sources (MovieBox & 4KHDHub)...",
                            id: "Mencari sumber streaming...",
                          ),
                          style: GoogleFonts.outfit(color: Colors.grey.shade400, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                // TMDB Resolved Sources Dropdown (Mobile)
                if (_isTmdb && _resolvedSources.isNotEmpty) ...[
                  _buildSourceDropdown(isTv: isTv),
                  const SizedBox(height: 16),
                ],
                // Play Button & Quality Button Row
                Row(
                  children: [
                    Expanded(
                      flex: _is4kHub ? 7 : 1,
                      child: TvFocusableCard(
                        onTap: () {
                          if (_noStreamingSourcesFound) {
                            _showUnavailableDialog();
                            return;
                          }
                          _playEpisode(_selectedSeasonNumber, _selectedEpisodeNumber);
                        },
                        borderRadius: BorderRadius.circular(12),
                        scaleFactor: 1.03,
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          decoration: BoxDecoration(
                            gradient: _noStreamingSourcesFound
                                ? const LinearGradient(
                                    colors: [Color(0xFF333333), Color(0xFF222222)],
                                  )
                                : const LinearGradient(
                                    colors: [Color(0xFFE50914), Color(0xFFB81D24)],
                                  ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                _noStreamingSourcesFound ? Icons.schedule_rounded : Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 26,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  playBtnText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.outfit(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (_is4kHub) ...[
                      const SizedBox(width: 8),
                      TvFocusableCard(
                        onTap: () => _open4kQualitySelector(),
                        borderRadius: BorderRadius.circular(12),
                        scaleFactor: 1.05,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1A1A1A),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.cyanAccent.withValues(alpha: 0.5), width: 1.2),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.tune_rounded, color: Colors.cyanAccent, size: 20),
                              const SizedBox(width: 4),
                              Text(
                                AppLanguageService.tr(en: "Quality", id: "Kualitas"),
                                style: GoogleFonts.outfit(
                                  color: Colors.cyanAccent,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 8),
                    _buildHeroDownloadButton(isTv, isMobile: true),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _buildEpisodesSection({required bool isTv}) {
    if (!_isTvShow) return const SizedBox.shrink();

    // Ensure episode progress is immediately loaded without needing to click any item
    if (_episodesProgress.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadEpisodesProgress();
      });
    }

    Map<String, dynamic>? currentSeasonData;
    for (final s in _seasons) {
      if (s is Map && (s['se'] ?? 1) == _selectedSeasonNumber) {
        currentSeasonData = Map<String, dynamic>.from(s);
        break;
      }
    }
    if (currentSeasonData == null) {
      if (_seasons.isNotEmpty && _seasons.first is Map) {
        currentSeasonData = Map<String, dynamic>.from(_seasons.first as Map);
      } else {
        currentSeasonData = {'se': 1, 'maxEp': _episodesCount};
      }
    }

    List<dynamic> epList = [];
    if (currentSeasonData['episodes'] is List && (currentSeasonData['episodes'] as List).isNotEmpty) {
      epList = currentSeasonData['episodes'];
    } else {
      final maxEp = int.tryParse(currentSeasonData['maxEp']?.toString() ?? '') ?? _episodesCount;
      final total = maxEp > 0 ? maxEp : 1;
      epList = List.generate(total, (i) {
        final epNum = i + 1;
        return {
          'ep': epNum,
          'se': _selectedSeasonNumber,
          'title': "Episode $epNum",
          'description': "Season $_selectedSeasonNumber • Episode $epNum",
        };
      });
    }

    final coverUrl = _details?['cover']?['url'] ?? _details?['coverUrl'] ?? "";

    const int pageSize = 50;
    final int totalEpisodes = epList.length;
    final int totalPages = (totalEpisodes / pageSize).ceil();

    // Auto-sync pagination to selected episode if season or selected episode changed
    if (_lastSyncedSeasonNumber != _selectedSeasonNumber || _lastSyncedEpisodeNumber != _selectedEpisodeNumber) {
      final selectedEpIndex = epList.indexWhere((ep) {
        final epNum = (ep is Map ? (ep['ep'] ?? 0) : 0);
        return epNum == _selectedEpisodeNumber;
      });
      final effectiveIndex = selectedEpIndex != -1 ? selectedEpIndex : (_selectedEpisodeNumber - 1);
      _selectedEpisodePageIndex = (effectiveIndex.clamp(0, totalEpisodes > 0 ? totalEpisodes - 1 : 0) ~/ pageSize);
      _lastSyncedSeasonNumber = _selectedSeasonNumber;
      _lastSyncedEpisodeNumber = _selectedEpisodeNumber;
    }

    if (_selectedEpisodePageIndex >= totalPages) {
      _selectedEpisodePageIndex = totalPages > 0 ? totalPages - 1 : 0;
    }
    if (_selectedEpisodePageIndex < 0) {
      _selectedEpisodePageIndex = 0;
    }

    final int startIndex = _selectedEpisodePageIndex * pageSize;
    final int endIndex = (startIndex + pageSize > totalEpisodes) ? totalEpisodes : startIndex + pageSize;
    final List<dynamic> pagedEpList = (totalPages > 1) ? epList.sublist(startIndex, endIndex) : epList;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Season Tabs (if more than 1 season)
        if (_seasons.length > 1) ...[
          Padding(
            padding: EdgeInsets.symmetric(horizontal: isTv ? 32.0 : 20.0, vertical: 8.0),
            child: SizedBox(
              height: isTv ? 44 : 38,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: _seasons.length,
                itemBuilder: (context, index) {
                  final s = _seasons[index];
                  final seNum = s['se'] ?? (index + 1);
                  final isSelected = seNum == _selectedSeasonNumber;
                  return Padding(
                    padding: const EdgeInsets.only(right: 12.0),
                    child: TvFocusableCard(
                      onTap: () {
                        final maxEp = int.tryParse(s['maxEp']?.toString() ?? '') ?? 1;
                        setState(() {
                          _selectedSeasonNumber = seNum;
                          _episodesCount = maxEp;
                          _selectedEpisodeNumber = 1;
                          _expandedEpisodeNumber = null;
                          _selectedEpisodePageIndex = 0;
                          _lastSyncedSeasonNumber = seNum;
                          _lastSyncedEpisodeNumber = 1;
                        });
                        _checkProgress();
                        _loadStreams();
                      },
                      borderRadius: BorderRadius.circular(20),
                      scaleFactor: 1.05,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: isTv ? 20 : 16,
                          vertical: isTv ? 10 : 8,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected ? Colors.redAccent : const Color(0xFF1E1E1E),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isSelected ? Colors.redAccent : const Color(0xFF333333),
                          ),
                        ),
                        child: Text(
                          "Season $seNum",
                          style: GoogleFonts.outfit(
                            color: Colors.white,
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                            fontSize: isTv ? 15 : 13,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Section Title
        Padding(
          padding: EdgeInsets.symmetric(horizontal: isTv ? 32.0 : 20.0, vertical: 8.0),
          child: Text(
            _seasons.length > 1
                ? "Season $_selectedSeasonNumber • ${epList.length} ${AppLanguageService.tr(en: "Episodes", id: "Episode")}"
                : "${epList.length} ${AppLanguageService.tr(en: "Episodes", id: "Episode")}",
            style: GoogleFonts.outfit(
              color: Colors.white,
              fontSize: isTv ? 22 : 18,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),

        // Episode Range Pagination Tabs (when totalPages > 1)
        if (totalPages > 1) ...[
          Padding(
            padding: EdgeInsets.symmetric(horizontal: isTv ? 32.0 : 20.0, vertical: 4.0),
            child: SizedBox(
              height: isTv ? 44 : 38,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: totalPages,
                itemBuilder: (context, p) {
                  final int pStart = p * pageSize;
                  final int pEnd = ((p + 1) * pageSize > totalEpisodes) ? totalEpisodes : (p + 1) * pageSize;
                  final firstItem = epList[pStart];
                  final lastItem = epList[pEnd - 1];
                  final firstEpNum = (firstItem is Map ? (firstItem['ep'] ?? (pStart + 1)) : (pStart + 1));
                  final lastEpNum = (lastItem is Map ? (lastItem['ep'] ?? pEnd) : pEnd);
                  final String rangeLabel = firstEpNum == lastEpNum ? "$firstEpNum" : "$firstEpNum-$lastEpNum";
                  final isSelected = p == _selectedEpisodePageIndex;

                  return Padding(
                    padding: const EdgeInsets.only(right: 10.0),
                    child: TvFocusableCard(
                      onTap: () {
                        setState(() {
                          _selectedEpisodePageIndex = p;
                        });
                      },
                      borderRadius: BorderRadius.circular(20),
                      scaleFactor: 1.05,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: isTv ? 20 : 16,
                          vertical: isTv ? 10 : 8,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected ? Colors.redAccent : const Color(0xFF1E1E1E),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isSelected ? Colors.redAccent : const Color(0xFF333333),
                          ),
                        ),
                        child: Center(
                          child: Text(
                            rangeLabel,
                            style: GoogleFonts.outfit(
                              color: Colors.white,
                              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                              fontSize: isTv ? 14 : 12.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],

        // Episodes List
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: isTv ? 32.0 : 20.0, vertical: 8.0),
          itemCount: pagedEpList.length,
          itemBuilder: (context, index) {
            final epItem = pagedEpList[index];
            final int epNum = (epItem is Map ? (epItem['ep'] ?? (startIndex + index + 1)) : (startIndex + index + 1)) as int;
            final isSelected = _selectedEpisodeNumber == epNum;
            final isExpanded = _expandedEpisodeNumber == epNum;

            final epProgress = _episodesProgress[epNum];
            final progressRatio = epProgress?.ratio ?? 0.0;
            final isEpFinished = epProgress?.isFinished ?? false;
            final hasProgress = epProgress?.hasProgress ?? false;

            // Check TVMaze metadata for official title, synopsis, still image, and rating
            final mazeKey = 'S${_selectedSeasonNumber}E$epNum';
            final mazeData = _tvMazeEpisodes[mazeKey];

            String epTitle = (epItem is Map ? (epItem['title'] ?? epItem['name'] ?? "Episode $epNum") : "Episode $epNum").toString();
            if (mazeData != null && mazeData.name.isNotEmpty) {
              epTitle = mazeData.name;
            }

            String epDesc = (epItem is Map ? (epItem['description'] ?? epItem['desc'] ?? epItem['intro'] ?? "") : "").toString();
            if (mazeData != null && mazeData.overview.isNotEmpty) {
              epDesc = mazeData.overview;
            }

            String epThumb = (epItem is Map ? (epItem['thumbnail'] ?? epItem['cover'] ?? epItem['pic'] ?? epItem['still_path'] ?? "") : "").toString();
            if (mazeData != null && mazeData.imageUrl != null && mazeData.imageUrl!.isNotEmpty) {
              epThumb = mazeData.imageUrl!;
            }
            final displayThumb = epThumb.isNotEmpty ? epThumb : coverUrl;

            return Padding(
              padding: const EdgeInsets.only(bottom: 12.0),
              child: TvFocusableCard(
                onTap: () {
                  setState(() {
                    if (_expandedEpisodeNumber == epNum) {
                      _expandedEpisodeNumber = null;
                    } else {
                      _expandedEpisodeNumber = epNum;
                      _selectedEpisodeNumber = epNum;
                    }
                  });
                  _checkProgress();
                  _loadStreams();
                },
                borderRadius: BorderRadius.circular(12),
                scaleFactor: 1.02,
                child: Container(
                  decoration: BoxDecoration(
                    color: (isSelected || isExpanded) ? const Color(0xFF28181A) : const Color(0xFF161616),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: (isSelected || isExpanded) ? Colors.redAccent.withValues(alpha: 0.8) : const Color(0xFF2C2C2C),
                      width: (isSelected || isExpanded) ? 1.5 : 1,
                    ),
                  ),
                  padding: EdgeInsets.all(isTv ? 14.0 : 10.0),
                  child: AnimatedSize(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeInOut,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Main Row: Thumbnail + Info + Actions
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            // Thumbnail Container (16:9)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                width: isTv ? 160 : 96,
                                height: isTv ? 90 : 54,
                                color: const Color(0xFF222222),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    if (displayThumb.isNotEmpty)
                                      Image.network(
                                        displayThumb,
                                        fit: BoxFit.cover,
                                        errorBuilder: (ctx, err, stack) => Container(
                                          color: const Color(0xFF222222),
                                          child: const Icon(Icons.movie, color: Colors.white24),
                                        ),
                                      ),
                                    // Dark gradient overlay
                                    Container(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: [
                                            Colors.transparent,
                                            Colors.black.withValues(alpha: 0.5),
                                          ],
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                        ),
                                      ),
                                    ),
                                    // Netflix Center Play Icon
                                    Center(
                                      child: Container(
                                        width: isTv ? 34 : 26,
                                        height: isTv ? 34 : 26,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: Colors.black.withValues(alpha: 0.55),
                                          border: Border.all(color: Colors.white70, width: 1.2),
                                        ),
                                        child: Icon(
                                          Icons.play_arrow_rounded,
                                          color: Colors.white,
                                          size: isTv ? 22 : 17,
                                        ),
                                      ),
                                    ),
                                    // Badge EP number
                                    Positioned(
                                      top: 4,
                                      left: 4,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(alpha: 0.75),
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          "EP $epNum",
                                          style: GoogleFonts.outfit(
                                            color: Colors.white,
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ),
                                    // Netflix Red Playback Progress Bar (at bottom edge of thumbnail)
                                    if (progressRatio > 0.0)
                                      Positioned(
                                        left: 0,
                                        right: 0,
                                        bottom: 0,
                                        child: Container(
                                          height: isTv ? 3.8 : 2.8,
                                          color: Colors.white.withValues(alpha: 0.28),
                                          alignment: Alignment.centerLeft,
                                          child: FractionallySizedBox(
                                            widthFactor: progressRatio,
                                            child: Container(
                                              color: const Color(0xFFE50914),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            SizedBox(width: isTv ? 16 : 12),
                            // Details
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          "Episode $epNum",
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.outfit(
                                            color: (isSelected || isExpanded) ? Colors.redAccent : Colors.white,
                                            fontSize: isTv ? 16 : 13.5,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                      if (mazeData?.rating != null) ...[
                                        const SizedBox(width: 5),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1.5),
                                          decoration: BoxDecoration(
                                            color: Colors.amber.withValues(alpha: 0.15),
                                            borderRadius: BorderRadius.circular(4),
                                            border: Border.all(color: Colors.amber.withValues(alpha: 0.4), width: 0.5),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(Icons.star_rounded, color: Colors.amber, size: 10),
                                              const SizedBox(width: 2),
                                              Text(
                                                mazeData!.rating!.toStringAsFixed(1),
                                                style: GoogleFonts.outfit(
                                                  color: Colors.amber,
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  if (hasProgress) ...[
                                    const SizedBox(height: 2),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (isEpFinished) ...[
                                          const Icon(Icons.check_circle_rounded, color: Colors.greenAccent, size: 11),
                                          const SizedBox(width: 3),
                                          Text(
                                            AppLanguageService.tr(en: "Watched", id: "Selesai ditonton"),
                                            style: GoogleFonts.outfit(
                                              color: Colors.greenAccent,
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ] else ...[
                                          Container(
                                            width: 5.5,
                                            height: 5.5,
                                            decoration: const BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: Color(0xFFE50914),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            "${AppLanguageService.tr(en: "Played to", id: "Ditonton s/d")} ${epProgress!.positionFormatted}",
                                            style: GoogleFonts.outfit(
                                              color: const Color(0xFFFF7B7B),
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                  if (epTitle.isNotEmpty && epTitle != "Episode $epNum") ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      epTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.outfit(
                                        color: Colors.white70,
                                        fontSize: isTv ? 14 : 11.5,
                                      ),
                                    ),
                                  ],
                                  if (!isExpanded) ...[
                                    const SizedBox(height: 3),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          AppLanguageService.tr(en: "Details", id: "Detail"),
                                          style: GoogleFonts.outfit(
                                            color: Colors.white38,
                                            fontSize: 10.5,
                                          ),
                                        ),
                                        const SizedBox(width: 2),
                                        const Icon(
                                          Icons.keyboard_arrow_down_rounded,
                                          color: Colors.white38,
                                          size: 13,
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            // Actions: Download & Play
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _buildEpisodeDownloadButton(epNum, isTv),
                                const SizedBox(width: 6),
                                _buildEpisodePlayButton(epNum, isTv, isSelected),
                              ],
                            ),
                          ],
                        ),

                        // Expanded Description & Actions
                        if (isExpanded) ...[
                          const SizedBox(height: 10),
                          Container(
                            height: 1,
                            color: const Color(0xFF2C2C2C),
                          ),
                          const SizedBox(height: 10),
                          if (epTitle.isNotEmpty && epTitle != "Episode $epNum") ...[
                            Text(
                              epTitle,
                              style: GoogleFonts.outfit(
                                color: Colors.white,
                                fontSize: isTv ? 16 : 14,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                          ],
                          if (mazeData?.airDate != null && mazeData!.airDate!.isNotEmpty) ...[
                            Row(
                              children: [
                                Icon(Icons.calendar_today_rounded, size: 11, color: Colors.grey.shade400),
                                const SizedBox(width: 5),
                                Text(
                                  "${AppLanguageService.tr(en: "Air Date:", id: "Tayang:")} ${mazeData.airDate!}",
                                  style: GoogleFonts.outfit(
                                    color: Colors.grey.shade400,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                          ],
                          Text(
                            epDesc.isNotEmpty
                                ? epDesc
                                : AppLanguageService.tr(
                                    en: "No description available for this episode.",
                                    id: "Tidak ada deskripsi untuk episode ini.",
                                  ),
                            style: GoogleFonts.outfit(
                              color: Colors.white.withValues(alpha: 0.85),
                              fontSize: isTv ? 14 : 12,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TvFocusableCard(
                            onTap: () => _playEpisode(_selectedSeasonNumber, epNum),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: Colors.redAccent,
                                borderRadius: BorderRadius.circular(8),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.redAccent.withValues(alpha: 0.3),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 20),
                                  const SizedBox(width: 6),
                                  Text(
                                    AppLanguageService.tr(
                                      en: "Play Episode $epNum",
                                      id: "Putar Episode $epNum",
                                    ),
                                    style: GoogleFonts.outfit(
                                      color: Colors.white,
                                      fontSize: isTv ? 15 : 13,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildContentLayout(bool isTv) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeaderSection(isTv: isTv),

          if (_castList.isNotEmpty || _isLoadingCast) ...[
            const Divider(color: Color(0xFF222222), height: 1),
            const SizedBox(height: 20),
            _buildCastSection(isTv: isTv),
            const SizedBox(height: 20),
          ],
          
          if (_isTvShow) ...[
            const Divider(color: Color(0xFF222222), height: 1),
            const SizedBox(height: 12),
            _buildEpisodesSection(isTv: isTv),
          ],
          
          SizedBox(height: isTv ? 60 : 40),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingDetails) {
      return const Scaffold(
        backgroundColor: Color(0xFF0F0F0F),
        body: Center(
          child: SpinKitRing(color: Colors.redAccent, size: 50.0),
        ),
      );
    }

    if (_errorMessage.isNotEmpty) {
      return Scaffold(
        backgroundColor: const Color(0xFF0F0F0F),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline, color: Colors.redAccent, size: 64),
                const SizedBox(height: 16),
                Text(
                  _errorMessage,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(color: Colors.white, fontSize: 18),
                ),
                const SizedBox(height: 24),
                TvFocusableCard(
                  onTap: () {
                    _loadDetails();
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.redAccent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      AppLanguageService.tr(en: "Retry", id: "Coba Lagi"),
                      style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final size = MediaQuery.of(context).size;
    final isTv = size.width > 800;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      body: Stack(
        children: [
          // Content Scroll
          Positioned.fill(
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(top: 60.0),
                child: _buildContentLayout(isTv),
              ),
            ),
          ),

          // Back button
          Positioned(
            top: 20,
            left: 20,
            child: SafeArea(
              child: TvFocusableCard(
                onTap: () => Navigator.pop(context),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  color: Colors.black.withOpacity(0.6),
                  child: const Icon(Icons.arrow_back, color: Colors.white, size: 24),
                ),
              ),
            ),
          ),

          // Favorite button
          Positioned(
            top: 20,
            right: 20,
            child: SafeArea(
              child: TvFocusableCard(
                onTap: _toggleFavorite,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  color: Colors.black.withOpacity(0.6),
                  child: Icon(
                    _isFavorite ? Icons.favorite : Icons.favorite_border,
                    color: _isFavorite ? Colors.redAccent : Colors.white,
                    size: 24,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
