import 'dart:math' as math;
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';

class NotificationSound {
  NotificationSound._();

  static final AudioPlayer _player = AudioPlayer();
  static Uint8List? _wav;
  static bool _playing = false;
  static bool _pending = false; // llegó otro pedido mientras sonaba

  // Genera un WAV mono 16-bit: dos "ding-dong" seguidos.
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

  static Future<void> playNewOrder() async {
    // Si ya está sonando, no lo interrumpe: lo repite una vez al terminar.
    if (_playing) {
      _pending = true;
      return;
    }
    _playing = true;
    try {
      _wav ??= _buildChime();
      await _player.play(BytesSource(_wav!), volume: 1.0);
      await _player.onPlayerComplete.first.timeout(const Duration(seconds: 5));
    } catch (_) {
      // Un fallo de audio nunca debe afectar al tablero.
    } finally {
      _playing = false;
    }
    if (_pending) {
      _pending = false;
      await playNewOrder();
    }
  }
}
