import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../providers/audio_provider.dart';
import '../providers/downloader_provider.dart';
import '../providers/theme_provider.dart';
import '../services/autocomplete_service.dart';
import '../widgets/search_autocomplete_field.dart';

class _VideoSearchItem {
  final String id;
  final String title;
  final String author;
  final String durationText;
  final String thumbnailUrl;
  final String url;

  const _VideoSearchItem({
    required this.id,
    required this.title,
    required this.author,
    required this.durationText,
    required this.thumbnailUrl,
    required this.url,
  });
}

class DownloaderScreen extends StatefulWidget {
  final bool initialVideoMode;

  const DownloaderScreen({Key? key, this.initialVideoMode = false}) : super(key: key);

  @override
  State<DownloaderScreen> createState() => _DownloaderScreenState();
}

class _DownloaderScreenState extends State<DownloaderScreen> with SingleTickerProviderStateMixin {
  final TextEditingController _urlController = TextEditingController();
  final YoutubeExplode _videoYt = YoutubeExplode();
  late final TabController _tabController;
  StreamSubscription? _intentSubscription;

  // Modo unificado: 'music' | 'video'
  late String _downloadMode;
  String _selectedChip = 'Para ti';
  String _searchSource = 'youtube'; // 'youtube' | 'audius' (solo en modo música)

  // Estado de búsqueda de video
  bool _isSearchingVideos = false;
  String _selectedVideoQuality = '720';
  List<_VideoSearchItem> _videoResults = [];

  // Filtro en pestaña Historial (24h): 'all' | 'music' | 'video'
  String _historyFilter = 'all';

