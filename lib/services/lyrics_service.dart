import 'dart:convert';
import 'package:http/http.dart' as http;

class LyricsLine {
  final Duration timestamp;
  final String text;

  LyricsLine({required this.timestamp, required this.text});
}

class LyricsService {
  static final Map<String, List<LyricsLine>> _cache = {};

  static const _headers = {
    'User-Agent': 'NovaMusic/1.0.0 (https://github.com/AngelGuevara04/NovaMusic)',
  };

  static bool _isGenericArtist(String artist) {
    final lower = artist.trim().toLowerCase();
    return lower.isEmpty ||
        lower == '<unknown>' ||
        lower == 'unknown' ||
        lower.contains('desconocido') ||
        lower.contains('novamusic') ||
        lower.contains('descargado') ||
        lower.contains('en la nube') ||
        lower == 'youtube' ||
        lower == 'varios';
  }

  static String _cleanSongTitle(String raw) {
    return raw
        .replaceAll(RegExp(r'\[.*?\]|\(.*?\)', caseSensitive: false), '')
        .replaceAll(
          RegExp(
            r'\b(official\s*(music\s*)?(video|audio|lyric\s*video|visualizer)|video\s*oficial|audio\s*oficial|letra|lyrics|hd|4k|remastered)\b',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(RegExp(r'\s*(feat\.|ft\.).*$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
  }

  static String _cleanArtistName(String raw) {
    return raw
        .replaceAll(RegExp(r'\bVEVO\b|-\s*Topic\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
  }

  static List<LyricsLine>? _extractLinesFromLrcMap(Map<String, dynamic> data) {
    final syncedLyrics = data['syncedLyrics']?.toString();
    final plainLyrics = data['plainLyrics']?.toString();

    if (syncedLyrics != null && syncedLyrics.trim().isNotEmpty) {
      final parsed = _parseLrc(syncedLyrics);
      if (parsed.isNotEmpty) return parsed;
    }
    if (plainLyrics != null && plainLyrics.trim().isNotEmpty) {
      final lines = plainLyrics
          .split('\n')
          .map((line) => LyricsLine(timestamp: Duration.zero, text: line.trim()))
          .where((l) => l.text.isNotEmpty)
          .toList();
      if (lines.isNotEmpty) return lines;
    }
    return null;
  }

  static Future<List<LyricsLine>> fetchLyrics(String title, String artist) async {
    String cleanTitle = _cleanSongTitle(title);
    String cleanArtist = _isGenericArtist(artist) ? '' : _cleanArtistName(artist);

    // Si el artista es genérico y el título viene como "Artista - Canción", separarlos
    if (cleanArtist.isEmpty && cleanTitle.contains(' - ')) {
      final parts = cleanTitle.split(' - ');
      if (parts.length >= 2 && parts.first.trim().isNotEmpty && parts.sublist(1).join(' - ').trim().isNotEmpty) {
        cleanArtist = _cleanArtistName(parts.first);
        cleanTitle = _cleanSongTitle(parts.sublist(1).join(' - '));
      }
    }

    if (cleanTitle.isEmpty) {
      cleanTitle = title.trim();
    }
    if (cleanTitle.isEmpty) return [];

    final cacheKey = '${cleanTitle}_$cleanArtist'.toLowerCase();
    if (_cache.containsKey(cacheKey)) {
      return _cache[cacheKey]!;
    }

    // 1. Intento exacto en lrclib.net/api/get
    try {
      final uri = Uri.parse('https://lrclib.net/api/get').replace(queryParameters: {
        'track_name': cleanTitle,
        if (cleanArtist.isNotEmpty) 'artist_name': cleanArtist,
      });

      final response = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is Map<String, dynamic>) {
          final lines = _extractLinesFromLrcMap(data);
          if (lines != null) {
            _cache[cacheKey] = lines;
            return lines;
          }
        }
      }
    } catch (e) {
      print('Lyrics /api/get error: $e');
    }

    // 2. Fallback: búsqueda flexible en lrclib.net/api/search
    final searchQueries = <String>[
      if (cleanArtist.isNotEmpty) '$cleanArtist $cleanTitle',
      cleanTitle,
    ];
    for (final q in searchQueries) {
      try {
        final uri = Uri.parse('https://lrclib.net/api/search').replace(queryParameters: {'q': q});
        final response = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 8));
        if (response.statusCode == 200) {
          final decoded = jsonDecode(response.body);
          if (decoded is List && decoded.isNotEmpty) {
            // Priorizar resultados con letra sincronizada
            for (final item in decoded.whereType<Map>()) {
              final map = Map<String, dynamic>.from(item);
              if ((map['syncedLyrics']?.toString().trim() ?? '').isNotEmpty) {
                final lines = _extractLinesFromLrcMap(map);
                if (lines != null) {
                  _cache[cacheKey] = lines;
                  return lines;
                }
              }
            }
            for (final item in decoded.whereType<Map>()) {
              final map = Map<String, dynamic>.from(item);
              final lines = _extractLinesFromLrcMap(map);
              if (lines != null) {
                _cache[cacheKey] = lines;
                return lines;
              }
            }
          }
        }
      } catch (e) {
        print('Lyrics /api/search error: $e');
      }
    }

    // 3. Fallback 2: api.lyrics.ovh cuando se conoce artista
    if (cleanArtist.isNotEmpty) {
      try {
        final uri = Uri.parse(
          'https://api.lyrics.ovh/v1/${Uri.encodeComponent(cleanArtist)}/${Uri.encodeComponent(cleanTitle)}',
        );
        final response = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 8));
        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          final rawLyrics = (data is Map ? data['lyrics'] : null)?.toString() ?? '';
          if (rawLyrics.trim().isNotEmpty) {
            final lines = rawLyrics
                .split('\n')
                .map((line) => LyricsLine(timestamp: Duration.zero, text: line.trim()))
                .where((l) => l.text.isNotEmpty)
                .toList();
            if (lines.isNotEmpty) {
              _cache[cacheKey] = lines;
              return lines;
            }
          }
        }
      } catch (e) {
        print('Lyrics lyrics.ovh error: $e');
      }
    }

    return [];
  }

  static List<LyricsLine> _parseLrc(String lrc) {
    final List<LyricsLine> lines = [];
    final regExp = RegExp(r'\[(\d{2}):(\d{2})\.(\d{2,3})\](.*)');

    for (var rawLine in lrc.split('\n')) {
      final match = regExp.firstMatch(rawLine.trim());
      if (match != null) {
        final minutes = int.parse(match.group(1)!);
        final seconds = int.parse(match.group(2)!);
        final millisStr = match.group(3)!;
        final millis = millisStr.length == 2 ? int.parse(millisStr) * 10 : int.parse(millisStr);
        final text = match.group(4)!.trim();

        if (text.isNotEmpty) {
          lines.add(LyricsLine(
            timestamp: Duration(minutes: minutes, seconds: seconds, milliseconds: millis),
            text: text,
          ));
        }
      }
    }

    lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return lines;
  }
}
