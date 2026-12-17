import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:gingacc/gingacc.dart';
import 'package:logging/logging.dart';
import 'package:web/web.dart' as web;

final _logger = Logger('ginga-testbed-mqtt-web');

Uri parseTestbedMqttUri(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    final host = Uri.base.host.isNotEmpty ? Uri.base.host : 'localhost';
    final scheme = Uri.base.scheme == 'https' ? 'wss' : 'ws';
    return Uri(scheme: scheme, host: host, port: 8080, path: '/mqtt');
  }
  final normalized = trimmed.contains('://') ? trimmed : 'ws://$trimmed';
  final uri = Uri.parse(normalized);
  final host = uri.host.isNotEmpty ? uri.host : 'localhost';
  if (uri.scheme == 'mqtt' || uri.scheme == 'tcp') {
    return Uri(scheme: 'ws', host: host, port: 8080, path: '/mqtt');
  }
  final scheme = (uri.scheme == 'wss' || uri.scheme == 'https') ? 'wss' : 'ws';
  final port = uri.hasPort ? uri.port : (scheme == 'wss' ? 443 : 8080);
  final path = uri.path.isNotEmpty ? uri.path : '/mqtt';
  return Uri(scheme: scheme, host: host, port: port, path: path);
}

class TestbedMqttPublisher {
  final Uri brokerUri;
  final String clientId;
  final Duration reconnectDelay;
  final Duration keepAliveInterval;
  final int maxPendingMessages;

  web.WebSocket? _socket;
  Timer? _reconnectTimer;
  Timer? _pingTimer;
  bool _started = false;
  bool _connecting = false;
  bool _connected = false;
  int _publishedCount = 0;
  final List<Uint8List> _pendingPackets = <Uint8List>[];

  TestbedMqttPublisher({
    String brokerUrl = defaultTestbedMqttUrl,
    String? clientId,
    this.reconnectDelay = const Duration(seconds: 2),
    this.keepAliveInterval = const Duration(seconds: 30),
    this.maxPendingMessages = 128,
  })  : brokerUri = parseTestbedMqttUri(brokerUrl),
        clientId = clientId ??
            'gingaf-web-${DateTime.now().millisecondsSinceEpoch.toRadixString(16)}';

