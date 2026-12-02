import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'tv_widgets.dart';

/// Teclado en pantalla para Android TV (estilo YouTube).
///
/// - Se ancla abajo y ocupa como máximo el 50 % del alto de la pantalla
///   (antes ocupaba TODO el alto porque el modal le daba altura infinita).
/// - Alto de teclas calculado a partir del ancho Y del alto reales.
/// - D-pad: el foco se queda dentro del teclado mientras está abierto.
/// - Letras, números y símbolos, con Shift.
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

  final TextEditingController controller;
  final String label;
  final bool obscure;
  final String actionLabel;

  final ValueChanged<String> onChar;
  final VoidCallback onBackspace;
  final VoidCallback onAction;
  final VoidCallback onClose;

  // Altura total = vista previa (0.8 tecla) + 5 filas + márgenes ≈ 6.9 teclas.
  static const double _unit = 6.9;

  /// Alto que ocupa el teclado para una pantalla dada. Lo usan también las
  /// pantallas para dejar espacio libre mientras el teclado está abierto.
  static double heightFor(Size screen) {
    final keyH = (screen.width / 10.5 * 0.58).clamp(38.0, 110.0).toDouble();
    return (keyH * _unit).clamp(0.0, screen.height * 0.5).toDouble();
  }

  @override
  State<TvKeyboard> createState() => _TvKeyboardState();
}

class _Metrics {
  const _Metrics({
    required this.keyH,
    required this.gap,
    required this.keyGap,
    required this.font,
    required this.icon,
    required this.radius,
  });
  final double keyH;
  final double gap;
  final double keyGap;
  final double font;
  final double icon;
  final double radius;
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

  late _Metrics _m;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _first.requestFocus();
    });
  }

  @override
  void dispose() {
    _first.dispose();
    super.dispose();
  }

  void _type(String character) {
    widget.onChar(_shift ? character.toUpperCase() : character);
    if (_shift) setState(() => _shift = false);
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final height = TvKeyboard.heightFor(screen);
    final width = screen.width;

    final hPad = (width * 0.012).clamp(6.0, 40.0).toDouble();
    final vPad = (height * 0.03).clamp(4.0, 24.0).toDouble();
    final gap = (height * 0.014).clamp(2.0, 10.0).toDouble();
    const borderTop = 2.0;

    // 1 vista previa (0.8) + 5 filas (1.0 c/u) = 5.8 teclas, y 5 separaciones.
    final inner = height - borderTop - (vPad * 2) - (gap * 5);
    final keyH = (inner / 5.8).floorToDouble();

    _m = _Metrics(
      keyH: keyH,
      gap: gap,
      keyGap: (width * 0.0028).clamp(1.5, 5.0).toDouble(),
      font: (keyH * 0.42).clamp(10.0, 30.0).toDouble(),
      icon: (keyH * 0.46).clamp(14.0, 34.0).toDouble(),
      radius: (keyH * 0.16).clamp(4.0, 12.0).toDouble(),
    );

    return FocusTraversalGroup(
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.red, width: 2)),
            boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 14)],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              SizedBox(
                height: keyH * 0.8,
                child: _preview(context, fontSize: _m.font * 0.75),
              ),
              _vgap(),

              // Números
              _row([
                for (var i = 0; i < _digits.length; i++)
                  _key(
                    label: _digits[i],
                    node: i == 0 ? _first : null,
                    onTap: () => _type(_digits[i]),
                  ),
              ]),
              _vgap(),

              // Fila 2
              _row([
                for (final c in (_symbols ? _s2 : _r2)) _charKey(c),
              ]),
              _vgap(),

              // Fila 3
              _row([
                for (final c in (_symbols ? _s3 : _r3)) _charKey(c),
              ]),
              _vgap(),

              // Fila 4 (shift + letras + borrar) — siempre suma 20 unidades.
              _row([
                if (!_symbols)
                  _key(
                    icon: Icons.arrow_upward,
                    flex: 3,
                    active: _shift,
                    onTap: () => setState(() => _shift = !_shift),
                  ),
                for (final c in (_symbols ? _s4 : _r4)) _charKey(c),
                _key(
                  icon: Icons.backspace_outlined,
                  flex: _symbols ? 2 : 3,
                  onTap: widget.onBackspace,
                ),
              ]),
              _vgap(),

              // Fila inferior (suma 20 unidades).
              _row([
                _key(
                  label: _symbols ? 'ABC' : '?123',
                  flex: 3,
                  onTap: () => setState(() {
                    _symbols = !_symbols;
                    _shift = false;
                  }),
                ),
                _key(label: '@', onTap: () => widget.onChar('@')),
                _key(label: '.', onTap: () => widget.onChar('.')),
                _key(
                  icon: Icons.space_bar,
                  flex: 4,
                  onTap: () => widget.onChar(' '),
                ),
                _key(
                  label: '.com',
                  flex: 3,
                  onTap: () => widget.onChar('.com'),
                ),
                _key(
                  icon: Icons.keyboard_hide_outlined,
                  onTap: widget.onClose,
                ),
                _key(
                  label: widget.actionLabel,
                  flex: 4,
                  primary: true,
                  onTap: widget.onAction,
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _vgap() => SizedBox(height: _m.gap);

  // Vista previa del texto escrito.
  Widget _preview(BuildContext context, {required double fontSize}) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (_, __) {
        final text = widget.controller.text;
        final shown = widget.obscure ? '•' * text.runes.length : text;

        return Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(
            horizontal: fontSize * 0.8,
            vertical: fontSize * 0.2,
          ),
          decoration: BoxDecoration(
            color: AppColors.surfaceHigh,
            borderRadius: BorderRadius.circular(fontSize * 0.5),
            border: Border.all(color: Colors.white, width: 1.5),
          ),
          child: Row(
            children: [
              Flexible(
                flex: 3,
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: fontSize,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
              SizedBox(width: fontSize * 0.6),
              Expanded(
                flex: 7,
                child: Text(
                  shown,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: fontSize * 1.15,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
              SizedBox(
                width: 2,
                height: fontSize * 1.4,
                child: const ColoredBox(color: Colors.white),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _row(List<Widget> keys) {
    return SizedBox(
      height: _m.keyH,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: keys,
      ),
    );
  }

  Widget _charKey(String character) {
    return _key(
      label: _shift ? character.toUpperCase() : character,
      onTap: () => _type(character),
    );
  }

  Widget _key({
    String? label,
    IconData? icon,
    int flex = 2,
    bool primary = false,
    bool active = false,
    FocusNode? node,
    required VoidCallback onTap,
  }) {
    Color background = AppColors.surfaceHigh;
    Color foreground = Colors.white;
    Color border = AppColors.border;

    if (primary) {
      background = AppColors.red;
      border = AppColors.red;
    } else if (active) {
      background = Colors.white;
      foreground = AppColors.red;
      border = Colors.white;
    }

    final isLong = (label ?? '').length > 1;

    return Expanded(
      flex: flex,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: _m.keyGap),
        child: TvFocusable(
          focusNode: node,
          radius: _m.radius,
          onTap: onTap,
          builder: (_, __) {
            return Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(_m.radius),
                border: Border.all(color: border, width: 1.2),
              ),
              child: icon != null
                  ? Icon(icon, size: _m.icon, color: foreground)
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label ?? '',
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: isLong ? _m.font * 0.75 : _m.font,
                          fontWeight: FontWeight.w700,
                          color: foreground,
                        ),
                      ),
                    ),
            );
          },
        ),
      ),
    );
  }
}
