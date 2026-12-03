import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:ffmpeg_kit_flutter_audio/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_audio/return_code.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:media_scanner/media_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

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

class _VideoDownloadJob {
  final String id;
  String title;
  String status;
  double progress;
  bool isDownloading;
  bool hasError;
  String? savedPath;

  _VideoDownloadJob({
    required this.id,
    required this.title,
    this.status = 'Iniciando...',
    this.progress = 0.0,
    this.isDownloading = true,
    this.hasError = false,
    this.savedPath,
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
  String _selectedQuality = '720'; // '360' | '720' | '1080'
  List<_VideoSearchItem> _results = [];
  final List<_VideoDownloadJob> _jobs = [];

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

  Future<void> _performSearchOrUrl() async {
    final q = _queryController.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();

    if (q.startsWith('http://') || q.startsWith('https://')) {
      await _startVideoDownload(url: q, titleHint: 'Video desde enlace');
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

  Future<void> _startVideoDownload({
    required String url,
    required String titleHint,
  }) async {
    final job = _VideoDownloadJob(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      title: titleHint,
      status: 'Preparando descarga (${_selectedQuality}p)...',
    );
    setState(() => _jobs.insert(0, job));

    if (kIsWeb) {
      await _downloadOnPc(job, url);
    } else {
      await _downloadOnAndroid(job, url);
    }
  }

  Future<void> _downloadOnPc(_VideoDownloadJob job, String url) async {
    try {
      setState(() {
        job.progress = -1.0;
        job.status = 'Descargando MP4 en Videos/NovaMusic...';
      });
      final uri = Uri.parse(
        '/api/download-video?url=${Uri.encodeComponent(url)}&quality=${Uri.encodeComponent(_selectedQuality)}&title=${Uri.encodeComponent(job.title)}',
      );
      final res = await http.get(uri).timeout(const Duration(minutes: 5));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map && data['ok'] == true) {
          if (mounted) {
            setState(() {
              job.title = (data['filename'] ?? job.title).toString();
              job.savedPath = (data['path'] ?? '').toString();
              job.progress = 1.0;
              job.isDownloading = false;
              job.status = 'Guardado en Videos/NovaMusic';
            });
          }
          return;
        }
      }
      throw Exception('HTTP ${res.statusCode}');
    } catch (e) {
      if (mounted) {
        setState(() {
          job.isDownloading = false;
          job.hasError = true;
          job.status = 'Error al descargar video ($e)';
        });
      }
    }
  }

  Future<void> _ensureAndroidStoragePermission() async {
    if (!Platform.isAndroid) return;
    final storageStatus = await Permission.storage.status;
    if (!storageStatus.isGranted) {
      await Permission.storage.request();
    }
    final manageStatus = await Permission.manageExternalStorage.status;
    if (!manageStatus.isGranted) {
      await Permission.manageExternalStorage.request();
    }
  }

  Future<String> _getAndroidVideoDirectory() async {
    await _ensureAndroidStoragePermission();
    final moviesDir = Directory('/storage/emulated/0/Movies/NovaMusic');
    try {
      if (!await moviesDir.exists()) {
        await moviesDir.create(recursive: true);
      }
      return moviesDir.path;
    } catch (_) {
      final dlDir = Directory('/storage/emulated/0/Download/NovaMusic_Videos');
      if (!await dlDir.exists()) {
        await dlDir.create(recursive: true);
      }
      return dlDir.path;
    }
  }

  Future<void> _downloadOnAndroid(_VideoDownloadJob job, String url) async {
    File? tempVideo;
    File? tempAudio;
    File? tempMerged;
    try {
      final video = await _yt.videos.get(url).timeout(const Duration(seconds: 12));
      if (mounted) {
        setState(() {
          job.title = video.title;
          job.status = 'Obteniendo calidades disponibles...';
        });
      }

      StreamManifest manifest;
      try {
        manifest = await _yt.videos.streamsClient
            .getManifest(video.id, requireWatchPage: false)
            .timeout(const Duration(seconds: 12));
      } catch (_) {
        manifest = await _yt.videos.streamsClient
            .getManifest(video.id)
            .timeout(const Duration(seconds: 12));
      }

      final targetHeight = int.tryParse(_selectedQuality) ?? 720;
      final tempDir = await getTemporaryDirectory();
      final safeName = '${video.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.mp4';
      final destDir = await _getAndroidVideoDirectory();
      final destPath = '$destDir/$safeName';

      // Preferir muxed (video + audio juntos) si cumple la calidad; si pide 1080p y hay videoOnly superior, combinar con FFmpeg
      MuxedStreamInfo? chosenMuxed;
      if (manifest.muxed.isNotEmpty) {
        final muxedList = manifest.muxed.toList()
          ..sort((a, b) => a.videoResolution.height.compareTo(b.videoResolution.height));
        chosenMuxed = muxedList.lastWhere(
          (m) => m.videoResolution.height <= targetHeight,
          orElse: () => muxedList.first,
        );
      }

      final bool needsSeparateMerge = targetHeight >= 1080 &&
          (chosenMuxed == null || chosenMuxed.videoResolution.height < 1080) &&
          manifest.videoOnly.isNotEmpty &&
          manifest.audioOnly.isNotEmpty;

      if (!needsSeparateMerge && chosenMuxed != null) {
        final stream = _yt.videos.streamsClient.get(chosenMuxed);
        tempVideo = File('${tempDir.path}/${job.id}_muxed.mp4');
        final sink = tempVideo.openWrite();
        final totalBytes = chosenMuxed.size.totalBytes;
        int received = 0;

        await for (final chunk in stream.timeout(const Duration(seconds: 20))) {
          received += chunk.length;
          sink.add(chunk);
          if (mounted && totalBytes > 0) {
            setState(() {
              job.progress = (received / totalBytes).clamp(0.0, 0.95);
              job.status = 'Descargando ${chosenMuxed!.videoResolution.height}p (${(job.progress * 100).toInt()}%)...';
            });
          }
        }
        await sink.close();
        await tempVideo.copy(destPath);
      } else if (manifest.videoOnly.isNotEmpty && manifest.audioOnly.isNotEmpty) {
        final vList = manifest.videoOnly.where((v) => v.container.name.toLowerCase() == 'mp4').toList();
        final vPool = vList.isNotEmpty ? vList : manifest.videoOnly.toList();
        vPool.sort((a, b) => a.videoResolution.height.compareTo(b.videoResolution.height));
        final chosenVideo = vPool.lastWhere(
          (v) => v.videoResolution.height <= targetHeight,
          orElse: () => vPool.first,
        );
        final aList = manifest.audioOnly.where((a) => a.container.name.toLowerCase() == 'mp4').toList();
        final chosenAudio = aList.isNotEmpty
            ? aList.withHighestBitrate()
            : manifest.audioOnly.withHighestBitrate();

        tempVideo = File('${tempDir.path}/${job.id}_v.${chosenVideo.container.name}');
        tempAudio = File('${tempDir.path}/${job.id}_a.${chosenAudio.container.name}');
        tempMerged = File('${tempDir.path}/${job.id}_out.mp4');

        final totalBytes = chosenVideo.size.totalBytes + chosenAudio.size.totalBytes;
        int received = 0;

        final vSink = tempVideo.openWrite();
        await for (final chunk in _yt.videos.streamsClient.get(chosenVideo).timeout(const Duration(seconds: 20))) {
          received += chunk.length;
          vSink.add(chunk);
          if (mounted && totalBytes > 0) {
            setState(() {
              job.progress = (received / totalBytes * 0.85).clamp(0.0, 0.85);
              job.status = 'Descargando video ${chosenVideo.videoResolution.height}p...';
            });
          }
        }
        await vSink.close();

        final aSink = tempAudio.openWrite();
        await for (final chunk in _yt.videos.streamsClient.get(chosenAudio).timeout(const Duration(seconds: 20))) {
          received += chunk.length;
          aSink.add(chunk);
          if (mounted && totalBytes > 0) {
            setState(() {
              job.progress = (received / totalBytes * 0.85).clamp(0.0, 0.85);
              job.status = 'Descargando pista de audio...';
            });
          }
        }
        await aSink.close();

        if (mounted) {
          setState(() {
            job.progress = 0.9;
            job.status = 'Combinando video y audio...';
          });
        }

        final session = await FFmpegKit.execute(
          '-y -i "${tempVideo.path}" -i "${tempAudio.path}" -c:v copy -c:a aac "${tempMerged.path}"',
        );
        final rc = await session.getReturnCode();
        if (!ReturnCode.isSuccess(rc) || !await tempMerged.exists()) {
          throw Exception('Error combinando video/audio');
        }
        await tempMerged.copy(destPath);
      } else {
        throw Exception('No hay streams de video disponibles');
      }

      try {
        await MediaScanner.loadMedia(path: destPath);
      } catch (_) {}

      if (mounted) {
        setState(() {
          job.progress = 1.0;
          job.isDownloading = false;
          job.savedPath = destPath;
          job.status = 'Guardado en Movies/NovaMusic';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          job.isDownloading = false;
          job.hasError = true;
          job.status = 'Error al descargar video ($e)';
        });
      }
    } finally {
      for (final f in [tempVideo, tempAudio, tempMerged]) {
        if (f != null && await f.exists()) {
          await f.delete().catchError((_) => f);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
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
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: TextField(
              controller: _queryController,
              style: const TextStyle(color: Colors.white),
              onSubmitted: (_) => _performSearchOrUrl(),
              decoration: InputDecoration(
                hintText: kIsWeb
                    ? 'Buscar en YouTube o pegar link (YouTube, TikTok, etc.)...'
                    : 'Buscar video en YouTube o pegar link...',
                hintStyle: const TextStyle(color: Colors.white60, fontSize: 13),
                filled: true,
                fillColor: const Color(0xFF232323),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.search, color: Colors.white70),
                  onPressed: _performSearchOrUrl,
                ),
              ),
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
          if (_jobs.isNotEmpty)
            Container(
              constraints: const BoxConstraints(maxHeight: 165),
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF1C1C1C),
                borderRadius: BorderRadius.circular(12),
              ),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _jobs.length,
                itemBuilder: (context, index) {
                  final job = _jobs[index];
                  return ListTile(
                    dense: true,
                    leading: Icon(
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
                    ),
                    title: Text(
                      job.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(job.status, style: const TextStyle(color: Colors.white70, fontSize: 11)),
                        if (job.isDownloading)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: LinearProgressIndicator(
                              value: job.progress >= 0 ? job.progress : null,
                              backgroundColor: Colors.white12,
                              valueColor: const AlwaysStoppedAnimation<Color>(Colors.deepPurpleAccent),
                            ),
                          ),
                      ],
                    ),
                  );
                },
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
                              onPressed: () => _startVideoDownload(url: item.url, titleHint: item.title),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
