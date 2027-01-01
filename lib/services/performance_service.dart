import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Detecta el nivel de hardware del dispositivo (RAM, núcleos, Android Go / Low-RAM)
/// y monitorea en tiempo real qué tan pesada resulta la app (fotogramas lentos / jank).
/// Si detecta un dispositivo de gama baja / muy baja o lentitud sostenida, activa
/// automáticamente el "Modo Rendimiento" para limitar efectos y procesos secundarios.
class PerformanceService extends ChangeNotifier {
  static final PerformanceService instance = PerformanceService._internal();
  factory PerformanceService() => instance;
  PerformanceService._internal();

  static const MethodChannel _channel = MethodChannel('com.ajgm1.music/device_perf');
  static const String _prefKey = 'pref_performance_mode_v1'; // 'auto' | 'on' | 'off'

  String _userMode = 'auto';
  bool _autoTriggered = false;
  String _autoReason = '';

  // Telemetría de hardware
  int _totalRamMb = 0;
  int _availRamMb = 0;
  int _cpuCores = 0;
  int _memoryClassMb = 256;
  bool _isLowRamFlag = false;
  bool _hardwareChecked = false;

  // Monitoreo en vivo de fluidez (FrameTimings)
  final List<int> _recentFrameMs = <int>[];
  int _consecutiveHeavyWindows = 0;
  double _avgFrameMs = 16.0;
  double _slowFrameRatio = 0.0;
  bool _timingsHooked = false;
  bool _autoNotifyBannerPending = false;

  String get userMode => _userMode;
  bool get isPerformanceModeActive {
    if (_userMode == 'on') return true;
    if (_userMode == 'off') return false;
    return _autoTriggered;
  }

  bool get autoTriggered => _autoTriggered;
  String get autoReason => _autoReason;
  int get totalRamMb => _totalRamMb;
  int get availRamMb => _availRamMb;
  int get cpuCores => _cpuCores;
  bool get isLowRamFlag => _isLowRamFlag;
  double get avgFrameMs => _avgFrameMs;
  double get slowFrameRatio => _slowFrameRatio;
  bool get hasAutoNotifyBanner => _autoNotifyBannerPending;

  void dismissAutoNotifyBanner() {
    if (_autoNotifyBannerPending) {
      _autoNotifyBannerPending = false;
      notifyListeners();
    }
  }

  String get deviceTierLabel {
    if (kIsWeb) return 'PC / Navegador';
    if (!_hardwareChecked || _totalRamMb <= 0) return 'Estándar';
    if (_isLowRamFlag || _totalRamMb <= 3200 || _cpuCores <= 4 || _memoryClassMb <= 192) {
      return 'Gama baja / ligera';
    }
    if (_totalRamMb <= 4600) {
      return 'Gama media-baja';
    }
    return 'Gama media / alta';
  }

  String get loadStatusLabel {
    if (_recentFrameMs.length < 8) return 'Evaluando fluidez...';
    if (_slowFrameRatio >= 0.40 || _avgFrameMs >= 34) return 'Pesada (${_avgFrameMs.round()} ms/frame)';
    if (_slowFrameRatio >= 0.20 || _avgFrameMs >= 24) return 'Moderada (${_avgFrameMs.round()} ms/frame)';
    return 'Fluida (${_avgFrameMs.round()} ms/frame)';
  }

