import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeProvider extends ChangeNotifier {
  ThemeMode _themeMode = ThemeMode.dark;
  bool _christmasThemeEnabled = true;

  ThemeMode get themeMode => _themeMode;
  bool get christmasThemeEnabled => _christmasThemeEnabled;

  /// Temporada navideña activa automáticamente del 1 de diciembre al 7 de enero (inclusive).
  /// A partir del 8 de enero vuelve automáticamente a los colores clásicos de NovaMusic.
  static bool isChristmasSeason([DateTime? now]) {
    final d = now ?? DateTime.now();
    return d.month == 12 || (d.month == 1 && d.day <= 7);
  }

  bool get isChristmasActiveNow => _christmasThemeEnabled && isChristmasSeason();

  static bool isChristmasActive(BuildContext context) {
    try {
      return Provider.of<ThemeProvider>(context, listen: false).isChristmasActiveNow;
    } catch (_) {
      return isChristmasSeason();
    }
  }

  static Color accentColor(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isChristmasActive(context)) {
      return isDark ? const Color(0xFFFFD54F) : const Color(0xFFB71C1C);
    }
    return isDark ? const Color(0xFFB388FF) : const Color(0xFF651FFF);
  }

  static Color secondaryAccentColor(BuildContext context) {
    if (isChristmasActive(context)) {
      return const Color(0xFF66BB6A);
    }
    return Colors.cyanAccent;
  }

  static List<Color> avatarGradient(BuildContext context) {
    if (isChristmasActive(context)) {
      return const [Color(0xFFD32F2F), Color(0xFF2E7D32)];
    }
    return const [Colors.deepPurpleAccent, Colors.purpleAccent];
  }

  String get themeModeLabel {
    switch (_themeMode) {
      case ThemeMode.light:
        return 'Claro';
      case ThemeMode.dark:
        return 'Oscuro';
      case ThemeMode.system:
        return 'Sistema';
    }
  }

  ThemeProvider() {
    _loadThemeMode();
  }

  Future<void> _loadThemeMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('pref_theme_mode') ?? 'dark';
      _themeMode = _parseMode(saved);
      _christmasThemeEnabled = prefs.getBool('pref_christmas_theme_enabled') ?? true;
      notifyListeners();
    } catch (_) {}
  }

  ThemeMode _parseMode(String raw) {
    switch (raw) {
      case 'light':
        return ThemeMode.light;
      case 'system':
        return ThemeMode.system;
      default:
        return ThemeMode.dark;
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = mode == ThemeMode.light
          ? 'light'
          : (mode == ThemeMode.system ? 'system' : 'dark');
      await prefs.setString('pref_theme_mode', str);
    } catch (_) {}
  }

  Future<void> setChristmasThemeEnabled(bool enabled) async {
    _christmasThemeEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('pref_christmas_theme_enabled', enabled);
    } catch (_) {}
  }

  static ThemeData buildLightTheme(BuildContext context, {bool christmas = false}) {
    if (christmas) {
      const primary = Color(0xFFC62828);
      const secondary = Color(0xFF2E7D32);
      const gold = Color(0xFFF9A825);
      const bg = Color(0xFFFAF6F2);
      return ThemeData(
        brightness: Brightness.light,
        useMaterial3: true,
        primaryColor: primary,
        colorScheme: ColorScheme.fromSeed(
          seedColor: primary,
          primary: primary,
          secondary: secondary,
          tertiary: gold,
          brightness: Brightness.light,
          surface: bg,
        ),
        scaffoldBackgroundColor: bg,
        cardColor: Colors.white,
        textTheme: GoogleFonts.outfitTextTheme(Theme.of(context).textTheme).apply(
          bodyColor: const Color(0xFF1C2420),
          displayColor: const Color(0xFF1C2420),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          elevation: 0,
          iconTheme: IconThemeData(color: Color(0xFF1C2420)),
          titleTextStyle: TextStyle(color: Color(0xFF1C2420), fontSize: 20, fontWeight: FontWeight.bold),
        ),
        snackBarTheme: const SnackBarThemeData(
          backgroundColor: Color(0xFF1D3329),
          contentTextStyle: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
          actionTextColor: Color(0xFFFFD54F),
          behavior: SnackBarBehavior.floating,
        ),
        dialogTheme: const DialogThemeData(
          backgroundColor: Colors.white,
          titleTextStyle: TextStyle(color: Color(0xFF1C2420), fontSize: 19, fontWeight: FontWeight.bold),
          contentTextStyle: TextStyle(color: Color(0xFF334039), fontSize: 15),
        ),
      );
    }

    return ThemeData(
      brightness: Brightness.light,
      useMaterial3: true,
      primaryColor: const Color(0xFF651FFF),
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF651FFF),
        brightness: Brightness.light,
        surface: const Color(0xFFF6F5FA),
      ),
      scaffoldBackgroundColor: const Color(0xFFF6F5FA),
      cardColor: Colors.white,
      textTheme: GoogleFonts.outfitTextTheme(Theme.of(context).textTheme).apply(
        bodyColor: const Color(0xFF1A1A24),
        displayColor: const Color(0xFF1A1A24),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: Color(0xFF1A1A24)),
        titleTextStyle: TextStyle(color: Color(0xFF1A1A24), fontSize: 20, fontWeight: FontWeight.bold),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: Color(0xFF282834),
        contentTextStyle: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
        actionTextColor: Color(0xFFB388FF),
        behavior: SnackBarBehavior.floating,
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: Colors.white,
        titleTextStyle: TextStyle(color: Color(0xFF1A1A24), fontSize: 19, fontWeight: FontWeight.bold),
        contentTextStyle: TextStyle(color: Color(0xFF333344), fontSize: 15),
      ),
    );
  }

  static ThemeData buildDarkTheme(BuildContext context, {bool christmas = false}) {
    if (christmas) {
      const primary = Color(0xFFE53935);
      const secondary = Color(0xFF43A047);
      const gold = Color(0xFFFFD54F);
      const bg = Color(0xFF101714);
      const card = Color(0xFF19241F);
      return ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        primaryColor: primary,
        colorScheme: ColorScheme.fromSeed(
          seedColor: primary,
          primary: primary,
          secondary: secondary,
          tertiary: gold,
          brightness: Brightness.dark,
          surface: bg,
        ),
        scaffoldBackgroundColor: bg,
        cardColor: card,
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
          backgroundColor: Color(0xFF1F2F28),
          contentTextStyle: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
          actionTextColor: gold,
          behavior: SnackBarBehavior.floating,
        ),
        dialogTheme: const DialogThemeData(
          backgroundColor: Color(0xFF18221D),
          titleTextStyle: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold),
          contentTextStyle: TextStyle(color: Color(0xFFEEEEEE), fontSize: 15),
        ),
      );
    }

    return ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      primaryColor: Colors.deepPurpleAccent,
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.deepPurpleAccent,
        brightness: Brightness.dark,
        surface: const Color(0xFF121212),
      ),
      scaffoldBackgroundColor: const Color(0xFF121212),
      cardColor: const Color(0xFF1E1E1E),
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
    );
  }
}
