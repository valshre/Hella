import 'package:flutter/material.dart';
import '../services/error_utils.dart';
import '../services/hella_api.dart';
import '../services/settings_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/tv_keyboard_field.dart';
import '../widgets/tv_widgets.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();

  String _rol = '';
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await HellaApi.perfil();
      if (!mounted) return;
      setState(() {
        _nameCtrl.text = '${d['nombre'] ?? ''}';
        _emailCtrl.text = '${d['email'] ?? ''}';
        _rol = '${d['rol'] ?? ''}';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyError(e);
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final nombre = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim();

    if (nombre.length < 2) {
      setState(() => _error = 'Ingresa tu nombre.');
      return;
    }
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _error = 'Ingresa un correo válido.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await HellaApi.actualizarPerfil(nombre: nombre, email: email);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          backgroundColor: AppColors.surfaceHigh,
          behavior: SnackBarBehavior.floating,
          content: Text('Perfil actualizado',
              style: TextStyle(color: Colors.white, fontSize: context.s(15))),
        ));
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _label(String t) => Padding(
        padding: EdgeInsets.only(bottom: context.s(8)),
        child: Text(t,
            style: TextStyle(
                fontSize: context.s(13),
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: AppColors.textMuted)),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.all(context.s(28)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ScreenHeader(
            title: 'Perfil',
            subtitle: 'Consulta y edita los datos de tu cuenta.',
          ),
          SizedBox(height: context.s(20)),
          Expanded(child: _content(context)),
        ],
      ),
    );
  }

  Widget _content(BuildContext context) {
    if (_loading) {
      return const Center(
          child: CircularProgressIndicator(color: AppColors.redLight));
    }
    if (_error != null && _nameCtrl.text.isEmpty && _emailCtrl.text.isEmpty) {
      return ErrorState(message: _error!, onRetry: _load);
    }
    return SingleChildScrollView(
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: context.s(560)),
          child: Container(
            padding: EdgeInsets.all(context.s(28)),
            decoration: panelDecoration(context),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null) ...[
                  Container(
                    padding: EdgeInsets.all(context.s(12)),
                    decoration: BoxDecoration(
                      color: AppColors.redSoft,
                      borderRadius: BorderRadius.circular(context.s(10)),
                      border: Border.all(
                          color: AppColors.red.withValues(alpha: 0.6)),
                    ),
                    child: Text(_error!,
                        style: TextStyle(
                            fontSize: context.s(14),
                            fontWeight: FontWeight.w600,
                            color: Colors.white)),
                  ),
                  SizedBox(height: context.s(16)),
                ],
                _label('ROL'),
                Text(_rol.isEmpty ? '-' : _rol,
                    style: TextStyle(
                        fontSize: context.s(18),
                        fontWeight: FontWeight.w700,
                        color: Colors.white)),
                SizedBox(height: context.s(20)),
                _label('NOMBRE'),
                TvKeyboardField(
                  controller: _nameCtrl,
                  hint: 'Nombre',
                  icon: Icons.person_outline,
                  actionLabel: 'Listo',
                ),
                SizedBox(height: context.s(16)),
                _label('CORREO ELECTRÓNICO'),
                TvKeyboardField(
                  controller: _emailCtrl,
                  hint: 'Correo electrónico',
                  icon: Icons.email_outlined,
                  actionLabel: 'Listo',
                ),
                SizedBox(height: context.s(24)),
                TvButton(
                  label: _saving ? 'Guardando…' : 'Guardar cambios',
                  icon: Icons.save_outlined,
                  style: TvButtonStyle.primary,
                  expand: true,
                  height: context.s(54),
                  fontSize: context.s(16),
                  onPressed: _saving ? null : _save,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
