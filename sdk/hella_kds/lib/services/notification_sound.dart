import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Sonido de "nuevo pedido".
///
/// Cambios respecto a la versión anterior:
///  - El WAV se escribe a un archivo temporal y se reproduce con
///    `DeviceFileSource` (lo más fiable en Android TV). `BytesSource` queda
///    como respaldo.
///  - Se configura el AudioContext (uso "media", foco transitorio) para que
///    el sistema no silencie el audio.
///  - La suscripción a "terminó de sonar" se hace ANTES de reproducir.
///  - Los errores ya NO se tragan en silencio: se imprimen con debugPrint
///    (búscalos en logcat con el filtro "NotificationSound").
class NotificationSound {
  NotificationSound._();

  static AudioPlayer? _player;
  static Uint8List? _wav;
  static String? _path;
  static bool _playing = false;
  static bool _pending = false; // llegó otro pedido mientras sonaba

  // ── Generación del WAV (mono, 16 bit): dos "ding-dong" ──────────────
  static Uint8List _buildChime() {
    const rate = 22050;
    final samples = <int>[];

    void tone(double freq, double secs) {
      final n = (rate * secs).toInt();
      for (var i = 0; i < n; i++) {
        final fadeIn = i / (rate * 0.01);
        final fadeOut = (n - i) / (rate * 0.04);
        final env = math.min(1.0, math.min(fadeIn, fadeOut));
        final v = math.sin(2 * math.pi * freq * i / rate) * env * 0.8;
        samples.add((v * 32767).toInt());
      }
    }

    void silence(double secs) {
      samples.addAll(List.filled((rate * secs).toInt(), 0));
    }

    tone(880, 0.18);
    tone(1175, 0.30);
    silence(0.18);
    tone(880, 0.18);
    tone(1175, 0.30);

    final dataLen = samples.length * 2;
    final b = ByteData(44 + dataLen);
    void str(int o, String s) {
      for (var i = 0; i < s.length; i++) {
        b.setUint8(o + i, s.codeUnitAt(i));
      }
    }

    str(0, 'RIFF');
    b.setUint32(4, 36 + dataLen, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    b.setUint32(16, 16, Endian.little);
    b.setUint16(20, 1, Endian.little); // PCM
    b.setUint16(22, 1, Endian.little); // mono
    b.setUint32(24, rate, Endian.little);
    b.setUint32(28, rate * 2, Endian.little);
    b.setUint16(32, 2, Endian.little);
    b.setUint16(34, 16, Endian.little);
    str(36, 'data');
    b.setUint32(40, dataLen, Endian.little);
    for (var i = 0; i < samples.length; i++) {
      b.setInt16(44 + i * 2, samples[i], Endian.little);
    }
    return b.buffer.asUint8List();
  }

  // ── Preparación (una sola vez) ──────────────────────────────────────
  static Future<AudioPlayer> _ensurePlayer() async {
    final existing = _player;
    if (existing != null) return existing;

    _wav ??= _buildChime();

    // Archivo temporal con el WAV.
    if (_path == null) {
      try {
        final f = File('${Directory.systemTemp.path}/hella_new_order.wav');
        await f.writeAsBytes(_wav!, flush: true);
        _path = f.path;
      } catch (e) {
        debugPrint('[NotificationSound] no se pudo escribir el WAV: $e');
      }
    }

    final p = AudioPlayer();
    await p.setReleaseMode(ReleaseMode.stop);
    try {
      await p.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            usageType: AndroidUsageType.media,
            contentType: AndroidContentType.sonification,
            audioFocus: AndroidAudioFocus.gainTransientMayDuck,
          ),
        ),
      );
    } catch (e) {
      debugPrint('[NotificationSound] setAudioContext falló: $e');
    }
    _player = p;
    return p;
  }

  static Future<void> _playSource(AudioPlayer p, Source src) async {
    final done = Completer<void>();
    final sub = p.onPlayerComplete.listen((_) {
      if (!done.isCompleted) done.complete();
    });
    try {
      await p.stop();
      await p.setVolume(1.0);
      await p.play(src);
      await done.future.timeout(const Duration(seconds: 6));
    } on TimeoutException {
      // Sonó pero no llegó el evento de fin: no es un error.
    } finally {
      await sub.cancel();
    }
  }

  // ── API pública ─────────────────────────────────────────────────────
  static Future<void> playNewOrder() async {
    // Si ya está sonando, no lo interrumpe: lo repite una vez al terminar.
    if (_playing) {
      _pending = true;
      return;
    }
    _playing = true;
    try {
      final p = await _ensurePlayer();

      var ok = false;
      if (_path != null) {
        try {
          await _playSource(p, DeviceFileSource(_path!));
          ok = true;
        } catch (e) {
          debugPrint('[NotificationSound] DeviceFileSource falló: $e');
        }
      }
      if (!ok) {
        try {
          await _playSource(p, BytesSource(_wav!));
        } catch (e) {
          debugPrint('[NotificationSound] BytesSource falló: $e');
          // Recrea el reproductor en el siguiente intento.
          try {
            await p.dispose();
          } catch (_) {}
          _player = null;
        }
      }
    } catch (e, st) {
      // Un fallo de audio nunca debe afectar al tablero, pero sí se registra.
      debugPrint('[NotificationSound] error: $e\n$st');
      _player = null;
    } finally {
      _playing = false;
    }

    if (_pending) {
      _pending = false;
      await playNewOrder();
    }
  }

  /// Para probar el sonido desde un botón (p. ej. en Ajustes).
  static Future<void> test() => playNewOrder();
}
