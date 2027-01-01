import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'package:audio_video_progress_bar/audio_video_progress_bar.dart';
import 'package:just_audio/just_audio.dart';
import '../providers/audio_provider.dart';
import '../providers/downloader_provider.dart';
import '../providers/theme_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/lyrics_service.dart';
import '../widgets/device_output_dialog.dart';
import '../widgets/song_artwork.dart';
import '../widgets/queue_sheet.dart';
import 'equalizer_screen.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({Key? key}) : super(key: key);

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  bool _showLyrics = false;
  List<LyricsLine> _lyrics = [];
  bool _loadingLyrics = false;
  String? _loadedSongKey;
  int _lyricsOffsetMs = 0;
  final ScrollController _lyricsScrollController = ScrollController();
  int _lastActiveIndex = -1;
  DateTime? _lastUserScrollTime;

  @override
  void dispose() {
    _lyricsScrollController.dispose();
    super.dispose();
  }

  void _loadLyricsForSong(SongModel song) async {
    final key = '${song.title}_${song.artist}';
    if (_loadedSongKey == key) return;
    setState(() {
      _loadingLyrics = true;
      _loadedSongKey = key;
      _lastActiveIndex = -1;
    });

    final prefs = await SharedPreferences.getInstance();
    final savedOffset = prefs.getInt('lyrics_offset_${song.id}') ?? 0;

    final fetched = await LyricsService.fetchLyrics(song.title, song.artist ?? '');
    if (mounted) {
      setState(() {
        _lyrics = fetched;
        _loadingLyrics = false;
        _lyricsOffsetMs = savedOffset;
      });
    }
  }

  void _updateLyricsOffset(int deltaMs, int songId) async {
    setState(() {
      _lyricsOffsetMs += deltaMs;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('lyrics_offset_$songId', _lyricsOffsetMs);
  }

  void _resetLyricsOffset(int songId) async {
    setState(() {
      _lyricsOffsetMs = 0;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('lyrics_offset_$songId');
  }

  void _showManualLyricsSearchDialog() {
    final current = Provider.of<AudioProvider>(context, listen: false).currentSong;
    final ctrl = TextEditingController(text: current?.title ?? '');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF222222),
        title: const Text('Buscar letra manualmente', style: TextStyle(color: Colors.white, fontSize: 16)),
        content: TextField(
          controller: ctrl,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Ej. Artista Canción',
            hintStyle: TextStyle(color: Colors.white54),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () async {
              final q = ctrl.text.trim();
              Navigator.pop(ctx);
              if (q.isEmpty) return;
              setState(() => _loadingLyrics = true);
              final found = await LyricsService.searchLyricsManual(q);
              if (mounted) {
                setState(() {
                  _lyrics = found;
                  _loadingLyrics = false;
                });
              }
            },
            child: const Text('Buscar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.keyboard_arrow_down, color: Colors.white, size: 35),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Reproduciendo',
          style: TextStyle(color: Colors.white70, fontSize: 14),
        ),
        centerTitle: true,
        actions: [
          Selector<AudioProvider, int>(
            selector: (_, p) => p.upNextQueue.length,
            builder: (context, queueCount, _) {
              return IconButton(
                icon: Badge(
                  isLabelVisible: queueCount > 0,
                  label: Text('$queueCount', style: const TextStyle(fontSize: 10)),
                  backgroundColor: Theme.of(context).primaryColor,
                  child: Icon(
                    Icons.queue_music_rounded,
                    color: queueCount > 0 ? ThemeProvider.accentColor(context) : Colors.white,
                  ),
                ),
                tooltip: 'Cola de reproducción',
                onPressed: () => showQueueBottomSheet(context),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.equalizer, color: Colors.white),
            tooltip: 'Ecualizador',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const EqualizerScreen()),
              );
            },
          ),
          IconButton(
            icon: Icon(
              Icons.lyrics,
              color: _showLyrics ? Theme.of(context).primaryColor : Colors.white70,
            ),
            tooltip: 'Letra',
            onPressed: () {
              setState(() {
                _showLyrics = !_showLyrics;
              });
            },
          ),
        ],
      ),
      body: Selector<AudioProvider, SongModel?>(
        selector: (context, provider) => provider.currentSong,
        builder: (context, song, child) {
          if (song == null) return const SizedBox.shrink();

          if (_showLyrics && _loadedSongKey != '${song.title}_${song.artist}') {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _loadLyricsForSong(song);
            });
          }

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Artwork or Lyrics View
                Expanded(
                  child: Center(
                    child: _showLyrics
                        ? _buildLyricsView(context)
                        : Hero(
                            tag: 'artwork_${song.id}',
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(30),
                                boxShadow: [
                                  BoxShadow(
                                    color: Theme.of(context).primaryColor.withValues(alpha: 0.28),
                                    blurRadius: 28,
                                    spreadRadius: 4,
                                  ),
                                ],
                              ),
                              child: SongArtworkWidget(
                                song: song,
                                size: 300,
                                borderRadius: 30,
                                isCloud: Provider.of<AudioProvider>(context, listen: false).isCloudSong(song),
                                isDiscovery: Provider.of<AudioProvider>(context, listen: false).isPlayingDiscoverySong,
                              ),
                            ),
                          ),
                  ),
                ),
                
                const SizedBox(height: 30),
                
                // Title and Artist
                Text(
                  song.title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  song.artist ?? "Artista desconocido",
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFDDDDDD),
                    fontWeight: FontWeight.w500,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 12),
                Consumer<AudioProvider>(
                  builder: (context, provider, child) {
                    final isFav = provider.isFavorite(song.id);
                    final isCloud = provider.isCloudSong(song);
                    final isDiscovery = provider.isPlayingDiscoverySong;

                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isDiscovery)
                          Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.amberAccent.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: Colors.amberAccent.withOpacity(0.5)),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  '✨ Recomendada • ${provider.currentDiscoverySeedInfo}',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.amberAccent,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: provider.isCurrentDiscoverySaved
                                            ? Colors.green.shade700
                                            : Colors.pinkAccent,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                      ),
                                      icon: Icon(
                                        provider.isCurrentDiscoverySaved ? Icons.check_circle : Icons.favorite,
                                        size: 16,
                                      ),
                                      label: Text(
                                        provider.isCurrentDiscoverySaved ? '¡Guardada!' : 'Me gusta (Guardar)',
                                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                                      ),
                                      onPressed: provider.isCurrentDiscoverySaved
                                          ? null
                                          : () async {
                                              final ok = await provider.likeCurrentDiscoverySong();
                                              if (ok && context.mounted) {
                                                ScaffoldMessenger.of(context).showSnackBar(
                                                  const SnackBar(
                                                    backgroundColor: Colors.green,
                                                    content: Text('✅ Canción guardada permanentemente en tu Lista de Canciones'),
                                                  ),
                                                );
                                              }
                                            },
                                    ),
                                    const SizedBox(width: 10),
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.white,
                                        side: const BorderSide(color: Colors.redAccent),
                                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                      ),
                                      icon: const Icon(Icons.close, color: Colors.redAccent, size: 16),
                                      label: const Text(
                                        '✕ Quitar',
                                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                                      ),
                                      onPressed: () async {
                                        await provider.dislikeCurrentDiscoverySong();
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        if (provider.isConnectingCloudStream)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 8),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.lightBlueAccent),
                                ),
                                SizedBox(width: 8),
                                Text(
                                  'Conectando audio en la nube...',
                                  style: TextStyle(color: Colors.lightBlueAccent, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            InkWell(
                              borderRadius: BorderRadius.circular(20),
                              onTap: () => provider.toggleFavorite(song),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                decoration: BoxDecoration(
                                  color: isFav ? Colors.redAccent.withValues(alpha: 0.15) : Colors.white10,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: isFav ? Colors.redAccent.withValues(alpha: 0.6) : Colors.white24,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      isFav ? Icons.favorite : Icons.favorite_border,
                                      color: isFav ? Colors.redAccent : Colors.white70,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      isFav ? 'En tus favoritas' : 'Añadir a favoritas',
                                      style: TextStyle(
                                        color: isFav ? Colors.redAccent : Colors.white70,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(20),
                              onTap: () => showQueueBottomSheet(context),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                decoration: BoxDecoration(
                                  color: provider.hasCustomQueue
                                      ? Theme.of(context).primaryColor.withValues(alpha: 0.2)
                                      : Colors.white10,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: provider.hasCustomQueue
                                        ? Theme.of(context).primaryColor.withValues(alpha: 0.65)
                                        : Colors.white24,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.queue_music_rounded,
                                      color: provider.hasCustomQueue
                                          ? ThemeProvider.accentColor(context)
                                          : Colors.white70,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      provider.hasCustomQueue
                                          ? 'Cola (${provider.upNextQueue.length})'
                                          : 'Cola',
                                      style: TextStyle(
                                        color: provider.hasCustomQueue
                                            ? ThemeProvider.accentColor(context)
                                            : Colors.white70,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (isCloud)
                              InkWell(
                                borderRadius: BorderRadius.circular(20),
                                onTap: () {
                                  final downloader = Provider.of<DownloaderProvider>(context, listen: false);
                                  downloader.downloadCloudSong(
                                    {
                                      'title': song.title,
                                      'artist': song.artist ?? '',
                                      'youtube_id': song.getMap['youtube_id']?.toString() ?? '',
                                    },
                                    onSuccess: () {
                                      provider.fetchSongs();
                                    },
                                  );
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('Descargando "${song.title}" a este dispositivo...')),
                                  );
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: Colors.lightBlueAccent.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(color: Colors.lightBlueAccent.withValues(alpha: 0.6)),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.download_rounded, color: Colors.lightBlueAccent, size: 18),
                                      SizedBox(width: 6),
                                      Text(
                                        'Descargar offline',
                                        style: TextStyle(color: Colors.lightBlueAccent, fontSize: 13, fontWeight: FontWeight.w600),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 25),
                
                // Progress Bar
                Consumer<AudioProvider>(
                  builder: (context, audioProvider, child) {
                    return ProgressBar(
                      progress: audioProvider.currentPosition,
                      total: audioProvider.totalDuration,
                      progressBarColor: Theme.of(context).primaryColor,
                      baseBarColor: Colors.white24,
                      thumbColor: Theme.of(context).primaryColor,
                      timeLabelTextStyle: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                      onSeek: (duration) {
                        audioProvider.seekTo(duration);
                      },
                    );
                  },
                ),
                
                const SizedBox(height: 20),
                
                // Controls
                Consumer<AudioProvider>(
                  builder: (context, audioProvider, child) {
                    final mode = audioProvider.playbackMode;
                    IconData modeIcon = Icons.shuffle;
                    Color modeColor = Colors.white70;
                    if (mode == 'smart_shuffle') {
                      modeIcon = Icons.auto_awesome;
                      modeColor = Colors.amberAccent;
                    } else if (mode == 'shuffle_local') {
                      modeIcon = Icons.shuffle;
                      modeColor = Theme.of(context).primaryColor;
                    }

                    return Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                color: mode != 'normal'
                                    ? modeColor.withValues(alpha: 0.22)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(14),
                                border: mode != 'normal'
                                    ? Border.all(color: modeColor.withValues(alpha: 0.7))
                                    : null,
                              ),
                              child: IconButton(
                                tooltip: 'Cambiar modo: En orden / Aleatorio / Inteligente',
                                icon: Icon(modeIcon, color: modeColor),
                                onPressed: () async {
                                  await audioProvider.cyclePlaybackMode();
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Modo: ${audioProvider.playbackModeLabel}'),
                                      duration: const Duration(seconds: 1),
                                    ),
                                  );
                                },
                              ),
                            ),
                            IconButton(
                              iconSize: 40,
                              icon: Icon(Icons.skip_previous, color: Theme.of(context).colorScheme.onSurface),
                              onPressed: () => audioProvider.previousSong(),
                            ),
                            Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Theme.of(context).primaryColor,
                                boxShadow: [
                                  BoxShadow(
                                    color: Theme.of(context).primaryColor.withValues(alpha: 0.4),
                                    blurRadius: 15,
                                    spreadRadius: 2,
                                  ),
                                ],
                              ),
                              child: IconButton(
                                iconSize: 50,
                                icon: Icon(
                                  audioProvider.isPlaying ? Icons.pause : Icons.play_arrow,
                                  color: Colors.white,
                                ),
                                onPressed: () => audioProvider.playPause(),
                              ),
                            ),
                            IconButton(
                              iconSize: 40,
                              icon: Icon(Icons.skip_next, color: Theme.of(context).colorScheme.onSurface),
                              onPressed: () => audioProvider.nextSong(),
                            ),
                            Container(
                              decoration: BoxDecoration(
                                color: audioProvider.loopMode != LoopMode.off
                                    ? Theme.of(context).primaryColor.withValues(alpha: 0.22)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(14),
                                border: audioProvider.loopMode != LoopMode.off
                                    ? Border.all(color: Theme.of(context).primaryColor.withValues(alpha: 0.7))
                                    : null,
                              ),
                              child: IconButton(
                                icon: Icon(
                                  audioProvider.loopMode == LoopMode.one ? Icons.repeat_one : Icons.repeat,
                                  color: audioProvider.loopMode != LoopMode.off
                                      ? Theme.of(context).primaryColor
                                      : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                                ),
                                onPressed: () => audioProvider.toggleRepeat(),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          alignment: WrapAlignment.center,
                          children: [
                            InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => audioProvider.cyclePlaybackMode(),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Text(
                                  'Modo: ${audioProvider.playbackModeLabel}',
                                  style: TextStyle(
                                    color: mode == 'smart_shuffle'
                                        ? Colors.amberAccent
                                        : (mode == 'shuffle_local'
                                            ? ThemeProvider.accentColor(context)
                                            : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7)),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () {
                                const speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
                                final curIdx = speeds.indexWhere((s) => (s - audioProvider.playbackSpeed).abs() < 0.05);
                                final next = speeds[(curIdx + 1) % speeds.length];
                                audioProvider.setPlaybackSpeed(next);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: audioProvider.playbackSpeed != 1.0
                                      ? Theme.of(context).primaryColor.withValues(alpha: 0.22)
                                      : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(14),
                                  border: audioProvider.playbackSpeed != 1.0
                                      ? Border.all(color: Theme.of(context).primaryColor.withValues(alpha: 0.6))
                                      : null,
                                ),
                                child: Text(
                                  '⚡ ${audioProvider.playbackSpeed.toStringAsFixed(audioProvider.playbackSpeed == 1.0 || audioProvider.playbackSpeed == 2.0 || audioProvider.playbackSpeed == 1.5 ? 1 : 2)}x',
                                  style: TextStyle(
                                    color: audioProvider.playbackSpeed != 1.0
                                        ? Theme.of(context).primaryColor
                                        : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                // Indicador de dispositivo activo (con soporte Spotify Connect)
                Consumer<AudioProvider>(
                  builder: (context, audioProvider, child) {
                    final isRemote = audioProvider.isControllingRemoteDevice;
                    final labelText = isRemote
                        ? '🔊 Escuchando en: ${audioProvider.remoteOutputDeviceName} (Control remoto)'
                        : (audioProvider.isPlaying
                            ? 'Reproduciendo en: ${audioProvider.currentDeviceName}'
                            : 'Pausado en: ${audioProvider.currentDeviceName}');

                    return InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => showDeviceOutputSwitcherDialog(context),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(
                          color: isRemote
                              ? Colors.greenAccent.withValues(alpha: 0.15)
                              : const Color(0xFF202020),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: (audioProvider.isPlaying || isRemote)
                                ? Colors.greenAccent.withValues(alpha: 0.6)
                                : Colors.white24,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isRemote ? Icons.speaker_group_rounded : audioProvider.currentDeviceIcon,
                              size: 16,
                              color: (audioProvider.isPlaying || isRemote) ? Colors.greenAccent : Colors.white70,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                labelText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: (audioProvider.isPlaying || isRemote) ? Colors.greenAccent : Colors.white70,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Icon(Icons.swap_horiz_rounded, size: 15, color: Colors.white54),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 24),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showDeviceDialog(BuildContext context, AudioProvider provider) {
    final otherDevices = provider.connectedDevices
        .where((d) => d['id'] != provider.deviceId)
        .toList();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF262626),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.speaker_group_outlined, color: Colors.greenAccent),
            SizedBox(width: 10),
            Text('Salida de Audio', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Dispositivo actual:',
                style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF1A1A1A),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.greenAccent.withOpacity(0.4)),
                ),
                child: Row(
                  children: [
                    Icon(provider.currentDeviceIcon, color: Colors.greenAccent, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            provider.currentDeviceName,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                          Text(
                            provider.isPlaying ? 'Reproduciendo audio aquí' : 'En pausa',
                            style: const TextStyle(color: Colors.greenAccent, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.check_circle, color: Colors.greenAccent, size: 20),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Otros dispositivos activos:',
                style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              if (otherDevices.isEmpty)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E1E),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'Inicia sesión en tu computadora o en otro celular con tu usuario y contraseña para transferir la música entre ellos.',
                    style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.4),
                  ),
                )
              else
                ...otherDevices.map((dev) {
                  final devName = dev['name'] ?? 'Dispositivo';
                  final platform = dev['platform'] ?? 'device';
                  final isComputer = platform == 'web' || platform == 'windows' || platform == 'desktop';
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E1E1E),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Row(
                      children: [
                        Icon(isComputer ? Icons.computer : Icons.smartphone, color: const Color(0xFFB388FF), size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(devName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                              const Text('En línea', style: TextStyle(color: Colors.white38, fontSize: 11)),
                            ],
                          ),
                        ),
                        ElevatedButton.icon(
                          onPressed: () {
                            provider.switchAudioOutput(dev['id']);
                            Navigator.pop(ctx);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Transfiriendo reproducción a $devName...'),
                                backgroundColor: const Color(0xFF7C4DFF),
                              ),
                            );
                          },
                          icon: const Icon(Icons.play_arrow, size: 16, color: Colors.white),
                          label: const Text('Pasar aquí', style: TextStyle(fontSize: 12, color: Colors.white)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF7C4DFF),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cerrar', style: TextStyle(color: Colors.deepPurpleAccent)),
          ),
        ],
      ),
    );
  }

  Widget _buildLyricsView(BuildContext context) {
    if (_loadingLyrics) {
      return const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Buscando letra...', style: TextStyle(color: Colors.white70)),
        ],
      );
    }

    if (_lyrics.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.lyrics_outlined, size: 60, color: Colors.white24),
            const SizedBox(height: 12),
            const Text('No se encontró letra para esta canción', style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton(
                  onPressed: () {
                    final current = Provider.of<AudioProvider>(context, listen: false).currentSong;
                    if (current != null) {
                      _loadedSongKey = null;
                      _loadLyricsForSong(current);
                    }
                  },
                  child: const Text('Reintentar'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.search, size: 16),
                  label: const Text('Buscar manualmente'),
                  onPressed: () => _showManualLyricsSearchDialog(),
                ),
              ],
            ),
          ],
        ),
      );
    }

    final hasSyncedLyrics = _lyrics.any((l) => l.timestamp > Duration.zero);

    return Consumer<AudioProvider>(
      builder: (context, provider, child) {
        final currentPos = provider.currentPosition;
        // Compensación de corte de silencio (+/- ms)
        final effectivePos = currentPos + Duration(milliseconds: _lyricsOffsetMs);

        // Buscar línea activa
        int activeIndex = -1;
        if (hasSyncedLyrics) {
          for (int i = 0; i < _lyrics.length; i++) {
            if (_lyrics[i].timestamp <= effectivePos) {
              activeIndex = i;
            } else {
              break;
            }
          }
        }

        // Auto-desplazamiento suave para centrar la letra activa
        if (activeIndex != _lastActiveIndex && activeIndex != -1) {
          _lastActiveIndex = activeIndex;
          final now = DateTime.now();
          final userRecentlyScrolled = _lastUserScrollTime != null &&
              now.difference(_lastUserScrollTime!).inSeconds < 3;

          if (!userRecentlyScrolled && _lyricsScrollController.hasClients) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!_lyricsScrollController.hasClients) return;
              final target = (activeIndex * 60.0) - 140.0;
              final maxScroll = _lyricsScrollController.position.maxScrollExtent;
              final clamped = target.clamp(0.0, maxScroll);
              _lyricsScrollController.animateTo(
                clamped,
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic,
              );
            });
          }
        }

        final currentSong = provider.currentSong;

        return Container(
          decoration: BoxDecoration(
            color: const Color(0xFF1E1E1E),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white12),
          ),
          child: Column(
            children: [
              // Barra de sincronización / calibración de silencio
              if (hasSyncedLyrics && currentSong != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: const BoxDecoration(
                    color: Color(0xFF161616),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.sync, size: 14, color: Colors.white54),
                      const SizedBox(width: 4),
                      const Text(
                        'Silencio:',
                        style: TextStyle(fontSize: 11, color: Colors.white54),
                      ),
                      const SizedBox(width: 6),
                      // -0.5s
                      InkWell(
                        onTap: () => _updateLyricsOffset(-500, currentSong.id),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white12,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text('-0.5s', style: TextStyle(fontSize: 10, color: Colors.white70)),
                        ),
                      ),
                      const SizedBox(width: 4),
                      // -0.1s
                      InkWell(
                        onTap: () => _updateLyricsOffset(-100, currentSong.id),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white12,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text('-0.1s', style: TextStyle(fontSize: 10, color: Colors.white70)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      // Indicador de Offset actual
                      GestureDetector(
                        onTap: () => _resetLyricsOffset(currentSong.id),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: _lyricsOffsetMs != 0 ? Colors.deepPurpleAccent.withOpacity(0.3) : Colors.transparent,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${_lyricsOffsetMs >= 0 ? '+' : ''}${(_lyricsOffsetMs / 1000.0).toStringAsFixed(1)}s',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: _lyricsOffsetMs != 0 ? Colors.cyanAccent : Colors.white70,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      // +0.1s
                      InkWell(
                        onTap: () => _updateLyricsOffset(100, currentSong.id),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white12,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text('+0.1s', style: TextStyle(fontSize: 10, color: Colors.white70)),
                        ),
                      ),
                      const SizedBox(width: 4),
                      // +0.5s
                      InkWell(
                        onTap: () => _updateLyricsOffset(500, currentSong.id),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white12,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text('+0.5s', style: TextStyle(fontSize: 10, color: Colors.white70)),
                        ),
                      ),
                      if (_lyricsOffsetMs != 0) ...[
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: () => _resetLyricsOffset(currentSong.id),
                          borderRadius: BorderRadius.circular(8),
                          child: const Padding(
                            padding: EdgeInsets.all(2.0),
                            child: Icon(Icons.restart_alt, size: 14, color: Colors.orangeAccent),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              // Lista con seguimiento en tiempo real
              Expanded(
                child: NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification is ScrollStartNotification && notification.dragDetails != null) {
                      _lastUserScrollTime = DateTime.now();
                    }
                    return false;
                  },
                  child: ListView.builder(
                    controller: _lyricsScrollController,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                    itemCount: _lyrics.length,
                    itemBuilder: (context, index) {
                      final line = _lyrics[index];
                      final isActive = index == activeIndex;
                      final isNear = (index - activeIndex).abs() == 1;

                      return GestureDetector(
                        onTap: hasSyncedLyrics
                            ? () {
                                final seekTarget = line.timestamp - Duration(milliseconds: _lyricsOffsetMs);
                                provider.seekTo(seekTarget < Duration.zero ? Duration.zero : seekTarget);
                              }
                            : null,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          margin: const EdgeInsets.symmetric(vertical: 4.0),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: isActive ? Colors.deepPurpleAccent.withOpacity(0.22) : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                            border: isActive
                                ? Border.all(color: Colors.deepPurpleAccent.withOpacity(0.4), width: 1)
                                : null,
                          ),
                          child: Text(
                            line.text,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: isActive ? 21 : (isNear ? 16 : 15),
                              fontWeight: isActive ? FontWeight.bold : FontWeight.w400,
                              color: isActive
                                  ? Colors.white
                                  : (isNear ? Colors.white70 : const Color(0xFF757575)),
                              height: 1.3,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}