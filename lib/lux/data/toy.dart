import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Lux1547 v4: connection state of the toy link.
enum ToyStatus { disconnected, connecting, connected, error }

/// Lux1547 v4: the toy link, speaking the Buttplug protocol to an
/// Intiface Central server on the user's own network (which in
/// turn drives Lovense and other toys). Nothing connects until the
/// user enables the link in the toy panel and connects there.
///
/// The transport is a plain websocket carrying JSON message
/// arrays, per the Buttplug spec (message version 3). Vibration is
/// sent as ScalarCmd, falling back to the older VibrateCmd when a
/// device rejects it.
class ToyService extends ChangeNotifier {
  ToyService();

  static const String defaultAddress = 'ws://127.0.0.1:12345';

  ToyStatus status = ToyStatus.disconnected;
  String? error;
  List<String> devices = [];

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  int _nextId = 1;
  int? _deviceIndex;
  bool _scalarRejected = false;
  double _current = 0;
  DateTime _lastSent = DateTime.fromMillisecondsSinceEpoch(0);

  bool get isConnected => status == ToyStatus.connected;

  Future<void> connect(String address) async {
    await disconnect();
    status = ToyStatus.connecting;
    error = null;
    notifyListeners();
    try {
      _channel = WebSocketChannel.connect(Uri.parse(address));
      await _channel!.ready;
      _subscription = _channel!.stream.listen(
        _onMessage,
        onError: (Object e) => _fail('$e'),
        onDone: () {
          if (status != ToyStatus.disconnected) {
            _fail('Connection closed');
          }
        },
      );
      _send('RequestServerInfo', {
        'ClientName': 'Lux1547',
        'MessageVersion': 3,
      });
    } on Object catch (e) {
      _fail('$e');
    }
  }

  Future<void> disconnect() async {
    if (isConnected) {
      try {
        _sendRaw([
          {
            'StopAllDevices': {'Id': _id()},
          },
        ]);
      } on Object {
        // The socket may already be gone; disconnecting anyway.
      }
    }
    await _subscription?.cancel();
    _subscription = null;
    await _channel?.sink.close();
    _channel = null;
    _deviceIndex = null;
    _current = 0;
    if (status != ToyStatus.disconnected) {
      status = ToyStatus.disconnected;
      notifyListeners();
    }
  }

  void _fail(String message) {
    status = ToyStatus.error;
    error = message;
    _deviceIndex = null;
    notifyListeners();
  }

  int _id() => _nextId++;

  void _send(String name, Map<String, dynamic> body) {
    _sendRaw([
      {
        name: {'Id': _id(), ...body},
      },
    ]);
  }

  void _sendRaw(List<Map<String, dynamic>> messages) {
    _channel?.sink.add(jsonEncode(messages));
  }

  void _onMessage(dynamic data) {
    final Object? decoded;
    try {
      decoded = jsonDecode(data as String);
    } on FormatException {
      return;
    }
    if (decoded is! List) return;
    for (final entry in decoded) {
      if (entry is! Map<String, dynamic>) continue;
      for (final MapEntry(:key, :value) in entry.entries) {
        if (value is! Map<String, dynamic>) continue;
        switch (key) {
          case 'ServerInfo':
            _send('RequestDeviceList', {});
            _send('StartScanning', {});
          case 'DeviceList':
            _readDevices(value['Devices']);
          case 'DeviceAdded':
            _readDevices([value]);
          case 'DeviceRemoved':
            if (value['DeviceIndex'] == _deviceIndex) {
              _deviceIndex = null;
              devices = [];
              notifyListeners();
            }
          case 'Error':
            final message = '${value['ErrorMessage'] ?? 'unknown error'}';
            if (message.contains('ScalarCmd')) {
              _scalarRejected = true;
            } else if (status == ToyStatus.connecting) {
              _fail(message);
            }
        }
      }
    }
  }

  void _readDevices(Object? list) {
    if (list is! List) return;
    final names = <String>[];
    int? firstVibrating;
    for (final device in list) {
      if (device is! Map<String, dynamic>) continue;
      final name = device['DeviceName'];
      if (name is String) names.add(name);
      final index = device['DeviceIndex'];
      final messages = device['DeviceMessages'];
      if (index is int && messages is Map<String, dynamic>) {
        final scalar = messages['ScalarCmd'];
        final vibrate = messages['VibrateCmd'];
        final supports =
            (scalar is List && scalar.isNotEmpty) ||
            (vibrate is List && vibrate.isNotEmpty);
        if (supports) firstVibrating ??= index;
      }
    }
    devices = names;
    _deviceIndex = firstVibrating ?? _deviceIndex;
    if (status == ToyStatus.connecting) status = ToyStatus.connected;
    notifyListeners();
  }

  /// Sets the vibration intensity (0–1). Sends are throttled and
  /// de-duplicated; intensity 0 stops the toy.
  void setIntensity(double value) {
    final clamped = value.clamp(0, 1).toDouble();
    if (!isConnected || _deviceIndex == null) return;
    final now = DateTime.now();
    if (clamped == _current &&
        now.difference(_lastSent) < const Duration(seconds: 5)) {
      return;
    }
    if (now.difference(_lastSent) < const Duration(milliseconds: 100) &&
        clamped != 0 &&
        clamped != _current) {
      // Let the newest value win on the next tick instead of
      // flooding the socket during slider drags.
      Timer(const Duration(milliseconds: 110), () => setIntensity(clamped));
      return;
    }
    _current = clamped;
    _lastSent = now;
    if (_scalarRejected) {
      _send('VibrateCmd', {
        'DeviceIndex': _deviceIndex,
        'Speeds': [
          {'Index': 0, 'Speed': clamped},
        ],
      });
    } else {
      _send('ScalarCmd', {
        'DeviceIndex': _deviceIndex,
        'Scalars': [
          {'Index': 0, 'Scalar': clamped, 'ActuatorType': 'Vibrate'},
        ],
      });
    }
  }

  void stop() => setIntensity(0);

  @override
  void dispose() {
    unawaited(disconnect());
    super.dispose();
  }
}
