import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:isolate';

import 'package:ffi/ffi.dart';

typedef _CreateC = Int32 Function();
typedef _CreateD = int Function();
typedef _SendC = Void Function(Int32, Pointer<Utf8>);
typedef _SendD = void Function(int, Pointer<Utf8>);
typedef _ReceiveC = Pointer<Utf8> Function(Double);
typedef _ReceiveD = Pointer<Utf8> Function(double);
typedef _ExecuteC = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _ExecuteD = Pointer<Utf8> Function(Pointer<Utf8>);

/// Thin dart:ffi binding to TDLib's JSON interface.
class TdNative {
  TdNative._(DynamicLibrary lib)
      : _create = lib.lookupFunction<_CreateC, _CreateD>('td_create_client_id'),
        _send = lib.lookupFunction<_SendC, _SendD>('td_send'),
        _execute = lib.lookupFunction<_ExecuteC, _ExecuteD>('td_execute');

  final _CreateD _create;
  final _SendD _send;
  final _ExecuteD _execute;

  static TdNative? _instance;

  /// Returns null when TDLib is not linked into this build.
  static TdNative? load() {
    if (_instance != null) return _instance;
    try {
      _instance = TdNative._(tdLibrary());
    } catch (_) {
      _instance = null;
    }
    return _instance;
  }

  int createClient() => _create();

  void send(int clientId, Map<String, dynamic> request) {
    final p = jsonEncode(request).toNativeUtf8();
    try {
      _send(clientId, p);
    } finally {
      malloc.free(p);
    }
  }

  Map<String, dynamic>? execute(Map<String, dynamic> request) {
    final p = jsonEncode(request).toNativeUtf8();
    try {
      final r = _execute(p);
      if (r.address == 0) return null;
      return jsonDecode(r.toDartString()) as Map<String, dynamic>;
    } finally {
      malloc.free(p);
    }
  }

  /// td_receive blocks, so it runs forever in its own isolate and streams JSON back.
  static Stream<Map<String, dynamic>> receiveStream() {
    final port = ReceivePort();
    Isolate.spawn(_receiveLoop, port.sendPort);
    return port.map((e) => jsonDecode(e as String) as Map<String, dynamic>).asBroadcastStream();
  }

  static void _receiveLoop(SendPort out) {
    final lib = tdLibrary();
    final receive = lib.lookupFunction<_ReceiveC, _ReceiveD>('td_receive');
    while (true) {
      final r = receive(1.0);
      if (r.address != 0) out.send(r.toDartString());
    }
  }
}


/// iOS links TDLib into the app; Android ships it as libtdjson.so; Windows ships
/// tdjson.dll (plus OpenSSL and zlib) next to inzo.exe.
DynamicLibrary tdLibrary() {
  if (Platform.isAndroid) return DynamicLibrary.open('libtdjson.so');
  if (Platform.isWindows) return DynamicLibrary.open('tdjson.dll');
  return DynamicLibrary.process();
}
