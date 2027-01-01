import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../providers/audio_provider.dart';
import '../screens/home_screen.dart';
import '../services/device_security_service.dart';
import '../services/permission_guard_service.dart';
import 'password_dialogs.dart';

/// Muestra el QR y código de 6 dígitos en un dispositivo SIN sesión (LoginScreen)
/// para iniciar sesión de forma segura desde otro dispositivo que ya tiene sesión activa.
Future<void> showQrLoginReceiverDialog(BuildContext context) async {
  await showDialog(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => const _QrLoginReceiverDialog(),
  );
}

class _QrLoginReceiverDialog extends StatefulWidget {
  const _QrLoginReceiverDialog();

  @override
  State<_QrLoginReceiverDialog> createState() => _QrLoginReceiverDialogState();
}

class _QrLoginReceiverDialogState extends State<_QrLoginReceiverDialog> {
  static const int _ttlSeconds = 120;

  late String _code;
  late String _nonce;
  late String _deviceLabel;
  int _secondsLeft = _ttlSeconds;
  Timer? _countdownTimer;
  RealtimeChannel? _channel;
  bool _isConnected = false;
  bool _isAuthorizing = false;
  bool _consumed = false;
  String? _statusNote;

  @override
  void initState() {
    super.initState();
    _deviceLabel = kIsWeb
        ? 'NovaMusic PC / Web'
        : (Platform.isAndroid ? 'Teléfono Android' : 'Dispositivo NovaMusic');
    _startNewPairingSession();
  }

  String get _qrPayload {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final uri = Uri(
      scheme: 'novamusic',
      host: 'qrlogin',
      queryParameters: {
        'c': _code,
        'n': _nonce,
        'd': _deviceLabel,
        't': ts.toString(),
      },
    );
    return uri.toString();
  }

  Future<void> _cleanupChannel() async {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    if (_channel != null) {
      try {
        await Supabase.instance.client.removeChannel(_channel!);
      } catch (_) {}
      _channel = null;
    }
  }