  bool get isConnected => _connected;
  int get publishedCount => _publishedCount;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    await _connect();
  }

  Future<void> _connect() async {
    if (!_started || _connecting || _connected) return;
    _connecting = true;
    try {
      final socket = web.WebSocket(brokerUri.toString(), 'mqtt'.toJS);
      socket.binaryType = 'arraybuffer';
      _socket = socket;

      socket.addEventListener(
        'open',
        (web.Event _) {
          if (!_started || _socket != socket) return;
          _connecting = false;
          socket.send(_buildConnectPacket(clientId, keepAliveSeconds: 60).toJS);
        }.toJS,
      );

      socket.addEventListener(
        'message',
        (web.MessageEvent event) {
          if (_socket != socket) return;
          final raw = event.data;
          if (raw != null && raw.isA<JSArrayBuffer>()) {
            final bytes = (raw as JSArrayBuffer).toDart.asUint8List();
            _handleIncoming(bytes);
          }
        }.toJS,
      );

      socket.addEventListener(
        'error',
        (web.Event _) {
          if (_socket != socket) return;
          _connecting = false;
          _handleDisconnect();
        }.toJS,
      );

      socket.addEventListener(
        'close',
        (web.Event _) {
          if (_socket != socket) return;
          _connecting = false;
          _handleDisconnect();
        }.toJS,
      );
    } catch (e) {
      _connecting = false;
      _logger.warning('Web MQTT connection failed ($brokerUri): $e');
      _scheduleReconnect();
    }
  }

  void _handleIncoming(Uint8List data) {
    if (data.length >= 4 && data[0] == 0x20 && data[1] == 0x02) {
      if (data[3] == 0x00) {
        _connected = true;
        _startPingTimer();
        _flushPending();
      } else {
        _handleDisconnect();
      }
    }
  }

  void _startPingTimer() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(keepAliveInterval, (_) {
      final sock = _socket;
      if (_connected && sock != null && sock.readyState == web.WebSocket.OPEN) {
        try {
          sock.send(Uint8List.fromList(const [0xC0, 0x00]).toJS);
        } catch (_) {
          _handleDisconnect();
        }
      }
    });
  }

  void _flushPending() {
    final sock = _socket;
    if (!_connected || sock == null || sock.readyState != web.WebSocket.OPEN) {
      return;
    }
    while (_pendingPackets.isNotEmpty) {
      final pkt = _pendingPackets.removeAt(0);
      try {
        sock.send(pkt.toJS);
        _publishedCount++;
      } catch (_) {
        _pendingPackets.insert(0, pkt);
        _handleDisconnect();
        return;
      }
    }
  }

  void _handleDisconnect() {
    _connected = false;
    _pingTimer?.cancel();
    _pingTimer = null;
    final sock = _socket;
    _socket = null;
    if (sock != null) {
      try {
        sock.close();
      } catch (_) {}
    }
    if (_started) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (!_started) return;
    if (_reconnectTimer?.isActive ?? false) return;
    _reconnectTimer = Timer(reconnectDelay, () {
      unawaited(_connect());
    });
  }

  void publishJson(
    String topic,
    Map<String, dynamic> payload, {
    bool retain = false,
  }) {
    if (!_started) return;
    final packet = _buildPublishPacket(
      topic,
      jsonEncode(payload),
      retain: retain,
    );
    final sock = _socket;
    if (_connected && sock != null && sock.readyState == web.WebSocket.OPEN) {
      try {
        sock.send(packet.toJS);
        _publishedCount++;
        return;
      } catch (_) {
        _handleDisconnect();
      }
    }
    if (_pendingPackets.length >= maxPendingMessages) {
      _pendingPackets.removeAt(0);
    }
    _pendingPackets.add(packet);
    if (!_connecting && !(_reconnectTimer?.isActive ?? false)) {
      unawaited(_connect());
    }
  }

  Future<void> stop() async {
    _started = false;
    _connecting = false;
    _connected = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    _pendingPackets.clear();
    final sock = _socket;
    _socket = null;
    if (sock != null) {
      try {
        if (sock.readyState == web.WebSocket.OPEN) {
          sock.send(Uint8List.fromList(const [0xE0, 0x00]).toJS);
        }
        sock.close();
      } catch (_) {}
    }
  }

  static List<int> _encodeRemainingLength(int length) {
    final out = <int>[];
    var x = length;
    do {
      var byte = x % 128;
      x ~/= 128;
      if (x > 0) {
        byte |= 0x80;
      }
      out.add(byte);
    } while (x > 0);
    return out;
  }

  static List<int> _encodeUtf8String(String value) {
    final bytes = utf8.encode(value);
    return <int>[
      (bytes.length >> 8) & 0xFF,
      bytes.length & 0xFF,
      ...bytes,
    ];
  }

  static Uint8List _buildConnectPacket(
    String clientId, {
    int keepAliveSeconds = 60,
  }) {
    final variableHeader = <int>[
      ..._encodeUtf8String('MQTT'),
      0x04,
      0x02,
      (keepAliveSeconds >> 8) & 0xFF,
      keepAliveSeconds & 0xFF,
    ];
    final payload = _encodeUtf8String(clientId);
    final remainingLength = variableHeader.length + payload.length;
    return Uint8List.fromList(<int>[
      0x10,
      ..._encodeRemainingLength(remainingLength),
      ...variableHeader,
      ...payload,
    ]);
  }

  static Uint8List _buildPublishPacket(
    String topic,
    String jsonPayload, {
    bool retain = false,
  }) {
    final topicField = _encodeUtf8String(topic);
    final payloadBytes = utf8.encode(jsonPayload);
    final remainingLength = topicField.length + payloadBytes.length;
    final headerByte = retain ? 0x31 : 0x30;
    return Uint8List.fromList(<int>[
      headerByte,
      ..._encodeRemainingLength(remainingLength),
      ...topicField,
      ...payloadBytes,
    ]);
  }
}
