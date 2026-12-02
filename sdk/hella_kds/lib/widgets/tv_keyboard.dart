import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'tv_widgets.dart';

/// Teclado adaptable para Android TV y pantallas de cocina.
///
/// - Se adapta al ancho y alto disponibles.
/// - Compatible con control remoto D-pad.
/// - Permite escribir letras, números y símbolos.
/// - Mantiene el foco dentro del teclado mientras está abierto.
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

  @override
  State<TvKeyboard> createState() => _TvKeyboardState();
}

class _TvKeyboardState extends State<TvKeyboard> {
  static const _digits = [
    '1',
    '2',
    '3',
    '4',
    '5',
    '6',
    '7',
    '8',
    '9',
    '0',
  ];

  static const _r2 = [
    'q',
    'w',
    'e',
    'r',
    't',
    'y',
    'u',
    'i',
    'o',
    'p',
  ];

  static const _r3 = [
    'a',
    's',
    'd',
    'f',
    'g',
    'h',
    'j',
    'k',
    'l',
    'ñ',
  ];

  static const _r4 = [
    'z',
    'x',
    'c',
    'v',
    'b',
    'n',
    'm',
  ];

  static const _s2 = [
    '!',
    '@',
    '#',
    r'$',
    '%',
    '^',
    '&',
    '*',
    '(',
    ')',
  ];

  static const _s3 = [
    '-',
    '_',
    '=',
    '+',
    '[',
    ']',
    '{',
    '}',
    r'\',
    '|',
  ];

  static const _s4 = [
    '~',
    '`',
    ';',
    ':',
    "'",
    '"',
    '<',
    '>',
    '?',
  ];

  final FocusNode _first = FocusNode(
    debugLabel: 'Teclado: primera tecla',
  );