  Future<void> _startNewPairingSession() async {
    await _cleanupChannel();
    if (!mounted) return;

    setState(() {
      _code = DeviceSecurityService.generatePairingCode(6);
      _nonce = DeviceSecurityService.generateNonceHex(24);
      _secondsLeft = _ttlSeconds;
      _isConnected = false;
      _isAuthorizing = false;
      _consumed = false;
      _statusNote = 'Esperando autorización desde otro dispositivo...';
    });

    final supabase = Supabase.instance.client;
    final ch = supabase.channel(
      'qr_login:$_code',
      opts: const RealtimeChannelConfig(self: false),
    );

    ch.onBroadcast(
      event: 'login_approve',
      callback: (payload) {
        if (!_consumed) {
          unawaited(_handleApprovalPayload(Map<String, dynamic>.from(payload)));
        }
      },
    );

    ch.subscribe((status, error) {
      if (!mounted) return;
      if (status == RealtimeSubscribeStatus.subscribed) {
        setState(() {
          _isConnected = true;
          _statusNote = 'Escanea el QR o ingresa el código en tu otro dispositivo';
        });
      }
    });

    _channel = ch;

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        timer.cancel();
        _cleanupChannel();
        setState(() {
          _secondsLeft = 0;
          _isConnected = false;
          _statusNote = 'El código expiró por seguridad. Genera uno nuevo.';
        });
      } else {
        setState(() => _secondsLeft--);
      }
    });
  }

  Future<void> _handleApprovalPayload(Map<String, dynamic> payload) async {
    if (_consumed || _secondsLeft <= 0 || !mounted) return;

    final username = (payload['username'] ?? '').toString().trim();
    final mode = (payload['mode'] ?? 'qr').toString();
    final receivedNonce = (payload['nonce'] ?? '').toString();
    final ts = (payload['ts'] is int)
        ? payload['ts'] as int
        : int.tryParse((payload['ts'] ?? '').toString()) ?? 0;
    final proof = (payload['proof'] ?? '').toString();
    final encryptedPwd = (payload['enc_pwd'] ?? '').toString();
    final approverDevice = (payload['from_device'] ?? 'Otro dispositivo').toString();

    if (username.isEmpty || proof.isEmpty) return;

    // 1. Verificar ventana temporal estricta (máx 150s de diferencia)
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if ((nowMs - ts).abs() > 150000) return;

    // 2. Si fue mediante QR, verificar que el nonce coincida exactamente
    final String expectedNonce = mode == 'qr' ? _nonce : 'MANUAL_CODE';
    if (mode == 'qr' && receivedNonce != _nonce) return;

    setState(() {
      _isAuthorizing = true;
      _statusNote = 'Verificando autorización de @$username...';
    });

    try {
      // 3. Verificar la prueba HMAC contra el password_hash real de la cuenta en Supabase
      final supabase = Supabase.instance.client;
      final row = await supabase
          .from('user_preferences')
          .select('username, password_hash')
          .eq('username', username)
          .maybeSingle();

      if (row == null) {
        if (mounted) {
          setState(() {
            _isAuthorizing = false;
            _statusNote = 'No se pudo verificar la cuenta autorizada.';
          });
        }
        return;
      }

      final storedHash = (row['password_hash'] ?? '').toString();
      if (storedHash.isNotEmpty) {
        final expectedProof = DeviceSecurityService.computeAuthProof(
          passwordHash: storedHash,
          code: _code,
          nonce: expectedNonce,
          timestampMs: ts,
        );
        if (proof != expectedProof) {
          if (mounted) {
            setState(() {
              _isAuthorizing = false;
              _statusNote = 'Firma de autorización inválida. Intenta de nuevo.';
            });
          }
          return;
        }
      }

      // 4. Si se usó código manual (sin escanear QR), pedir confirmación de 1 toque en este dispositivo
      if (mode != 'qr' && mounted) {
        final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (c) => AlertDialog(
            backgroundColor: Theme.of(context).dialogTheme.backgroundColor ?? const Color(0xFF1E1E1E),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: const Row(
              children: [
                Icon(Icons.verified_user_rounded, color: Colors.greenAccent),
                SizedBox(width: 10),
                Expanded(child: Text('Confirmar cuenta')),
              ],
            ),
            content: Text(
              'El dispositivo "$approverDevice" aprobó iniciar sesión como @$username.\n\n¿Confirmas entrar a esta cuenta?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Rechazar', style: TextStyle(color: Colors.redAccent)),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Sí, entrar'),
              ),
            ],
          ),
        );
        if (confirmed != true) {
          if (mounted) {
            setState(() {
              _isAuthorizing = false;
              _statusNote = 'Autorización cancelada.';
            });
          }
          return;
        }
      }

      _consumed = true;

      // Enviar acuse de recibo al dispositivo aprobador
      try {
        await _channel?.sendBroadcastMessage(
          event: 'login_ack',
          payload: {'ok': true, 'device': _deviceLabel},
        );
      } catch (_) {}

      await _cleanupChannel();

      // Guardar sesión local
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('current_username', username);

      // Si vino la contraseña cifrada con el nonce efímero del QR, guardarla cifrada localmente
      if (mode == 'qr' && encryptedPwd.isNotEmpty) {
        final decrypted = DeviceSecurityService.decryptWithSecret(encryptedPwd, _nonce);
        if (decrypted.isNotEmpty) {
          await DeviceSecurityService.savePassword(username, decrypted);
        }
      }

      if (kIsWeb) {
        try {
          await http
              .get(Uri.parse('/api/session?username=${Uri.encodeComponent(username)}'))
              .timeout(const Duration(seconds: 2));
        } catch (_) {}
      }

      if (mounted) {
        final audioProvider = Provider.of<AudioProvider>(context, listen: false);
        await audioProvider.loadPreferencesFromSupabase(username);
        if (!mounted) return;
        Navigator.of(context).pop();
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomeScreen()),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isAuthorizing = false;
          _statusNote = 'Error completando el inicio de sesión.';
        });
      }
    }
  }

  @override
  void dispose() {
    _cleanupChannel();
    super.dispose();
  }

  String get _formattedCode =>
      _code.length == 6 ? '${_code.substring(0, 3)} - ${_code.substring(3)}' : _code;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).primaryColor;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final expired = _secondsLeft <= 0;

    return AlertDialog(
      backgroundColor: isDark ? const Color(0xFF1C1C1E) : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: Row(
        children: [
          Icon(Icons.qr_code_2_rounded, color: primary, size: 26),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Iniciar sesión con QR',
              style: TextStyle(color: onSurface, fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'En tu otro dispositivo con NovaMusic abierto, ve a tu Perfil o Configuración → "Vincular otro dispositivo" y escanea este QR.',
              textAlign: TextAlign.center,
              style: TextStyle(color: onSurface.withValues(alpha: 0.72), fontSize: 12.5, height: 1.35),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: primary.withValues(alpha: 0.25),
                    blurRadius: 18,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: expired
                  ? SizedBox(
                      width: 200,
                      height: 200,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.timer_off_outlined, size: 48, color: Colors.black45),
                          const SizedBox(height: 10),
                          const Text(
                            'Código expirado',
                            style: TextStyle(color: Colors.black87, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 8),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(backgroundColor: primary, foregroundColor: Colors.white),
                            onPressed: _startNewPairingSession,
                            icon: const Icon(Icons.refresh, size: 18),
                            label: const Text('Generar nuevo QR'),
                          ),
                        ],
                      ),
                    )
                  : QrImageView(
                      data: _qrPayload,
                      version: QrVersions.auto,
                      size: 200,
                      backgroundColor: Colors.white,
                      eyeStyle: const QrEyeStyle(
                        eyeShape: QrEyeShape.square,
                        color: Colors.black,
                      ),
                      dataModuleStyle: const QrDataModuleStyle(
                        dataModuleShape: QrDataModuleShape.square,
                        color: Colors.black,
                      ),
                    ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: primary.withValues(alpha: 0.35)),
              ),
              child: Column(
                children: [
                  Text(
                    'O ingresa este código manual:',
                    style: TextStyle(color: onSurface.withValues(alpha: 0.65), fontSize: 11),
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    _formattedCode,
                    style: TextStyle(
                      color: onSurface,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 3,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (!expired) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: _secondsLeft / _ttlSeconds,
                  backgroundColor: onSurface.withValues(alpha: 0.1),
                  color: _secondsLeft <= 20 ? Colors.orangeAccent : primary,
                  minHeight: 5,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_isAuthorizing) ...[
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: primary),
                    ),
                    const SizedBox(width: 8),
                  ] else ...[
                    Icon(
                      _isConnected ? Icons.lock_clock_outlined : Icons.wifi_tethering,
                      size: 15,
                      color: _isConnected ? Colors.greenAccent : Colors.orangeAccent,
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      '${_statusNote ?? ""} (${_secondsLeft}s)',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: onSurface.withValues(alpha: 0.7), fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (!expired && !_isAuthorizing)
          TextButton.icon(
            onPressed: _startNewPairingSession,
            icon: const Icon(Icons.refresh, size: 17),
            label: const Text('Nuevo QR'),
          ),
        TextButton(
          onPressed: _isAuthorizing ? null : () => Navigator.of(context).pop(),
          child: Text('Cancelar', style: TextStyle(color: onSurface.withValues(alpha: 0.65))),
        ),
      ],
    );
  }
}

