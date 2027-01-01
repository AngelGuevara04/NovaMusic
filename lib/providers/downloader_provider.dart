import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ffmpeg_kit_flutter_audio/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_audio/return_code.dart';
import 'package:media_scanner/media_scanner.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/permission_guard_service.dart';

class DownloadHistoryEntry {
  final String id;
  final String type; // 'music' | 'video'
  String title;
  String subtitle;
  final String url;
  final String? quality;
  final String? preferredTitle;
  final String? preferredArtist;
  final String? preferredYoutubeId;
  String status;
  double progress;
  bool isDownloading;
  bool hasError;
  final int createdAtMs;

  DownloadHistoryEntry({
    required this.id,
    required this.type,
    required this.title,
    this.subtitle = '',
    required this.url,
    this.quality,
    this.preferredTitle,
    this.preferredArtist,
    this.preferredYoutubeId,
    this.status = 'Iniciando...',
    this.progress = 0.0,
    this.isDownloading = true,
    this.hasError = false,
    required this.createdAtMs,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'title': title,
        'subtitle': subtitle,
        'url': url,
        'quality': quality,
        'preferredTitle': preferredTitle,
        'preferredArtist': preferredArtist,
        'preferredYoutubeId': preferredYoutubeId,
        'status': status,
        'progress': progress,
        'isDownloading': isDownloading,
        'hasError': hasError,
        'createdAtMs': createdAtMs,
      };

  factory DownloadHistoryEntry.fromJson(Map<String, dynamic> json) {
    return DownloadHistoryEntry(
      id: (json['id'] ?? '').toString(),
      type: (json['type'] ?? 'music').toString(),
      title: (json['title'] ?? 'Descarga').toString(),
      subtitle: (json['subtitle'] ?? '').toString(),
      url: (json['url'] ?? '').toString(),
      quality: json['quality']?.toString(),
      preferredTitle: json['preferredTitle']?.toString(),
      preferredArtist: json['preferredArtist']?.toString(),
      preferredYoutubeId: json['preferredYoutubeId']?.toString(),
      status: (json['status'] ?? '').toString(),
      progress: (json['progress'] is num) ? (json['progress'] as num).toDouble() : 0.0,
      isDownloading: json['isDownloading'] == true,
      hasError: json['hasError'] == true,
      createdAtMs: (json['createdAtMs'] is int)
          ? json['createdAtMs'] as int
          : int.tryParse((json['createdAtMs'] ?? '').toString()) ?? DateTime.now().millisecondsSinceEpoch,
    );
  }
}

class DownloadTask {
  String id = UniqueKey().toString();
  int notifId = DateTime.now().millisecondsSinceEpoch.remainder(100000);
  String url;
  String title = "Obteniendo información...";
  String? preferredTitle;
  String? preferredArtist;
  String? preferredYoutubeId;
  String? normKey;
  double progress = 0.0;
  String status = "Iniciando...";
  bool isDownloading = true;
  bool hasError = false;
  final int createdAtMs = DateTime.now().millisecondsSinceEpoch;

  DownloadTask({
    required this.url,
    this.preferredTitle,
    this.preferredArtist,
    this.preferredYoutubeId,
    this.normKey,
  }) {
    if (preferredTitle != null && preferredTitle!.trim().isNotEmpty) {
      title = preferredTitle!.trim();
    }
  }
}

class VideoDownloadJob {
  final String id;
  final int notifId;
  String title;
  String status;
  double progress;
  bool isDownloading;
  bool hasError;
  bool cancelRequested;
  String? savedPath;

  VideoDownloadJob({
    required this.id,
    required this.notifId,
    required this.title,
    this.status = 'Iniciando...',
    this.progress = 0.0,
    this.isDownloading = true,
    this.hasError = false,
    this.cancelRequested = false,
    this.savedPath,
  });
}

class DownloaderProvider extends ChangeNotifier {
  static const String _historyPrefsKey = 'download_history_24h_v1';
  static const int _historyRetentionMs = 24 * 60 * 60 * 1000; // 1 día (24 horas)

  final YoutubeExplode _yt = YoutubeExplode();
  final List<DownloadTask> _activeDownloads = [];
  final List<VideoDownloadJob> _videoDownloads = [];
  final List<DownloadHistoryEntry> _downloadHistory = [];
  final Set<String> _downloadingCloudNormKeys = {};

  List<VideoDownloadJob> get videoDownloads => _videoDownloads;
  List<DownloadHistoryEntry> get downloadHistory {
    _pruneExpiredHistoryInMemory();
    return List.unmodifiable(_downloadHistory);
  }
  int get activeMusicDownloadsCount => _activeDownloads.where((t) => t.isDownloading).length;
  int get activeVideoDownloadsCount => _videoDownloads.where((j) => j.isDownloading).length;
  int get totalActiveDownloadsCount => activeMusicDownloadsCount + activeVideoDownloadsCount;
  List<Map<String, dynamic>> _audiusResults = [];
  List<Map<String, dynamic>> get audiusResults => _audiusResults;

  bool _isBatchDownloadingCloud = false;
  bool _cancelBatchRequested = false;
  int _batchCompletedCount = 0;
  int _batchTotalCount = 0;
  String _batchCurrentSongTitle = '';

  bool get isBatchDownloadingCloud => _isBatchDownloadingCloud;
  int get batchCompletedCount => _batchCompletedCount;
  int get batchTotalCount => _batchTotalCount;
  String get batchCurrentSongTitle => _batchCurrentSongTitle;

  bool isCloudSongDownloading(String normKey) =>
      normKey.isNotEmpty && _downloadingCloudNormKeys.contains(normKey);

  void cancelBatchCloudDownload() {
    _cancelBatchRequested = true;
    notifyListeners();
  }

  static String normalizeKey(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'\[.*?\]|\(.*?\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'feat\..*|ft\..*', caseSensitive: false), '')
        .replaceAll(RegExp(r'official|video|audio|lyrics|en vivo|letra|remastered', caseSensitive: false), '')
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ñ', 'n')
        .replaceAll(RegExp(r'[^a-zA-Z0-9]'), '')
        .trim();
  }
  
  List<Video> _searchResults = [];
  bool _isSearching = false;
  bool _highQualityFilter = true;
  String _lastQuery = '';

  List<Video> get searchResults => _searchResults;
  bool get isSearching => _isSearching;
  bool get highQualityFilter => _highQualityFilter;

  void setHighQualityFilter(bool value) {
    _highQualityFilter = value;
    notifyListeners();
    if (_lastQuery.isNotEmpty) {
      searchYoutube(_lastQuery);
    }
  }

  static bool isLiveOrLowQuality(Video video) {
    final title = video.title.toLowerCase();
    return title.contains('en vivo') ||
        title.contains('live') ||
        title.contains('concierto') ||
        title.contains('festival') ||
        title.contains('recital') ||
        title.contains('acustico') ||
        title.contains('acústico') ||
        title.contains('fancam') ||
        title.contains('grabado de') ||
        title.contains('bootleg') ||
        title.contains('8d audio') ||
        title.contains('bass boost') ||
        title.contains('slowed') ||
        title.contains('reverb') ||
        title.contains('karaoke') ||
        title.contains('reaccion') ||
        title.contains('reacción');
  }

  static bool isStudioOfficial(Video video) {
    final title = video.title.toLowerCase();
    final author = video.author.toLowerCase();
    return author.contains('- topic') ||
        author.contains('vevo') ||
        author.contains('official') ||
        author.contains('records') ||
        author.contains('music') ||
        author.contains('sony') ||
        author.contains('warner') ||
        author.contains('universal') ||
        title.contains('audio oficial') ||
        title.contains('official audio') ||
        title.contains('remastered') ||
        title.contains('version del album') ||
        title.contains('album version') ||
        title.contains('(audio)') ||
        title.contains('[audio]') ||
        title.contains('lyric video') ||
        title.contains('letras');
  }

  static int getAudioQualityScore(Video video) {
    final title = video.title.toLowerCase();
    final author = video.author.toLowerCase();
    int score = 0;

    // Máxima prioridad: Pistas máster de estudio de YouTube Music ("- Topic")
    if (author.contains('- topic')) {
      score += 120;
    }

    // Alta prioridad: Audio oficial sin efectos ni diálogos de videoclip
    if (title.contains('official audio') ||
        title.contains('audio oficial') ||
        title.contains('(audio)') ||
        title.contains('[audio]') ||
        title.contains('remastered') ||
        title.contains('album version') ||
        title.contains('version del album')) {
      score += 90;
    } else if (title.contains('lyric') || title.contains('letra')) {
      score += 60;
    }

    // Canales oficiales / sellos discográficos
    if (author.contains('vevo') ||
        author.contains('official') ||
        author.contains('records') ||
        author.contains('sony') ||
        author.contains('warner') ||
        author.contains('universal') ||
        author.contains('music')) {
      score += 45;
    }

    // Penalizar grabaciones en vivo, saturadas o alteradas
    if (isLiveOrLowQuality(video)) {
      score -= 150;
    }

    // Penalizar Shorts (<45s) o compilaciones largas (>15 min)
    final dur = video.duration;
    if (dur != null) {
      if (dur.inSeconds < 45 || dur.inMinutes > 15) {
        score -= 80;
      }
    }

    return score;
  }

