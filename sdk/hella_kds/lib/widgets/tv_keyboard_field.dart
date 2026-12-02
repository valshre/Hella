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

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor:
          Colors.transparent, // la lista sigue visible mientras escribes
      enableDrag: false,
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

    _isOpen = false;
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