/// Permite a un dispositivo CON sesión iniciada autorizar a otro dispositivo escaneando su QR
/// o ingresando su código temporal de 6 dígitos (previa verificación de identidad del dueño).
Future<void> showAuthorizeDeviceQrDialog(BuildContext context, String username) async {
  // 1. Verificar identidad del dueño del dispositivo antes de autorizar sesiones en otros dispositivos
  final verified = await verifyDeviceOwnerOrAccount(
    context,
    username: username,
    title: 'Autorizar nuevo dispositivo',
    subtitle: 'Verifica tu identidad para vincular otro dispositivo a @$username',
  );
  if (!verified || !context.mounted) return;

  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF1A1A1D)
        : Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _AuthorizeDeviceSheet(username: username),
  );
}

class _AuthorizeDeviceSheet extends StatefulWidget {
  final String username;
  const _AuthorizeDeviceSheet({required this.username});

  @override
  State<_AuthorizeDeviceSheet> createState() => _AuthorizeDeviceSheetState();
}

class _AuthorizeDeviceSheetState extends State<_AuthorizeDeviceSheet> {
  final TextEditingController _codeCtrl = TextEditingController();
  MobileScannerController? _scannerController;
  bool _useCameraMode = !kIsWeb && (Platform.isAndroid || Platform.isIOS);
  bool _isProcessing = false;
  bool _torchOn = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (_useCameraMode) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _initCameraWithPermission());
    }
  }

  Future<void> _initCameraWithPermission() async {
    if (!mounted) return;
    final granted = await PermissionGuardService.instance.ensureCameraPermission(context);
    if (!mounted) return;
    if (granted) {
      setState(() {
        _scannerController ??= MobileScannerController(
          detectionSpeed: DetectionSpeed.normal,
          facing: CameraFacing.back,
        );
      });
    } else {
      setState(() {
        _useCameraMode = false;
        _errorMessage = 'Sin permiso de cámara. Puedes vincular usando el código de 6 caracteres.';
      });
    }
  }

  @override
  void dispose() {
    _scannerController?.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  void _onBarcodeDetected(BarcodeCapture capture) {
    if (_isProcessing) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim() ?? '';
      if (raw.startsWith('novamusic://qrlogin')) {
        _handleQrUri(raw);
        return;
      }
    }
  }

  Future<void> _handleQrUri(String rawUri) async {
    final uri = Uri.tryParse(rawUri);
    if (uri == null) return;
    final code = (uri.queryParameters['c'] ?? '').trim().toUpperCase();
    final nonce = (uri.queryParameters['n'] ?? '').trim();
    final targetDevice = (uri.queryParameters['d'] ?? 'Otro dispositivo').trim();
    final ts = int.tryParse(uri.queryParameters['t'] ?? '') ?? 0;

    if (code.length != 6 || nonce.isEmpty) {
      setState(() => _errorMessage = 'El código QR escaneado no es válido.');
      return;
    }
    if (ts > 0 && (DateTime.now().millisecondsSinceEpoch - ts).abs() > 150000) {
      setState(() => _errorMessage = 'Ese QR ya expiró. Genera uno nuevo en el otro dispositivo.');
      return;
    }

    await _confirmAndApprove(
      code: code,
      nonce: nonce,
      targetDevice: targetDevice,
      mode: 'qr',
    );
  }

  Future<void> _handleManualCodeSubmit() async {
    final cleaned = _codeCtrl.text.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    if (cleaned.length != 6) {
      setState(() => _errorMessage = 'Ingresa los 6 caracteres del código mostrado en el otro dispositivo.');
      return;
    }
    await _confirmAndApprove(
      code: cleaned,
      nonce: 'MANUAL_CODE',
      targetDevice: 'Otro dispositivo (código manual)',
      mode: 'manual',
    );
  }

  Future<void> _confirmAndApprove({
    required String code,
    required String nonce,
    required String targetDevice,
    required String mode,
  }) async {
    if (_isProcessing) return;
    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });

    try {
      await _scannerController?.stop();
    } catch (_) {}

    if (!mounted) return;
    final primary = Theme.of(context).primaryColor;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        backgroundColor: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF1E1E1E)
            : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Icon(Icons.devices_rounded, color: primary),
            const SizedBox(width: 10),
            const Expanded(child: Text('¿Autorizar acceso?')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Cuenta: @${widget.username}', style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text('Destino: $targetDevice'),
            Text('Código: $code'),
            const SizedBox(height: 12),
            const Text(
              '⚠️ Aprueba solo si tú estás iniciando sesión en ese dispositivo en este momento.',
              style: TextStyle(color: Colors.orangeAccent, fontSize: 12.5),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: primary, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(c, true),
            icon: const Icon(Icons.check_circle_outline, size: 18),
            label: const Text('Autorizar'),
          ),
        ],
      ),
    );

    if (confirmed != true) {
      if (mounted) {
        setState(() => _isProcessing = false);
        if (_useCameraMode) {
          try {
            await _scannerController?.start();
          } catch (_) {}
        }
      }
      return;
    }

    RealtimeChannel? channel;
    try {
      final supabase = Supabase.instance.client;
      final row = await supabase
          .from('user_preferences')
          .select('password_hash')
          .eq('username', widget.username)
          .maybeSingle();

      final storedHash = (row?['password_hash'] ?? '').toString();
      final ts = DateTime.now().millisecondsSinceEpoch;
      final proof = DeviceSecurityService.computeAuthProof(
        passwordHash: storedHash,
        code: code,
        nonce: nonce,
        timestampMs: ts,
      );

      // Si es por QR (tiene nonce efímero de 256 bits) y tenemos contraseña cifrada localmente,
      // compartirla cifrada de extremo a extremo con ese nonce para que también funcione "Ver contraseña" allá.
      String encPwd = '';
      if (mode == 'qr') {
        final localPwd = await DeviceSecurityService.readPassword(widget.username);
        if (localPwd != null && localPwd.isNotEmpty) {
          encPwd = DeviceSecurityService.encryptWithSecret(localPwd, nonce);
        }
      }

      final ackCompleter = Completer<bool>();
      final subCompleter = Completer<bool>();

      channel = supabase.channel(
        'qr_login:$code',
        opts: const RealtimeChannelConfig(self: false),
      );

      channel.onBroadcast(
        event: 'login_ack',
        callback: (_) {
          if (!ackCompleter.isCompleted) ackCompleter.complete(true);
        },
      );

      channel.subscribe((status, error) {
        if (status == RealtimeSubscribeStatus.subscribed && !subCompleter.isCompleted) {
          subCompleter.complete(true);
        } else if ((status == RealtimeSubscribeStatus.channelError ||
                status == RealtimeSubscribeStatus.timedOut) &&
            !subCompleter.isCompleted) {
          subCompleter.complete(false);
        }
      });

      final subscribed = await subCompleter.future.timeout(
        const Duration(seconds: 8),
        onTimeout: () => false,
      );
      if (!subscribed) {
        throw Exception('No se pudo conectar al canal seguro.');
      }

      final fromLabel = kIsWeb
          ? 'NovaMusic PC'
          : (Platform.isAndroid ? 'Teléfono Android' : 'Otro dispositivo');

      await channel.sendBroadcastMessage(
        event: 'login_approve',
        payload: {
          'username': widget.username,
          'mode': mode,
          'nonce': nonce,
          'ts': ts,
          'proof': proof,
          'enc_pwd': encPwd,
          'from_device': fromLabel,
        },
      );

      // Esperar breve acuse (en código manual el otro dispositivo puede tardar unos segundos en confirmar)
      await ackCompleter.future.timeout(
        Duration(seconds: mode == 'qr' ? 4 : 2),
        onTimeout: () => false,
      );

      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ Autorización enviada para @$targetDevice'),
            backgroundColor: Colors.green.shade700,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _errorMessage = 'No se pudo autorizar el dispositivo: $e';
        });
      }
    } finally {
      if (channel != null) {
        try {
          await Supabase.instance.client.removeChannel(channel);
        } catch (_) {}
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).primaryColor;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: onSurface.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(Icons.qr_code_scanner_rounded, color: primary, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Vincular otro dispositivo',
                  style: TextStyle(color: onSurface, fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                icon: Icon(Icons.close, color: onSurface.withValues(alpha: 0.6)),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (!kIsWeb && (Platform.isAndroid || Platform.isIOS))
                Expanded(
                  child: ChoiceChip(
                    avatar: const Icon(Icons.camera_alt_outlined, size: 16),
                    label: const Text('Escanear QR'),
                    selected: _useCameraMode,
                    selectedColor: primary,
                    labelStyle: TextStyle(
                      color: _useCameraMode ? Colors.white : onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                    onSelected: (_) {
                      setState(() {
                        _useCameraMode = true;
                        _errorMessage = null;
                      });
                      _initCameraWithPermission();
                    },
                  ),
                ),
              if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) const SizedBox(width: 8),
              Expanded(
                child: ChoiceChip(
                  avatar: const Icon(Icons.pin_outlined, size: 16),
                  label: const Text('Ingresar código'),
                  selected: !_useCameraMode,
                  selectedColor: primary,
                  labelStyle: TextStyle(
                    color: !_useCameraMode ? Colors.white : onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                  onSelected: (_) {
                    setState(() {
                      _useCameraMode = false;
                      _errorMessage = null;
                    });
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_useCameraMode && _scannerController != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: SizedBox(
                height: 260,
                width: double.infinity,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    MobileScanner(
                      controller: _scannerController!,
                      onDetect: _onBarcodeDetected,
                      errorBuilder: (context, error) => Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.no_photography_outlined, size: 40, color: Colors.orangeAccent),
                              const SizedBox(height: 8),
                              Text(
                                'No se pudo abrir la cámara. Usa la pestaña "Ingresar código".',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: onSurface.withValues(alpha: 0.75), fontSize: 13),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Container(
                      width: 180,
                      height: 180,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: primary, width: 3),
                      ),
                    ),
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: CircleAvatar(
                        backgroundColor: Colors.black54,
                        child: IconButton(
                          icon: Icon(
                            _torchOn ? Icons.flash_on : Icons.flash_off,
                            color: _torchOn ? Colors.amberAccent : Colors.white,
                          ),
                          onPressed: () {
                            _scannerController?.toggleTorch();
                            setState(() => _torchOn = !_torchOn);
                          },
                        ),
                      ),
                    ),
                    if (_isProcessing)
                      Container(
                        color: Colors.black54,
                        child: const Center(child: CircularProgressIndicator()),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Apunta la cámara al código QR que aparece en el otro dispositivo.',
              textAlign: TextAlign.center,
              style: TextStyle(color: onSurface.withValues(alpha: 0.65), fontSize: 12),
            ),
          ] else ...[
            Text(
              'Escribe el código de 6 caracteres que aparece en el otro dispositivo:',
              textAlign: TextAlign.center,
              style: TextStyle(color: onSurface.withValues(alpha: 0.72), fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _codeCtrl,
              textCapitalization: TextCapitalization.characters,
              maxLength: 7,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: onSurface,
                fontSize: 22,
                fontWeight: FontWeight.bold,
                letterSpacing: 4,
              ),
              decoration: InputDecoration(
                counterText: '',
                hintText: 'EJ. K7M9P2',
                filled: true,
                fillColor: onSurface.withValues(alpha: 0.06),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
              onSubmitted: (_) => _handleManualCodeSubmit(),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _isProcessing ? null : _handleManualCodeSubmit,
                icon: _isProcessing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.verified_user_outlined),
                label: const Text('Autorizar dispositivo', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ],
          if (_errorMessage != null) ...[
            const SizedBox(height: 10),
            Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.redAccent, fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
    );
  }
}
