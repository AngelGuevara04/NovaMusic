import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/audio_provider.dart';
import '../providers/theme_provider.dart';
import 'song_artwork.dart';

void showQueueBottomSheet(BuildContext context) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  showModalBottomSheet(
    context: context,
    backgroundColor: isDark ? const Color(0xFF161A18) : Colors.white,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.76,
        minChildSize: 0.42,
        maxChildSize: 0.92,
        builder: (_, scrollController) {
          return Consumer<AudioProvider>(
            builder: (context, provider, _) {
              final current = provider.currentSong;
              final queue = provider.upNextQueue;
              final upcoming = provider.upcomingAutoSongs;
              final primary = Theme.of(context).primaryColor;
              final accent = ThemeProvider.accentColor(context);
              final cardBg = Theme.of(context).cardColor;
              final onSurface = Theme.of(context).colorScheme.onSurface;

              return Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: onSurface.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                    child: Row(
                      children: [
                        Icon(Icons.queue_music_rounded, color: accent),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Cola de reproducción',
                            style: TextStyle(color: onSurface, fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                        ),
                        if (queue.isNotEmpty)
                          TextButton.icon(
                            onPressed: () => provider.clearQueue(),
                            icon: const Icon(Icons.clear_all, size: 18, color: Colors.redAccent),
                            label: const Text('Vaciar', style: TextStyle(color: Colors.redAccent, fontSize: 13)),
                          ),
                      ],
                    ),
                  ),
                  Divider(color: onSurface.withValues(alpha: 0.1), height: 1),
                  Expanded(
                    child: ListView(
                      controller: scrollController,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      children: [
                        if (current != null) ...[
                          Text(
                            'REPRODUCIENDO AHORA',
                            style: TextStyle(
                              color: onSurface.withValues(alpha: 0.55),
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.9,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: primary.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: primary.withValues(alpha: 0.45)),
                            ),
                            child: Row(
                              children: [
                                SongArtworkWidget(
                                  song: current,
                                  size: 46,
                                  borderRadius: 10,
                                  isCloud: provider.isCloudSong(current),
                                  isDiscovery: provider.isPlayingDiscoverySong,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        current.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(color: accent, fontWeight: FontWeight.bold, fontSize: 14),
                                      ),
                                      Text(
                                        current.artist ?? 'Artista desconocido',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(color: onSurface.withValues(alpha: 0.72), fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(Icons.graphic_eq, color: accent, size: 22),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                        ],
                        Row(
                          children: [
                            Text(
                              'A CONTINUACIÓN (${queue.length})',
                              style: TextStyle(
                                color: onSurface.withValues(alpha: 0.55),
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.9,
                              ),
                            ),
                            const Spacer(),
                            if (queue.isNotEmpty)
                              Text(
                                queue.length > 1 ? 'Toca para reproducir • Arrastra ≡' : 'Toca para reproducir',
                                style: TextStyle(color: onSurface.withValues(alpha: 0.42), fontSize: 11),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (queue.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: onSurface.withValues(alpha: 0.08)),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.playlist_play_rounded, color: onSurface.withValues(alpha: 0.3), size: 32),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Agrega canciones desde (⋮) o toca "+" abajo para armar tu cola personalizada.',
                                    style: TextStyle(color: onSurface.withValues(alpha: 0.65), fontSize: 12.5),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          ReorderableListView.builder(
                            shrinkWrap: true,
                            buildDefaultDragHandles: false,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: queue.length,
                            onReorder: (oldIndex, newIndex) => provider.reorderQueue(oldIndex, newIndex),
                            itemBuilder: (ctx, i) {
                              final qSong = queue[i];
                              return Container(
                                key: ValueKey('q_${qSong.id}_$i'),
                                margin: const EdgeInsets.only(bottom: 8),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: primary.withValues(alpha: 0.2)),
                                ),
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                                  onTap: () {
                                    provider.playFromQueue(i);
                                  },
                                  leading: SongArtworkWidget(
                                    song: qSong,
                                    size: 42,
                                    borderRadius: 8,
                                    isCloud: provider.isCloudSong(qSong),
                                  ),
                                  title: Text(
                                    qSong.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: onSurface, fontSize: 14, fontWeight: FontWeight.w600),
                                  ),
                                  subtitle: Text(
                                    qSong.artist ?? 'Artista desconocido',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: onSurface.withValues(alpha: 0.58), fontSize: 12),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: Icon(Icons.close, color: onSurface.withValues(alpha: 0.55), size: 18),
                                        tooltip: 'Quitar de la cola',
                                        onPressed: () => provider.removeFromQueue(i),
                                      ),
                                      ReorderableDragStartListener(
                                        index: i,
                                        child: Padding(
                                          padding: const EdgeInsets.all(6.0),
                                          child: Icon(Icons.drag_handle, color: onSurface.withValues(alpha: 0.45)),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        if (upcoming.isNotEmpty) ...[
                          const SizedBox(height: 18),
                          Row(
                            children: [
                              Text(
                                'PRÓXIMAS DE TU LISTA',
                                style: TextStyle(
                                  color: onSurface.withValues(alpha: 0.55),
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.9,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                'Toca para saltar directo',
                                style: TextStyle(color: onSurface.withValues(alpha: 0.4), fontSize: 11),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ...upcoming.map((uSong) {
                            return Container(
                              margin: const EdgeInsets.only(bottom: 6),
                              decoration: BoxDecoration(
                                color: cardBg.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: ListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                                onTap: () => provider.playSongObject(uSong),
                                leading: SongArtworkWidget(
                                  song: uSong,
                                  size: 40,
                                  borderRadius: 8,
                                  isCloud: provider.isCloudSong(uSong),
                                ),
                                title: Text(
                                  uSong.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: onSurface, fontSize: 13.5, fontWeight: FontWeight.w500),
                                ),
                                subtitle: Text(
                                  uSong.artist ?? 'Artista desconocido',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: onSurface.withValues(alpha: 0.55), fontSize: 11.5),
                                ),
                                trailing: IconButton(
                                  tooltip: 'Subir a la cola',
                                  icon: Icon(Icons.queue_play_next_rounded, color: accent, size: 20),
                                  onPressed: () {
                                    provider.addToQueue(uSong);
                                    ScaffoldMessenger.of(context).hideCurrentSnackBar();
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('Agregada a la cola: ${uSong.title}'),
                                        duration: const Duration(seconds: 1),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            );
                          }),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          );
        },
      );
    },
  );
}
