import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:gingacc/gingacc.dart';
import 'package:logging/logging.dart';

final _logger = Logger('ginga-testbed-mqtt');

Uri parseTestbedMqttUri(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return Uri.parse(defaultTestbedMqttUrl);
  }
  final normalized =
      trimmed.contains('://') ? trimmed : 'mqtt://$trimmed';
  final uri = Uri.parse(normalized);
  final host = uri.host.isNotEmpty ? uri.host : 'localhost';
  final port = uri.hasPort ? uri.port : 1883;
  return Uri(scheme: 'mqtt', host: host, port: port);
}

class TestbedMqttPublisher {
  final Uri brokerUri;
  final String clientId;
  final Duration reconnectDelay;
  final Duration keepAliveInterval;
  final int maxPendingMessages;

  Socket? _socket;
  StreamSubscription<Uint8List>? _socketSub;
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
        clientId = clientId ?? 'gingaf-ccws-$pid';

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
      final socket = await Socket.connect(
        brokerUri.host,
        brokerUri.port,
        timeout: const Duration(seconds: 3),
      );
      if (!_started) {
        socket.destroy();
        return;
      }
      socket.setOption(SocketOption.tcpNoDelay, true);
      _socket = socket;
      _socketSub = socket.listen(
        _handleIncoming,
        onError: (_) => _handleDisconnect(),
        onDone: _handleDisconnect,
        cancelOnError: true,
      );
      socket.add(_buildConnectPacket(clientId, keepAliveSeconds: 60));
      await socket.flush();
    } catch (e) {
      _logger.warning(
        'Testbed MQTT connection failed (${brokerUri.host}:${brokerUri.port}): $e',
      );
      _scheduleReconnect();
    } finally {
      _connecting = false;
    }
  }

  void _handleIncoming(Uint8List data) {
    if (data.length >= 4 && data[0] == 0x20 && data[1] == 0x02) {
      if (data[3] == 0x00) {
        _connected = true;
        _logger.info(
          'Connected to testbed MQTT broker at mqtt://${brokerUri.host}:${brokerUri.port} (clientId=$clientId)',
        );
        _startPingTimer();
        _flushPending();
      } else {
        _logger.warning('Testbed MQTT CONNACK refused (code=${data[3]})');
        _handleDisconnect();
      }
    }
  }

  void _startPingTimer() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(keepAliveInterval, (_) {
      final sock = _socket;
      if (_connected && sock != null) {
        try {
          sock.add(Uint8List.fromList(const [0xC0, 0x00]));
        } catch (_) {
          _handleDisconnect();
        }
      }
    });
  }

  void _flushPending() {
    final sock = _socket;
    if (!_connected || sock == null) return;
    while (_pendingPackets.isNotEmpty) {
      final pkt = _pendingPackets.removeAt(0);
      try {
        sock.add(pkt);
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
    final sub = _socketSub;
    _socketSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    final sock = _socket;
    _socket = null;
    if (sock != null) {
      try {
        sock.destroy();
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
    if (_connected && sock != null) {
      try {
        sock.add(packet);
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
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    _pendingPackets.clear();
    final sock = _socket;
    _socket = null;
    final sub = _socketSub;
    _socketSub = null;
    _connected = false;
    if (sock != null) {
      try {
        sock.add(Uint8List.fromList(const [0xE0, 0x00]));
        await sock.flush();
      } catch (_) {}
      try {
        await sock.close();
      } catch (_) {}
      sock.destroy();
    }
    if (sub != null) {
      await sub.cancel();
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
