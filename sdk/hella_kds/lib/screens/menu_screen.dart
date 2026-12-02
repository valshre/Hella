import 'package:flutter/material.dart';
import '../services/error_utils.dart';
import '../services/hella_api.dart';
import '../theme/app_theme.dart';
import '../widgets/auto_refresh.dart';
import '../widgets/tv_widgets.dart';

class _MenuDish {
  _MenuDish(this.id, this.name, this.category, {this.available = true});
  final int id;
  final String name;
  final String category;
  bool available;

  factory _MenuDish.fromJson(Map<String, dynamic> j) => _MenuDish(
        (j['id'] as num).toInt(),
        '${j['nombre']}',
        '${j['categoria_nombre'] ?? 'Sin categoría'}',
        available: j['disponible'] != false && j['disponible'] != 0,
      );
}

class MenuScreen extends StatefulWidget {
  const MenuScreen({super.key});

  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends State<MenuScreen> with AutoRefresh<MenuScreen> {
  static const _all = 'Todas las categorías';
  static const _refreshEvery = Duration(seconds: 15);

  List<_MenuDish> _dishes = [];
  String _sig = ''; // firma de los datos: evita reconstruir si nada cambió
  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  final Set<int> _toggling = {}; // platillos con un cambio en curso

  String _category = _all;

  List<String> get _categories =>
      [_all, ..._dishes.map((d) => d.category).toSet()];

  @override
  void initState() {
    super.initState();
    _load();
    startAutoRefresh(_refreshEvery);
  }

  @override
  Future<void> silentRefresh() => _load(silent: true);

  Future<void> _load({bool silent = false}) async {
    if (_refreshing) return;
    // No pisar un cambio optimista que aún no confirma el servidor.
    if (silent && _toggling.isNotEmpty) return;
    _refreshing = true;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await HellaApi.platillosRaw();
      if (!mounted) return;
      // Si el usuario cambió algo mientras llegaba la respuesta, se descarta.
      if (silent && _toggling.isNotEmpty) return;
      final parsed = parseRows(data, _MenuDish.fromJson);
      final sig = parsed
          .map((d) => '${d.id}|${d.name}|${d.category}|${d.available}')
          .join('~');
      if (silent && sig == _sig && _error == null) return; // sin cambios
      setState(() {
        _dishes = parsed;
        _sig = sig;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      // Un refresco silencioso que falla no borra lo que ya se ve.
      if (silent && _dishes.isNotEmpty) return;
      setState(() {
        _error = friendlyError(e);
        _loading = false;
      });
    } finally {
      _refreshing = false;
    }
  }

  /// Cambia en pantalla al instante; si la API falla, lo revierte.
  Future<void> _toggle(_MenuDish d) async {
    // Protección: ignora toques repetidos mientras el cambio sigue en curso.
    if (!_toggling.add(d.id)) return;
    final nuevo = !d.available;
    setState(() => d.available = nuevo);
    try {
      await HellaApi.kdsTogglePlatillo(d.id, nuevo);
      _sig = ''; // fuerza que el próximo refresco sincronice el estado real
    } catch (e) {
      if (!mounted) return;
      setState(() => d.available = !nuevo);
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          backgroundColor: AppColors.surfaceHigh,
          behavior: SnackBarBehavior.floating,
          content: Text('No se pudo actualizar: ${friendlyError(e)}',
              style: TextStyle(color: Colors.white, fontSize: context.s(15))),
        ));
    } finally {
      _toggling.remove(d.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final available = _dishes.where((d) => d.available).length;
    final rows = _dishes
        .where((d) => _category == _all || d.category == _category)
        .toList();

    return Padding(
      padding: EdgeInsets.all(context.s(28)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ScreenHeader(
            title: 'Disponibilidad del menú',
            subtitle:
                '$available de ${_dishes.length} platillos disponibles. Los cambios se reflejarán en la web del cliente.',
            trailing: TvDropdown(
              value: _categories.contains(_category) ? _category : _all,
              items: _categories,
              onChanged: (v) => setState(() => _category = v),
            ),
          ),
          SizedBox(height: context.s(24)),
          Expanded(
            child: Container(
              decoration: panelDecoration(context),
              child: Column(
                children: [
                  _header(context),
                  Expanded(child: _content(context, rows)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(BuildContext context, List<_MenuDish> rows) {
    if (_loading) {
      return const Center(
          child: CircularProgressIndicator(color: AppColors.redLight));
    }
    if (_error != null) {
      return ErrorState(message: _error!, onRetry: _load);
    }
    if (rows.isEmpty) return const EmptyState(message: 'Sin platillos');
    return ListView.builder(
      padding: EdgeInsets.all(context.s(8)),
      itemCount: rows.length,
      // La key conserva el foco del control remoto cuando llegan datos nuevos.
      itemBuilder: (_, i) => KeyedSubtree(
        key: ValueKey(rows[i].id),
        child: _row(context, rows[i]),
      ),
    );
  }

  Widget _head(BuildContext context, String text, int flex,
      {TextAlign align = TextAlign.left}) {
    return Expanded(
      flex: flex,
      child: Text(text,
          textAlign: align,
          style: TextStyle(
              fontSize: context.s(12),
              letterSpacing: 0.8,
              color: AppColors.textMuted,
              fontWeight: FontWeight.w800)),
    );
  }

  Widget _header(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: context.s(28), vertical: context.s(16)),
      decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Row(
        children: [
          _head(context, 'PLATILLO', 3),
          _head(context, 'CATEGORÍA', 2),
          _head(context, 'DISPONIBILIDAD', 2),
          _head(context, 'ACCIÓN', 2, align: TextAlign.right),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, _MenuDish d) {
    final on = d.available;
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: context.s(20), vertical: context.s(10)),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(d.name,
                style: TextStyle(
                    fontSize: context.s(17),
                    fontWeight: FontWeight.w700,
                    color: on ? Colors.white : AppColors.textMuted)),
          ),
          Expanded(
            flex: 2,
            child: Text(d.category,
                style: TextStyle(
                    fontSize: context.s(16), color: AppColors.textMuted)),
          ),
          Expanded(
            flex: 2,
            child: Row(
              children: [
                Icon(on ? Icons.check_circle : Icons.cancel,
                    size: context.s(20),
                    color: on ? Colors.white : AppColors.redLight),
                SizedBox(width: context.s(8)),
                Flexible(
                  child: Text(on ? 'Disponible' : 'No disponible',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: context.s(15),
                          fontWeight: FontWeight.w600,
                          color: on ? Colors.white : AppColors.redLight)),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerRight,
              child: TvButton(
                label: on ? 'Deshabilitar' : 'Habilitar',
                icon: on ? Icons.block : Icons.check,
                style: on ? TvButtonStyle.danger : TvButtonStyle.primary,
                height: context.s(46),
                onPressed: () => _toggle(d),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
