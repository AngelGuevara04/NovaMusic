import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';
import '../providers/audio_provider.dart';
import '../providers/theme_provider.dart';
import '../services/device_security_service.dart';
import '../widgets/password_dialogs.dart';
import '../widgets/qr_login_dialogs.dart';
import 'home_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({Key? key}) : super(key: key);

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _userController = TextEditingController();
  final TextEditingController _passController = TextEditingController();
  final TextEditingController _confirmPassController = TextEditingController();
  final TextEditingController _recoveryPinController = TextEditingController();

  bool _isRegisterMode = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _isLoading = false;

  Future<void> _submit() async {
    final username = _userController.text.trim();
    final password = _passController.text.trim();
    final confirmPass = _confirmPassController.text.trim();
    final recoveryPin = _recoveryPinController.text.trim();

    if (username.isEmpty) {
      _showSnack('Por favor ingresa un nombre de usuario', isError: true);
      return;
    }

    if (username.length < 3) {
      _showSnack('El usuario debe tener al menos 3 caracteres', isError: true);
      return;
    }

    if (username.contains(' ')) {
      _showSnack('El nombre de usuario no debe contener espacios', isError: true);
      return;
    }

    if (password.isEmpty) {
      _showSnack('Por favor ingresa tu contraseña', isError: true);
      return;
    }

    if (_isRegisterMode) {
      final passError = PasswordValidator.getErrorMessage(password);
      if (passError != null) {
        _showSnack(passError, isError: true);
        return;
      }

      if (password != confirmPass) {
        _showSnack('Las contraseñas no coinciden', isError: true);
        return;
      }

      if (recoveryPin.isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(recoveryPin)) {
        _showSnack('El PIN de recuperación debe ser de 4 dígitos numéricos', isError: true);
        return;
      }
    }

    setState(() => _isLoading = true);

    try {
      final supabase = Supabase.instance.client;
      final existing = await supabase
          .from('user_preferences')
          .select()
          .eq('username', username)
          .maybeSingle();

      if (_isRegisterMode) {
        // Modo Registro
        if (existing != null) {
          _showSnack('Este usuario ya existe. Cambia al modo Iniciar Sesión.', isError: true);
          setState(() => _isLoading = false);
          return;
        }

        final hashed = PasswordValidator.hash(password);
        final insertMap = <String, dynamic>{
          'username': username,
          'password_hash': hashed,
          'hidden_songs': [],
          'favorite_songs': [],
          'library_songs': [],
          'playlists': [],
          'auto_delete': false,
          'last_active': DateTime.now().toIso8601String(),
        };
        if (recoveryPin.isNotEmpty) {
          insertMap['recovery_pin_hash'] = PasswordValidator.hash(recoveryPin);
        }

        await supabase.from('user_preferences').insert(insertMap);

        _showSnack('¡Cuenta creada con éxito! Bienvenido, @$username');
      } else {
        // Modo Iniciar Sesión
        if (existing == null) {
          _showSnack('El usuario no existe. Activa "Registrarse" para crearlo.', isError: true);
          setState(() => _isLoading = false);
          return;
        }

        final storedHash = existing['password_hash'] as String?;
        final enteredHash = PasswordValidator.hash(password);

        if (storedHash != null && storedHash.isNotEmpty) {
          if (storedHash != enteredHash) {
            _showSnack('Contraseña incorrecta. Si la olvidaste, toca "¿Olvidaste tu contraseña?".', isError: true);
            setState(() => _isLoading = false);
            return;
          }
        } else {
          // Usuario anterior sin contraseña: validar que cumpla el formato antes de asignarla
          final passError = PasswordValidator.getErrorMessage(password);
          if (passError != null) {
            _showSnack('Para proteger tu cuenta existente: $passError', isError: true);
            setState(() => _isLoading = false);
            return;
          }
          await supabase.from('user_preferences').update({
            'password_hash': enteredHash,
          }).eq('username', username);
        }
      }

      // Guardar sesión local y contraseña cifrada en bóveda del dispositivo
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('current_username', username);
      await DeviceSecurityService.savePassword(username, password);
      if (kIsWeb) {
        try {
          await http.get(Uri.parse('/api/session?username=${Uri.encodeComponent(username)}')).timeout(const Duration(seconds: 2));
        } catch (_) {}
      }

      if (mounted) {
        final audioProvider = Provider.of<AudioProvider>(context, listen: false);
        await audioProvider.loadPreferencesFromSupabase(username);

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const HomeScreen()),
        );
      }
    } catch (e) {
      if (mounted) {
        _showSnack('Error de conexión o autenticación: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.redAccent.shade700 : const Color(0xFF7C4DFF),
      ),
    );
  }

  Future<void> _loginAsGuest() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('current_username', '');
    if (mounted) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) => const HomeScreen()),
      );
    }
  }

  @override
  void dispose() {
    _userController.dispose();
    _passController.dispose();
    _confirmPassController.dispose();
    _recoveryPinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).primaryColor;
    final accent = ThemeProvider.accentColor(context);
    final isChristmas = ThemeProvider.isChristmasActive(context);
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 32.0, vertical: 24.0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: primary.withValues(alpha: 0.32),
                        blurRadius: 30,
                        spreadRadius: 4,
                      )
                    ],
                  ),
                  child: Icon(
                    isChristmas ? Icons.ac_unit_rounded : Icons.library_music_rounded,
                    size: 70,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  isChristmas ? 'NovaMusic 🎄' : 'NovaMusic',
                  style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold, letterSpacing: 0.8),
                ),
                const SizedBox(height: 6),
                Text(
                  _isRegisterMode
                      ? 'Crea tu cuenta con contraseña para sincronizar tus canciones en todos tus dispositivos'
                      : 'Inicia sesión para sincronizar tu música, listas y cambiar la salida de audio entre dispositivos',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.4),
                ),
                const SizedBox(height: 24),

                // Selector Modo: Iniciar Sesión / Registrarse
                Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E1E),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  padding: const EdgeInsets.all(4),
                  child: Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => _isRegisterMode = false),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: !_isRegisterMode ? primary : Colors.transparent,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              'Iniciar Sesión',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: !_isRegisterMode ? Colors.white : Colors.white60,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => _isRegisterMode = true),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: _isRegisterMode ? primary : Colors.transparent,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              'Registrarse',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: _isRegisterMode ? Colors.white : Colors.white60,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Campo Usuario (Genérico)
                TextField(
                  controller: _userController,
                  decoration: InputDecoration(
                    labelText: 'Usuario',
                    hintText: 'Ingresa tu nombre de usuario',
                    prefixIcon: const Icon(Icons.person_outline, color: Color(0xFFB388FF)),
                    filled: true,
                    fillColor: const Color(0xFF1E1E1E),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 14),

                // Campo Contraseña
                TextField(
                  controller: _passController,
                  obscureText: _obscurePassword,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Contraseña',
                    hintText: 'Mín. 6 caracteres, letras y números',
                    prefixIcon: const Icon(Icons.lock_outline, color: Color(0xFFB388FF)),
                    suffixIcon: IconButton(
                      icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility, color: Colors.white54),
                      onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                    ),
                    filled: true,
                    fillColor: const Color(0xFF1E1E1E),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                  ),
                ),

                // En modo Iniciar Sesión: botón de "¿Olvidaste tu contraseña?" y nota de formato
                if (!_isRegisterMode)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Flexible(
                          child: Text(
                            'Formato: mín. 6 caracteres (letras y números)',
                            style: TextStyle(color: Colors.white38, fontSize: 11),
                          ),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: _isLoading
                              ? null
                              : () => showForgotPasswordDialog(
                                    context,
                                    initialUsername: _userController.text.trim(),
                                  ),
                          child: const Text(
                            '¿Olvidaste tu contraseña?',
                            style: TextStyle(
                              color: Color(0xFFB388FF),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                // En modo Registro: confirmar contraseña primero para que ambos recuadros queden juntos, y abajo los requisitos + PIN
                if (_isRegisterMode) ...[
                  const SizedBox(height: 14),
                  TextField(
                    controller: _confirmPassController,
                    obscureText: _obscureConfirm,
                    decoration: InputDecoration(
                      labelText: 'Confirmar Contraseña',
                      hintText: 'Repite tu contraseña',
                      prefixIcon: const Icon(Icons.lock_reset, color: Color(0xFFB388FF)),
                      suffixIcon: IconButton(
                        icon: Icon(_obscureConfirm ? Icons.visibility_off : Icons.visibility, color: Colors.white54),
                        onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                      ),
                      filled: true,
                      fillColor: const Color(0xFF1E1E1E),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 10),
                  PasswordRequirementsChecklist(password: _passController.text),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _recoveryPinController,
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    decoration: InputDecoration(
                      counterText: '',
                      labelText: 'PIN de Recuperación de 4 dígitos (Opcional)',
                      hintText: 'Para recuperar tu cuenta si olvidas la clave',
                      prefixIcon: const Icon(Icons.pin_outlined, color: Colors.cyanAccent),
                      filled: true,
                      fillColor: const Color(0xFF1E1E1E),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                ],

                const SizedBox(height: 24),

                // Botón Acción Principal
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      shape: RoundedRectangleUniform(14),
                    ),
                    child: _isLoading
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                          )
                        : Text(
                            _isRegisterMode ? 'Crear Cuenta y Entrar' : 'Entrar',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                          ),
                  ),
                ),
                const SizedBox(height: 12),

                if (!_isRegisterMode) ...[
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: _isLoading ? null : () => showQrLoginReceiverDialog(context),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: accent,
                        side: BorderSide(color: primary.withValues(alpha: 0.65)),
                        shape: RoundedRectangleUniform(14),
                      ),
                      icon: const Icon(Icons.qr_code_2_rounded, size: 20),
                      label: const Text(
                        'Iniciar sesión con QR / Código',
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                // Botón Invitado
                TextButton(
                  onPressed: _isLoading ? null : _loginAsGuest,
                  child: const Text('Entrar como Invitado (Sin Nube)', style: TextStyle(color: Colors.white60)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class RoundedRectangleUniform extends RoundedRectangleBorder {
  RoundedRectangleUniform(double radius) : super(borderRadius: BorderRadius.circular(radius));
}
