import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../services/auth_service.dart';
import '../services/error_utils.dart';
import '../services/notification_sound.dart';
import '../services/settings_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/recipe_modal.dart';
import '../widgets/tv_keyboard_field.dart';
import '../widgets/tv_widgets.dart';
import 'login_screen.dart';

const _baseUrl = 'https://hella-i3o7.onrender.com/sdk';
// Render (plan gratis) duerme el server: la 1ª petición puede tardar ~50 s.
const _timeout = Duration(seconds: 60);

class _ApiError implements Exception {
  _ApiError(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

enum OrderStatus { pendiente, preparacion, listo, completado }

OrderStatus _parseStatus(String? v) {
  final s = (v ?? '').toLowerCase();
  if (s.contains('prepar')) return OrderStatus.preparacion;
  if (s.contains('complet')) return OrderStatus.completado;
  if (s.contains('listo')) return OrderStatus.listo;
  return OrderStatus.pendiente; // 'Pendiente' o cualquier otro
}

// Valores que espera tu PATCH /kds/pedidos/:id/estado
String _statusToApi(OrderStatus s) {
  switch (s) {
    case OrderStatus.pendiente:
      return 'Pendiente';
    case OrderStatus.preparacion:
      return 'En preparación';
    case OrderStatus.listo:
      return 'Listo';
    case OrderStatus.completado:
      return 'Completado';
  }
}

Priority _parsePriority(String? v) {
  switch ((v ?? '').toLowerCase()) {
    case 'urgente':
      return Priority.urgente;
    case 'alta':
      return Priority.alta;
    default:
      return Priority.normal;
  }
}

class _Dish {
  const _Dish(this.platilloId, this.qty, this.name, {this.hasRecipe = true});
  final int platilloId;
  final int qty;
  final String name;
  final bool hasRecipe;

  factory _Dish.fromJson(Map<String, dynamic> j) => _Dish(
        (j['platillo_id'] as num).toInt(),
        (j['cantidad'] as num?)?.toInt() ?? 1,
        '${j['platillo_nombre'] ?? ''}',
        // Si agregas 'tiene_receta' en el SQL se usa; si no, true.
        hasRecipe: j['tiene_receta'] as bool? ?? true,
      );
}

class _Order {
  _Order({
    required this.dbId,
    required this.received,
    required this.receivedAt,
    required this.client,
    required this.zone,
    required this.guests,
    required this.priority,
    required this.dishes,
    this.note,
    this.status = OrderStatus.pendiente,
  });

  final int dbId;
  String get id => '#$dbId';
  final String received; // hh:mm para mostrar
  final DateTime? receivedAt; // para ordenar por llegada
  final String client;
  final String zone;
  final int guests;
  final Priority priority;
  final List<_Dish> dishes;
  final String? note;
  OrderStatus status;

  factory _Order.fromJson(Map<String, dynamic> j) {
    final dt = DateTime.tryParse('${j['hora_recepcion']}')?.toLocal();
    final hhmm = dt == null
        ? '--:--'
        : '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    final nota = (j['notas_especiales'] as String?)?.trim();
    // LEFT JOIN: sin detalle llega [{platillo_id: null, ...}] -> se descarta.
    final platillos = ((j['platillos'] as List?) ?? [])
        .cast<Map<String, dynamic>>()
        .where((d) => d['platillo_id'] != null)
        .map(_Dish.fromJson)
        .toList();
    return _Order(
      dbId: (j['pedido_id'] as num).toInt(),
      received: hhmm,
      receivedAt: dt,
      client: '${j['cliente_nombre'] ?? ''}',
      zone: '${j['zona_domicilio'] ?? ''}',
      guests: (j['numero_comensales'] as num?)?.toInt() ?? 0,
      priority: _parsePriority(j['prioridad'] as String?),
      dishes: platillos,
      note: (nota == null || nota.isEmpty) ? null : nota,
      status: _parseStatus(j['estado'] as String?),
    );
  }
}

// Orden de llegada: el más antiguo primero; empata por id.
int _byArrival(_Order a, _Order b) {
  final ta = a.receivedAt;
  final tb = b.receivedAt;
  if (ta != null && tb != null) {
    final c = ta.compareTo(tb);
    if (c != 0) return c;
  } else if (ta != null) {
    return -1;
  } else if (tb != null) {
    return 1;
  }
  return a.dbId.compareTo(b.dbId);
}

class ComandasScreen extends StatefulWidget {
  const ComandasScreen({super.key});

  @override
  State<ComandasScreen> createState() => _ComandasScreenState();
}

class _ComandasScreenState extends State<ComandasScreen> {
  static const _pollEvery = Duration(seconds: 10);
  static const _toastDuration = Duration(seconds: 4);
  static const _maxQueuedToasts = 6;

  AuthSession? _session;
  String? get _token => _session?.token;
  bool _loggingOut = false;
  bool _openingRecipe = false; // evita abrir varios diálogos de receta
  bool _booting = true; // resolviendo la sesión guardada

  List<_Order> _orders = [];
  final Set<int> _busy = {}; // pedidos con un PATCH en curso

  // Detección de pedidos nuevos.
  final Set<int> _seenIds = {}; // pedidos que ya se mostraron
  bool _primed = false; // la 1ª carga no avisa (solo "siembra" los ids)

  bool _loading = true;
  String? _error; // error de la carga inicial
  bool _offline = false; // falló un refresco silencioso

  OrderStatus? _filter; // null = todos
  String _query = '';

  // Avisos en cola: nunca se pisan entre sí.
  String? _toast;
  final List<String> _toastQueue = [];
  Timer? _toastTimer;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    AuthService.session.addListener(_onSession);
    _init();
  }

  // Reacciona a login / logout (también si lo dispara otra parte de la app).
  void _onSession() {
    final s = AuthService.session.value;
    if (s == null) {
      _pollTimer?.cancel();
      _toastTimer?.cancel();
      _toastQueue.clear();
      _seenIds.clear();
      _primed = false;
      _session = null;
      _loggingOut = false;
      _busy.clear();
      if (mounted) {
        setState(() {
          _orders = [];
          _toast = null;
          _loading = true;
          _error = null;
        });
      }
    } else if (s.isChef && _session?.token != s.token) {
      _init();
    }
  }

  // Verifica la sesión (debe existir y ser rol Chef) antes de cargar.
  // Sin sesión, build() muestra el login en lugar de los pedidos.
  Future<void> _init() async {
    // En el primer arranque _loading ya es true (evita setState dentro de initState).
    if (mounted && !_loading) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    _loggingOut = false;

    AuthSession? s;
    try {
      s = AuthService.session.value ?? await AuthService.load();
    } catch (_) {}
    if (!mounted) return;

    if (s == null || !s.isChef) {
      if (s != null) await AuthService.clear(); // sesión de otro rol
      if (!mounted) return;
      setState(() {
        _booting = false;
        _loading = false;
      });
      return;
    }

    _session = s;
    if (AuthService.session.value == null) AuthService.session.value = s;
    setState(() => _booting = false);
    await _load();
    if (!mounted) return;
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(_pollEvery, (_) => _load(silent: true));
  }

  @override
  void dispose() {
    AuthService.session.removeListener(_onSession);
    _toastTimer?.cancel();
    _pollTimer?.cancel();
    super.dispose();
  }

  // ── HTTP ────────────────────────────────────────────────
  Future<dynamic> _request(String method, String path,
      {Map<String, dynamic>? body}) async {
    final uri = Uri.parse('$_baseUrl$path');
    final headers = {
      'Content-Type': 'application/json',
      if (_token != null) 'Authorization': 'Bearer $_token',
    };
    try {
      final r = method == 'GET'
          ? await http.get(uri, headers: headers).timeout(_timeout)
          : await http
              .patch(uri, headers: headers, body: jsonEncode(body))
              .timeout(_timeout);
      dynamic data;
      try {
        data = r.body.isEmpty ? null : jsonDecode(r.body);
      } catch (_) {}
      if (r.statusCode >= 200 && r.statusCode < 300) return data;
      if (r.statusCode == 401) {
        _logout();
        throw _ApiError('Sesión expirada', 401);
      }
      throw _ApiError(
          data is Map && data['error'] != null
              ? '${data['error']}'
              : 'Error ${r.statusCode}',
          r.statusCode);
    } on _ApiError {
      rethrow;
    } on TimeoutException {
      throw _ApiError('El servidor tardó demasiado en responder.');
    } catch (_) {
      throw _ApiError('Sin conexión con el servidor.');
    }
  }

  // Limpia la sesión; AuthGate se encarga de mostrar el login.
  Future<void> _logout() async {
    if (_loggingOut) return;
    _loggingOut = true;
    _pollTimer?.cancel();
    await AuthService.clear();
  }

  // ── Datos ───────────────────────────────────────────────
  Future<void> _load({bool silent = false}) async {
    // No pisar un cambio optimista que aún no confirma el servidor.
    if (silent && _busy.isNotEmpty) return;
    if (_session == null) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await _request('GET', '/kds/pedidos');
      if (data is! List) throw _ApiError('Respuesta inesperada del servidor.');
      // Un pedido malformado se ignora sin tumbar todo el tablero.
      final parsed = parseRows(data, _Order.fromJson);
      if (data.isNotEmpty && parsed.isEmpty) {
        throw _ApiError('Respuesta inesperada del servidor.');
      }
      if (!mounted) return;

      // Los pedidos ya completados salen del tablero; el resto, en orden de llegada.
      final active = parsed
          .where((o) => o.status != OrderStatus.completado)
          .toList()
        ..sort(_byArrival);

      // Detecta pedidos que no habíamos visto (solo después de la 1ª carga).
      final fresh = active.where((o) => !_seenIds.contains(o.dbId)).toList();
      _seenIds.addAll(active.map((o) => o.dbId));
      final announce = _primed && fresh.isNotEmpty;
      _primed = true;

      setState(() {
        _orders = active;
        _loading = false;
        _error = null;
        _offline = false;
      });

      if (announce) _notifyNewOrders(fresh);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_orders.isEmpty && !silent) _error = friendlyError(e);
      });
      if (silent && !_offline) {
        _offline = true;
        _showToast('Sin conexión. Reintentando…');
      }
    }
  }

  void _notifyNewOrders(List<_Order> fresh) {
    NotificationSound.playNewOrder();
    _showToast(fresh.length == 1
        ? 'Nuevo pedido ${fresh.first.id} · ${fresh.first.client}'
        : '${fresh.length} pedidos nuevos');
  }

  // Pendiente -> En preparación -> Completado
  // (si el pedido quedó en 'Listo' por otro lado, también pasa a Completado).
  Future<void> _advance(_Order o) async {
    if (_busy.contains(o.dbId)) return;
    final prev = o.status;
    final OrderStatus? next = prev == OrderStatus.pendiente
        ? OrderStatus.preparacion
        : (prev == OrderStatus.preparacion || prev == OrderStatus.listo)
            ? OrderStatus.completado
            : null;
    if (next == null) return;

    final chefId = _session?.chefId;
    if (chefId == null) {
      _showToast('No se encontró tu id de chef. Vuelve a iniciar sesión.');
      return;
    }

    _busy.add(o.dbId);
    setState(() => o.status = next); // optimista
    try {
      await _request('PATCH', '/kds/pedidos/${o.dbId}/estado', body: {
        'estado': _statusToApi(next),
        'chef_id': chefId,
      });
      if (!mounted) return;
      if (next == OrderStatus.completado) {
        setState(() => _orders.removeWhere((x) => x.dbId == o.dbId));
        _showToast('Pedido ${o.id} completado.');
      } else {
        _showToast('Pedido ${o.id} en preparación.');
      }
    } catch (e) {
      if (mounted) setState(() => o.status = prev); // rollback
      if (e is _ApiError && e.status == 401) return; // ya redirige al login
      _showToast(e is _ApiError
          ? 'No se pudo actualizar ${o.id}: ${e.message}'
          : 'No se pudo actualizar ${o.id}. Intenta de nuevo.');
    } finally {
      _busy.remove(o.dbId);
    }
  }

  Future<void> _openRecipe(_Dish d) async {
    // Protección: un solo diálogo a la vez aunque se presione OK varias veces.
    if (_openingRecipe) return;
    _openingRecipe = true;
    try {
      final data = await _request('GET', '/kds/receta/${d.platilloId}');
      if (data is! Map) throw _ApiError('Respuesta inesperada del servidor.');
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (_) => RecipeModal(receta: Map<String, dynamic>.from(data)),
      );
    } on _ApiError catch (e) {
      if (e.status == 401) return; // ya redirige al login
      _showToast(e.status == 404
          ? '${d.name} no tiene receta registrada.'
          : 'No se pudo cargar la receta.');
    } catch (_) {
      _showToast('No se pudo cargar la receta.');
    } finally {
      _openingRecipe = false;
    }
  }

  List<_Order> get _visible {
    final q = _query.trim().toLowerCase();
    return _orders.where((o) {
      if (o.status == OrderStatus.completado) return false;
      if (_filter != null && o.status != _filter) return false;
      if (q.isEmpty) return true;
      return o.id.toLowerCase().contains(q) ||
          o.client.toLowerCase().contains(q) ||
          o.zone.toLowerCase().contains(q) ||
          o.dishes.any((d) => d.name.toLowerCase().contains(q));
    }).toList();
  }

  int _count(OrderStatus? s) =>
      s == null ? _orders.length : _orders.where((o) => o.status == s).length;

  // ── Avisos en cola ──────────────────────────────────────
  void _showToast(String message) {
    if (!mounted) return;
    // Evita repetir el mismo aviso que ya está visible o en espera.
    if (_toast == message || _toastQueue.contains(message)) return;
    if (_toastQueue.length >= _maxQueuedToasts) _toastQueue.removeAt(0);
    _toastQueue.add(message);
    if (_toast == null) _nextToast();
  }

  void _nextToast() {
    _toastTimer?.cancel();
    if (!mounted) return;
    if (_toastQueue.isEmpty) {
      if (_toast != null) setState(() => _toast = null);
      return;
    }
    setState(() => _toast = _toastQueue.removeAt(0));
    _toastTimer = Timer(_toastDuration, _nextToast);
  }

  Widget _body(List<_Order> visible) {
    if (_loading) {
      return const Center(
          child: CircularProgressIndicator(color: Colors.white));
    }
    if (_error != null) {
      return ErrorState(
        message: _error!,
        prominent: true,
        onRetry: _session == null ? _init : _load,
      );
    }
    if (visible.isEmpty) {
      return const EmptyState(message: 'No hay pedidos para mostrar');
    }
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      // Mantiene construidas las tarjetas vecinas para que el control remoto
      // (←/→) siempre encuentre la siguiente tarjeta.
      cacheExtent: context.s(1200),
      itemCount: visible.length,
      separatorBuilder: (_, __) => SizedBox(width: context.s(18)),
      itemBuilder: (_, i) => _OrderCard(
        // La key conserva el foco y el scroll cuando llegan datos nuevos.
        key: ValueKey(visible[i].dbId),
        order: visible[i],
        onAdvance: () => _advance(visible[i]),
        onRecipe: _openRecipe,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_booting) {
      return const Center(
          child: CircularProgressIndicator(color: Colors.white));
    }
    return ValueListenableBuilder<AuthSession?>(
      valueListenable: AuthService.session,
      builder: (ctx, s, _) => s == null ? const LoginScreen() : _board(ctx),
    );
  }

  Widget _board(BuildContext context) {
    final visible = _visible;
    final kitchenNotes = (SettingsScope.maybeOf(context)?.notes ??
            SettingsController.defaultNotes)
        .trim();
    return Stack(
      children: [
        Padding(
          padding: EdgeInsets.all(context.s(28)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: TvKeyboardField(
                      hint: 'Buscar pedido, cliente o platillo...',
                      icon: Icons.search,
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ),
                  SizedBox(width: context.s(16)),
                  TvButton(
                    label: 'Salir',
                    icon: Icons.logout,
                    style: TvButtonStyle.outline,
                    height: context.s(54),
                    fontSize: context.s(16),
                    onPressed: _logout,
                  ),
                ],
              ),
              SizedBox(height: context.s(16)),
              Wrap(
                spacing: context.s(10),
                runSpacing: context.s(10),
                children: [
                  _chip('Todos', null),
                  _chip('Pendientes', OrderStatus.pendiente),
                  _chip('En preparación', OrderStatus.preparacion),
                ],
              ),
              if (kitchenNotes.isNotEmpty) ...[
                SizedBox(height: context.s(16)),
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(
                      horizontal: context.s(16), vertical: context.s(10)),
                  decoration: BoxDecoration(
                    color: AppColors.redSoft,
                    borderRadius: BorderRadius.circular(context.s(10)),
                    border:
                        Border.all(color: AppColors.red.withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.sticky_note_2_outlined,
                          size: context.s(20), color: AppColors.redLight),
                      SizedBox(width: context.s(10)),
                      Expanded(
                        child: Text(kitchenNotes,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: context.s(14), color: Colors.white)),
                      ),
                    ],
                  ),
                ),
              ],
              SizedBox(height: context.s(20)),
              Expanded(child: _body(visible)),
            ],
          ),
        ),
        Positioned(
          bottom: context.s(24),
          right: context.s(24),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position:
                    Tween<Offset>(begin: const Offset(0, 0.3), end: Offset.zero)
                        .animate(anim),
                child: child,
              ),
            ),
            child: _toast == null
                ? const SizedBox.shrink(key: ValueKey('none'))
                : _Toast(
                    key: ValueKey(_toast),
                    message: _toast!,
                    onClose: _nextToast, // cierra este y pasa al siguiente
                  ),
          ),
        ),
      ],
    );
  }

  Widget _chip(String label, OrderStatus? status) => TvChip(
        label: label,
        count: _count(status),
        selected: _filter == status,
        onTap: () => setState(() => _filter = status),
      );
}

