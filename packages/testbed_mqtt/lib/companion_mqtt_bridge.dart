import 'dart:async';

import 'package:gingacc/gingacc.dart';

import 'mqtt_publisher.dart';

String sanitizeMqttSegment(String? raw, {String fallback = 'default'}) {
  if (raw == null || raw.trim().isEmpty) return fallback;
  final cleaned = raw.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  return cleaned.isEmpty ? fallback : cleaned;
}

String sanitizeMqttDocSegment(String? rawAppId) {
  if (rawAppId == null || rawAppId.trim().isEmpty) return 'default';
  var s = rawAppId.trim();
  final qIdx = s.indexOf('?');
  if (qIdx != -1) s = s.substring(0, qIdx);
  final hIdx = s.indexOf('#');
  if (hIdx != -1) s = s.substring(0, hIdx);
  s = s.replaceAll('\\', '/');
  final slashIdx = s.lastIndexOf('/');
  if (slashIdx != -1 && slashIdx + 1 < s.length) {
    s = s.substring(slashIdx + 1);
  }
  if (s.toLowerCase().endsWith('.ncl')) {
    s = s.substring(0, s.length - 4);
  }
  return sanitizeMqttSegment(s, fallback: 'default');
}

String actionToNclState(String action) {
  switch (action.toLowerCase()) {
    case 'start':
    case 'resume':
      return 'occurring';
    case 'pause':
      return 'paused';
    case 'stop':
    case 'abort':
      return 'sleeping';
    default:
      return action;
  }
}

class CompanionTestbedMqttBridge {
  final String deviceClass;
  final TestbedMqttPublisher publisher;
  String? _handle;
  bool _started = false;

  CompanionTestbedMqttBridge({
    required this.deviceClass,
    String? handle,
    String? brokerUrl,
    TestbedMqttPublisher? publisher,
  })  : _handle = handle,
        publisher = publisher ??
            TestbedMqttPublisher(
              brokerUrl: brokerUrl ?? defaultTestbedMqttUrl,
              clientId:
                  'gingaf-companion-${sanitizeMqttSegment(deviceClass)}-${DateTime.now().millisecondsSinceEpoch.toRadixString(16)}',
            );

  bool get isStarted => _started;
  String? get handle => _handle;

  set handle(String? value) {
    _handle = value;
  }

  Future<void> start() async {
    if (_started) return;
    _started = true;
    await publisher.start();
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    await publisher.stop();
  }

  void publishNodeState({
    required String appId,
    required String nodeId,
    required String action,
    String eventType = 'presentation',
    String? label,
    String? value,
    String? librasGloss,
    String? correlationId,
    Map<String, double?>? metrics,
  }) {
    if (!_started) return;
    final doc = sanitizeMqttDocSegment(appId);
    final safeNode = sanitizeMqttSegment(nodeId, fallback: 'node');
    final safeEventType =
        sanitizeMqttSegment(eventType, fallback: 'presentation');
    final state = actionToNclState(action);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final cleanMetrics = _cleanMetrics(metrics);

    if (safeEventType == 'attribution') {
      publisher.publishJson('aop/ginga/$doc/$safeNode/attributionEvent/state', {
        'emitter': 'companion',
        if (_handle != null && _handle!.isNotEmpty) 'handle': _handle,
        'deviceClass': deviceClass,
        'appId': doc,
        'nodeId': nodeId,
        if (label != null && label.isNotEmpty) 'label': label,
        if (value != null) 'value': value,
        'action': action,
        'state': state,
        if (correlationId != null && correlationId.isNotEmpty)
          'correlationId': correlationId,
        if (cleanMetrics.isNotEmpty) 'metrics': cleanMetrics,
        'timestampMs': nowMs,
      });
      return;
    }

    publisher.publishJson(
      'aop/ginga/$doc/$safeNode/${safeEventType}Event/state',
      {
        'emitter': 'companion',
        if (_handle != null && _handle!.isNotEmpty) 'handle': _handle,
        'deviceClass': deviceClass,
        'appId': doc,
        'nodeId': nodeId,
        'eventType': safeEventType,
        'action': action,
        'state': state,
        if (label != null && label.isNotEmpty) 'label': label,
        if (value != null) 'value': value,
        if (librasGloss != null && librasGloss.isNotEmpty)
          'librasGloss': librasGloss,
        if (correlationId != null && correlationId.isNotEmpty)
          'correlationId': correlationId,
        if (cleanMetrics.isNotEmpty) 'metrics': cleanMetrics,
        'timestampMs': nowMs,
      },
    );
  }

  void publishEventNotification({
    required String appId,
    required String nodeId,
    required String eventType,
    required String transition,
    String? label,
    String? value,
    String? user,
    String? correlationId,
  }) {
    if (!_started) return;
    final doc = sanitizeMqttDocSegment(appId);
    final safeNode = sanitizeMqttSegment(nodeId, fallback: 'node');
    final safeEventType =
        sanitizeMqttSegment(eventType, fallback: 'presentation');
    final safeLabel = label?.trim() ?? '';
    final topic = safeLabel.isNotEmpty
        ? 'aop/ginga/$doc/$safeNode/${sanitizeMqttSegment(safeLabel)}/${safeEventType}Event/eventNotification'
        : 'aop/ginga/$doc/$safeNode/${safeEventType}Event/eventNotification';

    publisher.publishJson(topic, {
      'emitter': 'companion',
      if (_handle != null && _handle!.isNotEmpty) 'handle': _handle,
      'deviceClass': deviceClass,
      'appId': doc,
      'nodeId': nodeId,
      if (safeLabel.isNotEmpty) 'label': safeLabel,
      'eventType': safeEventType,
      'transition': transition,
      if (value != null) 'value': value,
      if (user != null) 'user': user,
      if (correlationId != null && correlationId.isNotEmpty)
        'correlationId': correlationId,
      'timestampMs': DateTime.now().millisecondsSinceEpoch,
    });
  }

  static Map<String, double> _cleanMetrics(Map<String, double?>? raw) {
    if (raw == null || raw.isEmpty) return const {};
    final out = <String, double>{};
    for (final entry in raw.entries) {
      final v = entry.value;
      if (v != null && v.isFinite) {
        out[entry.key] = v;
      }
    }
    return out;
  }
}
