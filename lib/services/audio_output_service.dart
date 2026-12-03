import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class NativeAudioOutputDevice {
  final int id;
  final String name;
  final String typeLabel;
  final bool isBluetooth;

  NativeAudioOutputDevice({
    required this.id,
    required this.name,
    required this.typeLabel,
    required this.isBluetooth,
  });
}

class AudioOutputService {
  static const MethodChannel _channel = MethodChannel('com.ajgm1.music/audio_output');

  static Future<List<NativeAudioOutputDevice>> getConnectedOutputs() async {
    if (kIsWeb || !Platform.isAndroid) return [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('getConnectedOutputs');
      if (raw == null) return [];
      return raw
          .whereType<Map>()
          .map((m) => NativeAudioOutputDevice(
                id: (m['id'] is int) ? m['id'] as int : int.tryParse('${m['id']}') ?? 0,
                name: (m['name'] ?? 'Salida de audio').toString(),
                typeLabel: (m['typeLabel'] ?? '').toString(),
                isBluetooth: m['isBluetooth'] == true,
              ))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<bool> openSystemOutputSwitcher() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openSystemOutputSwitcher');
      return ok == true;
    } catch (_) {
      return false;
    }
  }
}
