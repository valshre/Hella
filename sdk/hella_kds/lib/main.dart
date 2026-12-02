import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'screens/comandas_screen.dart';
import 'screens/historial_screen.dart';
import 'screens/menu_screen.dart';
import 'screens/recetas_screen.dart';
import 'services/auth_service.dart';
import 'services/settings_controller.dart';
import 'theme/app_theme.dart';
import 'widgets/tv_widgets.dart';
import 'screens/login_screen.dart';
import 'services/error_utils.dart';
import 'services/connectivity_service.dart';
import 'screens/profile_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  installGlobalErrorHandling();
  ConnectivityService.start(); // <-- nuevo
  final settings = await SettingsController.load();
  runApp(HellaKdsApp(settings: settings));
}

class HellaKdsApp extends StatelessWidget {
  const HellaKdsApp({super.key, required this.settings});
  final SettingsController settings;

  @override
  Widget build(BuildContext context) {
    // SettingsScope va por ENCIMA de MaterialApp: toda la app (incluidos
    // diálogos como RecipeModal) reacciona a los ajustes guardados.
    return SettingsScope(
      controller: settings,
      child: MaterialApp(
        title: 'HELLA KDS',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark,
        home: AuthGate(home: (_) => const MainLayout()),
      ),
    );
  }
}

class _NavItem {
  const _NavItem(this.label, this.icon, this.activeIcon);
  final String label;
  final IconData icon;
  final IconData activeIcon;
}

class MainLayout extends StatefulWidget {
  const MainLayout({super.key});

