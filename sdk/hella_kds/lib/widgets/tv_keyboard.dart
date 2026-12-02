import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'tv_widgets.dart';

/// Teclado en pantalla grande, pensado para el control remoto (D-pad).
/// Reemplaza al teclado del sistema, cuyas teclas salen diminutas en la TV.
///
/// - Las flechas mueven el foco entre teclas y OK escribe la tecla.
/// - El foco queda atrapado dentro del teclado hasta cerrarlo (tecla de
///   cerrar, Atrás, o la acción final).
class TvKeyboard extends StatefulWidget {
  const TvKeyboard({
    super.key,
    required this.controller,
    required this.label,
    required this.obscure,
    required this.actionLabel,
    required this.onChar,
    required this.onBackspace,
    required this.onAction,
    required this.onClose,
  });

  /// Campo que se está editando (solo se usa para mostrar la vista previa).
  final TextEditingController controller;
  final String label;
  final bool obscure;

  /// Texto de la tecla de acción (p. ej. «Siguiente», «Entrar»).
  final String actionLabel;

  final ValueChanged<String> onChar;
  final VoidCallback onBackspace;
  final VoidCallback onAction;
  final VoidCallback onClose;

  @override
  State<TvKeyboard> createState() => _TvKeyboardState();
}

class _TvKeyboardState extends State<TvKeyboard> {
  static const _digits = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'];
  static const _r2 = ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'];
  static const _r3 = ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', 'ñ'];
  static const _r4 = ['z', 'x', 'c', 'v', 'b', 'n', 'm'];

  static const _s2 = ['!', '@', '#', r'$', '%', '^', '&', '*', '(', ')'];
  static const _s3 = ['-', '_', '=', '+', '[', ']', '{', '}', r'\', '|'];
  static const _s4 = ['~', '`', ';', ':', "'", '"', '<', '>', '?'];

  final FocusNode _first = FocusNode(debugLabel: 'Teclado: primera tecla');

  bool _shift = false;
  bool _symbols = false;

  @override
  void initState() {
    super.initState();
    // El foco entra al teclado en cuanto aparece.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _first.requestFocus();
    });
  }

  @override
  void dispose() {
    _first.dispose();
    super.dispose();
  }

  void _type(String c) {
    widget.onChar(_shift ? c.toUpperCase() : c);
    if (_shift) setState(() => _shift = false);
  }

  @override
  Widget build(BuildContext context) {
    return FocusScope(
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(
            context.s(24), context.s(14), context.s(24), context.s(18)),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.red, width: 2)),
          boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 14)],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _preview(context),
            SizedBox(height: context.s(12)),
            _row(context, [
              for (var i = 0; i < _digits.length; i++)
                _key(context,
                    label: _digits[i],
                    node: i == 0 ? _first : null,
                    onTap: () => _type(_digits[i])),
            ]),
            _row(context, [
              for (final c in (_symbols ? _s2 : _r2)) _charKey(context, c),
            ]),
            _row(context, [
              for (final c in (_symbols ? _s3 : _r3)) _charKey(context, c),
            ]),
            _row(context, [
              if (!_symbols)
                _key(context,
                    icon: Icons.arrow_upward,
                    flex: 3,
                    active: _shift,
                    onTap: () => setState(() => _shift = !_shift)),
              for (final c in (_symbols ? _s4 : _r4)) _charKey(context, c),
              _key(context,
                  icon: Icons.backspace_outlined,
                  flex: _symbols ? 4 : 3,
                  onTap: widget.onBackspace),
            ]),
            _row(
                context,
                [
                  _key(context,
                      label: _symbols ? 'ABC' : '?123',
                      flex: 3,
                      onTap: () => setState(() {
                            _symbols = !_symbols;
                            _shift = false;
                          })),
                  _key(context, label: '@', onTap: () => widget.onChar('@')),
                  _key(context, label: '.', onTap: () => widget.onChar('.')),
                  _key(context, label: '_', onTap: () => widget.onChar('_')),
                  _key(context, label: '-', onTap: () => widget.onChar('-')),
                  _key(context,
                      icon: Icons.space_bar,
                      flex: 6,
                      onTap: () => widget.onChar(' ')),
                  _key(context, label: '.com', flex: 3, onTap: () {
                    widget.onChar('.com');
                  }),
                  _key(context,
                      icon: Icons.keyboard_hide_outlined,
                      onTap: widget.onClose),
                  _key(context,
                      label: widget.actionLabel,
                      flex: 4,
                      primary: true,
                      onTap: widget.onAction),
                ],
                last: true),
          ],
        ),
      ),
    );
  }

  // Vista previa de lo escrito (el campo real queda detrás del teclado).
  Widget _preview(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (_, __) {
        final t = widget.controller.text;
        final shown = widget.obscure ? '•' * t.runes.length : t;
        return Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(
              horizontal: context.s(16), vertical: context.s(10)),
          decoration: BoxDecoration(
            color: AppColors.surfaceHigh,
            borderRadius: BorderRadius.circular(context.s(10)),
            border: Border.all(color: Colors.white, width: 2),
          ),
          child: Row(
            children: [
              Text(widget.label,
                  style: TextStyle(
                      fontSize: context.s(15), color: AppColors.textMuted)),
              SizedBox(width: context.s(14)),
              Expanded(
                child: Text(shown,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: context.s(22),
                        fontWeight: FontWeight.w600,
                        color: Colors.white)),
              ),
              Container(width: 2, height: context.s(26), color: Colors.white),
            ],
          ),
        );
      },
    );
  }

  Widget _row(BuildContext context, List<Widget> keys, {bool last = false}) {
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : context.s(8)),
      child: Row(children: keys),
    );
  }

  Widget _charKey(BuildContext context, String c) =>
      _key(context, label: _shift ? c.toUpperCase() : c, onTap: () => _type(c));

  Widget _key(
    BuildContext context, {
    String? label,
    IconData? icon,
    int flex = 2,
    bool primary = false,
    bool active = false,
    FocusNode? node,
    required VoidCallback onTap,
  }) {
    Color bg = AppColors.surfaceHigh;
    Color fg = Colors.white;
    Color border = AppColors.border;
    if (primary) {
      bg = AppColors.red;
      border = AppColors.red;
    } else if (active) {
      bg = Colors.white;
      fg = AppColors.red;
      border = Colors.white;
    }
    final isLong = (label ?? '').length > 1;

    return Expanded(
      flex: flex,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: context.s(4)),
        child: TvFocusable(
          focusNode: node,
          radius: context.s(10),
          onTap: onTap,
          builder: (_, __) => Container(
            height: context.s(60),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(context.s(10)),
              border: Border.all(color: border, width: 1.2),
            ),
            child: icon != null
                ? Icon(icon, size: context.s(28), color: fg)
                : Text(label ?? '',
                    maxLines: 1,
                    style: TextStyle(
                        fontSize: context.s(isLong ? 18 : 26),
                        fontWeight: FontWeight.w700,
                        color: fg)),
          ),
        ),
      ),
    );
  }
}
