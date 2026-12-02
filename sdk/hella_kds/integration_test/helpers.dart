import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

// ⚠️ Reemplaza "hella_kds" por el campo `name:` de tu pubspec.yaml (en este archivo y en hella_e2e_test.dart).
import 'package:hella_kds/main.dart' as app;
import 'package:hella_kds/services/auth_service.dart';

// ── Configuración (se pasa con --dart-define, ver README-PRUEBAS.md) ─────────
const apiUrl = String.fromEnvironment('API_URL', defaultValue: 'https://hella-i3o7.onrender.com');
const authPrefix = String.fromEnvironment('AUTH_PREFIX', defaultValue: '/api');
const sdkPrefix = String.fromEnvironment('SDK_PREFIX', defaultValue: '/sdk');

const chefEmail = String.fromEnvironment('CHEF_EMAIL');
const chefPassword = String.fromEnvironment('CHEF_PASSWORD');
const clienteEmail = String.fromEnvironment('CLIENTE_EMAIL');
const clientePassword = String.fromEnvironment('CLIENTE_PASSWORD');
const suspendidoEmail = String.fromEnvironment('SUSPENDIDO_EMAIL'); // opcional (RF-05)
const suspendidoPassword = String.fromEnvironment('SUSPENDIDO_PASSWORD');

// Textos del menú lateral. Ajústalos si en tu menú se llaman distinto.
const navMenu = 'Menú';
const navRecetas = 'Recetas';
const navHistorial = 'Historial';

// Render (plan gratis) duerme el servidor: la primera petición puede tardar ~50 s.
const coldStart = Duration(seconds: 90);

// ── Utilidades de UI ─────────────────────────────────────────────────────────

/// Arranca la app desde cero y sin sesión guardada.
Future<void> launchApp(WidgetTester t) async {
  await AuthService.clear();
  AuthService.session.value = null;
  app.main();
  await t.pump(const Duration(seconds: 1));
}

/// Espera (en tiempo real) a que aparezca [f]. No usa pumpAndSettle porque la app
/// tiene animaciones infinitas y un Timer de sondeo cada 15 s.
Future<void> esperar(WidgetTester t, Finder f, {Duration timeout = const Duration(seconds: 20)}) async {
  final limite = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(limite)) {
    await t.pump();
    if (f.evaluate().isNotEmpty) return;
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  throw TestFailure('No apareció a tiempo: $f');
}

/// Escribe en el campo de texto número [campo] (0 = primero de la pantalla).
Future<void> escribir(WidgetTester t, int campo, String texto) async {
  await t.enterText(find.byType(TextField).at(campo), texto);
  await t.pump();
}

Future<void> tocar(WidgetTester t, Finder f) async {
  await t.tap(f);
  await t.pump();
}

/// Navega a una sección del menú lateral de forma robusta (abre el menú si está oculto).
Future<void> irA(WidgetTester t, String etiqueta) async {
  final finder = find.text(etiqueta);
  if (finder.evaluate().isEmpty) {
    // Si la opción no está visible, intenta abrir el menú lateral / drawer
    final menuIcon = find.byIcon(Icons.menu);
    if (menuIcon.evaluate().isNotEmpty) {
      await t.tap(menuIcon.first);
      await t.pump(const Duration(milliseconds: 300));
    }
  }
  await esperar(t, finder.first, timeout: const Duration(seconds: 10));
  await t.tap(finder.first);
  await t.pump();
}

Future<void> loginComoChef(WidgetTester t, {String? email, String? password}) async {
  await esperar(t, find.text('Entrar'));
  await escribir(t, 0, email ?? chefEmail);
  await escribir(t, 1, password ?? chefPassword);
  await tocar(t, find.text('Entrar'));
}

/// Espera a que el tablero de comandas esté en pantalla (el botón «Salir» solo existe ahí).
Future<void> esperarTablero(WidgetTester t) => esperar(t, find.text('Salir'), timeout: coldStart);

/// Texto único para aislar un pedido de prueba con el buscador del tablero.
String zonaUnica(String etiqueta) => 'Zona $etiqueta ${DateTime.now().millisecondsSinceEpoch}';

// ── Utilidades de API (preparan y verifican datos sin pasar por la UI) ───────
final _pedidosCreados = <int>[];
String? _chefTokenCache;

