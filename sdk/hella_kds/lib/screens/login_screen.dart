import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/auth_service.dart';
import '../services/settings_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/tv_keyboard.dart';
import '../widgets/tv_widgets.dart';

// ─────────────────────────────────────────────────────────────
// AUTH GATE
// ─────────────────────────────────────────────────────────────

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
    AuthSession? s;

    try {
      s = await AuthService.load();
    } catch (_) {
      s = null; // nunca dejar la app atascada en el spinner
    }

    AuthService.session.value = (s != null && s.isChef) ? s : null;

    if (mounted) {
      setState(() {
        _checking = false;
      });
    }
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
      builder: (ctx, s, _) {
        return s == null ? const LoginScreen() : widget.home(ctx);
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────
// LOGIN SCREEN
// ─────────────────────────────────────────────────────────────

// Campo que edita el teclado en pantalla.
enum _KbTarget { email, pass }

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  late final FocusNode _emailFocus;
  late final FocusNode _passFocus;
  late final FocusNode _visibilityFocus;

  bool _loading = false;
  bool _obscure = true;
  String? _error;

  // Teclado propio en pantalla (null = cerrado). Sustituye al del sistema.
  _KbTarget? _kb;

  @override
  void initState() {
    super.initState();

    _emailFocus = FocusNode(
      debugLabel: 'Correo',
      onKeyEvent: _handleTextFieldKey,
    );

    _passFocus = FocusNode(
      debugLabel: 'Contrasena',
      onKeyEvent: _handleTextFieldKey,
    );

    _visibilityFocus = FocusNode(debugLabel: 'Mostrar contraseña');
  }

  // ─────────────────────────────────────────────────────────
  // MANEJO DEL CONTROL REMOTO
  // ─────────────────────────────────────────────────────────

  KeyEventResult _handleTextFieldKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent) {
      final key = event.logicalKey;

      // ↑/↓ mueven el foco entre campos y botón sin quedar atrapados.
      if (key == LogicalKeyboardKey.arrowDown) {
        return node.focusInDirection(TraversalDirection.down)
            ? KeyEventResult.handled
            : KeyEventResult.ignored;
      }

      if (key == LogicalKeyboardKey.arrowUp) {
        return node.focusInDirection(TraversalDirection.up)
            ? KeyEventResult.handled
            : KeyEventResult.ignored;
      }

      // → al final del texto de la contraseña salta al ojo de mostrar/ocultar.
      if (key == LogicalKeyboardKey.arrowRight &&
          identical(node, _passFocus) &&
          _passCtrl.selection.isCollapsed &&
          (_passCtrl.selection.baseOffset < 0 ||
              _passCtrl.selection.baseOffset >= _passCtrl.text.length)) {
        _visibilityFocus.requestFocus();
        return KeyEventResult.handled;
      }

      final isSelect =
          key == LogicalKeyboardKey.select ||
          key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter;

      if (isSelect) {
        _openKeyboard(node);
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  // Abre el teclado grande en pantalla para el campo indicado.
  void _openKeyboard(FocusNode node) {
    if (_loading) return;

    node.requestFocus();

    setState(() {
      _kb = identical(node, _passFocus) ? _KbTarget.pass : _KbTarget.email;
    });

    _reveal(node);
  }

  // Desplaza el formulario para que el campo editado no quede tapado
  // por el teclado en pantallas bajas.
  void _reveal(FocusNode node) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = node.context;

      if (!mounted || ctx == null || !ctx.mounted) return;

      Scrollable.ensureVisible(
        ctx,
        alignment: 0.3,
        duration: const Duration(milliseconds: 150),
      );
    });
  }

  // Cierra el teclado y devuelve el foco al campo que se estaba editando.
  void _closeKeyboard({bool refocus = true}) {
    final target = _kb;
    if (target == null) return;

    setState(() {
      _kb = null;
    });

    if (refocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        (target == _KbTarget.pass ? _passFocus : _emailFocus).requestFocus();
      });
    }
  }

  TextEditingController get _kbCtrl =>
      _kb == _KbTarget.pass ? _passCtrl : _emailCtrl;

  void _kbChar(String c) {
    final t = _kbCtrl;
    final v = t.text + c;

    t.value = TextEditingValue(
      text: v,
      selection: TextSelection.collapsed(offset: v.length),
    );
  }

  void _kbBackspace() {
    final t = _kbCtrl;
    final runes = t.text.runes.toList();

    if (runes.isEmpty) return;

    runes.removeLast();
    final v = String.fromCharCodes(runes);

    t.value = TextEditingValue(
      text: v,
      selection: TextSelection.collapsed(offset: v.length),
    );
  }

  // «Siguiente» pasa de correo a contraseña; «Entrar» cierra y envía.
  void _kbAction() {
    if (_kb == _KbTarget.email) {
      setState(() {
        _kb = _KbTarget.pass;
      });
      _reveal(_passFocus);
      return;
    }

    _closeKeyboard(refocus: false);
    _submit();
  }

  void _focusPassword() {
    _openKeyboard(_passFocus);
  }

  // ─────────────────────────────────────────────────────────
  // LIBERAR RECURSOS
  // ─────────────────────────────────────────────────────────

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();

    _emailFocus.dispose();
    _passFocus.dispose();
    _visibilityFocus.dispose();

    super.dispose();
  }

  // ─────────────────────────────────────────────────────────
  // INICIAR SESIÓN
  // ─────────────────────────────────────────────────────────

  Future<void> _submit() async {
    if (_loading) return;

    final email = _emailCtrl.text.trim();
    final pass = _passCtrl.text;

    if (email.isEmpty || pass.isEmpty) {
      setState(() {
        _error = 'Ingresa tu correo y contraseña.';
      });

      if (email.isEmpty) {
        _emailFocus.requestFocus();
      } else {
        _passFocus.requestFocus();
      }

      return;
    }

    if (!email.contains('@') || !email.contains('.')) {
      setState(() {
        _error = 'Ingresa un correo válido.';
      });

      _emailFocus.requestFocus();
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await AuthService.login(email, pass);
    } on AuthException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
        });

        _passFocus.requestFocus();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Ocurrió un error inesperado.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });

        // Los campos estaban deshabilitados mientras cargaba y perdieron el
        // foco: lo devolvemos para que el control remoto siga funcionando.
        if (AuthService.session.value == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !_loading) _passFocus.requestFocus();
          });
        }
      }
    }
  }

  // ─────────────────────────────────────────────────────────
  // DECORACIÓN DE LOS CAMPOS
  // ─────────────────────────────────────────────────────────

  InputDecoration _decoration(String label, IconData icon, {Widget? suffix}) {
    final radius = BorderRadius.circular(context.s(12));

    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: AppColors.textMuted),
      floatingLabelStyle: const TextStyle(color: Colors.white),
      prefixIcon: Icon(icon, color: AppColors.textMuted),
      suffixIcon: suffix,
      filled: true,
      fillColor: AppColors.surfaceHigh,
      contentPadding: EdgeInsets.symmetric(
        horizontal: context.s(16),
        vertical: context.s(18),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: AppColors.border, width: 1.2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: Colors.white, width: 3),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────
  // INTERFAZ
  // ─────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Atrás cierra primero el teclado; sin teclado, se comporta como antes.
      canPop: _kb == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeKeyboard();
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: FocusTraversalGroup(
                  policy: OrderedTraversalPolicy(),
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
                            border: Border.all(
                              color: AppColors.border,
                              width: 1.2,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Icon(
                                Icons.soup_kitchen_outlined,
                                size: context.s(48),
                                color: AppColors.redLight,
                              ),

                              SizedBox(height: context.s(12)),

                              Text(
                                'HELLA · Cocina',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: context.s(28),
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),

                              SizedBox(height: context.s(6)),

                              Text(
                                'Inicia sesión con tu cuenta de Chef',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: context.s(15),
                                  color: AppColors.textMuted,
                                ),
                              ),

                              SizedBox(height: context.s(24)),

                              // ── MENSAJE DE ERROR ──
                              if (_error != null) ...[
                                Container(
                                  padding: EdgeInsets.all(context.s(12)),
                                  decoration: BoxDecoration(
                                    color: AppColors.redSoft,
                                    borderRadius: BorderRadius.circular(
                                      context.s(10),
                                    ),
                                    border: Border.all(
                                      color: AppColors.red.withValues(
                                        alpha: 0.6,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.error_outline,
                                        size: context.s(20),
                                        color: AppColors.redLight,
                                      ),
                                      SizedBox(width: context.s(10)),
                                      Expanded(
                                        child: Text(
                                          _error!,
                                          style: TextStyle(
                                            fontSize: context.s(14),
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(height: context.s(16)),
                              ],

                              // ───────────────────────────────
                              // CAMPO DE CORREO
                              // ───────────────────────────────
                              FocusTraversalOrder(
                                order: const NumericFocusOrder(1),
                                child: TextField(
                                  controller: _emailCtrl,
                                  focusNode: _emailFocus,
                                  autofocus: true,
                                  enabled: !_loading,
                                  // none: no se abre el teclado del sistema.
                                  keyboardType: TextInputType.none,
                                  textInputAction: TextInputAction.next,
                                  textCapitalization: TextCapitalization.none,
                                  autocorrect: false,
                                  enableSuggestions: false,
                                  cursorColor: Colors.white,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: context.s(16),
                                  ),
                                  scrollPadding: EdgeInsets.only(
                                    bottom: context.s(160),
                                  ),
                                  decoration: _decoration(
                                    'Correo electrónico',
                                    Icons.email_outlined,
                                  ),
                                  onTap: () {
                                    _openKeyboard(_emailFocus);
                                  },
                                  onSubmitted: (_) {
                                    _focusPassword();
                                  },
                                ),
                              ),

                              SizedBox(height: context.s(16)),

                              // ───────────────────────────────
                              // CAMPO DE CONTRASEÑA
                              // ───────────────────────────────
                              FocusTraversalOrder(
                                order: const NumericFocusOrder(2),
                                child: TextField(
                                  controller: _passCtrl,
                                  focusNode: _passFocus,
                                  enabled: !_loading,
                                  keyboardType: TextInputType.none,
                                  textInputAction: TextInputAction.done,
                                  textCapitalization: TextCapitalization.none,
                                  autocorrect: false,
                                  enableSuggestions: false,
                                  obscureText: _obscure,
                                  cursorColor: Colors.white,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: context.s(16),
                                  ),
                                  scrollPadding: EdgeInsets.only(
                                    bottom: context.s(160),
                                  ),
                                  decoration: _decoration(
                                    'Contraseña',
                                    Icons.lock_outline,
                                    suffix: IconButton(
                                      focusNode: _visibilityFocus,
                                      icon: Icon(
                                        _obscure
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined,
                                        color: AppColors.textMuted,
                                      ),
                                      onPressed: () {
                                        setState(() {
                                          _obscure = !_obscure;
                                        });
                                      },
                                    ),
                                  ),
                                  onTap: () {
                                    _openKeyboard(_passFocus);
                                  },
                                  onSubmitted: (_) => _submit(),
                                ),
                              ),

                              SizedBox(height: context.s(24)),

                              // ───────────────────────────────
                              // BOTÓN ENTRAR
                              // ───────────────────────────────
                              FocusTraversalOrder(
                                order: const NumericFocusOrder(3),
                                child: TvButton(
                                  label: _loading ? 'Entrando…' : 'Entrar',
                                  icon: Icons.login,
                                  style: TvButtonStyle.primary,
                                  expand: true,
                                  height: context.s(54),
                                  fontSize: context.s(16),
                                  onPressed: _loading ? null : _submit,
                                ),
                              ),

                              // ───────────────────────────────
                              // MENSAJE DE CARGA
                              // ───────────────────────────────
                              if (_loading) ...[
                                SizedBox(height: context.s(16)),
                                Text(
                                  'Si el servidor estaba dormido, puede tardar hasta un minuto.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: context.s(13),
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_kb != null)
                TvKeyboard(
                  controller: _kbCtrl,
                  label: _kb == _KbTarget.pass
                      ? 'Contraseña'
                      : 'Correo electrónico',
                  obscure: _kb == _KbTarget.pass && _obscure,
                  actionLabel: _kb == _KbTarget.pass ? 'Entrar' : 'Siguiente',
                  onChar: _kbChar,
                  onBackspace: _kbBackspace,
                  onAction: _kbAction,
                  onClose: _closeKeyboard,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
