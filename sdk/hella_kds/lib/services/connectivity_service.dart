import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';

class ConnectivityService {
  ConnectivityService._();

  static final ValueNotifier<bool> online = ValueNotifier<bool>(true);
  static Timer? _timer;

  static void start() {
    _timer?.cancel();
    checkNow();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => checkNow());
  }

  static Future<void> checkNow() async {
    bool ok;
    try {
      final r = await InternetAddress.lookup('google.com')
          .timeout(const Duration(seconds: 4));
      ok = r.isNotEmpty && r.first.rawAddress.isNotEmpty;
    } catch (_) {
      ok = false;
    }
    if (online.value != ok) online.value = ok;
  }
}
