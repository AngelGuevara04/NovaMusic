import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../providers/downloader_provider.dart';
import '../services/autocomplete_service.dart';
import '../widgets/search_autocomplete_field.dart';

class _VideoSearchItem {
  final String id;
  final String title;
  final String author;
  final String durationText;
  final String thumbnailUrl;
  final String url;

  _VideoSearchItem({
    required this.id,
    required this.title,
    required this.author,
    required this.durationText,
    required this.thumbnailUrl,
    required this.url,
  });
}

class VideoDownloaderScreen extends StatefulWidget {
  const VideoDownloaderScreen({Key? key}) : super(key: key);

  @override
  State<VideoDownloaderScreen> createState() => _VideoDownloaderScreenState();
}

class _VideoDownloaderScreenState extends State<VideoDownloaderScreen> {
  final TextEditingController _queryController = TextEditingController();
  final YoutubeExplode _yt = YoutubeExplode();

  bool _isSearching = false;
  String _selectedQuality = '720';
  List<_VideoSearchItem> _results = [];

  @override
  void dispose() {
    _queryController.dispose();
    _yt.close();
    super.dispose();
  }

  String _formatDuration(Duration? d) {
    if (d == null) return '';
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  Future<void> _performSearchOrUrl(DownloaderProvider downloader) async {
    final q = _queryController.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();

    if (q.startsWith('http://') || q.startsWith('https://')) {
      downloader.startVideoDownload(
        url: q,
        titleHint: 'Video desde enlace',
        quality: _selectedQuality,
      );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Descarga de video iniciada (revisa "En progreso")')),
      );
      return;
    }

    setState(() {
      _isSearching = true;
      _results = [];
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
            if (mounted) {
              setState(() => _results = items);
            }
          }
        }
      } else {
        final found = (await _yt.search.search(q).timeout(const Duration(seconds: 12))).take(15);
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
        if (mounted) {
          setState(() => _results = items);
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudieron buscar videos: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSearching = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<DownloaderProvider>(
      builder: (context, downloader, _) {
        final activeCount = downloader.activeVideoDownloadsCount;
        final jobs = downloader.videoDownloads;

        return DefaultTabController(
          length: 2,
          child: Scaffold(
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              elevation: 0,
              title: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Descargar Videos', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  Text('Módulo adicional • MP4', style: TextStyle(fontSize: 12, color: Colors.white60)),
                ],
              ),
              bottom: TabBar(
                indicatorColor: Colors.deepPurpleAccent,
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white54,
                tabs: [
                  const Tab(text: 'Buscar'),
                  Tab(
                    text: activeCount > 0
                        ? 'En progreso ($activeCount)'
                        : 'En progreso (${jobs.length})',
                  ),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                      child: SearchAutocompleteField(
                        controller: _queryController,
                        hintText: kIsWeb
                            ? 'Buscar en YouTube o pegar link (YouTube, TikTok, etc.)...'
                            : 'Buscar video en YouTube o pegar link...',
                        fillColor: const Color(0xFF232323),
                        fetchSuggestions: AutocompleteService.fetchYouTubeSuggestions,
                        onSubmit: (_) => _performSearchOrUrl(downloader),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      child: Row(
                        children: [
                          const Text('Calidad:', style: TextStyle(color: Colors.white70, fontSize: 12)),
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
                                selected: _selectedQuality == q.$1,
                                selectedColor: Colors.deepPurpleAccent,
                                backgroundColor: const Color(0xFF232323),
                                labelStyle: TextStyle(
                                  color: _selectedQuality == q.$1 ? Colors.white : Colors.white70,
                                  fontSize: 12,
                                ),
                                onSelected: (_) => setState(() => _selectedQuality = q.$1),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _isSearching
                          ? const Center(child: CircularProgressIndicator())
                          : _results.isEmpty
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Text(
                                      kIsWeb
                                          ? 'Busca un video o pega un enlace para guardarlo en Videos/NovaMusic.'
                                          : 'Busca un video o pega un enlace de YouTube para guardarlo en Movies/NovaMusic.',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(color: Colors.white54, fontSize: 14),
                                    ),
                                  ),
                                )
                              : ListView.builder(
                                  itemCount: _results.length,
                                  itemBuilder: (context, index) {
                                    final item = _results[index];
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
                                                  color: const Color(0xFF2C2C2C),
                                                  child: const Icon(Icons.ondemand_video, color: Colors.white54),
                                                ),
                                              )
                                            : Container(
                                                width: 72,
                                                height: 48,
                                                color: const Color(0xFF2C2C2C),
                                                child: const Icon(Icons.ondemand_video, color: Colors.white54),
                                              ),
                                      ),
                                      title: Text(
                                        item.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
                                      ),
                                      subtitle: Text(
                                        item.durationText.isNotEmpty
                                            ? '${item.author} • ${item.durationText}'
                                            : item.author,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(color: Colors.white60, fontSize: 12),
                                      ),
                                      trailing: IconButton(
                                        icon: const Icon(Icons.download_for_offline, color: Colors.deepPurpleAccent, size: 30),
                                        onPressed: () {
                                          downloader.startVideoDownload(
                                            url: item.url,
                                            titleHint: item.title,
                                            quality: _selectedQuality,
                                          );
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(
                                              content: Text('Descargando "${item.title}" (ver en "En progreso")'),
                                              duration: const Duration(seconds: 2),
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
                // Tab 2: Descargas de video en progreso / historial
                Column(
                  children: [
                    if (jobs.any((j) => !j.isDownloading))
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () => downloader.clearFinishedVideoDownloads(),
                          icon: const Icon(Icons.clear_all, size: 18, color: Colors.white70),
                          label: const Text('Limpiar terminadas', style: TextStyle(color: Colors.white70, fontSize: 12)),
                        ),
                      ),
                    Expanded(
                      child: jobs.isEmpty
                          ? const Center(
                              child: Text(
                                'No hay descargas de video en progreso.',
                                style: TextStyle(color: Colors.white54, fontSize: 14),
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.all(12),
                              itemCount: jobs.length,
                              itemBuilder: (context, index) {
                                final job = jobs[index];
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF1E1E1E),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: job.hasError
                                          ? Colors.redAccent.withValues(alpha: 0.4)
                                          : job.isDownloading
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
                                            job.hasError
                                                ? Icons.error_outline
                                                : job.isDownloading
                                                    ? Icons.downloading_rounded
                                                    : Icons.check_circle_outline,
                                            color: job.hasError
                                                ? Colors.redAccent
                                                : job.isDownloading
                                                    ? Colors.cyanAccent
                                                    : Colors.greenAccent,
                                            size: 20,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              job.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                                            ),
                                          ),
                                          if (job.isDownloading)
                                            IconButton(
                                              tooltip: 'Cancelar descarga',
                                              icon: const Icon(Icons.close, color: Colors.redAccent, size: 20),
                                              onPressed: () => downloader.cancelVideoDownload(job.id),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(job.status, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                                      if (job.isDownloading) ...[
                                        const SizedBox(height: 8),
                                        LinearProgressIndicator(
                                          value: job.progress >= 0 ? job.progress : null,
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
