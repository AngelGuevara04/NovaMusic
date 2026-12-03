import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import '../services/autocomplete_service.dart';
import '../widgets/search_autocomplete_field.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../providers/downloader_provider.dart';
import '../providers/audio_provider.dart';

class DownloaderScreen extends StatefulWidget {
  const DownloaderScreen({Key? key}) : super(key: key);

  @override
  State<DownloaderScreen> createState() => _DownloaderScreenState();
}

class _DownloaderScreenState extends State<DownloaderScreen> {
  final TextEditingController _urlController = TextEditingController();
  late StreamSubscription _intentSubscription;
  String _selectedChip = 'Para ti';
  String _searchSource = 'youtube'; // 'youtube' | 'audius'

  @override
  void initState() {
    super.initState();
    _initSharingIntent();
    
    // Al abrir la pantalla, cargar recomendaciones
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
    _intentSubscription = ReceiveSharingIntent.instance.getMediaStream().listen((value) {
      if (value.isNotEmpty) _processSharedText(value.first.path);
    });

    ReceiveSharingIntent.instance.getInitialMedia().then((value) {
      if (value.isNotEmpty) _processSharedText(value.first.path);
    });
  }

  void _processSharedText(String text) {
    RegExp regExp = RegExp(r"(https?://[^\s]+)");
    var match = regExp.firstMatch(text);

    if (match != null) {
      setState(() {
        _urlController.text = match.group(0)!;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enlace recibido. Presiona descargar.'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  void _performSearch() {
    final query = _urlController.text.trim();
    if (query.isNotEmpty) {
      FocusScope.of(context).unfocus();
      setState(() {
        _selectedChip = '';
      });
      if (query.startsWith('http')) {
        _startDownload(query);
      } else {
        final downloader = Provider.of<DownloaderProvider>(context, listen: false);
        if (_searchSource == 'audius') {
          downloader.searchAudius(query);
        } else {
          downloader.searchYoutube(query);
        }
      }
    }
  }

  void _startDownload(String url) {
    if (url.isNotEmpty) {
      final downloader = Provider.of<DownloaderProvider>(context, listen: false);
      final audioProvider = Provider.of<AudioProvider>(context, listen: false);
      
      downloader.startDownload(url, onSuccess: () {
        audioProvider.fetchSongs();
      });
    }
  }

  @override
  void dispose() {
    _intentSubscription.cancel();
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final audioProvider = Provider.of<AudioProvider>(context);
    final localArtists = _getLocalArtists(audioProvider);

    return Consumer<DownloaderProvider>(
      builder: (context, downloader, child) {
        final activeMusicCount = downloader.activeMusicDownloadsCount;
        return DefaultTabController(
          length: 2,
          child: Scaffold(
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              elevation: 0,
              title: const Text(
                'Descargas',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              bottom: TabBar(
                indicatorColor: Colors.deepPurpleAccent,
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white54,
                tabs: [
                  const Tab(text: 'Buscar'),
                  Tab(
                    text: activeMusicCount > 0
                        ? 'En progreso ($activeMusicCount)'
                        : 'En progreso (${downloader.activeDownloads.length})',
                  ),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                child: SearchAutocompleteField(
                  controller: _urlController,
                  hintText: 'Buscar o pegar link (YouTube, Spotify, SoundCloud)...',
                  fillColor: const Color(0xFF2C2C2C),
                  fetchSuggestions: AutocompleteService.fetchYouTubeSuggestions,
                  onSubmit: (_) => _performSearch(),
                ),
              ),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 2.0),
                child: Row(
                  children: [
                    ChoiceChip(
                      label: const Text('YouTube'),
                      selected: _searchSource == 'youtube',
                      selectedColor: Colors.deepPurpleAccent,
                      backgroundColor: const Color(0xFF232323),
                      labelStyle: TextStyle(
                        color: _searchSource == 'youtube' ? Colors.white : Colors.white70,
                        fontSize: 12,
                      ),
                      onSelected: (_) {
                        setState(() => _searchSource = 'youtube');
                        if (_urlController.text.trim().isNotEmpty && !_urlController.text.trim().startsWith('http')) {
                          _performSearch();
                        }
                      },
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('Audius (Indie / Alternativo)'),
                      selected: _searchSource == 'audius',
                      selectedColor: Colors.deepPurpleAccent,
                      backgroundColor: const Color(0xFF232323),
                      labelStyle: TextStyle(
                        color: _searchSource == 'audius' ? Colors.white : Colors.white70,
                        fontSize: 12,
                      ),
                      onSelected: (_) {
                        setState(() => _searchSource = 'audius');
                        if (_urlController.text.trim().isNotEmpty && !_urlController.text.trim().startsWith('http')) {
                          _performSearch();
                        }
                      },
                    ),
                  ],
                ),
              ),

              // Chips de artistas recomendados basados en su música
              if (localArtists.isNotEmpty)
                Container(
                  height: 42,
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          selected: _selectedChip == 'Para ti',
                          label: const Text('✨ Para ti'),
                          selectedColor: Theme.of(context).primaryColor,
                          labelStyle: TextStyle(
                            color: _selectedChip == 'Para ti' ? Colors.white : Colors.white70,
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
                            selectedColor: Theme.of(context).primaryColor,
                            labelStyle: TextStyle(
                              color: isSelected ? Colors.white : Colors.white70,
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

              // Banner explicativo de recomendación
              if (downloader.currentRecommendationArtist != null && !downloader.isSearching)
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.deepPurpleAccent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.deepPurpleAccent.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.auto_awesome, color: Colors.deepPurpleAccent, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          (audioProvider.currentUsername != null && audioProvider.currentUsername!.isNotEmpty)
                              ? 'Recomendado para @${audioProvider.currentUsername} basado en: ${downloader.currentRecommendationArtist}'
                              : 'Recomendado para ti basado en: ${downloader.currentRecommendationArtist}',
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      InkWell(
                        onTap: () {
                          downloader.loadRecommendations(localArtists);
                        },
                        child: const Padding(
                          padding: EdgeInsets.all(4.0),
                          child: Icon(Icons.refresh, color: Colors.white70, size: 18),
                        ),
                      ),
                    ],
                  ),
                ),

              // Descargas activas
              if (downloader.activeDownloads.isNotEmpty)
                Container(
                  height: 120,
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: downloader.activeDownloads.length,
                    itemBuilder: (context, index) {
                      final task = downloader.activeDownloads[index];
                      return Container(
                        width: 280,
                        margin: const EdgeInsets.only(left: 16),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E1E1E),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Theme.of(context).primaryColor.withValues(alpha: 0.5)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(task.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
                            const Spacer(),
                            if (task.isDownloading)
                              LinearProgressIndicator(value: task.progress >= 0 ? task.progress : null),
                            const SizedBox(height: 8),
                            Text(task.status, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: task.hasError ? Colors.red : Colors.greenAccent)),
                          ],
                        ),
                      );
                    },
                  ),
                ),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),
                child: Row(
                  children: [
                    FilterChip(
                      avatar: Icon(
                        downloader.highQualityFilter ? Icons.verified : Icons.tune,
                        size: 16,
                        color: downloader.highQualityFilter ? Colors.amberAccent : Colors.white70,
                      ),
                      label: const Text('Filtro: Calidad Estudio / Oficial'),
                      selected: downloader.highQualityFilter,
                      selectedColor: Colors.deepPurpleAccent.withValues(alpha: 0.3),
                      checkmarkColor: Colors.amberAccent,
                      labelStyle: TextStyle(
                        color: downloader.highQualityFilter ? Colors.white : Colors.white70,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                      onSelected: (val) {
                        downloader.setHighQualityFilter(val);
                      },
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        downloader.highQualityFilter ? 'Prioriza audio oficial sin saturación' : 'Mostrando todo',
                        style: const TextStyle(color: Colors.white38, fontSize: 11),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),

              const Divider(color: Colors.white10),

              // Lista de resultados o recomendaciones con Vista Previa
              Expanded(
                child: downloader.isSearching
                    ? const Center(child: CircularProgressIndicator())
                    : _searchSource == 'audius'
                        ? (downloader.audiusResults.isEmpty
                            ? const Center(
                                child: Text('Busca artistas independientes en Audius.', style: TextStyle(color: Color(0xFFCCCCCC), fontSize: 15)),
                              )
                            : ListView.builder(
                                itemCount: downloader.audiusResults.length,
                                itemBuilder: (context, index) {
                                  final track = downloader.audiusResults[index];
                                  final title = (track['title'] ?? 'Sin título').toString();
                                  final userMap = track['user'] is Map ? Map<String, dynamic>.from(track['user']) : <String, dynamic>{};
                                  final artist = (userMap['name'] ?? 'Artista Audius').toString();
                                  final artMap = track['artwork'] is Map ? Map<String, dynamic>.from(track['artwork']) : <String, dynamic>{};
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
                                                color: const Color(0xFF2C2C2C),
                                                child: const Icon(Icons.music_note, color: Colors.white54),
                                              ),
                                            )
                                          : Container(
                                              width: 55,
                                              height: 55,
                                              color: const Color(0xFF2C2C2C),
                                              child: const Icon(Icons.music_note, color: Colors.white54),
                                            ),
                                    ),
                                    title: Text(
                                      title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                                    ),
                                    subtitle: Text(
                                      '$artist • Audius',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Colors.cyanAccent, fontSize: 12),
                                    ),
                                    trailing: IconButton(
                                      icon: const Icon(Icons.download_for_offline, color: Colors.deepPurpleAccent, size: 30),
                                      onPressed: () {
                                        downloader.downloadAudiusTrack(
                                          track,
                                          onSuccess: () {
                                            Provider.of<AudioProvider>(context, listen: false).fetchSongs();
                                          },
                                        );
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text('Descargando "$title" desde Audius...'),
                                            duration: const Duration(seconds: 2),
                                          ),
                                        );
                                      },
                                    ),
                                  );
                                },
                              ))
                        : downloader.searchResults.isEmpty
                        ? const Center(
                            child: Text('Busca tu música favorita para descargarla.', style: TextStyle(color: Color(0xFFCCCCCC), fontSize: 15)),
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
                                      color: const Color(0xFF2C2C2C),
                                      child: const Icon(Icons.music_note, color: Colors.white54),
                                    ),
                                  ),
                                ),
                                title: Text(
                                  video.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                                subtitle: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        video.author,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(color: Color(0xFFCCCCCC), fontSize: 12),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    if (DownloaderProvider.isStudioOfficial(video))
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.deepPurpleAccent.withValues(alpha: 0.25),
                                          borderRadius: BorderRadius.circular(4),
                                          border: Border.all(color: Colors.deepPurpleAccent.withValues(alpha: 0.5)),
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
                                  tooltip: 'Descargar canción',
                                  icon: const Icon(Icons.download_rounded, color: Colors.deepPurpleAccent, size: 28),
                                  onPressed: () {
                                    _startDownload(video.url);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Descarga iniciada'),
                                        duration: Duration(seconds: 2),
                                      ),
                                    );
                                  },
                                ),
                              );
                            },
                          ),
              ),
            ],
          ),
          // Tab 2: Descargas de música en progreso / historial
          Column(
            children: [
              if (downloader.activeDownloads.any((t) => !t.isDownloading))
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () => downloader.clearFinishedMusicDownloads(),
                    icon: const Icon(Icons.clear_all, size: 18, color: Colors.white70),
                    label: const Text('Limpiar terminadas', style: TextStyle(color: Colors.white70, fontSize: 12)),
                  ),
                ),
              Expanded(
                child: downloader.activeDownloads.isEmpty
                    ? const Center(
                        child: Text(
                          'No hay descargas de música en progreso.',
                          style: TextStyle(color: Colors.white54, fontSize: 14),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: downloader.activeDownloads.length,
                        itemBuilder: (context, index) {
                          final task = downloader.activeDownloads[index];
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1E1E1E),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: task.hasError
                                    ? Colors.redAccent.withValues(alpha: 0.4)
                                    : task.isDownloading
                                        ? Colors.deepPurpleAccent.withValues(alpha: 0.5)
                                        : Colors.greenAccent.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      task.hasError
                                          ? Icons.error_outline
                                          : task.isDownloading
                                              ? Icons.downloading_rounded
                                              : Icons.check_circle_outline,
                                      color: task.hasError
                                          ? Colors.redAccent
                                          : task.isDownloading
                                              ? Colors.cyanAccent
                                              : Colors.greenAccent,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        task.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(task.status, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                                if (task.isDownloading) ...[
                                  const SizedBox(height: 8),
                                  LinearProgressIndicator(
                                    value: task.progress >= 0 ? task.progress : null,
                                    backgroundColor: Colors.white12,
                                    valueColor: const AlwaysStoppedAnimation<Color>(Colors.deepPurpleAccent),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
},
);
}
}
