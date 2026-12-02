import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'auth_service.dart';
import 'hella_api.dart';

/// Convierte cualquier excepción en un mensaje corto y legible para el usuario.
/// No hace llamadas al back ni cambia ninguna lógica: solo traduce errores.
String friendlyError(Object e) {
  if (e is ApiException) return e.message;
  if (e is AuthException) return e.message;
  if (e is TimeoutException) {
    return 'El servidor tardó demasiado en responder. Intenta de nuevo.';
  }
  if (e is FormatException || e is TypeError) {
    return 'Respuesta inválida del servidor.';
  }

  final type = e.runtimeType.toString();
  var text = e.toString().trim();

  if (type.contains('SocketException') ||
      type.contains('ClientException') ||
      type.contains('HandshakeException') ||
      type.contains('TlsException') ||
      text.contains('Failed host lookup') ||
      text.contains('Connection refused') ||
      text.contains('Connection reset') ||
      text.contains('Network is unreachable')) {
    return 'No se pudo conectar con el servidor. Revisa tu conexión.';
  }

  if (text.startsWith('Exception: ')) text = text.substring(11).trim();

  // Mensajes internos de Dart: no se los mostramos al usuario.
  final internal = text.isEmpty ||
      text.startsWith("type '") ||
      text.contains('is not a subtype') ||
      text.contains('Null check') ||
      text.contains('NoSuchMethodError') ||
      text.contains('RangeError') ||
      text.contains('StateError') ||
      text.contains("Instance of '");
  return internal ? 'Ocurrió un error inesperado.' : text;
}

/// Convierte filas crudas en objetos ignorando las filas dañadas, para que un
/// solo registro malformado no tumbe toda la pantalla.
List<T> parseRows<T>(Iterable<dynamic> rows, T Function(Map<String, dynamic>) f) {
  final out = <T>[];
  for (final raw in rows) {
    try {
      if (raw is Map) out.add(f(Map<String, dynamic>.from(raw)));
    } catch (e) {
      debugPrint('Fila ignorada por formato inválido: $e');
    }
  }
  return out;
}

/// Captura errores no controlados (Flutter y asíncronos) para que la app
/// nunca se cierre ni muestre la pantalla roja de error.
/// Llámalo UNA vez al inicio de main(), antes de runApp().
void installGlobalErrorHandling() {
  FlutterError.onError = (details) {
    FlutterError.dumpErrorToConsole(details);
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Error no controlado: $error\n$stack');
    return true; // marcado como manejado: no cierra la app
  };

  // Si un widget falla al construirse, se muestra un recuadro discreto
  // en lugar de la pantalla roja / gris.
  ErrorWidget.builder = (details) => Container(
        alignment: Alignment.center,
        color: AppColors.surface,
        padding: const EdgeInsets.all(16),
        child: Text(
          'No se pudo mostrar esta sección.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textMuted),
        ),
      );
}
