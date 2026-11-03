import 'package:flutter/material.dart';
import '../services/auth_service.dart';
// Mismos imports que comandas_screen.dart (de aquí sale context.s y AppColors).
// ignore_for_file: unused_import
import '../services/settings_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/tv_widgets.dart';

/// Envuelve tu pantalla principal (la que ya tiene el menú).
/// Sin sesión de Chef muestra el login; con sesión muestra [home].
/// Cerrar sesión o un 401 vuelven al login sin tocar tu menú.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.home});
  final WidgetBuilder home;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    final s = await AuthService.load();
    AuthService.session.value = (s != null && s.isChef) ? s : null;
    if (mounted) setState(() => _checking = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: Colors.white)),
      );
    }
    return ValueListenableBuilder<AuthSession?>(
      valueListenable: AuthService.session,
      builder: (ctx, s, _) =>
          s == null ? const LoginScreen() : widget.home(ctx),
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _passFocus = FocusNode();

  bool _loading = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _passFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading) return;
    final email = _emailCtrl.text.trim();
    final pass = _passCtrl.text;

    if (email.isEmpty || pass.isEmpty) {
      setState(() => _error = 'Ingresa tu correo y contraseña.');
      return;
    }
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _error = 'Ingresa un correo válido.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      // Al guardar la sesión, AuthGate cambia solo a tu pantalla principal.
      await AuthService.login(email, pass);
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Ocurrió un error inesperado.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  InputDecoration _decoration(String label, IconData icon, {Widget? suffix}) {
    final radius = BorderRadius.circular(context.s(12));
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: AppColors.textMuted),
      floatingLabelStyle: const TextStyle(color: Colors.white),
      prefixIcon: Icon(icon, color: AppColors.textMuted),
      suffixIcon: suffix,
      filled: true,
      fillColor: AppColors.surfaceHigh,
      contentPadding: EdgeInsets.symmetric(
          horizontal: context.s(16), vertical: context.s(18)),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: AppColors.border, width: 1.2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: Colors.white, width: 2.5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(context.s(24)),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: context.s(520)),
              child: Container(
                padding: EdgeInsets.all(context.s(32)),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(context.s(16)),
                  border: Border.all(color: AppColors.border, width: 1.2),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(Icons.soup_kitchen_outlined,
                        size: context.s(48), color: AppColors.redLight),
                    SizedBox(height: context.s(12)),
                    Text('HELLA · Cocina',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: context.s(28),
                            fontWeight: FontWeight.w800,
                            color: Colors.white)),
                    SizedBox(height: context.s(6)),
                    Text('Inicia sesión con tu cuenta de Chef',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: context.s(15),
                            color: AppColors.textMuted)),
                    SizedBox(height: context.s(24)),
                    if (_error != null) ...[
                      Container(
                        padding: EdgeInsets.all(context.s(12)),
                        decoration: BoxDecoration(
                          color: AppColors.redSoft,
                          borderRadius: BorderRadius.circular(context.s(10)),
                          border: Border.all(
                              color: AppColors.red.withValues(alpha: 0.6)),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.error_outline,
                                size: context.s(20), color: AppColors.redLight),
                            SizedBox(width: context.s(10)),
                            Expanded(
                              child: Text(_error!,
                                  style: TextStyle(
                                      fontSize: context.s(14),
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white)),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: context.s(16)),
                    ],
                    TextField(
                      controller: _emailCtrl,
                      enabled: !_loading,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autocorrect: false,
                      cursorColor: Colors.white,
                      style: TextStyle(
                          color: Colors.white, fontSize: context.s(16)),
                      decoration: _decoration(
                          'Correo electrónico', Icons.email_outlined),
                      onSubmitted: (_) => _passFocus.requestFocus(),
                    ),
                    SizedBox(height: context.s(16)),
                    TextField(
                      controller: _passCtrl,
                      focusNode: _passFocus,
                      enabled: !_loading,
                      obscureText: _obscure,
                      textInputAction: TextInputAction.done,
                      cursorColor: Colors.white,
                      style: TextStyle(
                          color: Colors.white, fontSize: context.s(16)),
                      decoration: _decoration(
                        'Contraseña',
                        Icons.lock_outline,
                        suffix: IconButton(
                          icon: Icon(
                              _obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              color: AppColors.textMuted),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      onSubmitted: (_) => _submit(),
                    ),
                    SizedBox(height: context.s(24)),
                    TvButton(
                      label: _loading ? 'Entrando…' : 'Entrar',
                      icon: Icons.login,
                      style: TvButtonStyle.primary,
                      expand: true,
                      height: context.s(54),
                      fontSize: context.s(16),
                      onPressed: _loading ? null : _submit,
                    ),
                    if (_loading) ...[
                      SizedBox(height: context.s(16)),
                      Text(
                        'Si el servidor estaba dormido, puede tardar hasta un minuto.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: context.s(13),
                            color: AppColors.textMuted),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
