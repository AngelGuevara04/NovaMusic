import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'services/nova_audio_background.dart';
import 'services/performance_service.dart';
import 'services/permission_guard_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'providers/audio_provider.dart';
import 'providers/downloader_provider.dart';
import 'providers/theme_provider.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Escudo global contra cierres inesperados por excepciones de permisos o plugins en segundo plano
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('NovaMusic FlutterError: ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    debugPrint('NovaMusic PlatformError atrapado (sin cerrar app): $error');
    return true;
  };

  // Detectar hardware (RAM/núcleos/Low-RAM) y configurar límites de caché antes de dibujar la UI
  await PerformanceService.instance.init();
  await PermissionGuardService.instance.refreshStatusesSilently();
  
  await Supabase.initialize(
    url: 'https://pqvlwcqfjqrukgvwfhnh.supabase.co',
    anonKey: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InBxdmx3Y3FmanFydWtndndmaG5oIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODI5MjQ5MzYsImV4cCI6MjA5ODUwMDkzNn0.F1AYU6R5ri3DnZEdfsHA9dTRbZXEpNdjalZWd5nfWp8',
  );

  if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
    try {
      await JustAudioBackground.init(
        androidNotificationChannelId: 'com.ajgm1.music.channel.audio.v6',
        androidNotificationChannelName: 'Reproductor Nova Music',
        androidNotificationOngoing: true,
        androidShowNotificationBadge: true,
        androidStopForegroundOnPause: false,
        androidNotificationIcon: 'mipmap/ic_launcher',
        notificationColor: ThemeProvider.isChristmasSeason()
            ? const Color(0xFFD32F2F)
            : const Color(0xFF7C4DFF),
      );

      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (_) {}
  }
  
  final prefs = await SharedPreferences.getInstance();
  String? initialUser = prefs.getString('current_username');
  if (kIsWeb) {
    try {
      if (initialUser == null || initialUser.isEmpty) {
        final res = await http.get(Uri.parse('/api/session')).timeout(const Duration(seconds: 2));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          final saved = (data['username'] ?? '').toString().trim();
          if (saved.isNotEmpty) {
            initialUser = saved;
            await prefs.setString('current_username', saved);
          }
        }
      } else {
        // Asegurar respaldo en disco para futuras actualizaciones de PC
        http.get(Uri.parse('/api/session?username=${Uri.encodeComponent(initialUser)}')).ignore();
      }
    } catch (_) {}
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: PerformanceService.instance),
        ChangeNotifierProvider.value(value: PermissionGuardService.instance),
        ChangeNotifierProvider(create: (_) => AudioProvider()),
        ChangeNotifierProvider(create: (_) => DownloaderProvider()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ],
      child: MyApp(initialUser: initialUser),
    ),
  );
}

class MyApp extends StatelessWidget {
  final String? initialUser;
  
  const MyApp({Key? key, this.initialUser}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, _) {
        return MaterialApp(
          title: 'NovaMusic',
          debugShowCheckedModeBanner: false,
          themeMode: themeProvider.themeMode,
          theme: ThemeProvider.buildLightTheme(
            context,
            christmas: themeProvider.isChristmasActiveNow,
          ),
          darkTheme: ThemeProvider.buildDarkTheme(
            context,
            christmas: themeProvider.isChristmasActiveNow,
          ),
          home: initialUser != null && initialUser!.isNotEmpty ? const HomeScreen() : const LoginScreen(),
        );
      },
    );
  }
}
