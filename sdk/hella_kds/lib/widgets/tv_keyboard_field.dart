import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/settings_controller.dart';
import '../theme/app_theme.dart';
import 'tv_keyboard.dart';

class TvKeyboardField extends StatefulWidget {
  const TvKeyboardField({
    super.key,
    required this.hint,
    this.icon = Icons.search,
    this.controller,
    this.onChanged,
    this.label,
    this.actionLabel = 'Listo',
    this.enabled = true,
  });

  final String hint;
  final IconData icon;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final String? label; // título del teclado (por defecto, el hint)
  final String actionLabel;
  final bool enabled;

  /// `true` mientras hay un teclado abierto. Las pantallas con scroll (p. ej.
  /// Perfil) lo escuchan para dejar espacio libre abajo y que el campo que
  /// se está editando quede visible por encima del teclado.
  static final ValueNotifier<bool> keyboardOpen = ValueNotifier<bool>(false);

  @override
  State<TvKeyboardField> createState() => _TvKeyboardFieldState();
}

class _TvKeyboardFieldState extends State<TvKeyboardField> {
  late final TextEditingController _ctrl =
      widget.controller ?? TextEditingController();
  late final bool _ownsCtrl = widget.controller == null;
  late final FocusNode _focus;
  String _last = '';
  bool _isOpen = false;

  @override
  void initState() {
    super.initState();
    _last = _ctrl.text;
    _focus = FocusNode(debugLabel: widget.hint, onKeyEvent: _onKey);
    _ctrl.addListener(_notify);
  }

  @override
  void dispose() {
    _ctrl.removeListener(_notify);
    _focus.dispose();
    if (_ownsCtrl) _ctrl.dispose();
    if (_isOpen) TvKeyboardField.keyboardOpen.value = false;
    super.dispose();
  }

  // Notifica solo cuando cambia el texto (el teclado edita el controller).
  void _notify() {
    if (_ctrl.text == _last) return;
    _last = _ctrl.text;
    widget.onChanged?.call(_last);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;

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
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _openKeyboard();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _char(String c) {
    final v = _ctrl.text + c;
    _ctrl.value = TextEditingValue(
      text: v,
      selection: TextSelection.collapsed(offset: v.length),
    );
  }

  void _backspace() {
    final runes = _ctrl.text.runes.toList();
    if (runes.isEmpty) return;
    runes.removeLast();
    final v = String.fromCharCodes(runes);
    _ctrl.value = TextEditingValue(
      text: v,
      selection: TextSelection.collapsed(offset: v.length),
    );
  }

  Future<void> _openKeyboard() async {
    if (_isOpen || !widget.enabled) return;
    _isOpen = true;
    _focus.requestFocus();

    // Avisa a la pantalla para que reserve espacio abajo…
    TvKeyboardField.keyboardOpen.value = true;

    try {
      // …espera a que se reconstruya y sube el campo a la parte alta.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await Scrollable.ensureVisible(
        context,
        alignment: 0.1,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
      if (!mounted) return;

      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        // La lista sigue visible (y navegable) mientras escribes.
        barrierColor: Colors.transparent,
        enableDrag: false,
        // Material 3 limita las hojas a 640 px de ancho: en TV lo quitamos.
        constraints: const BoxConstraints(maxWidth: double.infinity),
        builder: (sheetCtx) => TvKeyboard(
          controller: _ctrl,
          label: widget.label ?? widget.hint,
          obscure: false,
          actionLabel: widget.actionLabel,
          onChar: _char,
          onBackspace: _backspace,
          onAction: () => Navigator.of(sheetCtx).pop(),
          onClose: () => Navigator.of(sheetCtx).pop(),
        ),
      );
    } finally {
      _isOpen = false;
      TvKeyboardField.keyboardOpen.value = false;
    }

    if (mounted) _focus.requestFocus(); // el control remoto no se pierde
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(context.s(12));
    return TextField(
      controller: _ctrl,
      focusNode: _focus,
      enabled: widget.enabled,
      keyboardType: TextInputType.none, // sin teclado del sistema
      autocorrect: false,
      enableSuggestions: false,
      cursorColor: Colors.white,
      style: TextStyle(color: Colors.white, fontSize: context.s(16)),
      decoration: InputDecoration(
        hintText: widget.hint,
        hintStyle: const TextStyle(color: AppColors.textMuted),
        prefixIcon: Icon(widget.icon, color: AppColors.textMuted),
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
      ),
      onTap: _openKeyboard,
    );
  }
}
