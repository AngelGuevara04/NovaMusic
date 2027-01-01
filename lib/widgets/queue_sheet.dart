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
        initialChildSize: 0.78,
        minChildSize: 0.45,
        maxChildSize: 0.94,
        builder: (_, scrollController) {
          return Consumer<AudioProvider>(
            builder: (context, provider, _) {
              final current = provider.currentSong;
              final queue = provider.fullUpcomingQueue;
              final hasCustom = provider.hasCustomQueue;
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
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Cola de reproducción',
                                style: TextStyle(color: onSurface, fontSize: 18, fontWeight: FontWeight.bold),
                              ),
                              Text(
                                'Arrastra ≡ para mover el orden • Toca para reproducir • ✕ para quitar',
                                style: TextStyle(color: onSurface.withValues(alpha: 0.55), fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                        if (hasCustom)
                          TextButton.icon(
                            onPressed: () {
                              provider.clearQueue();
                              ScaffoldMessenger.of(context).hideCurrentSnackBar();
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Orden de cola restablecido al de tu lista'),
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            },
                            icon: const Icon(Icons.restart_alt, size: 17, color: Colors.orangeAccent),
                            label: const Text('Restablecer', style: TextStyle(color: Colors.orangeAccent, fontSize: 12)),
                          ),
                      ],
                    ),
                  ),
                  Divider(color: onSurface.withValues(alpha: 0.1), height: 1),
                  if (current != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'REPRODUCIENDO AHORA',
                            style: TextStyle(
                              color: onSurface.withValues(alpha: 0.55),
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.9,
                            ),
                          ),
                          const SizedBox(height: 6),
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
                                  size: 44,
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
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                    child: Row(
                      children: [
                        Text(
                          hasCustom
                              ? 'A CONTINUACIÓN • PERSONALIZADA (${queue.length})'
                              : 'A CONTINUACIÓN (${queue.length})',
                          style: TextStyle(
                            color: hasCustom ? accent : onSurface.withValues(alpha: 0.55),
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.9,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: queue.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.playlist_play_rounded, color: onSurface.withValues(alpha: 0.25), size: 48),
                                  const SizedBox(height: 8),
                                  Text(
                                    'No hay canciones próximas en la cola',
                                    style: TextStyle(color: onSurface.withValues(alpha: 0.65), fontSize: 14),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : ReorderableListView.builder(
                            scrollController: scrollController,
                            padding: const EdgeInsets.fromLTRB(16, 2, 16, 24),
                            buildDefaultDragHandles: false,
                            itemCount: queue.length,
                            onReorder: (oldIndex, newIndex) =>
                                provider.reorderFullQueue(oldIndex, newIndex),
                            itemBuilder: (ctx, i) {
                              final qSong = queue[i];
                              return Container(
                                key: ValueKey('queue_item_${qSong.id}_$i'),
                                margin: const EdgeInsets.only(bottom: 8),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: hasCustom
                                        ? primary.withValues(alpha: 0.25)
                                        : onSurface.withValues(alpha: 0.08),
                                  ),
                                ),
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                                  onTap: () => provider.playFromFullQueue(i),
                                  leading: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SizedBox(
                                        width: 22,
                                        child: Text(
                                          '${i + 1}',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: onSurface.withValues(alpha: 0.45),
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      SongArtworkWidget(
                                        song: qSong,
                                        size: 42,
                                        borderRadius: 8,
                                        isCloud: provider.isCloudSong(qSong),
                                      ),
                                    ],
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
                                        icon: Icon(Icons.close, color: onSurface.withValues(alpha: 0.55), size: 19),
                                        tooltip: 'Quitar de la cola',
                                        onPressed: () => provider.removeFromFullQueue(i),
                                      ),
                                      ReorderableDragStartListener(
                                        index: i,
                                        child: Padding(
                                          padding: const EdgeInsets.all(6.0),
                                          child: Icon(Icons.drag_handle_rounded, color: accent),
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
              );
            },
          );
        },
      );
    },
  );
}