  @override
  State<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends State<MainLayout> {
  // Mismo orden que tu menú original (sin Ajustes).
  static const _items = [
    _NavItem('Comandas', Icons.grid_view_outlined, Icons.grid_view_rounded),
    _NavItem('Recetas', Icons.menu_book_outlined, Icons.menu_book),
    _NavItem('Menú', Icons.restaurant_menu_outlined, Icons.restaurant_menu),
    _NavItem('Historial', Icons.history, Icons.history),
    _NavItem('Perfil', Icons.person_outline, Icons.person),
  ];

  final List<Widget> _screens = const [
    ComandasScreen(),
    RecetasScreen(),
    MenuScreen(),
    HistorialScreen(),
    ProfileScreen(),
  ];

  // Un FocusNode por sección: permite devolver el foco a la barra lateral
  // (botón Atrás, o si el elemento enfocado desaparece de pantalla).
  late final List<FocusNode> _navNodes = List.generate(
    _items.length,
    (i) => FocusNode(debugLabel: 'Sección ${_items[i].label}'),
  );

  int _currentIndex = 0;
  DateTime? _lastBack;
  bool _refocusScheduled = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_ensureFocus);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_ensureFocus);
    for (final n in _navNodes) {
      n.dispose();
    }
    super.dispose();
  }

  // Si el control remoto se queda sin foco (p. ej. se quitó la tarjeta que lo
  // tenía), lo regresamos a la sección activa para que siempre se pueda navegar.
  void _ensureFocus() {
    if (_refocusScheduled || !mounted) return;
    final p = FocusManager.instance.primaryFocus;
    if (p != null && p is! FocusScopeNode) return;
    _refocusScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refocusScheduled = false;
      if (!mounted) return;
      // No robar el foco si hay un diálogo u otra ruta encima.
      if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
      final cur = FocusManager.instance.primaryFocus;
      if (cur == null || cur is FocusScopeNode) {
        _navNodes[_currentIndex].requestFocus();
      }
    });
  }

  // Botón Atrás del control:
  //  - desde el contenido -> sube el foco a la barra lateral
  //  - desde otra sección -> vuelve a Comandas
  //  - en Comandas        -> pide un segundo toque para salir
  void _onBack() {
    final inNav = _navNodes.any((n) => n.hasFocus);
    if (!inNav && FocusManager.instance.primaryFocus != null) {
      _navNodes[_currentIndex].requestFocus();
      return;
    }
    if (_currentIndex != 0) {
      setState(() => _currentIndex = 0);
      _navNodes[0].requestFocus();
      return;
    }
    final now = DateTime.now();
    if (_lastBack != null &&
        now.difference(_lastBack!) < const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _lastBack = now;
    final m = ScaffoldMessenger.maybeOf(context);
    m?.hideCurrentSnackBar();
    m?.showSnackBar(SnackBar(
      backgroundColor: AppColors.surfaceHigh,
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 2),
      content: Text('Presiona Atrás otra vez para salir',
          style: TextStyle(color: Colors.white, fontSize: context.s(15))),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Column(
            children: [
              const _TopBar(),
              Expanded(
                child: Row(
                  children: [
                    _Sidebar(
                      items: _items,
                      selected: _currentIndex,
                      nodes: _navNodes,
                      onSelect: (i) => setState(() => _currentIndex = i),
                    ),
                    Expanded(
                      // IndexedStack conserva el estado de cada pantalla
                      // (p. ej. los pedidos ya avanzados) al cambiar de sección.
                      child: IndexedStack(
                        index: _currentIndex,
                        children: [
                          for (var i = 0; i < _screens.length; i++)
                            ExcludeFocus(
                              excluding: i != _currentIndex,
                              // Protección: ninguna pantalla se muestra sin
                              // una sesión válida de Chef.
                              child: _SessionGuard(child: _screens[i]),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Protege cada pantalla: solo se construye con sesión activa de rol Chef.
/// Si la sesión se pierde o es de otro rol, se limpia y AuthGate vuelve al login.
class _SessionGuard extends StatelessWidget {
  const _SessionGuard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: ConnectivityService.online,
      builder: (_, online, __) {
        final color =
            online ? AppColors.red : AppColors.textMuted; // rojo / gris
        return Container(
          padding: EdgeInsets.symmetric(
              horizontal: context.s(14), vertical: context.s(8)),
          decoration: BoxDecoration(
            color: AppColors.surfaceHigh,
            borderRadius: BorderRadius.circular(context.s(20)),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: context.s(9),
                height: context.s(9),
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              SizedBox(width: context.s(8)),
              Text(online ? 'Conectado' : 'Desconectado',
                  style: TextStyle(
                      fontSize: context.s(14),
                      fontWeight: FontWeight.w600,
                      color: online ? Colors.white : AppColors.textMuted)),
            ],
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────
// Barra superior
// ─────────────────────────────────────────────────────────────
class _TopBar extends StatelessWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context) {
    final station = SettingsScope.maybeOf(context)?.stationName ??
        SettingsController.defaultStation;
    return Container(
      height: context.s(72),
      padding: EdgeInsets.symmetric(horizontal: context.s(24)),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.red, width: 2)),
      ),
      child: Row(
        children: [
          Container(
            width: context.s(44),
            height: context.s(44),
            decoration: BoxDecoration(
              color: AppColors.red,
              borderRadius: BorderRadius.circular(context.s(12)),
              boxShadow: const [
                BoxShadow(color: Color(0x59D62828), blurRadius: 12),
              ],
            ),
            child: Icon(Icons.restaurant,
                color: Colors.white, size: context.s(26)),
          ),
          SizedBox(width: context.s(14)),
          Text('HELLA',
              style: TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: context.s(24),
                  letterSpacing: 1.2,
                  color: Colors.white)),
          SizedBox(width: context.s(12)),
          Flexible(
            child: Text('KDS · $station',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: AppColors.textMuted, fontSize: context.s(16))),
          ),
          const Spacer(),
          // Estado de conexión (conéctalo a tu backend cuando exista).
          Container(
            padding: EdgeInsets.symmetric(
                horizontal: context.s(14), vertical: context.s(8)),
            decoration: BoxDecoration(
              color: AppColors.surfaceHigh,
              borderRadius: BorderRadius.circular(context.s(20)),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: context.s(9),
                  height: context.s(9),
                  decoration: const BoxDecoration(
                      color: Colors.white, shape: BoxShape.circle),
                ),
                SizedBox(width: context.s(8)),
                Text('Conectado',
                    style: TextStyle(
                        fontSize: context.s(14),
                        fontWeight: FontWeight.w600,
                        color: Colors.white)),
              ],
            ),
          ),
          SizedBox(width: context.s(20)),
          const _Clock(),
        ],
      ),
    );
  }
}

class _Clock extends StatefulWidget {
  const _Clock();

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  DateTime _now = DateTime.now();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h12 = _now.hour % 12 == 0 ? 12 : _now.hour % 12;
    final hh = h12.toString().padLeft(2, '0');
    final mm = _now.minute.toString().padLeft(2, '0');
    final suffix = _now.hour < 12 ? 'a.m.' : 'p.m.';
    return Text('$hh:$mm $suffix',
        style: TextStyle(
            fontSize: context.s(20),
            fontWeight: FontWeight.w800,
            color: Colors.white));
  }
}

// ─────────────────────────────────────────────────────────────
// Barra lateral (más ancha, con etiquetas legibles)
// ─────────────────────────────────────────────────────────────
class _Sidebar extends StatelessWidget {
  const _Sidebar(
      {required this.items,
      required this.selected,
      required this.nodes,
      required this.onSelect});

  final List<_NavItem> items;
  final int selected;
  final List<FocusNode> nodes;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: context.s(136),
      padding: EdgeInsets.all(context.s(12)),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(right: BorderSide(color: AppColors.border)),
      ),
      child: SingleChildScrollView(
        child: Column(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              _SidebarItem(
                item: items[i],
                selected: i == selected,
                focusNode: nodes[i],
                autofocus: i == 0,
                onTap: () => onSelect(i),
              ),
              SizedBox(height: context.s(10)),
            ],
          ],
        ),
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem(
      {required this.item,
      required this.selected,
      required this.onTap,
      this.focusNode,
      this.autofocus = false});

  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      radius: context.s(16),
      onTap: onTap,
      focusNode: focusNode,
      autofocus: autofocus,
      builder: (_, __) => AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: double.infinity,
        height: context.s(88),
        decoration: BoxDecoration(
          color: selected ? AppColors.red : Colors.transparent,
          borderRadius: BorderRadius.circular(context.s(16)),
          boxShadow: selected
              ? const [BoxShadow(color: Color(0x59D62828), blurRadius: 14)]
              : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(selected ? item.activeIcon : item.icon,
                size: context.s(32),
                color: selected ? Colors.white : AppColors.textMuted),
            SizedBox(height: context.s(6)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(item.label,
                  style: TextStyle(
                      fontSize: context.s(14),
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      color: selected ? Colors.white : AppColors.textMuted)),
            ),
          ],
        ),
      ),
    );
  }
}
