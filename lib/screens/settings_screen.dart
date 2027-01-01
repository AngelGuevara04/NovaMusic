import '../widgets/suggestion_dialog.dart';
import '../widgets/share_app_dialog.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/audio_provider.dart';
import '../providers/theme_provider.dart';
import '../services/performance_service.dart';
import '../services/permission_guard_service.dart';
import '../services/updater_service.dart';
import 'cloud_backup_screen.dart';
import 'hidden_songs_screen.dart';
import 'equalizer_screen.dart';
import 'stats_screen.dart';
import 'login_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({Key? key}) : super(key: key);

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _autoDelete = false;
  bool _isLoading = true;
  String _currentUsername = '';

  // Updater state
  bool _isCheckingUpdate = false;
  bool _isDownloadingUpdate = false;
  double _downloadProgress = 0.0;
  String _downloadStatus = '';
  ReleaseInfo? _availableRelease;
  String? _updateMessage;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _autoDelete = prefs.getBool('auto_delete_from_device') ?? false;
      _currentUsername = prefs.getString('current_username') ?? '';
      _isLoading = false;
    });
  }

  Future<void> _toggleAutoDelete(bool value) async {
    setState(() {
      _autoDelete = value;
    });
    if (mounted) {
      await Provider.of<AudioProvider>(context, listen: false).setAutoDeleteFromDevice(value);
    }
  }

  Future<void> _checkForUpdate() async {
    setState(() {
      _isCheckingUpdate = true;
      _updateMessage = null;
      _availableRelease = null;
    });

    try {
      final release = await UpdaterService.checkForUpdate();
      if (!mounted) return;

      setState(() {
        _isCheckingUpdate = false;
        if (release != null) {
          _availableRelease = release;
          _updateMessage = '¡Nueva versión disponible: ${release.tagName}!';
        } else {
          _updateMessage = 'Tienes instalada la versión más reciente (v${UpdaterService.currentVersion}).';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isCheckingUpdate = false;
        _updateMessage = 'Error al comprobar actualizaciones: $e';
      });
    }
  }

  Future<void> _startDownloadAndInstall() async {
    if (_availableRelease == null) return;

    setState(() {
      _isDownloadingUpdate = true;
      _downloadProgress = kIsWeb ? -1.0 : 0.0;
      _downloadStatus = kIsWeb
          ? 'Descargando e instalando actualización en tu PC...'
          : 'Iniciando descarga...';
    });

    if (kIsWeb) {
      final ok = await UpdaterService.updatePcApp(_availableRelease!.apkDownloadUrl);
      if (!mounted) return;
      setState(() {
        _isDownloadingUpdate = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Actualización lista. Reiniciando NovaMusic...'
                : 'No se pudo actualizar la versión de PC automáticamente.',
          ),
        ),
      );
      return;
    }

    final apkFile = await UpdaterService.downloadApk(
      _availableRelease!.apkDownloadUrl,
      onProgress: (progress, status) {
        if (mounted) {
          setState(() {
            _downloadProgress = progress;
            _downloadStatus = status;
          });
        }
      },
    );

    if (!mounted) return;

    setState(() {
      _isDownloadingUpdate = false;
    });

    if (apkFile != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Instalando actualización automáticamente...')),
      );
      final success = await UpdaterService.installApk(apkFile);
      if (!success && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo iniciar el instalador.')),
        );
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Error al descargar la actualización.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).primaryColor;
    final audioProvider = Provider.of<AudioProvider>(context);
    final themeProvider = Provider.of<ThemeProvider>(context);
    final perfService = Provider.of<PerformanceService>(context);
    final permGuard = Provider.of<PermissionGuardService>(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = Theme.of(context).cardColor;
    final onSurface = Theme.of(context).colorScheme.onSurface;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          'Configuración',
          style: TextStyle(fontWeight: FontWeight.bold, color: onSurface),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              children: [
                _buildSectionHeader('APARIENCIA Y RENDIMIENTO'),
                Card(
                  color: cardBg,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.palette_outlined, color: primaryColor, size: 20),
                                const SizedBox(width: 10),
                                Text(
                                  'Tema de la aplicación',
                                  style: TextStyle(color: onSurface, fontWeight: FontWeight.w600, fontSize: 15),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                for (final opt in const [
                                  (ThemeMode.light, 'Claro', Icons.light_mode_outlined),
                                  (ThemeMode.dark, 'Oscuro', Icons.dark_mode_outlined),
                                  (ThemeMode.system, 'Sistema', Icons.brightness_auto_outlined),
                                ])
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 3),
                                      child: ChoiceChip(
                                        avatar: Icon(
                                          opt.$3,
                                          size: 16,
                                          color: themeProvider.themeMode == opt.$1
                                              ? Colors.white
                                              : (isDark ? Colors.white70 : Colors.black87),
                                        ),
                                        label: Text(opt.$2, style: const TextStyle(fontSize: 12)),
                                        selected: themeProvider.themeMode == opt.$1,
                                        selectedColor: primaryColor,
                                        backgroundColor: isDark ? const Color(0xFF2A2A2A) : const Color(0xFFECEAF4),
                                        labelStyle: TextStyle(
                                          color: themeProvider.themeMode == opt.$1
                                              ? Colors.white
                                              : onSurface,
                                          fontWeight: FontWeight.w600,
                                        ),
                                        onSelected: (_) => themeProvider.setThemeMode(opt.$1),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 1, indent: 16, endIndent: 16),
                      if (ThemeProvider.isChristmasSeason()) ...[
                        SwitchListTile(
                          secondary: const Icon(Icons.ac_unit_rounded, color: Color(0xFFFFD54F)),
                          title: Text(
                            'Modo Navideño 🎄',
                            style: TextStyle(color: onSurface, fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            'Colores festivos activos automáticamente hasta el 7 de enero.',
                            style: TextStyle(color: onSurface.withValues(alpha: 0.65), fontSize: 12),
                          ),
                          value: themeProvider.christmasThemeEnabled,
                          activeThumbColor: const Color(0xFFE53935),
                          onChanged: (val) => themeProvider.setChristmasThemeEnabled(val),
                        ),
                        const Divider(height: 1, indent: 16, endIndent: 16),
                      ],
                      SwitchListTile(
                        secondary: const Icon(Icons.battery_saver_rounded, color: Colors.greenAccent),
                        title: Text(
                          'Modo Ahorro de Batería',
                          style: TextStyle(color: onSurface, fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          'Reduce sincronización en segundo plano y desactiva crossfade para gastar menos energía.',
                          style: TextStyle(color: onSurface.withValues(alpha: 0.65), fontSize: 12),
                        ),
                        value: audioProvider.powerSaverMode,
                        activeThumbColor: Colors.greenAccent,
                        onChanged: (val) => audioProvider.setPowerSaverMode(val),
                      ),
                      const Divider(height: 1, indent: 16, endIndent: 16),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.speed_rounded,
                                  color: perfService.isPerformanceModeActive ? Colors.greenAccent : primaryColor,
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Modo Rendimiento (Gama Baja)',
                                    style: TextStyle(color: onSurface, fontWeight: FontWeight.w600, fontSize: 15),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: (perfService.isPerformanceModeActive ? Colors.greenAccent : Colors.white24)
                                        .withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    perfService.isPerformanceModeActive ? 'ACTIVO' : 'NORMAL',
                                    style: TextStyle(
                                      color: perfService.isPerformanceModeActive
                                          ? Colors.greenAccent
                                          : onSurface.withValues(alpha: 0.7),
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${perfService.hardwareSummary}\nCarga UI: ${perfService.loadStatusLabel}',
                              style: TextStyle(color: onSurface.withValues(alpha: 0.68), fontSize: 11.5, height: 1.35),
                            ),
                            if (perfService.autoTriggered && perfService.autoReason.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                '⚡ ${perfService.autoReason}',
                                style: const TextStyle(color: Colors.amberAccent, fontSize: 11.5, fontWeight: FontWeight.w600),
                              ),
                            ],
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                for (final opt in const [
                                  ('auto', 'Automático'),
                                  ('on', 'Activado'),
                                  ('off', 'Desactivado'),
                                ])
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 3),
                                      child: ChoiceChip(
                                        label: Text(opt.$2, style: const TextStyle(fontSize: 11.5)),
                                        selected: perfService.userMode == opt.$1,
                                        selectedColor: primaryColor,
                                        backgroundColor: isDark ? const Color(0xFF2A2A2A) : const Color(0xFFECEAF4),
                                        labelStyle: TextStyle(
                                          color: perfService.userMode == opt.$1 ? Colors.white : onSurface,
                                          fontWeight: FontWeight.w600,
                                        ),
                                        onSelected: (_) => perfService.setUserMode(opt.$1),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Limita animaciones, caché de portadas, crossfade y descargas en segundo plano para dejar solo lo esencial.',
                              style: TextStyle(color: onSurface.withValues(alpha: 0.58), fontSize: 11.5),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                _buildSectionHeader('ACTUALIZACIONES DE LA APLICACIÓN'),
                Card(
                  color: cardBg,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: primaryColor.withOpacity(0.2),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(Icons.system_update_alt, color: primaryColor, size: 26),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Actualización Automática',
                                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                                  ),
                                  Text(
                                    'Versión actual: v${UpdaterService.currentVersion}',
                                    style: const TextStyle(color: Color(0xFFE0E0E0), fontSize: 13),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (_updateMessage != null) ...[
                          const SizedBox(height: 14),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: _availableRelease != null
                                  ? Colors.green.withOpacity(0.15)
                                  : Colors.white.withOpacity(0.05),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _availableRelease != null ? Colors.greenAccent : Colors.white24,
                              ),
                            ),
                            child: Text(
                              _updateMessage!,
                              style: TextStyle(
                                color: _availableRelease != null ? Colors.greenAccent : Colors.white,
                                fontWeight: FontWeight.w500,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                        if (_isDownloadingUpdate) ...[
                          const SizedBox(height: 16),
                          LinearProgressIndicator(
                            value: _downloadProgress >= 0 ? _downloadProgress : null,
                            backgroundColor: Colors.white10,
                            valueColor: AlwaysStoppedAnimation<Color>(primaryColor),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _downloadStatus,
                            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ],
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(color: primaryColor),
                                  padding: const EdgeInsets.symmetric(vertical: 11),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                onPressed: _isCheckingUpdate || _isDownloadingUpdate ? null : _checkForUpdate,
                                icon: _isCheckingUpdate
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                      )
                                    : const Icon(Icons.refresh, color: Colors.white),
                                label: Text(
                                  _isCheckingUpdate ? 'Revisando...' : 'Revisar si hay actualización',
                                  style: const TextStyle(color: Colors.white),
                                ),
                              ),
                            ),
                            if (_availableRelease != null && !_isDownloadingUpdate) ...[
                              const SizedBox(width: 12),
                              Expanded(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: primaryColor,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 11),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  onPressed: _startDownloadAndInstall,
                                  icon: const Icon(Icons.download),
                                  label: const Text('Instalar ahora'),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                _buildSectionHeader('TU MÚSICA Y ALMACENAMIENTO'),
                Card(
                  color: cardBg,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.cloud_done_outlined, color: Colors.cyanAccent),
                        title: const Text(
                          'Copia de Seguridad en la Nube',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                        ),
                        subtitle: const Text(
                          'Descarga tus canciones respaldadas o administra tu nube',
                          style: TextStyle(color: Color(0xFFDDDDDD), fontSize: 13),
                        ),
                        trailing: const Icon(Icons.chevron_right, color: Colors.white38),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (context) => const CloudBackupScreen()),
                          );
                        },
                      ),
                      const Divider(color: Colors.white12, height: 1),
                      SwitchListTile(
                        activeColor: primaryColor,
                        title: const Text(
                          'Borrar también del dispositivo al quitar',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                        ),
                        subtitle: const Text(
                          'Si está activo, al deslizar una canción para quitarla se borra el archivo directamente de la memoria (sin guardarla en ocultas).',
                          style: TextStyle(color: Color(0xFFDDDDDD), fontSize: 12.5, height: 1.3),
                        ),
                        value: _autoDelete,
                        onChanged: _toggleAutoDelete,
                      ),
                      if (!_autoDelete) ...[
                        const Divider(color: Colors.white12, height: 1),
                        ListTile(
                          leading: const Icon(Icons.visibility_off_outlined, color: Colors.amberAccent),
                          title: const Text('Canciones Ocultas', style: TextStyle(color: Colors.white)),
                          subtitle: Text(
                            audioProvider.hiddenSongs.isEmpty
                                ? 'No tienes canciones ocultas actualmente'
                                : 'Buscar y restaurar (${audioProvider.hiddenSongs.length} ocultas)',
                            style: const TextStyle(color: Color(0xFFDDDDDD), fontSize: 13),
                          ),
                          trailing: const Icon(Icons.chevron_right, color: Colors.white38),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (context) => const HiddenSongsScreen()),
                            );
                          },
                        ),
                      ],
                      if (!kIsWeb) ...[
                        const Divider(color: Colors.white12, height: 1),
                        ListTile(
                          leading: Icon(
                            permGuard.hasAudioPermission
                                ? Icons.verified_user_outlined
                                : Icons.warning_amber_rounded,
                            color: permGuard.hasAudioPermission ? Colors.greenAccent : Colors.orangeAccent,
                          ),
                          title: Text(
                            'Permisos de la aplicación',
                            style: TextStyle(color: onSurface, fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            permGuard.hasAudioPermission
                                ? 'Permiso de música activo • Toca para revisar todos'
                                : 'Falta permiso de música/almacenamiento • Toca para conceder',
                            style: TextStyle(
                              color: permGuard.hasAudioPermission
                                  ? onSurface.withValues(alpha: 0.72)
                                  : Colors.orangeAccent,
                              fontSize: 12.5,
                            ),
                          ),
                          trailing: Icon(Icons.chevron_right, color: onSurface.withValues(alpha: 0.38)),
                          onTap: () async {
                            await permGuard.requestAllAppPermissionsInteractive(context);
                            if (permGuard.hasAudioPermission && context.mounted) {
                              await audioProvider.fetchSongs();
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                _buildSectionHeader('SONIDO Y COMUNIDAD'),
                Card(
                  color: cardBg,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.equalizer, color: Colors.deepPurpleAccent),
                        title: const Text('Ecualizador y Refuerzo de Graves', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                        subtitle: const Text(
                          'Personaliza el sonido a tu gusto',
                          style: TextStyle(color: Color(0xFFDDDDDD), fontSize: 13),
                        ),
                        trailing: const Icon(Icons.chevron_right, color: Colors.white38),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (context) => const EqualizerScreen()),
                          );
                        },
                      ),
                      const Divider(color: Colors.white12, height: 1),
                      SwitchListTile(
                        activeColor: primaryColor,
                        secondary: const Icon(Icons.power_settings_new_rounded, color: Colors.orangeAccent),
                        title: const Text(
                          'Detener música al cerrar la app',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                        ),
                        subtitle: const Text(
                          'Si está activo, al cerrar la ventana de la app se para la música (al salir sin cerrarla sigue sonando).',
                          style: TextStyle(color: Color(0xFFDDDDDD), fontSize: 12.5, height: 1.3),
                        ),
                        value: audioProvider.stopMusicOnAppClose,
                        onChanged: (val) => audioProvider.setStopMusicOnAppClose(val),
                      ),
                      const Divider(color: Colors.white12, height: 1),
                      ListTile(
                        leading: const Icon(Icons.waves_rounded, color: Colors.tealAccent),
                        title: const Text('Transición suave (Crossfade)', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          audioProvider.crossfadeSeconds == 0
                              ? 'Desactivado (cambio normal)'
                              : 'Suavizado de ${audioProvider.crossfadeSeconds} segundos entre canciones',
                          style: const TextStyle(color: Color(0xFFDDDDDD), fontSize: 13),
                        ),
                        trailing: DropdownButton<int>(
                          value: audioProvider.crossfadeSeconds,
                          dropdownColor: const Color(0xFF262626),
                          underline: const SizedBox.shrink(),
                          style: const TextStyle(color: Colors.tealAccent, fontWeight: FontWeight.bold),
                          items: const [
                            DropdownMenuItem(value: 0, child: Text('Off')),
                            DropdownMenuItem(value: 2, child: Text('2s')),
                            DropdownMenuItem(value: 4, child: Text('4s')),
                            DropdownMenuItem(value: 6, child: Text('6s')),
                          ],
                          onChanged: (val) {
                            if (val != null) {
                              audioProvider.setCrossfadeSeconds(val);
                            }
                          },
                        ),
                      ),
                      const Divider(color: Colors.white12, height: 1),
                      ListTile(
                        leading: const Icon(Icons.bar_chart_rounded, color: Colors.cyanAccent),
                        title: const Text('Estadísticas y Lo más escuchado', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          audioProvider.totalPlayCount == 0
                              ? 'Mira tus canciones y artistas favoritos'
                              : '${audioProvider.totalPlayCount} reproducciones registradas',
                          style: const TextStyle(color: Color(0xFFDDDDDD), fontSize: 13),
                        ),
                        trailing: const Icon(Icons.chevron_right, color: Colors.white38),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (context) => const StatsScreen()),
                          );
                        },
                      ),
                      if (!kIsWeb) ...[
                        const Divider(color: Colors.white12, height: 1),
                        ListTile(
                          leading: const Icon(Icons.share_rounded, color: Colors.cyanAccent),
                          title: const Text('Compartir NovaMusic', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                          subtitle: const Text(
                            'Copia el enlace de descarga o envíala por WhatsApp y otras apps',
                            style: TextStyle(color: Color(0xFFDDDDDD), fontSize: 13),
                          ),
                          trailing: const Icon(Icons.chevron_right, color: Colors.white38),
                          onTap: () => showShareAppDialog(context),
                        ),
                      ],
                      const Divider(color: Colors.white12, height: 1),
                      ListTile(
                        leading: const Icon(Icons.lightbulb_outline, color: Colors.amberAccent),
                        title: const Text('Enviar Sugerencia o Reportar Fallo', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                        subtitle: const Text(
                          'Tus sugerencias se revisan y aplican automáticamente',
                          style: TextStyle(color: Color(0xFFDDDDDD), fontSize: 13),
                        ),
                        trailing: const Icon(Icons.chevron_right, color: Colors.white38),
                        onTap: () => showSuggestionDialog(context),
                      ),
                    ],
                  ),
                ),
                if (_currentUsername.isEmpty) ...[
                  const SizedBox(height: 22),
                  _buildSectionHeader('CUENTA'),
                  Card(
                    color: cardBg,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: ListTile(
                      leading: Icon(Icons.login_rounded, color: primaryColor),
                      title: Text(
                        'Iniciar Sesión / Crear Cuenta',
                        style: TextStyle(color: onSurface, fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'Inicia sesión para respaldar tus canciones en la nube',
                        style: TextStyle(color: onSurface.withValues(alpha: 0.7), fontSize: 13),
                      ),
                      trailing: Icon(Icons.chevron_right, color: onSurface.withValues(alpha: 0.38)),
                      onTap: () {
                        Navigator.pushReplacement(
                          context,
                          MaterialPageRoute(builder: (context) => const LoginScreen()),
                        );
                      },
                    ),
                  ),
                ],
                const SizedBox(height: 24),
              ],
            ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          color: ThemeProvider.accentColor(context),
          fontSize: 12,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.1,
        ),
      ),
    );
  }
}