  String get hardwareSummary {
    if (kIsWeb) return 'Escritorio / Web • Carga: $loadStatusLabel';
    final ramText = _totalRamMb > 0
        ? '${(_totalRamMb / 1024.0).toStringAsFixed(1)} GB RAM'
        : 'RAM n/d';
    final coresText = _cpuCores > 0 ? '$_cpuCores núcleos' : '';
    final parts = [ramText, if (coresText.isNotEmpty) coresText, deviceTierLabel];
    return parts.join(' • ');
  }

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefKey);
      if (saved == 'auto' || saved == 'on' || saved == 'off') {
        _userMode = saved!;
      }
    } catch (_) {}

    await _probeHardware();
    _applyImageCacheLimits();
    _hookFrameTimings();
    notifyListeners();
  }

  Future<void> setUserMode(String mode) async {
    if (mode != 'auto' && mode != 'on' && mode != 'off') return;
    _userMode = mode;
    _autoNotifyBannerPending = false;
    _applyImageCacheLimits();
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, mode);
    } catch (_) {}
  }

  Future<void> _probeHardware() async {
    if (kIsWeb || !Platform.isAndroid) {
      _hardwareChecked = true;
      return;
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getDeviceHardwareInfo');
      if (raw != null) {
        _totalRamMb = (raw['totalRamMb'] as num?)?.toInt() ?? 0;
        _availRamMb = (raw['availRamMb'] as num?)?.toInt() ?? 0;
        _cpuCores = (raw['cpuCores'] as num?)?.toInt() ?? 0;
        _memoryClassMb = (raw['memoryClassMb'] as num?)?.toInt() ?? 256;
        _isLowRamFlag = raw['isLowRamDevice'] == true;
        _hardwareChecked = true;

        final bool isUltraLowEnd = _isLowRamFlag ||
            (_totalRamMb > 0 && _totalRamMb <= 3200) ||
            (_cpuCores > 0 && _cpuCores <= 4) ||
            (_memoryClassMb > 0 && _memoryClassMb <= 192);
        final bool isTightMemory =
            _totalRamMb > 0 && _totalRamMb <= 4400 && _availRamMb > 0 && _availRamMb < 850;

        if (isUltraLowEnd || isTightMemory) {
          _autoTriggered = true;
          final ramGb = _totalRamMb > 0 ? (_totalRamMb / 1024.0).toStringAsFixed(1) : '?';
          _autoReason = _isLowRamFlag
              ? 'Dispositivo Android de baja RAM detectado ($ramGb GB)'
              : 'Hardware ligero detectado ($ramGb GB RAM • $_cpuCores núcleos)';
          if (_userMode == 'auto') {
            _autoNotifyBannerPending = true;
          }
        }
      }
    } catch (_) {
      _hardwareChecked = true;
    }
  }

  void _hookFrameTimings() {
    if (_timingsHooked || kIsWeb) return;
    _timingsHooked = true;
    try {
      SchedulerBinding.instance.addTimingsCallback(_onFrameTimings);
    } catch (_) {}
  }

  void _onFrameTimings(List<FrameTiming> timings) {
    for (final t in timings) {
      final ms = t.totalSpan.inMilliseconds;
      // Ignorar pausas largas cuando la app estuvo inactiva o en segundo plano
      if (ms <= 0 || ms > 700) continue;
      _recentFrameMs.add(ms);
      if (_recentFrameMs.length > 40) {
        _recentFrameMs.removeAt(0);
      }
    }
    if (_recentFrameMs.length < 30) return;

    final sum = _recentFrameMs.fold<int>(0, (a, b) => a + b);
    _avgFrameMs = sum / _recentFrameMs.length;
    final slowCount = _recentFrameMs.where((ms) => ms >= 38).length;
    _slowFrameRatio = slowCount / _recentFrameMs.length;

    if (_userMode == 'auto' && !_autoTriggered) {
      if (_slowFrameRatio >= 0.45 && _avgFrameMs >= 34) {
        _consecutiveHeavyWindows++;
        if (_consecutiveHeavyWindows >= 2) {
          _autoTriggered = true;
          _autoReason = 'Carga pesada detectada (${_avgFrameMs.round()} ms/frame)';
          _autoNotifyBannerPending = true;
          _applyImageCacheLimits();
          notifyListeners();
        }
      } else {
        _consecutiveHeavyWindows = 0;
      }
    }
  }

  void _applyImageCacheLimits() {
    try {
      if (isPerformanceModeActive) {
        PaintingBinding.instance.imageCache.maximumSizeBytes = 12 * 1024 * 1024;
        PaintingBinding.instance.imageCache.maximumSize = 40;
        PaintingBinding.instance.imageCache.clear();
      } else {
        PaintingBinding.instance.imageCache.maximumSizeBytes = 40 * 1024 * 1024;
        PaintingBinding.instance.imageCache.maximumSize = 200;
      }
    } catch (_) {}
  }
}
