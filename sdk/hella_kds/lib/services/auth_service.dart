import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const kApiHost = 'https://hella-i3o7.onrender.com';

// Render (plan gratis) puede dormir el servidor.
// La primera petición puede tardar aproximadamente 50 segundos.
const _timeout = Duration(seconds: 60);

class AuthException implements Exception {
  AuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

class AuthSession {
  const AuthSession({
    required this.token,
    required this.role,
    this.name,
    this.email,
  });

  final String token;
  final String role;
  final String? name;
  final String? email;

  bool get isChef => role.trim().toLowerCase() == 'chef';

  // ID del usuario desde el claim "id" del JWT.
  int? get chefId => AuthService.idFromToken(token);
}

class AuthService {
  static const _kToken = 'token';
  static const _kRole = 'userRole';
  static const _kName = 'userName';
  static const _kEmail = 'userEmail';
  static const _kChefId = 'chefId';

  // Sesión actual. Null = no hay sesión.
  static final ValueNotifier<AuthSession?> session =
      ValueNotifier<AuthSession?>(null);

  // ── Sesión guardada ─────────────────────────────────────

  static Future<AuthSession?> load() async {
    try {
      final p = await SharedPreferences.getInstance();

      final token = p.getString(_kToken);
      final role = p.getString(_kRole);

      if (token == null || token.isEmpty || role == null || role.isEmpty) {
        return null;
      }

      return AuthSession(
        token: token,
        role: role,
        name: p.getString(_kName),
        email: p.getString(_kEmail),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(AuthSession s) async {
    // Primero en memoria.
    session.value = s;

    try {
      final p = await SharedPreferences.getInstance();

      await p.setString(_kToken, s.token);
      await p.setString(_kRole, s.role);

      if (s.name != null) {
        await p.setString(_kName, s.name!);
      } else {
        await p.remove(_kName);
      }

      if (s.email != null) {
        await p.setString(_kEmail, s.email!);
      } else {
        await p.remove(_kEmail);
      }
    } catch (_) {}
  }

  static Future<void> clear() async {
    session.value = null;

    try {
      final p = await SharedPreferences.getInstance();

      await p.remove(_kToken);
      await p.remove(_kRole);
      await p.remove(_kName);
      await p.remove(_kEmail);
      await p.remove(_kChefId);
    } catch (_) {}
  }

  // ── Login (POST /api/login) ─────────────────────────────

  static Future<AuthSession> login(
    String email,
    String password,
  ) async {
    http.Response r;

    try {
      r = await http
          .post(
            Uri.parse('$kApiHost/api/login'),
            headers: {
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'email': email,
              'password': password,
            }),
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw AuthException(
        'El servidor tardó demasiado en responder. Intenta de nuevo.',
      );
    } catch (_) {
      throw AuthException(
        'No se pudo conectar con el servidor.',
      );
    }

    Map<String, dynamic>? data;

    try {
      final decoded = jsonDecode(r.body);

      if (decoded is Map<String, dynamic>) {
        data = decoded;
      }
    } catch (_) {}

    if (r.statusCode < 200 || r.statusCode >= 300) {
      final err = data?['error'];

      if (err != null) {
        throw AuthException('$err');
      }

      if (r.statusCode >= 500) {
        throw AuthException(
          'El servidor no está disponible. Intenta en unos segundos.',
        );
      }

      throw AuthException('Error ${r.statusCode}');
    }

    final token = data?['token'];
    final rol = data?['rol'];

    if (data == null || token is! String || token.isEmpty || rol is! String) {
      throw AuthException(
        'Respuesta inválida del servidor.',
      );
    }

    final nombre = data['nombre'];
    final correo = data['email'];

    final nueva = AuthSession(
      token: token,
      role: rol,
      name: nombre is String ? nombre : null,
      email: correo is String ? correo : null,
    );

    if (!nueva.isChef) {
      throw AuthException(
        'Acceso restringido: solo el rol Chef puede entrar a cocina.',
      );
    }

    if (nueva.chefId == null) {
      throw AuthException(
        'El token no incluye el id del usuario.',
      );
    }

    await save(nueva);

    return nueva;
  }

  // ── ID del usuario desde el JWT ────────────────────────

  static int? idFromToken(String token) {
    try {
      final parts = token.split('.');

      if (parts.length != 3) {
        return null;
      }

      final payload = utf8.decode(
        base64Url.decode(
          base64Url.normalize(parts[1]),
        ),
      );

      final decoded = jsonDecode(payload);

      if (decoded is! Map) {
        return null;
      }

      final value = decoded['id'];

      if (value is num) {
        return value.toInt();
      }

      if (value is String) {
        return int.tryParse(value);
      }
    } catch (_) {}

    return null;
  }
}