// ─────────────────────────────────────────────────────────────
// Tarjeta de pedido (sin cambios de UI, solo recibe key)
// ─────────────────────────────────────────────────────────────
class _OrderCard extends StatelessWidget {
  const _OrderCard({
    super.key,
    required this.order,
    required this.onAdvance,
    required this.onRecipe,
  });

  final _Order order;
  final VoidCallback onAdvance;
  final void Function(_Dish) onRecipe;

  @override
  Widget build(BuildContext context) {
    final o = order;
    final urgent = o.priority == Priority.urgente;

    String actionLabel;
    IconData actionIcon;
    TvButtonStyle actionStyle;
    VoidCallback? actionCb;
    switch (o.status) {
      case OrderStatus.pendiente:
        actionLabel = 'Comenzar';
        actionIcon = Icons.play_arrow_rounded;
        actionStyle = TvButtonStyle.primary;
        actionCb = onAdvance;
        break;
      case OrderStatus.preparacion:
        actionLabel = 'Marcar completado';
        actionIcon = Icons.check_rounded;
        actionStyle = TvButtonStyle.light;
        actionCb = onAdvance;
        break;
      case OrderStatus.listo:
        actionLabel = 'Completar';
        actionIcon = Icons.check_circle_outline;
        actionStyle = TvButtonStyle.light;
        actionCb = onAdvance;
        break;
      case OrderStatus.completado:
        actionLabel = 'Completado';
        actionIcon = Icons.check_circle;
        actionStyle = TvButtonStyle.outline;
        actionCb = null;
        break;
    }

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      child: Builder(builder: (ctx) {
        final within = Focus.of(ctx).hasFocus;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: context.s(350),
          padding: EdgeInsets.all(context.s(18)),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(context.s(16)),
            border: Border.all(
              color: within
                  ? Colors.white
                  : (urgent ? AppColors.red : AppColors.border),
              width: within ? 3 : (urgent ? 2 : 1.2),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(o.id,
                      style: TextStyle(
                          fontSize: context.s(26),
                          fontWeight: FontWeight.w800,
                          color: Colors.white)),
                  PriorityBadge(priority: o.priority),
                ],
              ),
              SizedBox(height: context.s(6)),
              _StatusLine(status: o.status),
              SizedBox(height: context.s(12)),
              Expanded(
                child: ListView(
                  children: [
                    _meta(context, Icons.person_outline, o.client,
                        strong: true),
                    _meta(context, Icons.location_on_outlined, o.zone),
                    _meta(context, Icons.groups_outlined,
                        '${o.guests} comensales'),
                    _meta(context, Icons.schedule, 'Recibido ${o.received}'),
                    Divider(color: AppColors.border, height: context.s(26)),
                    for (final d in o.dishes) _dishRow(context, d),
                    if (o.note != null) _note(context, o.note!),
                  ],
                ),
              ),
              SizedBox(height: context.s(12)),
              TvButton(
                label: actionLabel,
                icon: actionIcon,
                style: actionStyle,
                expand: true,
                height: context.s(54),
                fontSize: context.s(16),
                onPressed: actionCb,
              ),
            ],
          ),
        );
      }),
    );
  }

  Widget _meta(BuildContext context, IconData icon, String text,
      {bool strong = false}) {
    return Padding(
      padding: EdgeInsets.only(bottom: context.s(6)),
      child: Row(
        children: [
          Icon(icon, size: context.s(18), color: AppColors.textMuted),
          SizedBox(width: context.s(8)),
          Expanded(
            child: Text(text,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: context.s(14),
                    fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
                    color: strong ? Colors.white : AppColors.textMuted)),
          ),
        ],
      ),
    );
  }

  Widget _dishRow(BuildContext context, _Dish d) {
    return Container(
      margin: EdgeInsets.only(bottom: context.s(8)),
      padding: EdgeInsets.symmetric(
          horizontal: context.s(12), vertical: context.s(8)),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(context.s(10)),
      ),
      child: Row(
        children: [
          Text('${d.qty}×',
              style: TextStyle(
                  fontSize: context.s(16),
                  fontWeight: FontWeight.w800,
                  color: AppColors.redLight)),
          SizedBox(width: context.s(10)),
          Expanded(
            child: Text(d.name,
                style: TextStyle(fontSize: context.s(15), color: Colors.white)),
          ),
          if (d.hasRecipe)
            TvButton(
              label: 'Receta',
              icon: Icons.menu_book,
              style: TvButtonStyle.outline,
              height: context.s(38),
              fontSize: context.s(13),
              onPressed: () => onRecipe(d),
            ),
        ],
      ),
    );
  }

  Widget _note(BuildContext context, String text) {
    return Container(
      margin: EdgeInsets.only(top: context.s(4)),
      padding: EdgeInsets.all(context.s(12)),
      decoration: BoxDecoration(
        color: AppColors.redSoft,
        borderRadius: BorderRadius.circular(context.s(10)),
        border: Border.all(color: AppColors.red.withValues(alpha: 0.6)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded,
              size: context.s(20), color: AppColors.redLight),
          SizedBox(width: context.s(10)),
          Expanded(
            child: Text(text,
                style: TextStyle(
                    fontSize: context.s(14),
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: Colors.white)),
          ),
        ],
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.status});
  final OrderStatus status;

  @override
  Widget build(BuildContext context) {
    String text;
    Color dot;
    switch (status) {
      case OrderStatus.pendiente:
        text = 'Pendiente';
        dot = AppColors.textMuted;
        break;
      case OrderStatus.preparacion:
        text = 'En preparación';
        dot = AppColors.red;
        break;
      case OrderStatus.listo:
        text = 'Listo';
        dot = Colors.white;
        break;
      case OrderStatus.completado:
        text = 'Completado';
        dot = Colors.white;
        break;
    }
    return Row(
      children: [
        Container(
          width: context.s(9),
          height: context.s(9),
          decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
        ),
        SizedBox(width: context.s(8)),
        Text(text,
            style: TextStyle(
                fontSize: context.s(14),
                fontWeight: FontWeight.w600,
                color: Colors.white70)),
      ],
    );
  }
}

class _Toast extends StatelessWidget {
  const _Toast({super.key, required this.message, required this.onClose});
  final String message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: context.s(18), vertical: context.s(12)),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(context.s(12)),
        border: Border.all(color: AppColors.red, width: 1.6),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12)],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.notifications_active,
              color: AppColors.redLight, size: context.s(22)),
          SizedBox(width: context.s(12)),
          Text(message,
              style: TextStyle(color: Colors.white, fontSize: context.s(15))),
          SizedBox(width: context.s(14)),
          TvFocusable(
            onTap: onClose,
            radius: context.s(20),
            builder: (_, __) => Padding(
              padding: EdgeInsets.all(context.s(6)),
              child: Icon(Icons.close,
                  color: AppColors.textMuted, size: context.s(20)),
            ),
          ),
        ],
      ),
    );
  }
}