  @override
  void initState() {
    super.initState();
    _downloadMode = widget.initialVideoMode ? 'video' : 'music';
    _tabController = TabController(length: 2, vsync: this);
    _initSharingIntent();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final downloader = Provider.of<DownloaderProvider>(context, listen: false);
      final audioProvider = Provider.of<AudioProvider>(context, listen: false);

      if (!downloader.isSearching && downloader.searchResults.isEmpty) {
        final artists = _getLocalArtists(audioProvider);
        downloader.loadRecommendations(artists);
      }
    });
  }

  List<String> _getLocalArtists(AudioProvider audioProvider) {
    if (audioProvider.favoriteSongs.isNotEmpty) {
      final favArtists = audioProvider.favoriteSongs
          .map((s) => s.artist?.trim() ?? '')
          .where((a) => a.isNotEmpty && a != '<unknown>' && a != 'Unknown' && a.length > 1)
          .toSet()
          .toList();
      if (favArtists.isNotEmpty) return favArtists;
    }
    return audioProvider.songs
        .map((s) => s.artist?.trim() ?? '')
        .where((a) => a.isNotEmpty && a != '<unknown>' && a != 'Unknown' && a.length > 1)
        .toSet()
        .toList();
  }

  void _initSharingIntent() {
    if (kIsWeb) return;
    try {
      _intentSubscription = ReceiveSharingIntent.instance.getMediaStream().listen((value) {
        if (value.isNotEmpty) _processSharedText(value.first.path);
      });

      ReceiveSharingIntent.instance.getInitialMedia().then((value) {
        if (value.isNotEmpty) _processSharedText(value.first.path);
      });
    } catch (_) {}
  }

  void _processSharedText(String text) {
    final regExp = RegExp(r"(https?://[^\s]+)");
    final match = regExp.firstMatch(text);

    if (match != null && mounted) {
      setState(() {
        _urlController.text = match.group(0)!;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enlace recibido. Elige Música o Video y presiona buscar/descargar.'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  String _formatDuration(Duration? d) {
    if (d == null) return '';
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  String _formatRelativeTime(int createdAtMs) {
    final diff = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(createdAtMs));
    if (diff.inSeconds < 45) return 'Ahora';
    if (diff.inMinutes < 60) return 'Hace ${diff.inMinutes} min';
    if (diff.inHours < 24) return 'Hace ${diff.inHours} h';
    return 'Hace 1 día';
  }

  void _showDownloadStartedSnack(String title, {required bool isVideo}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isVideo
              ? '🎬 Descargando video "$title"...'
              : '🎵 Descargando "$title"...',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        duration: const Duration(seconds: 3),
        action: SnackBarAction(
          label: 'Ver historial',
          onPressed: () => _tabController.animateTo(1),
        ),
      ),
    );
  }

  Future<void> _performSearch() async {
    final query = _urlController.text.trim();
    if (query.isEmpty) return;
    FocusScope.of(context).unfocus();

    if (_downloadMode == 'video') {
      await _performVideoSearchOrUrl(query);
      return;
    }

    setState(() {
      _selectedChip = '';
    });
    if (query.startsWith('http://') || query.startsWith('https://')) {
      _startMusicDownload(query);
      _showDownloadStartedSnack('Canción desde enlace', isVideo: false);
    } else {
      final downloader = Provider.of<DownloaderProvider>(context, listen: false);
      if (_searchSource == 'audius') {
        await downloader.searchAudius(query);
      } else {
        await downloader.searchYoutube(query);
      }
    }
  }

  void _startMusicDownload(
    String url, {
    String? title,
    String? artist,
    String? youtubeId,
  }) {
    if (url.isEmpty) return;
    final downloader = Provider.of<DownloaderProvider>(context, listen: false);
    final audioProvider = Provider.of<AudioProvider>(context, listen: false);

    downloader.startDownload(
      url,
      preferredTitle: title,
      preferredArtist: artist,
      preferredYoutubeId: youtubeId,
      onSuccess: () {
        audioProvider.fetchSongs();
      },
    );
  }

  Future<void> _performVideoSearchOrUrl(String q) async {
    final downloader = Provider.of<DownloaderProvider>(context, listen: false);

    if (q.startsWith('http://') || q.startsWith('https://')) {
      downloader.startVideoDownload(
        url: q,
        titleHint: 'Video desde enlace',
        quality: _selectedVideoQuality,
      );
      _showDownloadStartedSnack('Video desde enlace', isVideo: true);
      return;
    }

    setState(() {
      _isSearchingVideos = true;
      _videoResults = [];
    });

    try {
      if (kIsWeb) {
        final uri = Uri.parse('/api/video-search?q=${Uri.encodeComponent(q)}');
        final res = await http.get(uri).timeout(const Duration(seconds: 20));
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          if (decoded is Map && decoded['results'] is List) {
            final items = <_VideoSearchItem>[];
            for (final raw in (decoded['results'] as List).whereType<Map>()) {
              final map = Map<String, dynamic>.from(raw);
              items.add(
                _VideoSearchItem(
                  id: (map['id'] ?? '').toString(),
                  title: (map['title'] ?? 'Sin título').toString(),
                  author: (map['author'] ?? '').toString(),
                  durationText: (map['duration'] ?? '').toString(),
                  thumbnailUrl: (map['thumbnail'] ?? '').toString(),
                  url: (map['url'] ?? '').toString(),
                ),
              );
            }
            if (mounted) setState(() => _videoResults = items);
          }
        }
      } else {
        final found = (await _videoYt.search.search(q).timeout(const Duration(seconds: 12))).take(15);
        final items = found
            .map(
              (v) => _VideoSearchItem(
                id: v.id.value,
                title: v.title,
                author: v.author,
                durationText: _formatDuration(v.duration),
                thumbnailUrl: v.thumbnails.lowResUrl,
                url: v.url,
              ),
            )
            .toList();
        if (mounted) setState(() => _videoResults = items);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudieron buscar videos: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSearchingVideos = false);
    }
  }

  @override
  void dispose() {
    _intentSubscription?.cancel();
    _tabController.dispose();
    _urlController.dispose();
    _videoYt.close();
    super.dispose();
  }

  Widget _buildModeToggle(Color primary, Color cardBg, Color onSurface) {
    final isMusic = _downloadMode == 'music';
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: onSurface.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () {
                if (!isMusic) {
                  setState(() => _downloadMode = 'music');
                  if (_urlController.text.trim().isNotEmpty &&
                      !_urlController.text.trim().startsWith('http')) {
                    _performSearch();
                  }
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: isMusic ? primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.music_note_rounded,
                      size: 17,
                      color: isMusic ? Colors.white : onSurface.withValues(alpha: 0.65),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Música (MP3)',
                      style: TextStyle(
                        color: isMusic ? Colors.white : onSurface.withValues(alpha: 0.7),
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () {
                if (isMusic) {
                  setState(() => _downloadMode = 'video');
                  if (_urlController.text.trim().isNotEmpty &&
                      !_urlController.text.trim().startsWith('http')) {
                    _performSearch();
                  }
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: !isMusic ? primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.ondemand_video_rounded,
                      size: 17,
                      color: !isMusic ? Colors.white : onSurface.withValues(alpha: 0.65),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Video (MP4)',
                      style: TextStyle(
                        color: !isMusic ? Colors.white : onSurface.withValues(alpha: 0.7),
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMusicSearchSection(
    BuildContext context,
    DownloaderProvider downloader,
    AudioProvider audioProvider,
    List<String> localArtists,
    Color primary,
    Color cardBg,
    Color onSurface,
  ) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 2.0),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('YouTube'),
                  selected: _searchSource == 'youtube',
                  selectedColor: primary,
                  backgroundColor: cardBg,
                  labelStyle: TextStyle(
                    color: _searchSource == 'youtube' ? Colors.white : onSurface.withValues(alpha: 0.75),
                    fontSize: 12,
                  ),
                  onSelected: (_) {
                    setState(() => _searchSource = 'youtube');
                    if (_urlController.text.trim().isNotEmpty &&
                        !_urlController.text.trim().startsWith('http')) {
                      _performSearch();
                    }
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Audius (Indie / Alternativo)'),
                  selected: _searchSource == 'audius',
                  selectedColor: primary,
                  backgroundColor: cardBg,
                  labelStyle: TextStyle(
                    color: _searchSource == 'audius' ? Colors.white : onSurface.withValues(alpha: 0.75),
                    fontSize: 12,
                  ),
                  onSelected: (_) {
                    setState(() => _searchSource = 'audius');
                    if (_urlController.text.trim().isNotEmpty &&
                        !_urlController.text.trim().startsWith('http')) {
                      _performSearch();
                    }
                  },
                ),
              ],
            ),
          ),
          if (localArtists.isNotEmpty)
            Container(
              height: 40,
              margin: const EdgeInsets.only(bottom: 4),
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      selected: _selectedChip == 'Para ti',
                      label: const Text('✨ Para ti'),
                      selectedColor: primary,
                      backgroundColor: cardBg,
                      labelStyle: TextStyle(
                        color: _selectedChip == 'Para ti' ? Colors.white : onSurface.withValues(alpha: 0.75),
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                      onSelected: (selected) {
                        if (selected) {
                          setState(() => _selectedChip = 'Para ti');
                          downloader.loadRecommendations(localArtists);
                        }
                      },
                    ),
                  ),
                  ...localArtists.take(12).map((artist) {
                    final isSelected = _selectedChip == artist;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        selected: isSelected,
                        label: Text(artist),
                        selectedColor: primary,
                        backgroundColor: cardBg,
                        labelStyle: TextStyle(
                          color: isSelected ? Colors.white : onSurface.withValues(alpha: 0.75),
                          fontSize: 12,
                        ),
                        onSelected: (selected) {
                          if (selected) {
                            setState(() {
                              _selectedChip = artist;
                              _urlController.text = artist;
                            });
                            downloader.recommendForArtist(artist);
                          }
                        },
                      ),
                    );
                  }),
                ],
              ),
            ),
          if (downloader.currentRecommendationArtist != null && !downloader.isSearching)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: primary.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  Icon(Icons.auto_awesome, color: primary, size: 17),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      (audioProvider.currentUsername != null && audioProvider.currentUsername!.isNotEmpty)
                          ? 'Recomendado para @${audioProvider.currentUsername} basado en: ${downloader.currentRecommendationArtist}'
                          : 'Recomendado para ti basado en: ${downloader.currentRecommendationArtist}',
                      style: TextStyle(color: onSurface, fontSize: 12, fontWeight: FontWeight.w500),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  InkWell(
                    onTap: () => downloader.loadRecommendations(localArtists),
                    child: Padding(
                      padding: const EdgeInsets.all(4.0),
                      child: Icon(Icons.refresh, color: onSurface.withValues(alpha: 0.7), size: 17),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 2.0),
            child: Row(
              children: [
                FilterChip(
                  avatar: Icon(
                    downloader.highQualityFilter ? Icons.verified : Icons.tune,
                    size: 15,
                    color: downloader.highQualityFilter ? Colors.amberAccent : onSurface.withValues(alpha: 0.65),
                  ),
                  label: const Text('Calidad Estudio / Oficial'),
                  selected: downloader.highQualityFilter,
                  selectedColor: primary.withValues(alpha: 0.28),
                  backgroundColor: cardBg,
                  checkmarkColor: Colors.amberAccent,
                  labelStyle: TextStyle(
                    color: downloader.highQualityFilter ? Colors.white : onSurface.withValues(alpha: 0.75),
                    fontWeight: FontWeight.bold,
                    fontSize: 11.5,
                  ),
                  onSelected: (val) => downloader.setHighQualityFilter(val),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    downloader.highQualityFilter ? 'Prioriza audio oficial' : 'Mostrando todo',
                    style: TextStyle(color: onSurface.withValues(alpha: 0.45), fontSize: 11),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          Divider(color: onSurface.withValues(alpha: 0.08), height: 10),
          Expanded(
            child: downloader.isSearching
                ? const Center(child: CircularProgressIndicator())
                : _searchSource == 'audius'
                    ? (downloader.audiusResults.isEmpty
                        ? Center(
                            child: Text(
                              'Busca artistas independientes en Audius.',
                              style: TextStyle(color: onSurface.withValues(alpha: 0.65), fontSize: 15),
                            ),
                          )
                        : ListView.builder(
                            itemCount: downloader.audiusResults.length,
                            itemBuilder: (context, index) {
                              final track = downloader.audiusResults[index];
                              final title = (track['title'] ?? 'Sin título').toString();
                              final userMap = track['user'] is Map
                                  ? Map<String, dynamic>.from(track['user'])
                                  : <String, dynamic>{};
                              final artist = (userMap['name'] ?? 'Artista Audius').toString();
                              final artMap = track['artwork'] is Map
                                  ? Map<String, dynamic>.from(track['artwork'])
                                  : <String, dynamic>{};
                              final thumb = (artMap['150x150'] ?? artMap['480x480'] ?? '').toString();

                              return ListTile(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                                leading: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: thumb.isNotEmpty
                                      ? Image.network(
                                          thumb,
                                          width: 55,
                                          height: 55,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) => Container(
                                            width: 55,
                                            height: 55,
                                            color: cardBg,
                                            child: const Icon(Icons.music_note, color: Colors.white54),
                                          ),
                                        )
                                      : Container(
                                          width: 55,
                                          height: 55,
                                          color: cardBg,
                                          child: const Icon(Icons.music_note, color: Colors.white54),
                                        ),
                                ),
                                title: Text(
                                  title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: onSurface, fontWeight: FontWeight.bold, fontSize: 14),
                                ),
                                subtitle: Text(
                                  '$artist • Audius',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: ThemeProvider.secondaryAccentColor(context), fontSize: 12),
                                ),
                                trailing: IconButton(
                                  icon: Icon(Icons.download_for_offline, color: primary, size: 30),
                                  onPressed: () {
                                    downloader.downloadAudiusTrack(
                                      track,
                                      onSuccess: () => audioProvider.fetchSongs(),
                                    );
                                    _showDownloadStartedSnack(title, isVideo: false);
                                  },
                                ),
                              );
                            },
                          ))
                    : downloader.searchResults.isEmpty
                        ? Center(
                            child: Text(
                              'Busca tu música favorita para descargarla.',
                              style: TextStyle(color: onSurface.withValues(alpha: 0.65), fontSize: 15),
                            ),
                          )
                        : ListView.builder(
                            itemCount: downloader.searchResults.length,
                            itemBuilder: (context, index) {
                              final video = downloader.searchResults[index];
                              return ListTile(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                                leading: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.network(
                                    video.thumbnails.lowResUrl,
                                    width: 55,
                                    height: 55,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => Container(
                                      width: 55,
                                      height: 55,
                                      color: cardBg,
                                      child: const Icon(Icons.music_note, color: Colors.white54),
                                    ),
                                  ),
                                ),
                                title: Text(
                                  video.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: onSurface, fontWeight: FontWeight.bold, fontSize: 14),
                                ),
                                subtitle: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        video.author,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(color: onSurface.withValues(alpha: 0.68), fontSize: 12),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    if (DownloaderProvider.isStudioOfficial(video))
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: primary.withValues(alpha: 0.22),
                                          borderRadius: BorderRadius.circular(4),
                                          border: Border.all(color: primary.withValues(alpha: 0.45)),
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.verified, size: 10, color: Colors.amberAccent),
                                            SizedBox(width: 3),
                                            Text('Estudio', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                                          ],
                                        ),
                                      )
                                    else if (DownloaderProvider.isLiveOrLowQuality(video))
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.orangeAccent.withValues(alpha: 0.2),
                                          borderRadius: BorderRadius.circular(4),
                                          border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.5)),
                                        ),
                                        child: const Text('En vivo', style: TextStyle(color: Colors.orangeAccent, fontSize: 10, fontWeight: FontWeight.bold)),
                                      ),
                                  ],
                                ),
                                trailing: IconButton(
                                  tooltip: 'Descargar canción (MP3)',
                                  icon: Icon(Icons.download_rounded, color: primary, size: 28),
                                  onPressed: () {
                                    _startMusicDownload(
                                      video.url,
                                      title: video.title,
                                      artist: video.author,
                                      youtubeId: video.id.value,
                                    );
                                    _showDownloadStartedSnack(video.title, isVideo: false);
                                  },
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }

  Widget _buildVideoSearchSection(
    BuildContext context,
    DownloaderProvider downloader,
    Color primary,
    Color cardBg,
    Color onSurface,
  ) {
    return Expanded(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                Text('Calidad:', style: TextStyle(color: onSurface.withValues(alpha: 0.72), fontSize: 12)),
                const SizedBox(width: 8),
                for (final q in const [
                  ('360', '360p'),
                  ('720', '720p HD'),
                  ('1080', '1080p'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(q.$2),
                      selected: _selectedVideoQuality == q.$1,
                      selectedColor: primary,
                      backgroundColor: cardBg,
                      labelStyle: TextStyle(
                        color: _selectedVideoQuality == q.$1 ? Colors.white : onSurface.withValues(alpha: 0.75),
                        fontSize: 12,
                      ),
                      onSelected: (_) => setState(() => _selectedVideoQuality = q.$1),
                    ),
                  ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.orangeAccent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                const Icon(Icons.folder_special_outlined, color: Colors.orangeAccent, size: 17),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    kIsWeb
                        ? 'Los videos se guardan en Videos/NovaMusic y nunca aparecen en tu lista de canciones.'
                        : 'Los videos se guardan en Movies/NovaMusic y nunca se mezclan con tu lista de música.',
                    style: TextStyle(color: onSurface.withValues(alpha: 0.85), fontSize: 11.5),
                  ),
                ),
              ],
            ),
          ),
          Divider(color: onSurface.withValues(alpha: 0.08), height: 10),
          Expanded(
            child: _isSearchingVideos
                ? const Center(child: CircularProgressIndicator())
                : _videoResults.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.ondemand_video_rounded, size: 54, color: onSurface.withValues(alpha: 0.25)),
                              const SizedBox(height: 10),
                              Text(
                                kIsWeb
                                    ? 'Busca un video o pega un enlace para descargarlo en MP4 (Videos/NovaMusic).'
                                    : 'Busca un video o pega un enlace de YouTube para guardarlo en MP4 (Movies/NovaMusic).',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: onSurface.withValues(alpha: 0.6), fontSize: 14),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        itemCount: _videoResults.length,
                        itemBuilder: (context, index) {
                          final item = _videoResults[index];
                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: item.thumbnailUrl.isNotEmpty
                                  ? Image.network(
                                      item.thumbnailUrl,
                                      width: 72,
                                      height: 48,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => Container(
                                        width: 72,
                                        height: 48,
                                        color: cardBg,
                                        child: const Icon(Icons.ondemand_video, color: Colors.white54),
                                      ),
                                    )
                                  : Container(
                                      width: 72,
                                      height: 48,
                                      color: cardBg,
                                      child: const Icon(Icons.ondemand_video, color: Colors.white54),
                                    ),
                            ),
                            title: Text(
                              item.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: onSurface, fontWeight: FontWeight.w600, fontSize: 13.5),
                            ),
                            subtitle: Text(
                              item.durationText.isNotEmpty
                                  ? '${item.author} • ${item.durationText}'
                                  : item.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: onSurface.withValues(alpha: 0.65), fontSize: 12),
                            ),
                            trailing: IconButton(
                              tooltip: 'Descargar video (MP4)',
                              icon: Icon(Icons.download_for_offline, color: primary, size: 30),
                              onPressed: () {
                                downloader.startVideoDownload(
                                  url: item.url,
                                  titleHint: item.title,
                                  quality: _selectedVideoQuality,
                                );
                                _showDownloadStartedSnack(item.title, isVideo: true);
                              },
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryTab(
    BuildContext context,
    DownloaderProvider downloader,
    AudioProvider audioProvider,
    Color primary,
    Color cardBg,
    Color onSurface,
  ) {
    final allHistory = downloader.downloadHistory;
    final filtered = _historyFilter == 'all'
        ? allHistory
        : allHistory.where((e) => e.type == _historyFilter).toList();
    final hasFinished = filtered.any((e) => !e.isDownloading);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 4),
          child: Row(
            children: [
              Icon(Icons.history_rounded, size: 16, color: onSurface.withValues(alpha: 0.6)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Se conserva automáticamente durante 24 horas',
                  style: TextStyle(color: onSurface.withValues(alpha: 0.62), fontSize: 12),
                ),
              ),
              if (hasFinished)
                TextButton.icon(
                  onPressed: () => downloader.clearDownloadHistory(
                    typeFilter: _historyFilter == 'all' ? null : _historyFilter,
                  ),
                  icon: Icon(Icons.clear_all, size: 17, color: onSurface.withValues(alpha: 0.72)),
                  label: Text('Limpiar', style: TextStyle(color: onSurface.withValues(alpha: 0.72), fontSize: 12)),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
          child: Row(
            children: [
              for (final f in const [
                ('all', 'Todo'),
                ('music', '🎵 Música'),
                ('video', '🎬 Videos'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(f.$2),
                    selected: _historyFilter == f.$1,
                    selectedColor: primary,
                    backgroundColor: cardBg,
                    labelStyle: TextStyle(
                      color: _historyFilter == f.$1 ? Colors.white : onSurface.withValues(alpha: 0.75),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                    onSelected: (_) => setState(() => _historyFilter = f.$1),
                  ),
                ),
            ],
          ),
        ),
        Divider(color: onSurface.withValues(alpha: 0.08), height: 12),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.download_done_rounded, size: 52, color: onSurface.withValues(alpha: 0.22)),
                        const SizedBox(height: 10),
                        Text(
                          'Tu historial de descargas (últimas 24h) está vacío.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: onSurface.withValues(alpha: 0.6), fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final entry = filtered[index];
                    final isVideo = entry.type == 'video';
                    final borderColor = entry.hasError
                        ? Colors.redAccent.withValues(alpha: 0.45)
                        : entry.isDownloading
                            ? primary.withValues(alpha: 0.55)
                            : Colors.greenAccent.withValues(alpha: 0.4);

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: borderColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: (isVideo ? Colors.orangeAccent : primary).withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  isVideo ? '🎬 Video' : '🎵 Música',
                                  style: TextStyle(
                                    color: isVideo ? Colors.orangeAccent : ThemeProvider.accentColor(context),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  entry.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: onSurface,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                _formatRelativeTime(entry.createdAtMs),
                                style: TextStyle(color: onSurface.withValues(alpha: 0.45), fontSize: 11),
                              ),
                              if (entry.isDownloading && isVideo)
                                IconButton(
                                  constraints: const BoxConstraints(),
                                  padding: const EdgeInsets.only(left: 6),
                                  tooltip: 'Cancelar descarga',
                                  icon: const Icon(Icons.close, color: Colors.redAccent, size: 19),
                                  onPressed: () => downloader.cancelVideoDownload(entry.id),
                                )
                              else if (!entry.isDownloading && entry.hasError)
                                IconButton(
                                  constraints: const BoxConstraints(),
                                  padding: const EdgeInsets.only(left: 6),
                                  tooltip: 'Reintentar descarga',
                                  icon: Icon(Icons.refresh_rounded, color: primary, size: 20),
                                  onPressed: () {
                                    downloader.retryHistoryEntry(
                                      entry,
                                      onSuccess: () => audioProvider.fetchSongs(),
                                    );
                                  },
                                )
                              else if (!entry.isDownloading)
                                IconButton(
                                  constraints: const BoxConstraints(),
                                  padding: const EdgeInsets.only(left: 6),
                                  tooltip: 'Quitar del historial',
                                  icon: Icon(Icons.close, color: onSurface.withValues(alpha: 0.4), size: 18),
                                  onPressed: () => downloader.removeHistoryEntry(entry.id),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Icon(
                                entry.hasError
                                    ? Icons.error_outline
                                    : entry.isDownloading
                                        ? Icons.downloading_rounded
                                        : Icons.check_circle_outline,
                                color: entry.hasError
                                    ? Colors.redAccent
                                    : entry.isDownloading
                                        ? ThemeProvider.secondaryAccentColor(context)
                                        : Colors.greenAccent,
                                size: 16,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  entry.status,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: onSurface.withValues(alpha: 0.72), fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                          if (entry.isDownloading) ...[
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: entry.progress >= 0 ? entry.progress : null,
                                backgroundColor: onSurface.withValues(alpha: 0.1),
                                valueColor: AlwaysStoppedAnimation<Color>(primary),
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final audioProvider = Provider.of<AudioProvider>(context);
    final localArtists = _getLocalArtists(audioProvider);
    final primary = Theme.of(context).primaryColor;
    final cardBg = Theme.of(context).cardColor;
    final onSurface = Theme.of(context).colorScheme.onSurface;

    return Consumer<DownloaderProvider>(
      builder: (context, downloader, child) {
        final activeTotal = downloader.totalActiveDownloadsCount;
        final historyCount = downloader.downloadHistory.length;

        return Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: Text(
              'Descargas',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: onSurface,
              ),
            ),
            bottom: TabBar(
              controller: _tabController,
              indicatorColor: primary,
              labelColor: onSurface,
              unselectedLabelColor: onSurface.withValues(alpha: 0.55),
              tabs: [
                const Tab(text: 'Buscar'),
                Tab(
                  text: activeTotal > 0
                      ? 'Historial • $activeTotal activas'
                      : (historyCount > 0 ? 'Historial ($historyCount)' : 'Historial (24h)'),
                ),
              ],
            ),
          ),
          body: TabBarView(
            controller: _tabController,
            children: [
              // Pestaña 1: Búsqueda unificada (Música / Video) — 100% limpia sin descargas mezcladas
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildModeToggle(primary, cardBg, onSurface),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 6.0),
                    child: SearchAutocompleteField(
                      controller: _urlController,
                      hintText: _downloadMode == 'video'
                          ? (kIsWeb
                              ? 'Buscar video o pegar link (YouTube, TikTok, etc.)...'
                              : 'Buscar video en YouTube o pegar link...')
                          : 'Buscar canción o pegar link (YouTube, Spotify)...',
                      fillColor: cardBg,
                      fetchSuggestions: AutocompleteService.fetchYouTubeSuggestions,
                      onSubmit: (_) => _performSearch(),
                    ),
                  ),
                  if (_downloadMode == 'music')
                    _buildMusicSearchSection(
                      context,
                      downloader,
                      audioProvider,
                      localArtists,
                      primary,
                      cardBg,
                      onSurface,
                    )
                  else
                    _buildVideoSearchSection(
                      context,
                      downloader,
                      primary,
                      cardBg,
                      onSurface,
                    ),
                ],
              ),
              // Pestaña 2: Historial de descargas (retención 24h)
              _buildHistoryTab(
                context,
                downloader,
                audioProvider,
                primary,
                cardBg,
                onSurface,
              ),
            ],
          ),
        );
      },
    );
  }
}
