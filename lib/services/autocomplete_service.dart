import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class AutocompleteService {
  static final Map<String, List<String>> _cache = {};

  static Future<List<String>> fetchYouTubeSuggestions(String rawQuery) async {
    final q = rawQuery.trim();
    if (q.length < 2 || q.startsWith('http://') || q.startsWith('https://')) {
      return [];
    }

    final cacheKey = q.toLowerCase();
    if (_cache.containsKey(cacheKey)) {
      return _cache[cacheKey]!;
    }

    try {
      if (kIsWeb) {
        final uri = Uri.parse('/api/suggest?q=${Uri.encodeComponent(q)}');
        final res = await http.get(uri).timeout(const Duration(seconds: 4));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          if (data is Map && data['suggestions'] is List) {
            final list = (data['suggestions'] as List)
                .map((e) => e.toString().trim())
                .where((s) => s.isNotEmpty)
                .take(6)
                .toList();
            _cache[cacheKey] = list;
            return list;
          }
        }
      } else {
        final uri = Uri.parse(
          'https://suggestqueries.google.com/complete/search',
        ).replace(queryParameters: {
          'client': 'firefox',
          'ds': 'yt',
          'q': q,
        });
        final res = await http.get(uri).timeout(const Duration(seconds: 4));
        if (res.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(res.bodyBytes));
          if (decoded is List && decoded.length >= 2 && decoded[1] is List) {
            final list = (decoded[1] as List)
                .map((e) => e.toString().trim())
                .where((s) => s.isNotEmpty)
                .take(6)
                .toList();
            _cache[cacheKey] = list;
            return list;
          }
        }
      }
    } catch (_) {}

    return [];
  }
}
