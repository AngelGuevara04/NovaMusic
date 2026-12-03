import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'services/nova_audio_background.dart';
import 'package:audio_session/audio_session.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'providers/audio_provider.dart';
import 'providers/downloader_provider.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Limitar caché de imágenes en RAM para evitar sobrecalentamiento/OOM en gama baja
  PaintingBinding.instance.imageCache.maximumSizeBytes = 40 * 1024 * 1024;
  PaintingBinding.instance.imageCache.maximumSize = 200;
  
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
        notificationColor: const Color(0xFF7C4DFF),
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
        ChangeNotifierProvider(create: (_) => AudioProvider()),
        ChangeNotifierProvider(create: (_) => DownloaderProvider()),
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
    return MaterialApp(
      title: 'Premium Music Player',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primaryColor: Colors.deepPurpleAccent,
        scaffoldBackgroundColor: const Color(0xFF121212),
        brightness: Brightness.dark,
        useMaterial3: true,
        textTheme: GoogleFonts.outfitTextTheme(Theme.of(context).textTheme).apply(
          bodyColor: Colors.white,
          displayColor: Colors.white,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          elevation: 0,
          iconTheme: IconThemeData(color: Colors.white),
        ),
        snackBarTheme: const SnackBarThemeData(
          backgroundColor: Color(0xFF262626),
          contentTextStyle: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
          actionTextColor: Color(0xFFB388FF),
          behavior: SnackBarBehavior.floating,
        ),
        dialogTheme: const DialogThemeData(
          backgroundColor: Color(0xFF1E1E1E),
          titleTextStyle: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold),
          contentTextStyle: TextStyle(color: Color(0xFFEEEEEE), fontSize: 15),
        ),
      ),
      home: initialUser != null && initialUser!.isNotEmpty ? const HomeScreen() : const LoginScreen(),
    );
  }
}