  String? _currentRecommendationArtist;
  String? get currentRecommendationArtist => _currentRecommendationArtist;

  static final FlutterLocalNotificationsPlugin notificationsPlugin = FlutterLocalNotificationsPlugin();
  static Future<void> Function(String actionId)? onDiscoveryNotificationAction;
  static const int discoveryNotificationId = 888999;

  // Filtro de masterización de estudio en streaming + recorte de silencio al inicio y al final:
  // - start_periods=1:start_duration=0.05:start_threshold=-44dB -> elimina todo el silencio inicial
  // - stop_periods=-1:stop_duration=1.8:stop_threshold=-48dB -> elimina silencios muertos al final sin congelar la RAM
  // - highpass=f=25, acompressor y alimiter -> sonido limpio de estudio a -0.4 dB
  static const String studioMasterAndTrimSilenceFilter =
      '-af "silenceremove=start_periods=1:start_duration=0.05:start_threshold=-44dB:stop_periods=-1:stop_duration=1.8:stop_threshold=-48dB,highpass=f=25,acompressor=threshold=-16dB:ratio=2.2:attack=15:release=200:makeup=2.5dB,alimiter=limit=0.95:attack=5:release=50"';

  static bool _initialized = false;
  
  List<DownloadTask> get activeDownloads => _activeDownloads;

  DownloaderProvider() {
    initNotificationsStatic();
    unawaited(_loadDownloadHistory());
  }

  bool _pruneExpiredHistoryInMemory() {
    final cutoff = DateTime.now().millisecondsSinceEpoch - _historyRetentionMs;
    final before = _downloadHistory.length;
    _downloadHistory.removeWhere((e) => !e.isDownloading && e.createdAtMs < cutoff);
    return _downloadHistory.length != before;
  }

  Future<void> _loadDownloadHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_historyPrefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final cutoff = DateTime.now().millisecondsSinceEpoch - _historyRetentionMs;
      final loaded = <DownloadHistoryEntry>[];
      for (final item in decoded.whereType<Map>()) {
        final entry = DownloadHistoryEntry.fromJson(Map<String, dynamic>.from(item));
        if (entry.createdAtMs < cutoff) continue;
        // Si quedó alguna descarga "en progreso" de una sesión anterior cerrada, marcarla como interrumpida
        if (entry.isDownloading) {
          entry.isDownloading = false;
          entry.hasError = true;
          entry.status = 'Interrumpida al cerrar la app';
        }
        loaded.add(entry);
      }
      _downloadHistory
        ..clear()
        ..addAll(loaded);
      await _persistDownloadHistory();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _persistDownloadHistory() async {
    try {
      _pruneExpiredHistoryInMemory();
      final prefs = await SharedPreferences.getInstance();
      final trimmed = _downloadHistory.take(120).map((e) => e.toJson()).toList();
      await prefs.setString(_historyPrefsKey, jsonEncode(trimmed));
    } catch (_) {}
  }

  void _syncMusicTaskToHistory(DownloadTask task, {bool persist = false}) {
    final idx = _downloadHistory.indexWhere((e) => e.id == task.id);
    if (idx == -1) {
      _downloadHistory.insert(
        0,
        DownloadHistoryEntry(
          id: task.id,
          type: 'music',
          title: task.title,
          subtitle: task.preferredArtist ?? 'Audio MP3',
          url: task.url,
          preferredTitle: task.preferredTitle,
          preferredArtist: task.preferredArtist,
          preferredYoutubeId: task.preferredYoutubeId,
          status: task.status,
          progress: task.progress,
          isDownloading: task.isDownloading,
          hasError: task.hasError,
          createdAtMs: task.createdAtMs,
        ),
      );
    } else {
      final entry = _downloadHistory[idx];
      entry.title = task.title;
      if (task.preferredArtist != null && task.preferredArtist!.isNotEmpty) {
        entry.subtitle = task.preferredArtist!;
      }
      entry.status = task.status;
      entry.progress = task.progress;
      entry.isDownloading = task.isDownloading;
      entry.hasError = task.hasError;
    }
    if (persist) {
      unawaited(_persistDownloadHistory());
    }
  }

  void _syncVideoJobToHistory(
    VideoDownloadJob job, {
    String url = '',
    String quality = '720',
    bool persist = false,
  }) {
    final idx = _downloadHistory.indexWhere((e) => e.id == job.id);
    if (idx == -1) {
      _downloadHistory.insert(
        0,
        DownloadHistoryEntry(
          id: job.id,
          type: 'video',
          title: job.title,
          subtitle: 'Video MP4 • ${quality}p',
          url: url,
          quality: quality,
          status: job.status,
          progress: job.progress,
          isDownloading: job.isDownloading,
          hasError: job.hasError,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    } else {
      final entry = _downloadHistory[idx];
      entry.title = job.title;
      entry.status = job.status;
      entry.progress = job.progress;
      entry.isDownloading = job.isDownloading;
      entry.hasError = job.hasError;
    }
    if (persist) {
      unawaited(_persistDownloadHistory());
    }
  }

  void clearDownloadHistory({String? typeFilter}) {
    _downloadHistory.removeWhere((e) {
      if (e.isDownloading) return false;
      if (typeFilter != null && typeFilter.isNotEmpty && e.type != typeFilter) return false;
      return true;
    });
    if (typeFilter == null || typeFilter == 'music') {
      _activeDownloads.removeWhere((t) => !t.isDownloading);
    }
    if (typeFilter == null || typeFilter == 'video') {
      _videoDownloads.removeWhere((j) => !j.isDownloading);
    }
    unawaited(_persistDownloadHistory());
    notifyListeners();
  }

  void removeHistoryEntry(String id) {
    _downloadHistory.removeWhere((e) => e.id == id && !e.isDownloading);
    _activeDownloads.removeWhere((t) => t.id == id && !t.isDownloading);
    _videoDownloads.removeWhere((j) => j.id == id && !j.isDownloading);
    unawaited(_persistDownloadHistory());
    notifyListeners();
  }

  Future<void> retryHistoryEntry(
    DownloadHistoryEntry entry, {
    required Function() onSuccess,
  }) async {
    if (entry.isDownloading) return;
    if (entry.type == 'video') {
      await startVideoDownload(
        url: entry.url,
        titleHint: entry.title,
        quality: entry.quality ?? '720',
      );
    } else {
      await startDownload(
        entry.url,
        onSuccess: onSuccess,
        preferredTitle: entry.preferredTitle ?? entry.title,
        preferredArtist: entry.preferredArtist,
        preferredYoutubeId: entry.preferredYoutubeId,
      );
    }
  }

  static Future<void> initNotificationsStatic() async {
    if (kIsWeb) return;
    if (_initialized) return;

    try {
      const AndroidInitializationSettings initializationSettingsAndroid =
          AndroidInitializationSettings('@mipmap/launcher_icon');
      const InitializationSettings initializationSettings =
          InitializationSettings(android: initializationSettingsAndroid);

      await notificationsPlugin.initialize(
        settings: initializationSettings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          final actionId = response.actionId;
          if (actionId != null && actionId.isNotEmpty && onDiscoveryNotificationAction != null) {
            onDiscoveryNotificationAction!(actionId);
          }
        },
      );
      _initialized = true;
    } catch (_) {}
  }

  static Future<void> showDiscoveryLoadingNotification(String title, String body) async {
    if (kIsWeb || !Platform.isAndroid) return;
    if (!PermissionGuardService.instance.hasNotificationPermission) return;
    try {
      await initNotificationsStatic();
      const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        'discovery_channel',
        'Modo Descubrimiento ✨',
        channelDescription: 'Recomendaciones inteligentes de música nueva',
        importance: Importance.low,
        priority: Priority.low,
        onlyAlertOnce: true,
        showProgress: true,
        indeterminate: true,
        ongoing: true,
        autoCancel: false,
        icon: '@mipmap/launcher_icon',
      );
      const NotificationDetails details = NotificationDetails(android: androidDetails);
      await notificationsPlugin.show(
        id: discoveryNotificationId,
        title: title,
        body: body,
        notificationDetails: details,
      );
    } catch (_) {}
  }

  static Future<void> showDiscoveryPlayingNotification({
    required String songTitle,
    required String artist,
    required String seedInfo,
    bool isSaved = false,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return;
    if (!PermissionGuardService.instance.hasNotificationPermission) return;
    try {
      await initNotificationsStatic();

      final List<AndroidNotificationAction> actions = isSaved
          ? const [
              AndroidNotificationAction(
                'discovery_next',
                '⏭️ Siguiente recomendación',
                showsUserInterface: false,
                cancelNotification: false,
              ),
            ]
          : const [
              AndroidNotificationAction(
                'discovery_like',
                '❤️ Me gusta (Guardar)',
                showsUserInterface: false,
                cancelNotification: false,
              ),
              AndroidNotificationAction(
                'discovery_dislike',
                '✕ Quitar',
                showsUserInterface: false,
                cancelNotification: false,
              ),
            ];

      final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        'discovery_channel',
        'Modo Descubrimiento ✨',
        channelDescription: 'Recomendaciones inteligentes con botones Me gusta y Quitar',
        importance: Importance.high,
        priority: Priority.high,
        onlyAlertOnce: true,
        ongoing: !isSaved,
        autoCancel: isSaved,
        icon: '@mipmap/launcher_icon',
        styleInformation: BigTextStyleInformation(
          isSaved
              ? '$artist\n✅ Descargada permanentemente en tu Lista de Canciones ($seedInfo)'
              : '$artist • $seedInfo\nToca "❤️ Me gusta" para guardarla en tu lista o "✕ Quitar" para no volver a recomendarla.',
          contentTitle: isSaved ? '✅ Guardada: $songTitle' : '✨ Recomendada: $songTitle',
        ),
        actions: actions,
      );
      final NotificationDetails details = NotificationDetails(android: androidDetails);
      await notificationsPlugin.show(
        id: discoveryNotificationId,
        title: isSaved ? '✅ Guardada: $songTitle' : '✨ Recomendada: $songTitle',
        body: '$artist • $seedInfo',
        notificationDetails: details,
      );
    } catch (_) {}
  }