Future<dynamic> _api(String metodo, String ruta, {String? token, Map<String, dynamic>? body}) async {
  final uri = Uri.parse('$apiUrl$ruta');
  final headers = {
    'Content-Type': 'application/json',
    if (token != null) 'Authorization': 'Bearer $token',
  };
  final cuerpo = body == null ? null : jsonEncode(body);
  final http.Response r = switch (metodo) {
    'GET' => await http.get(uri, headers: headers).timeout(coldStart),
    'POST' => await http.post(uri, headers: headers, body: cuerpo).timeout(coldStart),
    'PATCH' => await http.patch(uri, headers: headers, body: cuerpo).timeout(coldStart),
    _ => throw ArgumentError(metodo),
  };
  if (r.statusCode >= 300) throw StateError('$metodo $ruta -> ${r.statusCode} ${r.body}');
  return r.body.isEmpty ? null : jsonDecode(r.body);
}

Future<String> _login(String email, String password) async {
  final d = await _api('POST', '$authPrefix/login', body: {'email': email, 'password': password});
  return d['token'] as String;
}

Future<String> _chefToken() async => _chefTokenCache ??= await _login(chefEmail, chefPassword);

/// Crea un pedido real como cliente (por API) y lo recuerda para limpiarlo al final.
Future<int> crearPedidoApi({required String zona, String prioridad = 'Normal'}) async {
  final token = await _login(clienteEmail, clientePassword);
  final menu = await _api('GET', '$sdkPrefix/cliente/menu') as List;
  if (menu.isEmpty) throw StateError('La BD no tiene platillos disponibles con receta.');
  final d = await _api('POST', '$sdkPrefix/cliente/pedidos', token: token, body: {
    'zona_domicilio': zona,
    'numero_comensales': 2,
    'prioridad': prioridad,
    'items': [
      {'platillo_id': menu.first['platillo_id'], 'cantidad': 1},
    ],
  });
  final id = (d['pedido']['id'] as num).toInt();
  _pedidosCreados.add(id);
  return id;
}

Future<void> cambiarEstadoApi(int id, String estado) async {
  await _api('PATCH', '$sdkPrefix/kds/pedidos/$id/estado', token: await _chefToken(), body: {'estado': estado});
}

/// Estado actual del pedido en el tablero (null si ya no está activo).
Future<String?> estadoActivoApi(int id) async {
  final lista = await _api('GET', '$sdkPrefix/kds/pedidos', token: await _chefToken()) as List;
  for (final p in lista) {
    if ((p['pedido_id'] as num).toInt() == id) return '${p['estado']}';
  }
  return null;
}

Future<bool> enHistorialApi(int id) async {
  final lista = await _api('GET', '$sdkPrefix/kds/historial', token: await _chefToken()) as List;
  return lista.any((h) => (h['pedido_id'] as num).toInt() == id);
}

/// Primer platillo disponible del catálogo (el mismo orden que muestra la pantalla Menú).
Future<Map<String, dynamic>> primerPlatilloDisponibleApi() async {
  final lista = await _api('GET', '$sdkPrefix/platillos') as List;
  final p = lista.firstWhere((x) => x['disponible'] != false && x['disponible'] != 0);
  return {'id': (p['id'] as num).toInt(), 'nombre': '${p['nombre']}'};
}

Future<bool> platilloDisponibleApi(int id) async {
  final lista = await _api('GET', '$sdkPrefix/platillos') as List;
  final p = lista.firstWhere((x) => (x['id'] as num).toInt() == id);
  return p['disponible'] != false && p['disponible'] != 0;
}

Future<void> fijarDisponibilidadApi(int id, bool disponible) async {
  await _api('PATCH', '$sdkPrefix/kds/platillos/$id/toggle', token: await _chefToken(), body: {'disponible': disponible});
}

/// Nombre de un platillo del menú del cliente (siempre tiene receta).
Future<String> platilloConRecetaApi() async {
  final menu = await _api('GET', '$sdkPrefix/cliente/menu') as List;
  return '${menu.first['nombre']}';
}

/// Espera a que una condición asíncrona de la API se cumpla (la UI es optimista y el PATCH tarda).
Future<bool> esperarApi(Future<bool> Function() condicion, {Duration timeout = const Duration(seconds: 15)}) async {
  final limite = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(limite)) {
    if (await condicion()) return true;
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  return false;
}

/// Completa los pedidos de prueba que hayan quedado activos para no ensuciar el tablero.
Future<void> limpiarPedidosDePrueba() async {
  if (_pedidosCreados.isEmpty) return;
  try {
    final token = await _chefToken();
    final activos = await _api('GET', '$sdkPrefix/kds/pedidos', token: token) as List;
    final idsActivos = activos.map((p) => (p['pedido_id'] as num).toInt()).toSet();
    for (final id in _pedidosCreados.where(idsActivos.contains)) {
      await cambiarEstadoApi(id, 'Completado');
    }
  } catch (_) {
    // La limpieza nunca debe tumbar una prueba.
  } finally {
    _pedidosCreados.clear();
  }
}