  bool _shift = false;
  bool _symbols = false;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _first.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _first.dispose();
    super.dispose();
  }

  void _type(String character) {
    widget.onChar(
      _shift ? character.toUpperCase() : character,
    );

    if (_shift) {
      setState(() => _shift = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final screenSize = MediaQuery.sizeOf(context);

        // Si el contenedor tiene una altura limitada, se utiliza.
        // Si no, se toma una fracción de la pantalla como respaldo.
        final availableHeight = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : screenSize.height * 0.55;

        final availableWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : screenSize.width;

        // Evita cálculos inválidos en contenedores muy pequeños.
        final width =
            availableWidth.isFinite ? availableWidth : screenSize.width;

        final height = availableHeight.isFinite
            ? availableHeight
            : screenSize.height * 0.55;

        // Márgenes proporcionales al tamaño disponible.
        final horizontalPadding = width * 0.018;
        final verticalPadding = height * 0.018;

        // Cinco filas de teclas y una vista previa.
        const rowCount = 5;
        const previewRatio = 0.85;

        final rowSpacing = height * 0.012;

        final usableHeight =
            height - (verticalPadding * 2) - (rowSpacing * rowCount);

        final keyHeight = usableHeight / (rowCount + previewRatio);

        final previewHeight = keyHeight * previewRatio;

        // Tamaños de texto e iconos basados en el tamaño real.
        final scale = (keyHeight / 60).clamp(0.45, 1.8);

        final fontSize = (keyHeight * 0.43).clamp(12.0, 28.0);

        final iconSize = (keyHeight * 0.45).clamp(16.0, 32.0);

        final keyPadding = (width * 0.003).clamp(1.0, 5.0);

        final keyRadius = (keyHeight * 0.16).clamp(4.0, 12.0);

        return SizedBox(
          width: double.infinity,
          height: height,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: verticalPadding,
            ),
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(
                top: BorderSide(
                  color: AppColors.red,
                  width: 2,
                ),
              ),
              boxShadow: [
                BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 14,
                ),
              ],
            ),
            child: Column(
              children: [
                SizedBox(
                  height: previewHeight,
                  child: _preview(
                    context,
                    fontSize: fontSize * 0.65,
                  ),
                ),

                SizedBox(height: rowSpacing),

                // Fila de números.
                _row(
                  context,
                  keyHeight: keyHeight,
                  keyPadding: keyPadding,
                  keyRadius: keyRadius,
                  fontSize: fontSize,
                  iconSize: iconSize,
                  keys: [
                    for (var i = 0; i < _digits.length; i++)
                      _key(
                        context,
                        label: _digits[i],
                        node: i == 0 ? _first : null,
                        onTap: () => _type(_digits[i]),
                      ),
                  ],
                ),

                SizedBox(height: rowSpacing),

                // Primera fila de letras o símbolos.
                _row(
                  context,
                  keyHeight: keyHeight,
                  keyPadding: keyPadding,
                  keyRadius: keyRadius,
                  fontSize: fontSize,
                  iconSize: iconSize,
                  keys: [
                    for (final c in (_symbols ? _s2 : _r2))
                      _charKey(context, c),
                  ],
                ),

                SizedBox(height: rowSpacing),

                // Segunda fila de letras o símbolos.
                _row(
                  context,
                  keyHeight: keyHeight,
                  keyPadding: keyPadding,
                  keyRadius: keyRadius,
                  fontSize: fontSize,
                  iconSize: iconSize,
                  keys: [
                    for (final c in (_symbols ? _s3 : _r3))
                      _charKey(context, c),
                  ],
                ),

                SizedBox(height: rowSpacing),

                // Tercera fila.
                _row(
                  context,
                  keyHeight: keyHeight,
                  keyPadding: keyPadding,
                  keyRadius: keyRadius,
                  fontSize: fontSize,
                  iconSize: iconSize,
                  keys: [
                    if (!_symbols)
                      _key(
                        context,
                        icon: Icons.arrow_upward,
                        flex: 3,
                        active: _shift,
                        onTap: () {
                          setState(() => _shift = !_shift);
                        },
                      ),
                    for (final c in (_symbols ? _s4 : _r4))
                      _charKey(context, c),
                    _key(
                      context,
                      icon: Icons.backspace_outlined,
                      flex: _symbols ? 4 : 3,
                      onTap: widget.onBackspace,
                    ),
                  ],
                ),

                SizedBox(height: rowSpacing),

                // Fila inferior de acciones.
                _row(
                  context,
                  keyHeight: keyHeight,
                  keyPadding: keyPadding,
                  keyRadius: keyRadius,
                  fontSize: fontSize,
                  iconSize: iconSize,
                  keys: [
                    _key(
                      context,
                      label: _symbols ? 'ABC' : '?123',
                      flex: 3,
                      onTap: () {
                        setState(() {
                          _symbols = !_symbols;
                          _shift = false;
                        });
                      },
                    ),
                    _key(
                      context,
                      label: '@',
                      onTap: () => widget.onChar('@'),
                    ),
                    _key(
                      context,
                      label: '.',
                      onTap: () => widget.onChar('.'),
                    ),
                    _key(
                      context,
                      label: '_',
                      onTap: () => widget.onChar('_'),
                    ),
                    _key(
                      context,
                      label: '-',
                      onTap: () => widget.onChar('-'),
                    ),
                    _key(
                      context,
                      icon: Icons.space_bar,
                      flex: 6,
                      onTap: () => widget.onChar(' '),
                    ),
                    _key(
                      context,
                      label: '.com',
                      flex: 3,
                      onTap: () => widget.onChar('.com'),
                    ),
                    _key(
                      context,
                      icon: Icons.keyboard_hide_outlined,
                      onTap: widget.onClose,
                    ),
                    _key(
                      context,
                      label: widget.actionLabel,
                      flex: 4,
                      primary: true,
                      onTap: widget.onAction,
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // Vista previa del texto escrito.
  Widget _preview(
    BuildContext context, {
    required double fontSize,
  }) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (_, __) {
        final text = widget.controller.text;

        final shown = widget.obscure ? '•' * text.runes.length : text;

        return Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(
            horizontal: fontSize * 0.8,
            vertical: fontSize * 0.3,
          ),
          decoration: BoxDecoration(
            color: AppColors.surfaceHigh,
            borderRadius: BorderRadius.circular(fontSize * 0.5),
            border: Border.all(
              color: Colors.white,
              width: 1.5,
            ),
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
                height: fontSize * 1.5,
                child: const ColoredBox(
                  color: Colors.white,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _row(
    BuildContext context, {
    required List<Widget> keys,
    required double keyHeight,
    required double keyPadding,
    required double keyRadius,
    required double fontSize,
    required double iconSize,
  }) {
    return SizedBox(
      height: keyHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: keys,
      ),
    );
  }

  Widget _charKey(BuildContext context, String character) {
    return _key(
      context,
      label: _shift ? character.toUpperCase() : character,
      onTap: () => _type(character),
    );
  }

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
    final screenSize = MediaQuery.sizeOf(context);

    final availableHeight = screenSize.height;

    final scale = (availableHeight / 1080).clamp(0.45, 1.8);

    final keyHeight = (availableHeight * 0.055).clamp(30.0, 75.0);

    final horizontalPadding = (screenSize.width * 0.003).clamp(1.0, 5.0);

    final radius = (keyHeight * 0.16).clamp(4.0, 12.0);

    final fontSize = (keyHeight * 0.43).clamp(12.0, 28.0);

    final iconSize = (keyHeight * 0.45).clamp(16.0, 32.0);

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
        padding: EdgeInsets.symmetric(
          horizontal: horizontalPadding,
          vertical: 2,
        ),
        child: TvFocusable(
          focusNode: node,
          radius: radius,
          onTap: onTap,
          builder: (_, __) {
            return Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(
                  color: border,
                  width: 1.2,
                ),
              ),
              child: icon != null
                  ? Icon(
                      icon,
                      size: iconSize,
                      color: foreground,
                    )
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label ?? '',
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: isLong ? fontSize * 0.7 : fontSize,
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
