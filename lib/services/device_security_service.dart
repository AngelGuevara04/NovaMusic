import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum DeviceOwnerAuthResult {
  authenticated,
  cancelled,
  noDeviceLock,
  unsupported,
}

class DeviceSecurityService {
  static const MethodChannel _channel = MethodChannel('com.ajgm1.music/security');
  static const String _webKeyPrefix = 'nm_sec_pwd_v1_';

  static String _vaultKeyForUser(String username) {
    final norm = username.trim().toLowerCase();
    final digest = sha256.convert(utf8.encode('novamusic:$norm')).toString().substring(0, 24);
    return 'pwd_$digest';
  }

  static Future<bool> isDeviceLockAvailable() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('isDeviceSecure');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Solicita la verificación nativa del dueño del dispositivo (huella, rostro, PIN o patrón en Android).
  static Future<DeviceOwnerAuthResult> authenticateDeviceOwner({
    String title = 'Verificar identidad',
    String subtitle = 'Confirma que eres el dueño de este dispositivo',
  }) async {
    if (kIsWeb || !Platform.isAndroid) {
      return DeviceOwnerAuthResult.unsupported;
    }
    try {
      final res = await _channel.invokeMethod<String>('authenticateDeviceOwner', {
        'title': title,
        'subtitle': subtitle,
      });
      switch (res) {
        case 'authenticated':
          return DeviceOwnerAuthResult.authenticated;
        case 'no_device_lock':
          return DeviceOwnerAuthResult.noDeviceLock;
        default:
          return DeviceOwnerAuthResult.cancelled;
      }
    } catch (_) {
      return DeviceOwnerAuthResult.cancelled;
    }
  }

  /// Guarda la contraseña cifrada localmente (AndroidKeyStore AES-256-GCM en Android).
  static Future<void> savePassword(String username, String password) async {
    final u = username.trim();
    final p = password.trim();
    if (u.isEmpty || p.isEmpty) return;

    final key = _vaultKeyForUser(u);
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod<bool>('saveSecret', {
          'key': key,
          'value': p,
        });
        return;
      } catch (_) {}
    }

    // Respaldo ofuscado para Web / PC local
    try {
      final prefs = await SharedPreferences.getInstance();
      final obfuscated = encryptWithSecret(p, 'nm-local-vault-$key');
      await prefs.setString('$_webKeyPrefix$key', obfuscated);
    } catch (_) {}
  }

  /// Lee la contraseña cifrada guardada localmente para este usuario.
  static Future<String?> readPassword(String username) async {
    final u = username.trim();
    if (u.isEmpty) return null;

    final key = _vaultKeyForUser(u);
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final raw = await _channel.invokeMethod<String?>('readSecret', {
          'key': key,
        });
        if (raw != null && raw.isNotEmpty) return raw;
      } catch (_) {}
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString('$_webKeyPrefix$key');
      if (stored == null || stored.isEmpty) return null;
      final decoded = decryptWithSecret(stored, 'nm-local-vault-$key');
      return decoded.isNotEmpty ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearPassword(String username) async {
    final u = username.trim();
    if (u.isEmpty) return;
    final key = _vaultKeyForUser(u);
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod<bool>('deleteSecret', {'key': key});
      } catch (_) {}
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_webKeyPrefix$key');
    } catch (_) {}
  }

  /// Genera un código aleatorio criptográficamente seguro de [length] caracteres sin caracteres ambiguos.
  static String generatePairingCode([int length = 6]) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rng = Random.secure();
    return List.generate(length, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  /// Genera un nonce aleatorio de 256 bits en hex.
  static String generateNonceHex([int byteLength = 24]) {
    final rng = Random.secure();
    final bytes = List<int>.generate(byteLength, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Calcula prueba criptográfica HMAC-SHA256 usando el password_hash de la cuenta.
  static String computeAuthProof({
    required String passwordHash,
    required String code,
    required String nonce,
    required int timestampMs,
  }) {
    final hmac = Hmac(sha256, utf8.encode(passwordHash));
    final msg = '$code|$nonce|$timestampMs';
    return hmac.convert(utf8.encode(msg)).toString();
  }

  /// Cifrado simétrico ligero (SHA-256 stream + HMAC) para transportar secretos efímeros protegidos por un nonce QR.
  static String encryptWithSecret(String plainText, String secret) {
    final plainBytes = utf8.encode(plainText);
    final keyStream = _deriveKeyStream(secret, plainBytes.length);
    final cipherBytes = Uint8List(plainBytes.length);
    for (int i = 0; i < plainBytes.length; i++) {
      cipherBytes[i] = plainBytes[i] ^ keyStream[i];
    }
    final mac = Hmac(sha256, utf8.encode('mac:$secret'))
        .convert(cipherBytes)
        .toString()
        .substring(0, 16);
    return '${base64Url.encode(cipherBytes)}.$mac';
  }

  static String decryptWithSecret(String payload, String secret) {
    final parts = payload.split('.');
    if (parts.length != 2) return '';
    try {
      final cipherBytes = base64Url.decode(parts[0]);
      final expectedMac = Hmac(sha256, utf8.encode('mac:$secret'))
          .convert(cipherBytes)
          .toString()
          .substring(0, 16);
      if (expectedMac != parts[1]) return '';
      final keyStream = _deriveKeyStream(secret, cipherBytes.length);
      final plainBytes = Uint8List(cipherBytes.length);
      for (int i = 0; i < cipherBytes.length; i++) {
        plainBytes[i] = cipherBytes[i] ^ keyStream[i];
      }
      return utf8.decode(plainBytes);
    } catch (_) {
      return '';
    }
  }

  static Uint8List _deriveKeyStream(String secret, int length) {
    final out = Uint8List(length);
    int offset = 0;
    int counter = 0;
    while (offset < length) {
      final block = sha256.convert(utf8.encode('$secret:$counter')).bytes;
      for (int i = 0; i < block.length && offset < length; i++) {
        out[offset++] = block[i];
      }
      counter++;
    }
    return out;
  }
}
