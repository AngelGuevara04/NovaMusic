import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

/// Gestor centralizado, serializado y a prueba de fallos para todos los permisos de NovaMusic.
/// Evita que dos solicitudes simultáneas o un permiso revocado tras una actualización
/// provoquen el cierre inesperado de la app.
class PermissionGuardService extends ChangeNotifier {
  static final PermissionGuardService instance = PermissionGuardService._internal();
  factory PermissionGuardService() => instance;
  PermissionGuardService._internal();

  Future<void> _serialLock = Future<void>.value();

  bool _hasAudioPermission = kIsWeb;
  bool _hasNotificationPermission = kIsWeb;
  bool _audioPermanentlyDenied = false;
  bool _hasCheckedOnce = kIsWeb;

  bool get hasAudioPermission => kIsWeb || _hasAudioPermission;
  bool get hasNotificationPermission => kIsWeb || _hasNotificationPermission;
  bool get audioPermanentlyDenied => _audioPermanentlyDenied;
  bool get hasCheckedOnce => _hasCheckedOnce;

  /// Ejecuta solicitudes de permisos una a la vez para evitar PlatformException
  /// ("A request for permissions is already running") en Android.
  Future<T> _runSerialized<T>(Future<T> Function() action) {
    final prev = _serialLock;
    final next = prev.catchError((_) {}).then((_) => action());
    _serialLock = next.then((_) {}, onError: (_) {});
    return next;
  }

  /// Comprueba el estado actual de los permisos sin abrir diálogos del sistema.
  Future<bool> refreshStatusesSilently() async {
    if (kIsWeb || !Platform.isAndroid) {
      _hasAudioPermission = true;
      _hasNotificationPermission = true;
      _audioPermanentlyDenied = false;
      _hasCheckedOnce = true;
      notifyListeners();
      return true;
    }

    try {
      final audioSt = await Permission.audio.status;
      final storageSt = await Permission.storage.status;
      final notifSt = await Permission.notification.status;

      _hasAudioPermission = audioSt.isGranted || storageSt.isGranted;
      _audioPermanentlyDenied =
          !_hasAudioPermission && (audioSt.isPermanentlyDenied || storageSt.isPermanentlyDenied);
      _hasNotificationPermission = notifSt.isGranted;
      _hasCheckedOnce = true;
      notifyListeners();
      return _hasAudioPermission;
    } catch (_) {
      return _hasAudioPermission;
    }
  }

  /// Verifica y vuelve a solicitar los permisos críticos de música/notificaciones si faltan
  /// (por ejemplo, si el sistema los revocó tras actualizar el APK).
  Future<bool> ensureAudioPermission({
    BuildContext? context,
    bool allowPrompt = true,
    bool requestNotificationsToo = false,
  }) async {
    if (kIsWeb || !Platform.isAndroid) {
      _hasAudioPermission = true;
      _hasCheckedOnce = true;
      return true;
    }

    return _runSerialized<bool>(() async {
      try {
        var audioSt = await Permission.audio.status;
        var storageSt = await Permission.storage.status;

        if (!audioSt.isGranted && !storageSt.isGranted && allowPrompt) {
          audioSt = await Permission.audio.request();
          if (!audioSt.isGranted) {
            storageSt = await Permission.storage.request();
          }
        }

        _hasAudioPermission = audioSt.isGranted || storageSt.isGranted;
        _audioPermanentlyDenied = !_hasAudioPermission &&
            (audioSt.isPermanentlyDenied || storageSt.isPermanentlyDenied);

        if (requestNotificationsToo) {
          try {
            var notifSt = await Permission.notification.status;
            if (notifSt.isDenied && allowPrompt) {
              notifSt = await Permission.notification.request();
            }
            _hasNotificationPermission = notifSt.isGranted;
          } catch (_) {}
        }

        _hasCheckedOnce = true;
        notifyListeners();

        if (!_hasAudioPermission && _audioPermanentlyDenied && context != null && context.mounted) {
          await showOpenSettingsDialog(
            context,
            title: 'Permiso de música necesario',
            message:
                'Android desactivó el permiso de acceso a tu música (puede ocurrir tras una actualización).\n\nÁbrelo en Ajustes → Permisos → Música y audio para que NovaMusic cargue tus canciones sin problemas.',
          );
        }

        return _hasAudioPermission;
      } catch (_) {
        _hasCheckedOnce = true;
        notifyListeners();
        return _hasAudioPermission;
      }
    });
  }

  Future<bool> ensureNotificationPermission({bool allowPrompt = true}) async {
    if (kIsWeb || !Platform.isAndroid) return true;
    return _runSerialized<bool>(() async {
      try {
        var st = await Permission.notification.status;
        if (st.isDenied && allowPrompt) {
          st = await Permission.notification.request();
        }
        _hasNotificationPermission = st.isGranted;
        notifyListeners();
        return _hasNotificationPermission;
      } catch (_) {
        return false;
      }
    });
  }

  Future<bool> ensureStorageWritePermission() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    return _runSerialized<bool>(() async {
      try {
        var storageSt = await Permission.storage.status;
        if (storageSt.isDenied) {
          storageSt = await Permission.storage.request();
        }
        var manageSt = await Permission.manageExternalStorage.status;
        if (manageSt.isDenied) {
          manageSt = await Permission.manageExternalStorage.request();
        }
        return storageSt.isGranted || manageSt.isGranted || _hasAudioPermission;
      } catch (_) {
        return false;
      }
    });
  }

  Future<bool> ensureCameraPermission(BuildContext context) async {
    if (kIsWeb || !Platform.isAndroid) return true;
    return _runSerialized<bool>(() async {
      try {
        var st = await Permission.camera.status;
        if (!st.isGranted) {
          st = await Permission.camera.request();
        }
        if (st.isGranted) return true;
        if (st.isPermanentlyDenied && context.mounted) {
          await showOpenSettingsDialog(
            context,
            title: 'Permiso de cámara',
            message:
                'Para escanear el código QR necesitas habilitar la cámara en Ajustes (o puedes usar la pestaña "Ingresar código").',
          );
        }
        return false;
      } catch (_) {
        return false;
      }
    });
  }

  Future<void> requestAllAppPermissionsInteractive(BuildContext context) async {
    if (kIsWeb || !Platform.isAndroid) return;
    final ok = await ensureAudioPermission(
      context: context,
      allowPrompt: true,
      requestNotificationsToo: true,
    );
    await _runSerialized<void>(() async {
      try {
        if (await Permission.ignoreBatteryOptimizations.isDenied) {
          await Permission.ignoreBatteryOptimizations.request();
        }
      } catch (_) {}
    });
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? '✅ Permisos verificados correctamente.'
                : '⚠️ Aún falta el permiso de música. Puedes habilitarlo en Ajustes.',
          ),
        ),
      );
    }
  }

  Future<void> showOpenSettingsDialog(
    BuildContext context, {
    required String title,
    required String message,
  }) async {
    if (!context.mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(context).dialogTheme.backgroundColor ?? const Color(0xFF1E1E1E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Icon(Icons.admin_panel_settings_outlined, color: Theme.of(context).primaryColor),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
          ],
        ),
        content: Text(message, style: const TextStyle(fontSize: 13.5, height: 1.4)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Ahora no'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).primaryColor,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              await openAppSettings();
            },
            icon: const Icon(Icons.settings, size: 17),
            label: const Text('Abrir Ajustes'),
          ),
        ],
      ),
    );
  }
}
