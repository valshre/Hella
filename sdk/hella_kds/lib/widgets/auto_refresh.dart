import 'dart:async';
import 'package:flutter/widgets.dart';

/// Refresca una pantalla cada cierto tiempo sin mostrar spinners.
///
/// Uso:
///   class _MiState extends State<Mi> with AutoRefresh<Mi> {
///     @override
///     Future<void> silentRefresh() => _load(silent: true);
///
///     @override
///     void initState() {
///       super.initState();
///       _load();
///       startAutoRefresh();
///     }
///   }
mixin AutoRefresh<T extends StatefulWidget> on State<T> {
  Timer? _autoTimer;

  /// Debe recargar los datos sin mostrar el indicador de carga.
  Future<void> silentRefresh();

  void startAutoRefresh([Duration every = const Duration(seconds: 15)]) {
    _autoTimer?.cancel();
    _autoTimer = Timer.periodic(every, (_) {
      if (mounted) silentRefresh();
    });
  }

  void stopAutoRefresh() {
    _autoTimer?.cancel();
    _autoTimer = null;
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    super.dispose();
  }
}