  static Future<void> cancelDiscoveryNotification() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await notificationsPlugin.cancel(id: discoveryNotificationId);
    } catch (_) {}
  }

  String _formatBytes(num bytes) {
    if (bytes == 0) return "0 MB";
    return "${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB";
  }

  Future<void> _showProgressNotification(DownloadTask task, int progressPercent, String body) async {
    if (kIsWeb || !Platform.isAndroid) return;
    if (!PermissionGuardService.instance.hasNotificationPermission) return;
    try {
      AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        'download_channel',
        'Descargas Activas',
        channelDescription: 'Muestra el progreso de tus descargas',
        importance: Importance.low,
        priority: Priority.low,
        onlyAlertOnce: true,
        showProgress: progressPercent >= 0,
        maxProgress: 100,
        progress: progressPercent,
        icon: '@mipmap/launcher_icon',
      );
      NotificationDetails details = NotificationDetails(android: androidDetails);
      await notificationsPlugin.show(
        id: task.notifId,
        title: task.title,
        body: body,
        notificationDetails: details,
      );
    } catch (_) {}
  }

  Future<void> _showSuccessNotification(DownloadTask task) async {
    if (kIsWeb || !Platform.isAndroid) return;
    if (!PermissionGuardService.instance.hasNotificationPermission) return;
    try {
      const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        'success_channel',
        'Descargas Completadas',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        icon: '@mipmap/launcher_icon',
      );
      const NotificationDetails details = NotificationDetails(android: androidDetails);
      await notificationsPlugin.show(
        id: task.notifId,
        title: '✅ ¡Descarga Completada!',
        body: task.title,
        notificationDetails: details,
      );
    } catch (_) {}
  }

  Future<void> _showErrorNotification(DownloadTask task) async {
    if (kIsWeb || !Platform.isAndroid) return;
    if (!PermissionGuardService.instance.hasNotificationPermission) return;
    try {
      const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        'error_channel',
        'Errores de Descarga',
        importance: Importance.high,
        priority: Priority.high,
        icon: '@mipmap/launcher_icon',
      );
      const NotificationDetails details = NotificationDetails(android: androidDetails);
      await notificationsPlugin.show(
        id: task.notifId,
        title: '❌ Error en la descarga',
        body: task.title,
        notificationDetails: details,
      );
    } catch (_) {}
  }

  Future<void> _showVideoProgressNotification(VideoDownloadJob job, int progressPercent, String body) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final androidDetails = AndroidNotificationDetails(
        'download_channel',
        'Descargas Activas',
        channelDescription: 'Muestra el progreso de tus descargas',
        importance: Importance.low,
        priority: Priority.low,
        onlyAlertOnce: true,
        showProgress: progressPercent >= 0,
        indeterminate: progressPercent < 0,
        maxProgress: 100,
        progress: progressPercent >= 0 ? progressPercent : 0,
        icon: '@mipmap/launcher_icon',
      );
      await notificationsPlugin.show(
        id: job.notifId,
        title: '🎬 ${job.title}',
        body: body,
        notificationDetails: NotificationDetails(android: androidDetails),
      );
    } catch (_) {}
  }

  Future<void> _showVideoDoneNotification(VideoDownloadJob job, {required bool success}) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final androidDetails = AndroidNotificationDetails(
        success ? 'success_channel' : 'error_channel',
        success ? 'Descargas Completadas' : 'Errores de Descarga',
        importance: success ? Importance.defaultImportance : Importance.high,
        priority: success ? Priority.defaultPriority : Priority.high,
        icon: '@mipmap/launcher_icon',
      );
      await notificationsPlugin.show(
        id: job.notifId,
        title: success ? '✅ Video descargado' : '❌ Descarga de video cancelada/error',
        body: job.title,
        notificationDetails: NotificationDetails(android: androidDetails),
      );
    } catch (_) {}
  }

  void clearFinishedMusicDownloads() {
    clearDownloadHistory(typeFilter: 'music');
  }

  void cancelVideoDownload(String jobId) {
    final idx = _videoDownloads.indexWhere((j) => j.id == jobId);
    if (idx != -1) {
      _videoDownloads[idx].cancelRequested = true;
      _videoDownloads[idx].isDownloading = false;
      _videoDownloads[idx].hasError = true;
      _videoDownloads[idx].status = 'Cancelada por el usuario';
      _syncVideoJobToHistory(_videoDownloads[idx], persist: true);
      notifyListeners();
      unawaited(notificationsPlugin.cancel(id: _videoDownloads[idx].notifId));
    }
  }

  void clearFinishedVideoDownloads() {
    clearDownloadHistory(typeFilter: 'video');
  }

  Future<void> startVideoDownload({
    required String url,
    required String titleHint,
    required String quality,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final job = VideoDownloadJob(
      id: 'vid_$nowMs',
      notifId: (nowMs % 100000) + 200000,
      title: titleHint,
      status: 'Preparando descarga (${quality}p)...',
      progress: -1.0,
    );
    _videoDownloads.insert(0, job);
    _syncVideoJobToHistory(job, url: url, quality: quality, persist: true);
    notifyListeners();

    await _showVideoProgressNotification(job, -1, 'Preparando video (${quality}p)...');

    if (kIsWeb) {
      await _downloadVideoOnPc(job, url, quality);
    } else {
      await _downloadVideoOnAndroid(job, url, quality);
    }
  }

  Future<void> _downloadVideoOnPc(VideoDownloadJob job, String url, String quality) async {
    try {
      job.progress = -1.0;
      job.status = 'Descargando MP4 en Videos/NovaMusic...';
      notifyListeners();

      final uri = Uri.parse(
        '/api/download-video?url=${Uri.encodeComponent(url)}&quality=${Uri.encodeComponent(quality)}&title=${Uri.encodeComponent(job.title)}',
      );
      final res = await http.get(uri).timeout(const Duration(minutes: 5));
      if (job.cancelRequested) return;
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map && data['ok'] == true) {
          job.title = (data['filename'] ?? job.title).toString();
          job.savedPath = (data['path'] ?? '').toString();
          job.progress = 1.0;
          job.isDownloading = false;
          job.status = 'Guardado en Videos/NovaMusic';
          _syncVideoJobToHistory(job, persist: true);
          notifyListeners();
          return;
        }
      }
      throw Exception('HTTP ${res.statusCode}');
    } catch (e) {
      if (!job.cancelRequested) {
        job.isDownloading = false;
        job.hasError = true;
        job.status = 'Error al descargar video ($e)';
        _syncVideoJobToHistory(job, persist: true);
        notifyListeners();
      }
    }
  }

  Future<String> _getAndroidVideoDirectory() async {
    if (Platform.isAndroid) {
      await PermissionGuardService.instance.ensureStorageWritePermission();
    }
    final moviesDir = Directory('/storage/emulated/0/Movies/NovaMusic');
    try {
      if (!await moviesDir.exists()) {
        await moviesDir.create(recursive: true);
      }
      return moviesDir.path;
    } catch (_) {
      try {
        final dlDir = Directory('/storage/emulated/0/Download/NovaMusic_Videos');
        if (!await dlDir.exists()) {
          await dlDir.create(recursive: true);
        }
        return dlDir.path;
      } catch (_) {
        final appDir = await getApplicationDocumentsDirectory();
        final safeDir = Directory('${appDir.path}/NovaMusic_Videos');
        if (!await safeDir.exists()) {
          await safeDir.create(recursive: true);
        }
        return safeDir.path;
      }
    }
  }

  Future<void> _downloadVideoOnAndroid(VideoDownloadJob job, String url, String quality) async {
    File? tempVideo;
    File? tempAudio;
    File? tempMerged;
    try {
      final video = await _yt.videos.get(url).timeout(const Duration(seconds: 12));
      if (job.cancelRequested) return;
      job.title = video.title;
      job.status = 'Obteniendo calidades disponibles...';
      _syncVideoJobToHistory(job);
      notifyListeners();
      await _showVideoProgressNotification(job, -1, 'Obteniendo calidades...');

      final manifest = await _fetchManifestSafely(video.id);
      if (job.cancelRequested) return;

      final targetHeight = int.tryParse(quality) ?? 720;
      final tempDir = await getTemporaryDirectory();
      final safeName = '${video.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.mp4';
      final destDir = await _getAndroidVideoDirectory();
      final destPath = '$destDir/$safeName';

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

      int lastNotifPct = -1;
      if (!needsSeparateMerge && chosenMuxed != null) {
        final stream = _yt.videos.streamsClient.get(chosenMuxed);
        tempVideo = File('${tempDir.path}/${job.id}_muxed.mp4');
        final sink = tempVideo.openWrite();
        final totalBytes = chosenMuxed.size.totalBytes;
        int received = 0;

        await for (final chunk in stream.timeout(const Duration(seconds: 20))) {
          if (job.cancelRequested) {
            await sink.close();
            return;
          }
          received += chunk.length;
          sink.add(chunk);
          if (totalBytes > 0) {
            job.progress = (received / totalBytes).clamp(0.0, 0.95);
            final pct = (job.progress * 100).toInt();
            job.status = 'Descargando ${chosenMuxed.videoResolution.height}p ($pct%)...';
            if (pct - lastNotifPct >= 5) {
              lastNotifPct = pct;
              _syncVideoJobToHistory(job);
              notifyListeners();
              unawaited(_showVideoProgressNotification(job, pct, job.status));
            }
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
          if (job.cancelRequested) {
            await vSink.close();
            return;
          }
          received += chunk.length;
          vSink.add(chunk);
          if (totalBytes > 0) {
            job.progress = (received / totalBytes * 0.85).clamp(0.0, 0.85);
            final pct = (job.progress * 100).toInt();
            job.status = 'Descargando video ${chosenVideo.videoResolution.height}p ($pct%)...';
            if (pct - lastNotifPct >= 5) {
              lastNotifPct = pct;
              _syncVideoJobToHistory(job);
              notifyListeners();
              unawaited(_showVideoProgressNotification(job, pct, job.status));
            }
          }
        }
        await vSink.close();

        final aSink = tempAudio.openWrite();
        await for (final chunk in _yt.videos.streamsClient.get(chosenAudio).timeout(const Duration(seconds: 20))) {
          if (job.cancelRequested) {
            await aSink.close();
            return;
          }
          received += chunk.length;
          aSink.add(chunk);
          if (totalBytes > 0) {
            job.progress = (received / totalBytes * 0.85).clamp(0.0, 0.85);
            final pct = (job.progress * 100).toInt();
            job.status = 'Descargando audio ($pct%)...';
            if (pct - lastNotifPct >= 5) {
              lastNotifPct = pct;
              _syncVideoJobToHistory(job);
              notifyListeners();
              unawaited(_showVideoProgressNotification(job, pct, job.status));
            }
          }
        }
        await aSink.close();

        job.progress = 0.9;
        job.status = 'Combinando video y audio...';
        notifyListeners();
        unawaited(_showVideoProgressNotification(job, 90, job.status));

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

      job.progress = 1.0;
      job.isDownloading = false;
      job.savedPath = destPath;
      job.status = 'Guardado en Movies/NovaMusic';
      _syncVideoJobToHistory(job, persist: true);
      notifyListeners();
      await _showVideoDoneNotification(job, success: true);
    } catch (e) {
      if (!job.cancelRequested) {
        job.isDownloading = false;
        job.hasError = true;
        job.status = 'Error al descargar video';
        _syncVideoJobToHistory(job, persist: true);
        notifyListeners();
        await _showVideoDoneNotification(job, success: false);
      }
    } finally {
      for (final f in [tempVideo, tempAudio, tempMerged]) {
        if (f != null && await f.exists()) {
          await f.delete().catchError((_) => f);
        }
      }
    }
  }

  Future<void> searchYoutube(String query) async {
    if (query.isEmpty) return;
    _lastQuery = query;
    _isSearching = true;
    notifyListeners();

    try {
      final results = (await _yt.search.search(query).timeout(const Duration(seconds: 12))).toList();
      if (_highQualityFilter) {
        // Ordenar por puntaje de calidad de estudio (priorizando "- Topic" y "Official Audio")
        results.sort((a, b) => getAudioQualityScore(b).compareTo(getAudioQualityScore(a)));
      }
      _searchResults = results;
    } catch (e) {
      _searchResults = [];
    }

    _isSearching = false;
    notifyListeners();
  }

  Future<void> loadRecommendations(List<String> artists) async {
    if (artists.isEmpty) {
      _currentRecommendationArtist = "Top 2026";
      await searchYoutube("Musica 2026");
      return;
    }
    
    final validArtists = artists.where((a) => a.trim().isNotEmpty && a != '<unknown>' && a != 'Unknown').toList();
    if (validArtists.isEmpty) {
      _currentRecommendationArtist = "Top 2026";
      await searchYoutube("Musica 2026");
      return;
    }

    validArtists.shuffle();
    String randomArtist = validArtists.first;
    _currentRecommendationArtist = randomArtist;
    await searchYoutube("$randomArtist canciones");
  }

  Future<void> recommendForArtist(String artist) async {
    _currentRecommendationArtist = artist;
    await searchYoutube("$artist canciones");
  }

  Future<Map<String, String>?> _resolveSpotifyMetadata(String spotifyUrl) async {
    try {
      String title = '';
      String artist = '';

      final oembedUri = Uri.parse('https://open.spotify.com/oembed').replace(
        queryParameters: {'url': spotifyUrl},
      );
      final oembedRes = await http.get(oembedUri).timeout(const Duration(seconds: 8));
      if (oembedRes.statusCode == 200) {
        final data = jsonDecode(oembedRes.body);
        if (data is Map) {
          title = (data['title'] ?? '').toString().trim();
        }
      }

      try {
        final pageRes = await http.get(
          Uri.parse(spotifyUrl),
          headers: {'User-Agent': 'Mozilla/5.0'},
        ).timeout(const Duration(seconds: 6));
        if (pageRes.statusCode == 200) {
          final descMatch = RegExp(
            r'<meta\s+property="og:description"\s+content="([^"]+)"',
            caseSensitive: false,
          ).firstMatch(pageRes.body);
          if (descMatch != null) {
            final desc = descMatch.group(1) ?? '';
            final parts = desc.split('·');
            if (parts.isNotEmpty && parts.first.trim().isNotEmpty) {
              artist = parts.first.trim();
            }
          }
          if (title.isEmpty) {
            final titleMatch = RegExp(
              r'<meta\s+property="og:title"\s+content="([^"]+)"',
              caseSensitive: false,
            ).firstMatch(pageRes.body);
            if (titleMatch != null) {
              title = (titleMatch.group(1) ?? '').trim();
            }
          }
        }
      } catch (_) {}

      if (title.isNotEmpty) {
        return {'title': title, 'artist': artist};
      }
    } catch (e) {
      print('Spotify metadata error: $e');
    }
    return null;
  }

  Future<void> searchAudius(String query) async {
    if (query.trim().isEmpty) return;
    _isSearching = true;
    notifyListeners();
    try {
      final uri = Uri.parse('https://discoveryprovider.audius.co/v1/tracks/search').replace(
        queryParameters: {'query': query.trim(), 'app_name': 'NovaMusic'},
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['data'] is List) {
          _audiusResults = (decoded['data'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .take(20)
              .toList();
        } else {
          _audiusResults = [];
        }
      } else {
        _audiusResults = [];
      }
    } catch (e) {
      print('Error searching Audius: $e');
      _audiusResults = [];
    } finally {
      _isSearching = false;
      notifyListeners();
    }
  }

  Future<void> downloadAudiusTrack(
    Map<String, dynamic> track, {
    required Function() onSuccess,
  }) async {
    final trackId = (track['id'] ?? '').toString().trim();
    final title = (track['title'] ?? 'Audio Audius').toString().trim();
    final userMap = track['user'] is Map ? Map<String, dynamic>.from(track['user']) : <String, dynamic>{};
    final artist = (userMap['name'] ?? '').toString().trim();
    if (trackId.isEmpty) return;

    final streamUrl = 'https://discoveryprovider.audius.co/v1/tracks/$trackId/stream?app_name=NovaMusic';
    final task = DownloadTask(
      url: streamUrl,
      preferredTitle: title,
      preferredArtist: artist.isNotEmpty ? artist : null,
      normKey: normalizeKey(title),
    );
    _activeDownloads.insert(0, task);
    _syncMusicTaskToHistory(task, persist: true);
    notifyListeners();

    if (!kIsWeb && Platform.isAndroid) {
      _showProgressNotification(task, 0, 'Descargando desde Audius...');
    }

    if (kIsWeb) {
      await _downloadOnWebOrPc(task, onSuccess);
      return;
    }

    try {
      await _downloadDirectHttpAudio(task, streamUrl, onSuccess);
    } catch (e) {
      // Si falla Audius directo, intentar automáticamente en YouTube como respaldo
      try {
        task.status = 'Buscando fuente alternativa...';
        _syncMusicTaskToHistory(task);
        notifyListeners();
        await _downloadFallbackSearchMethod(task, onSuccess, <String>{});
        return;
      } catch (_) {}
      task.status = 'Error descargando desde Audius.';
      task.hasError = true;
      task.isDownloading = false;
      _syncMusicTaskToHistory(task, persist: true);
      notifyListeners();
      if (!kIsWeb && Platform.isAndroid) {
        _showErrorNotification(task);
      }
    }
  }

  Future<void> _downloadDirectHttpAudio(
    DownloadTask task,
    String streamUrl,
    Function() onSuccess,
  ) async {
    task.status = 'Descargando audio...';
    task.progress = 0.2;
    notifyListeners();

    final tempDir = await getTemporaryDirectory();
    final tempAudioFile = File('${tempDir.path}/${task.id}_direct.mp3');
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(streamUrl));
      final response = await client.send(request).timeout(const Duration(seconds: 25));
      if (response.statusCode < 200 || response.statusCode >= 400) {
        throw Exception('HTTP ${response.statusCode}');
      }
      final totalBytes = response.contentLength ?? 0;
      var receivedBytes = 0;
      final sink = tempAudioFile.openWrite();
      await for (final chunk in response.stream) {
        receivedBytes += chunk.length;
        sink.add(chunk);
        if (totalBytes > 0) {
          task.progress = (receivedBytes / totalBytes).clamp(0.0, 0.95);
          notifyListeners();
        }
      }
      await sink.close();
      final displayTitle = (task.preferredTitle != null && task.preferredTitle!.isNotEmpty)
          ? task.preferredTitle!
          : task.title;
      final safeName = '${displayTitle.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.mp3';
      await _autoSaveToDownloads(task, tempAudioFile.path, safeName, onSuccess);
    } finally {
      client.close();
      if (await tempAudioFile.exists()) {
        await tempAudioFile.delete().catchError((_) => tempAudioFile);
      }
    }
  }

  Future<void> _downloadFromAudiusFallback(DownloadTask task, Function() onSuccess) async {
    String cleanTitle = (task.preferredTitle ?? '').trim();
    if (cleanTitle.isEmpty || cleanTitle == 'Obteniendo información...') {
      cleanTitle = task.title.trim();
    }
    if (cleanTitle.isEmpty || cleanTitle == 'Obteniendo información...' || cleanTitle.startsWith('http')) {
      cleanTitle = task.url.trim();
    }
    final q = '${task.preferredArtist ?? ''} $cleanTitle'
        .replaceAll(RegExp(r'\[.*?\]|\(.*?\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (q.isEmpty || q.startsWith('http')) {
      throw Exception('Sin consulta válida para Audius');
    }
    final uri = Uri.parse('https://discoveryprovider.audius.co/v1/tracks/search').replace(
      queryParameters: {'query': q, 'app_name': 'NovaMusic'},
    );
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) throw Exception('Audius ${res.statusCode}');
    final decoded = jsonDecode(res.body);
    final list = (decoded is Map && decoded['data'] is List) ? decoded['data'] as List : [];
    if (list.isEmpty) throw Exception('Sin resultados en Audius');

    Object? lastErr;
    for (final raw in list.take(3)) {
      if (raw is! Map) continue;
      final candidate = Map<String, dynamic>.from(raw);
      final trackId = (candidate['id'] ?? '').toString().trim();
      if (trackId.isEmpty) continue;
      try {
        if (task.preferredTitle == null || task.preferredTitle!.isEmpty) {
          task.preferredTitle = (candidate['title'] ?? '').toString().trim();
        }
        final streamUrl = 'https://discoveryprovider.audius.co/v1/tracks/$trackId/stream?app_name=NovaMusic';
        await _downloadDirectHttpAudio(task, streamUrl, onSuccess);
        return;
      } catch (e) {
        lastErr = e;
      }
    }
    throw lastErr ?? Exception('Ningún track de Audius funcionó');
  }

  Future<void> startDownload(
    String url, {
    required Function() onSuccess,
    String? preferredTitle,
    String? preferredArtist,
    String? preferredYoutubeId,
  }) async {
    if (url.isEmpty) return;

    // Resolver enlaces de Spotify (track/album/playlist) a título + artista
    if (url.contains('open.spotify.com')) {
      final meta = await _resolveSpotifyMetadata(url);
      if (meta != null && (meta['title'] ?? '').isNotEmpty) {
        preferredTitle = meta['title'];
        if ((meta['artist'] ?? '').isNotEmpty) {
          preferredArtist = meta['artist'];
        }
        url = '${preferredArtist ?? ''} ${preferredTitle ?? ''}'.trim();
      }
    }

    // Detectar si es una playlist de YouTube
    if (!kIsWeb && (url.contains('list=') || url.contains('/playlist'))) {
      try {
        final playlistIdMatch = RegExp(r'[?&]list=([^#&?]+)').firstMatch(url);
        final playlistId = playlistIdMatch?.group(1) ?? url;

        var playlistVideos = _yt.playlists.getVideos(playlistId);
        int queuedCount = 0;

        await for (var video in playlistVideos) {
          final newTask = DownloadTask(
            url: video.url,
            preferredTitle: video.title,
            preferredArtist: video.author,
            preferredYoutubeId: video.id.value,
          );
          newTask.title = video.title;
          _activeDownloads.insert(0, newTask);
          _syncMusicTaskToHistory(newTask, persist: true);
          notifyListeners();
          queuedCount++;

          _processDownloadTask(newTask, onSuccess);
          if (queuedCount >= 25) break;
        }
        return;
      } catch (e) {
        print("Error analizando playlist: $e");
      }
    }

    final normKey = normalizeKey(preferredTitle ?? url);
    final newTask = DownloadTask(
      url: url,
      preferredTitle: preferredTitle,
      preferredArtist: preferredArtist,
      preferredYoutubeId: preferredYoutubeId,
      normKey: normKey,
    );
    _activeDownloads.insert(0, newTask);
    _syncMusicTaskToHistory(newTask, persist: true);
    notifyListeners();

    if (!kIsWeb && Platform.isAndroid) {
      _showProgressNotification(newTask, 0, "Iniciando conexión...");
    }
    await _processDownloadTask(newTask, onSuccess);
  }

  /// Descarga una canción respaldada en la nube (Supabase guarda el nombre/artista y opcionalmente youtube_id)
  /// Funciona tanto en Celular (Android) como en Computadora (Windows / Web).
  Future<bool> downloadCloudSong(
    Map<String, dynamic> cloudItem, {
    required FutureOr<void> Function() onSuccess,
  }) async {
    final rawTitle = (cloudItem['title'] ?? '').toString().trim();
    final rawArtist = (cloudItem['artist'] ?? '').toString().trim();
    final rawYtId = (cloudItem['youtube_id'] ?? '').toString().trim();
    if (rawTitle.isEmpty) return false;

    final normKey = normalizeKey(rawTitle);
    if (normKey.isNotEmpty && _downloadingCloudNormKeys.contains(normKey)) {
      return false;
    }

    if (normKey.isNotEmpty) {
      _downloadingCloudNormKeys.add(normKey);
      notifyListeners();
    }

    try {
      final bool hasValidYtId = RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(rawYtId);
      final lowerArtist = rawArtist.toLowerCase();
      final isGenericArtist = lowerArtist.isEmpty ||
          lowerArtist.contains('desconocido') ||
          lowerArtist.contains('novamusic') ||
          lowerArtist.contains('descargado') ||
          lowerArtist.contains('en la nube') ||
          lowerArtist == '<unknown>' ||
          lowerArtist == 'unknown';

      String queryOrUrl;
      if (hasValidYtId) {
        queryOrUrl = 'https://www.youtube.com/watch?v=$rawYtId';
      } else if (!isGenericArtist && !rawTitle.toLowerCase().contains(lowerArtist)) {
        queryOrUrl = '$rawArtist - $rawTitle';
      } else {
        queryOrUrl = rawTitle;
      }

      final task = DownloadTask(
        url: queryOrUrl,
        preferredTitle: rawTitle,
        preferredArtist: isGenericArtist ? null : rawArtist,
        preferredYoutubeId: hasValidYtId ? rawYtId : null,
        normKey: normKey,
      );
      _activeDownloads.insert(0, task);
      _syncMusicTaskToHistory(task, persist: true);
      notifyListeners();

      if (!kIsWeb && Platform.isAndroid) {
        _showProgressNotification(task, 0, 'Recuperando de tu nube...');
      }

      await _processDownloadTask(task, () async {
        await onSuccess();
      });

      return !task.hasError;
    } finally {
      if (normKey.isNotEmpty) {
        _downloadingCloudNormKeys.remove(normKey);
      }
      notifyListeners();
    }
  }

  /// Descarga en lote todas las canciones de la nube que falten en este dispositivo (móvil o PC)
  Future<void> downloadAllCloudSongs(
    List<Map<String, dynamic>> missingSongs, {
    required FutureOr<void> Function() onProgressUpdate,
  }) async {
    if (_isBatchDownloadingCloud || missingSongs.isEmpty) return;

    _isBatchDownloadingCloud = true;
    _cancelBatchRequested = false;
    _batchCompletedCount = 0;
    _batchTotalCount = missingSongs.length;
    _batchCurrentSongTitle = 'Preparando descargas...';
    notifyListeners();

    try {
      for (final item in missingSongs) {
        if (_cancelBatchRequested) break;
        final title = (item['title'] ?? 'Canción').toString().trim();
        _batchCurrentSongTitle = title;
        notifyListeners();

        await downloadCloudSong(
          item,
          onSuccess: onProgressUpdate,
        );

        _batchCompletedCount++;
        notifyListeners();
      }
    } finally {
      _isBatchDownloadingCloud = false;
      _cancelBatchRequested = false;
      _batchCurrentSongTitle = '';
      await onProgressUpdate();
      notifyListeners();
    }
  }

  /// Extrae título y autor de un enlace de YouTube vía oEmbed ligero como respaldo si `videos.get` falla.
  Future<void> _ensureCleanMetadataForFallback(DownloadTask task) async {
    if (task.preferredTitle != null &&
        task.preferredTitle!.trim().isNotEmpty &&
        !task.preferredTitle!.startsWith('http')) {
      return;
    }
    if (task.title.isNotEmpty &&
        task.title != 'Obteniendo información...' &&
        !task.title.startsWith('http')) {
      task.preferredTitle = task.title;
      return;
    }
    final raw = task.url.trim();
    if (!raw.startsWith('http')) {
      task.preferredTitle = raw;
      return;
    }
    try {
      final oembedUri = Uri.parse('https://www.youtube.com/oembed').replace(
        queryParameters: {'url': raw, 'format': 'json'},
      );
      final res = await http.get(oembedUri).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map) {
          final t = (data['title'] ?? '').toString().trim();
          final a = (data['author_name'] ?? '').toString().trim();
          if (t.isNotEmpty) {
            task.preferredTitle = t;
            task.title = t;
          }
          if (a.isNotEmpty && (task.preferredArtist == null || task.preferredArtist!.isEmpty)) {
            task.preferredArtist = a;
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _processDownloadTask(DownloadTask task, Function() onSuccess) async {
    if (kIsWeb) {
      await _downloadOnWebOrPc(task, onSuccess);
      return;
    }

    final Set<String> failedVideoIds = <String>{};
    try {
      await _downloadNormalMethod(task, onSuccess, failedVideoIds: failedVideoIds);
    } catch (e) {
      await _ensureCleanMetadataForFallback(task);
      task.status = 'Fuente fallida, buscando otra opción automáticamente...';
      task.progress = -1.0;
      _syncMusicTaskToHistory(task);
      notifyListeners();
      if (!kIsWeb && Platform.isAndroid) {
        _showProgressNotification(task, -1, 'Buscando otra versión de la canción...');
      }

      try {
        await _downloadFallbackSearchMethod(task, onSuccess, failedVideoIds);
      } catch (fallbackError) {
        try {
          task.status = 'Probando servidor alternativo (Audius)...';
          _syncMusicTaskToHistory(task);
          notifyListeners();
          await _downloadFromAudiusFallback(task, onSuccess);
        } catch (_) {
          task.status = 'Error: No se encontró fuente disponible.';
          task.hasError = true;
          task.isDownloading = false;
          _syncMusicTaskToHistory(task, persist: true);
          notifyListeners();
          if (!kIsWeb && Platform.isAndroid) {
            _showErrorNotification(task);
          }
        }
      }
    }
  }

  Future<void> _downloadOnWebOrPc(DownloadTask task, Function() onSuccess) async {
    try {
      task.status = 'Descargando canción a esta computadora...';
      task.progress = -1.0;
      notifyListeners();

      String ytId = task.preferredYoutubeId ?? '';
      if (ytId.isEmpty) {
        final m = RegExp(r'(?:v=|\/|youtu\.be\/)([0-9A-Za-z_-]{11})').firstMatch(task.url);
        if (m != null) {
          ytId = m.group(1) ?? '';
        } else if (RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(task.url.trim())) {
          ytId = task.url.trim();
        }
      }

      final title = (task.preferredTitle != null && task.preferredTitle!.trim().isNotEmpty)
          ? task.preferredTitle!.trim()
          : task.title.trim();
      final artist = (task.preferredArtist ?? '').trim();
      final query = (task.url.startsWith('http') && title.isNotEmpty && title != 'Obteniendo información...')
          ? '$artist $title'.trim()
          : (title.isNotEmpty && title != 'Obteniendo información...' ? '$artist $title'.trim() : task.url.trim());

      final uri = Uri.parse(
        '/api/save-local?id=${Uri.encodeComponent(ytId)}&q=${Uri.encodeComponent(query)}&title=${Uri.encodeComponent(title)}&artist=${Uri.encodeComponent(artist)}',
      );

      final response = await http.get(uri).timeout(const Duration(seconds: 40));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is Map && data['ok'] == true) {
          task.title = (data['filename'] ?? title).toString().replaceAll('.mp3', '');
          task.status = '¡Descargada en Music/NovaMusic!';
          task.progress = 1.0;
          task.isDownloading = false;
          task.hasError = false;
          _syncMusicTaskToHistory(task, persist: true);
          notifyListeners();
          await onSuccess();
          return;
        }
      }
      throw Exception('Error en descarga local de PC (${response.statusCode})');
    } catch (e) {
      task.status = 'Error al descargar en este dispositivo.';
      task.hasError = true;
      task.isDownloading = false;
      _syncMusicTaskToHistory(task, persist: true);
      notifyListeners();
    }
  }

  Future<Video> _searchBestVideoByName(String rawQuery) async {
    final cleanQuery = rawQuery.trim();
    final results = (await _yt.search.search(cleanQuery).timeout(const Duration(seconds: 12))).toList();
    if (results.isEmpty) {
      throw Exception('No se encontraron resultados para "$cleanQuery"');
    }
    final nonLive = results.where((v) => !isLiveOrLowQuality(v)).toList();
    final pool = nonLive.isNotEmpty ? nonLive : results;
    pool.sort((a, b) => getAudioQualityScore(b).compareTo(getAudioQualityScore(a)));
    return pool.first;
  }

  Future<String> _getDownloadsDirectory() async {
    // 1. Prioridad: Carpeta pública accesible /storage/emulated/0/Music/NovaMusic
    try {
      final targetDir = Directory('/storage/emulated/0/Music/NovaMusic');
      if (!await targetDir.exists()) {
        await targetDir.create(recursive: true);
      }
      return targetDir.path;
    } catch (_) {}

    // 2. Carpeta pública /storage/emulated/0/Download/NovaMusic
    try {
      final targetDir = Directory('/storage/emulated/0/Download/NovaMusic');
      if (!await targetDir.exists()) {
        await targetDir.create(recursive: true);
      }
      return targetDir.path;
    } catch (_) {}

    // 3. Carpeta externa Music estándar
    try {
      final musicDirs = await getExternalStorageDirectories(type: StorageDirectory.music);
      if (musicDirs != null && musicDirs.isNotEmpty) {
        final targetDir = Directory('${musicDirs.first.path}/NovaMusic');
        if (!await targetDir.exists()) {
          await targetDir.create(recursive: true);
        }
        return targetDir.path;
      }
    } catch (_) {}

    // 3. Intentar ruta externa derivada
    try {
      Directory? dir = await getExternalStorageDirectory();
      if (dir != null) {
        String newPath = "";
        List<String> paths = dir.path.split("/");
        for (int x = 1; x < paths.length; x++) {
          String folder = paths[x];
          if (folder != "Android") {
            newPath += "/$folder";
          } else {
            break;
          }
        }
        newPath = "$newPath/Music/NovaMusic";
        Directory targetDir = Directory(newPath);
        if (!await targetDir.exists()) {
          await targetDir.create(recursive: true);
        }
        return targetDir.path;
      }
    } catch (_) {}

    // 4. Fallback seguro a documentos de la app
    final appDir = await getApplicationDocumentsDirectory();
    final fallbackDir = Directory('${appDir.path}/NovaMusic');
    if (!await fallbackDir.exists()) {
      await fallbackDir.create(recursive: true);
    }
    return fallbackDir.path;
  }

  Future<Video> _findStudioMasterIfBetter(Video original, String cleanArtist, String cleanTitle) async {
    if (!_highQualityFilter) return original;
    final origAuthor = original.author.toLowerCase();
    final origTitle = original.title.toLowerCase();

    // Si ya es una pista máster de estudio ("- Topic" o "Official Audio"), usarla directamente
    if (origAuthor.contains('- topic') ||
        origTitle.contains('official audio') ||
        origTitle.contains('audio oficial')) {
      return original;
    }

    // Si el usuario explícitamente eligió algo "en vivo" o "live", respetarlo
    if (isLiveOrLowQuality(original)) {
      return original;
    }

    try {
      final searchQuery = '$cleanArtist $cleanTitle official audio';
      final candidates = await _yt.search.search(searchQuery).timeout(const Duration( milliseconds: 3500));
      final normTargetTitle = cleanTitle.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      final normTargetArtist = cleanArtist.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

      if (normTargetTitle.length < 3) return original;

      for (final c in candidates) {
        if (isLiveOrLowQuality(c)) continue;
        final cAuthor = c.author.toLowerCase();
        final cTitle = c.title.toLowerCase();
        final cNormTitle = cTitle.replaceAll(RegExp(r'[^a-z0-9]'), '');
        final cNormAuthor = cAuthor.replaceAll(RegExp(r'[^a-z0-9]'), '');

        final isTopicOrAudio = cAuthor.contains('- topic') ||
            cTitle.contains('official audio') ||
            cTitle.contains('audio oficial') ||
            cTitle.contains('(audio)');

        if (!isTopicOrAudio) continue;

        final titleMatches = cNormTitle.contains(normTargetTitle) || normTargetTitle.contains(cNormTitle);
        final artistMatches = normTargetArtist.isEmpty ||
            cNormAuthor.contains(normTargetArtist) ||
            cNormTitle.contains(normTargetArtist);

        if (titleMatches && artistMatches) {
          final dur = c.duration;
          if (dur == null || (dur.inSeconds >= 50 && dur.inMinutes <= 12)) {
            return c;
          }
        }
      }
    } catch (_) {}

    return original;
  }

  Future<StreamManifest> _fetchManifestSafely(dynamic videoId) async {
    try {
      return await _yt.videos.streamsClient
          .getManifest(videoId, requireWatchPage: false)
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      return await _yt.videos.streamsClient
          .getManifest(videoId, requireWatchPage: true)
          .timeout(const Duration(seconds: 10));
    }
  }

  Future<void> _downloadNormalMethod(
    DownloadTask task,
    Function() onSuccess, {
    Set<String>? failedVideoIds,
  }) async {
    task.status = "Conectando con YouTube...";
    _syncMusicTaskToHistory(task);
    notifyListeners();

    Video video;
    final rawInput = task.url.trim();
    final isDirectVideoUrlOrId = rawInput.startsWith('http://') ||
        rawInput.startsWith('https://') ||
        RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(rawInput);

    if (isDirectVideoUrlOrId) {
      try {
        video = await _yt.videos.get(rawInput).timeout(const Duration(seconds: 10));
      } catch (_) {
        await _ensureCleanMetadataForFallback(task);
        final fallbackQuery = (task.preferredTitle != null && task.preferredTitle!.isNotEmpty)
            ? '${task.preferredArtist ?? ""} ${task.preferredTitle} official audio'
            : '$rawInput official audio';
        video = await _searchBestVideoByName(fallbackQuery);
      }
    } else {
      // Caso canciones de la nube (Supabase guarda el nombre/artista)
      task.status = 'Buscando "${task.preferredTitle ?? rawInput}" en la nube...';
      _syncMusicTaskToHistory(task);
      notifyListeners();
      video = await _searchBestVideoByName('$rawInput official audio');
    }

    task.preferredYoutubeId = video.id.value;
    if (task.preferredTitle != null && task.preferredTitle!.trim().isNotEmpty) {
      task.title = task.preferredTitle!.trim();
    } else {
      task.title = video.title;
      task.preferredTitle = video.title;
    }
    if (task.preferredArtist == null || task.preferredArtist!.trim().isEmpty) {
      task.preferredArtist = video.author;
    }
    task.status = "Analizando mejor calidad de estudio...";
    _syncMusicTaskToHistory(task);
    notifyListeners();
    if (!kIsWeb && Platform.isAndroid) {
      _showProgressNotification(task, 0, "Preparando audio de alta calidad...");
    }

    // Auto-etiquetado previo para búsqueda de máster de estudio
    String author = (task.preferredArtist != null && task.preferredArtist!.trim().isNotEmpty)
        ? task.preferredArtist!.trim()
        : video.author;
    String songTitle = (task.preferredTitle != null && task.preferredTitle!.trim().isNotEmpty)
        ? task.preferredTitle!.trim()
        : video.title;

    author = author
        .replaceAll(RegExp(r'VEVO', caseSensitive: false), '')
        .replaceAll(RegExp(r'- Topic', caseSensitive: false), '')
        .trim();

    if (songTitle.contains(' - ') && (task.preferredArtist == null || task.preferredArtist!.isEmpty)) {
      var parts = songTitle.split(' - ');
      if (parts.length >= 2) {
        author = parts[0].trim();
        songTitle = parts[1].trim();
      }
    }

    songTitle = songTitle.replaceAll(RegExp(r'\[.*?\]|\(.*?\)', caseSensitive: false), '').trim();
    if (author.isEmpty) author = "Desconocido";
    if (songTitle.isEmpty) songTitle = "Canción desconocida";

    // Buscar si existe la pista máster "- Topic" / "Official Audio" sin diálogos de videoclip
    Video audioSourceVideo = await _findStudioMasterIfBetter(video, author, songTitle);
    final List<Video> primaryCandidates = [
      audioSourceVideo,
      if (audioSourceVideo.id.value != video.id.value) video,
    ];

    Object? lastPrimaryErr;
    for (final candidateVideo in primaryCandidates) {
      try {
        await _downloadAndMasterSpecificVideo(
          task: task,
          audioSourceVideo: candidateVideo,
          metadataVideo: video,
          author: author,
          onSuccess: onSuccess,
        );
        return;
      } catch (e) {
        failedVideoIds?.add(candidateVideo.id.value);
        lastPrimaryErr = e;
      }
    }
    throw lastPrimaryErr ?? Exception('No se pudo descargar la fuente inicial');
  }

  Future<void> _downloadAndMasterSpecificVideo({
    required DownloadTask task,
    required Video audioSourceVideo,
    required Video metadataVideo,
    required String author,
    required Function() onSuccess,
    bool simpleMasterFallback = false,
  }) async {
    task.preferredYoutubeId = audioSourceVideo.id.value;
    final manifest = await _fetchManifestSafely(audioSourceVideo.id);

    // Construir lista ordenada de streams candidatos (muxed primero por estabilidad SABR, luego audioOnly)
    final List<StreamInfo> candidateStreams = [];
    if (manifest.muxed.isNotEmpty) {
      candidateStreams.add(manifest.muxed.withHighestBitrate());
    }
    if (manifest.audioOnly.isNotEmpty) {
      candidateStreams.add(manifest.audioOnly.withHighestBitrate());
    }
    if (candidateStreams.isEmpty) {
      throw Exception("No se encontró stream de audio compatible");
    }

    Directory tempDir = await getTemporaryDirectory();
    final baseDisplayTitle = (task.preferredTitle != null && task.preferredTitle!.trim().isNotEmpty)
        ? task.preferredTitle!.trim()
        : metadataVideo.title;
    String safeTitle = baseDisplayTitle.replaceAll(RegExp(r'[<>:"/\\|?*]'), '').trim();
    if (safeTitle.isEmpty) safeTitle = 'NovaMusic_${DateTime.now().millisecondsSinceEpoch}';

    File? downloadedTempFile;
    Object? streamErr;
    for (final streamInfo in candidateStreams) {
      final ext = streamInfo.container.name.toLowerCase();
      final tempFile = File('${tempDir.path}/${task.id}_${audioSourceVideo.id.value}.$ext');
      if (await tempFile.exists()) await tempFile.delete();

      task.status = "Iniciando descarga...";
      _syncMusicTaskToHistory(task);
      notifyListeners();

      var stream = _yt.videos.streamsClient.get(streamInfo);
      var fileStream = tempFile.openWrite(mode: FileMode.write);
      var totalBytes = streamInfo.size.totalBytes;
      var receivedBytes = 0;

      try {
        await for (var data in stream.timeout(const Duration(seconds: 15))) {
          receivedBytes += data.length;
          fileStream.add(data);
          double currentProgress = totalBytes > 0 ? (receivedBytes / totalBytes) : 0.0;

          if (currentProgress - task.progress > 0.03 || currentProgress >= 1.0) {
            task.progress = currentProgress.clamp(0.0, 1.0);
            task.status = 'Descargando: ${_formatBytes(receivedBytes)} / ${_formatBytes(totalBytes)}';
            _syncMusicTaskToHistory(task);
            notifyListeners();
            if (!kIsWeb && Platform.isAndroid) {
              _showProgressNotification(task, (task.progress * 100).toInt(), task.status);
            }
          }
        }
        await fileStream.flush();
        await fileStream.close();
        if (receivedBytes > 10240) {
          downloadedTempFile = tempFile;
          break;
        }
        streamErr = Exception('Descarga vacía ($receivedBytes bytes)');
        if (await tempFile.exists()) await tempFile.delete();
      } catch (e) {
        try {
          await fileStream.flush();
          await fileStream.close();
        } catch (_) {}
        if (await tempFile.exists()) await tempFile.delete().catchError((_) => tempFile);
        streamErr = e;
      }
    }

    if (downloadedTempFile == null) {
      throw streamErr ?? Exception('Error descargando stream');
    }

    task.status = 'Masterizando a MP3 320kbps...';
    task.progress = -1.0;
    _syncMusicTaskToHistory(task);
    notifyListeners();
    if (!kIsWeb && Platform.isAndroid) {
      _showProgressNotification(task, -1, "Masterizando audio de estudio 320kbps...");
    }

    File tempThumbFile = File('${tempDir.path}/${task.id}_thumb.jpg');
    bool hasThumbnail = false;
    try {
      final thumbUrl = metadataVideo.thumbnails.maxResUrl.isNotEmpty
          ? metadataVideo.thumbnails.maxResUrl
          : metadataVideo.thumbnails.highResUrl;
      final thumbRes = await http.get(Uri.parse(thumbUrl)).timeout(const Duration(seconds: 4));
      if (thumbRes.statusCode == 200) {
        await tempThumbFile.writeAsBytes(thumbRes.bodyBytes);
        hasThumbnail = true;
      }
    } catch (_) {}

    File tempAudioFile = File('${tempDir.path}/${task.id}.mp3');
    if (await tempAudioFile.exists()) await tempAudioFile.delete();

    final safeMetaTitle = baseDisplayTitle.replaceAll('"', '');
    final safeMetaArtist = author.replaceAll('"', '');
    String metadata = '-metadata title="$safeMetaTitle" -metadata artist="$safeMetaArtist"';
    String audioCodecFlags = '-ar 44100 -ac 2 -b:a 320k';

    String command;
    if (!simpleMasterFallback) {
      String afFilter = studioMasterAndTrimSilenceFilter;
      if (hasThumbnail) {
        command = '-y -i "${downloadedTempFile.path}" -i "${tempThumbFile.path}" -map 0:a -map 1:v $afFilter $audioCodecFlags -c:v mjpeg -id3v2_version 3 -metadata:s:v title="Album cover" -metadata:s:v comment="Cover (front)" $metadata "${tempAudioFile.path}"';
      } else {
        command = '-y -i "${downloadedTempFile.path}" -vn $afFilter $audioCodecFlags $metadata "${tempAudioFile.path}"';
      }
    } else {
      command = '-y -i "${downloadedTempFile.path}" -vn $audioCodecFlags $metadata "${tempAudioFile.path}"';
    }

    var session = await FFmpegKit.execute(command);
    var returnCode = await session.getReturnCode();

    if (!ReturnCode.isSuccess(returnCode)) {
      if (hasThumbnail) {
        command = '-y -i "${downloadedTempFile.path}" -i "${tempThumbFile.path}" -map 0:a -map 1:v $audioCodecFlags -c:v mjpeg -id3v2_version 3 -metadata:s:v title="Album cover" -metadata:s:v comment="Cover (front)" $metadata "${tempAudioFile.path}"';
      } else {
        command = '-y -i "${downloadedTempFile.path}" -vn $audioCodecFlags $metadata "${tempAudioFile.path}"';
      }
      session = await FFmpegKit.execute(command);
      returnCode = await session.getReturnCode();
    }

    try {
      if (ReturnCode.isSuccess(returnCode) && await tempAudioFile.exists()) {
        await _autoSaveToDownloads(task, tempAudioFile.path, '$safeTitle.mp3', onSuccess);
      } else {
        throw Exception('FFmpeg falló');
      }
    } finally {
      if (await downloadedTempFile.exists()) await downloadedTempFile.delete().catchError((_) => downloadedTempFile!);
      if (await tempAudioFile.exists()) await tempAudioFile.delete().catchError((_) => tempAudioFile);
      if (await tempThumbFile.exists()) await tempThumbFile.delete().catchError((_) => tempThumbFile);
    }
  }

  Future<void> _downloadFallbackSearchMethod(
    DownloadTask task,
    Function() onSuccess,
    Set<String> failedVideoIds,
  ) async {
    await _ensureCleanMetadataForFallback(task);

    final rawTitle = (task.preferredTitle != null && task.preferredTitle!.trim().isNotEmpty)
        ? task.preferredTitle!.trim()
        : (task.title != 'Obteniendo información...' ? task.title.trim() : task.url.trim());
    final cleanTitle = rawTitle
        .replaceAll(RegExp(r'\[.*?\]|\(.*?\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final cleanArtist = (task.preferredArtist ?? '')
        .replaceAll(RegExp(r'VEVO|- Topic', caseSensitive: false), '')
        .trim();

    if (cleanTitle.isEmpty || cleanTitle.startsWith('http')) {
      throw Exception('Sin título válido para búsqueda alternativa');
    }

    final List<String> queries = [
      if (cleanArtist.isNotEmpty && !cleanTitle.toLowerCase().contains(cleanArtist.toLowerCase()))
        '$cleanArtist $cleanTitle official audio',
      '$cleanTitle official audio',
      if (cleanArtist.isNotEmpty) '$cleanArtist $cleanTitle lyrics' else '$cleanTitle lyrics',
      cleanTitle,
    ].toSet().toList();

    final List<Video> candidatePool = [];
    final Set<String> seenIds = {...failedVideoIds};

    for (final q in queries) {
      if (candidatePool.length >= 8) break;
      try {
        final found = (await _yt.search.search(q).timeout(const Duration(seconds: 10))).toList();
        found.sort((a, b) => getAudioQualityScore(b).compareTo(getAudioQualityScore(a)));
        for (final v in found) {
          if (seenIds.add(v.id.value)) {
            candidatePool.add(v);
            if (candidatePool.length >= 8) break;
          }
        }
      } catch (_) {}
    }

    if (candidatePool.isEmpty) {
      throw Exception('Sin resultados alternativos en YouTube');
    }

    final int maxAttempts = candidatePool.length < 6 ? candidatePool.length : 6;
    Object? lastErr;
    for (int i = 0; i < maxAttempts; i++) {
      final candidate = candidatePool[i];
      task.status = 'Probando fuente alternativa (${i + 1}/$maxAttempts)...';
      task.progress = -1.0;
      _syncMusicTaskToHistory(task);
      notifyListeners();
      if (!kIsWeb && Platform.isAndroid) {
        _showProgressNotification(task, -1, 'Probando versión alternativa (${i + 1}/$maxAttempts)...');
      }

      try {
        await _downloadAndMasterSpecificVideo(
          task: task,
          audioSourceVideo: candidate,
          metadataVideo: candidate,
          author: cleanArtist.isNotEmpty ? cleanArtist : candidate.author,
          onSuccess: onSuccess,
          simpleMasterFallback: i >= 2,
        );
        return;
      } catch (e) {
        failedVideoIds.add(candidate.id.value);
        lastErr = e;
      }
    }

    throw lastErr ?? Exception('Ninguna fuente alternativa de YouTube funcionó');
  }

  Future<void> _autoSaveToDownloads(DownloadTask task, String tempPath, String fileName, Function() onSuccess) async {
    try {
      String targetDirectory = await _getDownloadsDirectory();

      String safeFileName = fileName.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
      String finalPath = '$targetDirectory/$safeFileName';

      File tempFile = File(tempPath);
      await tempFile.copy(finalPath);

      if (!kIsWeb && Platform.isAndroid) {
        await MediaScanner.loadMedia(path: finalPath);
      }

      task.status = '¡Guardado en tu música!';
      task.progress = 1.0;
      task.isDownloading = false;
      task.hasError = false;
      _syncMusicTaskToHistory(task, persist: true);
      notifyListeners();

      // Auto-registrar o actualizar youtube_id en la biblioteca en la nube del usuario actual
      try {
        final prefs = await SharedPreferences.getInstance();
        final username = prefs.getString('current_username');
        if (username != null && username.isNotEmpty) {
          final supabase = Supabase.instance.client;
          final res = await supabase.from('user_preferences').select('library_songs').eq('username', username).maybeSingle();
          List<dynamic> existing = res != null && res['library_songs'] != null ? List.from(res['library_songs']) : [];

          String ytId = task.preferredYoutubeId ?? '';
          if (ytId.isEmpty) {
            final reg = RegExp(r'(?:v=|\/|youtu\.be\/)([0-9A-Za-z_-]{11})');
            final m = reg.firstMatch(task.url);
            if (m != null) ytId = m.group(1) ?? '';
          }

          final cleanTitle = (task.preferredTitle != null && task.preferredTitle!.trim().isNotEmpty)
              ? task.preferredTitle!.trim()
              : safeFileName
                  .replaceAll(RegExp(r'\.(mp3|m4a|wav)$', caseSensitive: false), '')
                  .replaceAll('_', ' ')
                  .trim();

          final normNew = normalizeKey(cleanTitle);
          bool updatedExisting = false;

          for (int i = 0; i < existing.length; i++) {
            final item = existing[i];
            if (item is! Map) continue;
            final itemTitle = (item['title'] ?? '').toString();
            final normExisting = normalizeKey(itemTitle);
            if (normExisting == normNew || (ytId.isNotEmpty && item['youtube_id'] == ytId)) {
              updatedExisting = true;
              if (ytId.isNotEmpty && (item['youtube_id'] == null || item['youtube_id'].toString().isEmpty)) {
                final updatedMap = Map<String, dynamic>.from(item);
                updatedMap['youtube_id'] = ytId;
                existing[i] = updatedMap;
                await supabase.from('user_preferences').update({
                  'library_songs': existing,
                  'last_active': DateTime.now().toIso8601String(),
                }).eq('username', username);
              }
              break;
            }
          }

          if (!updatedExisting) {
            existing.add({
              'id': DateTime.now().millisecondsSinceEpoch,
              'title': cleanTitle,
              'artist': task.preferredArtist ?? 'Descargado',
              'youtube_id': ytId,
              'url': finalPath,
              'file_name': safeFileName,
              'added_at': DateTime.now().toIso8601String(),
            });
            await supabase.from('user_preferences').update({
              'library_songs': existing,
              'last_active': DateTime.now().toIso8601String(),
            }).eq('username', username);
          }
        }
      } catch (e) {
        print('Error registrando canción en nube: $e');
      }

      if (!kIsWeb && Platform.isAndroid) {
        _showSuccessNotification(task);
      }
      onSuccess();
    } catch (e) {
      task.status = 'Error al guardar archivo.';
      task.hasError = true;
      task.isDownloading = false;
      _syncMusicTaskToHistory(task, persist: true);
      notifyListeners();
      if (!kIsWeb && Platform.isAndroid) {
        _showErrorNotification(task);
      }
    }
  }

  @override
  void dispose() {
    _yt.close();
    super.dispose();
  }
}


