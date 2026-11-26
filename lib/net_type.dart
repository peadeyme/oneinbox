import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

/// Wi-Fi or mobile data right now (for auto-download "Wi-Fi only").
class NetType {
  static bool wifi = true;
  static StreamSubscription<List<ConnectivityResult>>? _sub;

  static Future<void> init() async {
    try {
      wifi = _isWifi(await Connectivity().checkConnectivity());
      _sub ??= Connectivity().onConnectivityChanged.listen((r) => wifi = _isWifi(r));
    } catch (_) {}
  }

  static bool _isWifi(List<ConnectivityResult> r) => r.contains(ConnectivityResult.wifi) || r.contains(ConnectivityResult.ethernet);
}
