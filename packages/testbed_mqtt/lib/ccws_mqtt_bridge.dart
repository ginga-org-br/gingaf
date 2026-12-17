import 'dart:async';

import 'package:gingacc/gingacc.dart';

import 'companion_mqtt_bridge.dart';
import 'mqtt_publisher.dart';

class CcwsTestbedMqttBridge extends CcwsEventObserver {
  final GingaCC gingacc;
  final TestbedMqttPublisher publisher;
  final Map<String, String> _deviceClassesByHandle = {};
  final Set<String> _directMqttHandles = {};
  final Map<String, Map<String, dynamic>> _nodePropertiesByKey = {};
  final Map<String, StreamSubscription<Map<String, dynamic>>> _deviceSubs = {};
  bool _attached = false;

  CcwsTestbedMqttBridge({
    required this.gingacc,
    String? brokerUrl,
    TestbedMqttPublisher? publisher,
  }) : publisher = publisher ??
            TestbedMqttPublisher(
              brokerUrl:
                  brokerUrl ?? gingacc.config.testbedMqtt ?? defaultTestbedMqttUrl,
            );

  bool get isAttached => _attached;

  Future<void> start() async {
    if (_attached) return;
    _attached = true;
    gingacc.ccws.addObserver(this);
    await publisher.start();
  }

  Future<void> stop() async {
    if (_attached) {
      _attached = false;
      gingacc.ccws.removeObserver(this);
    }
    for (final sub in _deviceSubs.values) {
      await sub.cancel();
    }
    _deviceSubs.clear();
    _deviceClassesByHandle.clear();
    _directMqttHandles.clear();
    _nodePropertiesByKey.clear();
    await publisher.stop();
  }

  @override
  void onRemoteDeviceRegistered(
    Map<String, dynamic> device,
    RemoteDeviceChannel channel,
  ) {
    if (!_attached) return;
    final handle = device['handle']?.toString() ?? channel.deviceId;
    final deviceClass =
        device['deviceClass']?.toString() ?? channel.deviceClass;
    final supportedTypes = (device['supportedTypes'] is List)
        ? (device['supportedTypes'] as List).map((e) => e.toString()).toList()
        : List<String>.from(channel.supportedTypes);
    final isDirectMqtt = device['directMqtt'] == true;
    _deviceClassesByHandle[handle] = deviceClass;
    if (isDirectMqtt) {
      _directMqttHandles.add(handle);
    } else {
      _directMqttHandles.remove(handle);
    }

    final devNumber = gingacc.getRemoteDevicesByClass(deviceClass).length;
    publisher.publishJson('aop/ginga/remote-device/registered', {
      'emitter': 'ccws',
      'handle': handle,
      'deviceClass': deviceClass,
      'supportedTypes': supportedTypes,
      'devNumber': devNumber,
      if (isDirectMqtt) 'directMqtt': true,
      if (device['metrics'] is Map)
        'metrics': Map<String, dynamic>.from(device['metrics'] as Map),
      if (device['wsPort'] is int) 'wsPort': device['wsPort'],
      'timestampMs': DateTime.now().millisecondsSinceEpoch,
    });

    channel.addHostObserver((msg) {
      _publishHostMessage(handle, deviceClass, msg);
    });

    _deviceSubs[handle]?.cancel();
    _deviceSubs[handle] = channel.onDeviceMessage.listen((msg) {
      _publishDeviceMessage(handle, deviceClass, msg);
    });
  }

  @override
  void onRemoteDeviceUnregistered(String handle) {
    final deviceClass = _deviceClassesByHandle.remove(handle);
    _directMqttHandles.remove(handle);
    _deviceSubs.remove(handle)?.cancel();
    _nodePropertiesByKey.removeWhere((k, _) => k.startsWith('$handle::'));
    if (!_attached || deviceClass == null) return;
    publisher.publishJson('aop/ginga/remote-device/unregistered', {
      'emitter': 'ccws',
      'handle': handle,
      'deviceClass': deviceClass,
      'devNumber': gingacc.getRemoteDevicesByClass(deviceClass).length,
      'timestampMs': DateTime.now().millisecondsSinceEpoch,
    });
  }

  @override
  void onContextUpdated(Map<String, dynamic> snapshot) {
    if (!_attached) return;
    final remoteList = snapshot['remoteDevices'];
    publisher.publishJson('aop/ginga/context/state', {
      'emitter': 'ccws',
      'currentUserId': snapshot['currentUserId']?.toString() ?? '',
      'remoteDeviceCount': remoteList is List ? remoteList.length : 0,
      'activeAppContextId': snapshot['activeAppContextId']?.toString() ?? '',
      'timestampMs': DateTime.now().millisecondsSinceEpoch,
    });
  }

  @override
  void onAppContextSaved(String appId, Map<String, dynamic> snapshot) {
    if (!_attached) return;
    final doc = sanitizeMqttDocSegment(appId);
    publisher.publishJson('aop/ginga/app-context/$doc/state', {
      'emitter': 'ccws',
      'appId': doc,
      'state': snapshot['state']?.toString() ?? 'occurring',
      'currentUserId': gingacc.users.currentUserId ?? '',
      'timestampMs': DateTime.now().millisecondsSinceEpoch,
    });
  }

  void _publishHostMessage(
    String handle,
    String deviceClass,
    Map<String, dynamic> msg,
  ) {
    if (!_attached) return;
    final rawNodeId = msg['nodeId']?.toString();
    if (rawNodeId == null || rawNodeId.isEmpty) return;

    final doc = sanitizeMqttDocSegment(msg['appId']?.toString());
    final nodeId = sanitizeMqttSegment(rawNodeId, fallback: 'node');
    final cacheKey = '$handle::$rawNodeId';
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final correlationId = msg['correlationId']?.toString();

    final action = msg['action']?.toString();
    if (action != null && action.isNotEmpty) {
      final eventType = sanitizeMqttSegment(
        msg['eventType']?.toString(),
        fallback: 'presentation',
      );
      final label = msg['label']?.toString();
      final value = msg['value'];
      final cachedProps = _nodePropertiesByKey[cacheKey];

      if (eventType == 'attribution' &&
          label != null &&
          label.isNotEmpty &&
          value != null) {
        final updated = Map<String, dynamic>.from(cachedProps ?? const {});
        updated[label] = value;
        _nodePropertiesByKey[cacheKey] = updated;
      }

      if (_directMqttHandles.contains(handle)) {
        return;
      }

      final state = actionToNclState(action);
      if (eventType == 'attribution') {
        publisher.publishJson('aop/ginga/$doc/$nodeId/attributionEvent/state', {
          'emitter': 'ccws',
          'handle': handle,
          'deviceClass': deviceClass,
          'appId': doc,
          'nodeId': rawNodeId,
          if (label != null && label.isNotEmpty) 'label': label,
          if (value != null) 'value': value.toString(),
          'action': action,
          'state': state,
          if (correlationId != null && correlationId.isNotEmpty)
            'correlationId': correlationId,
          'timestampMs': nowMs,
        });
      } else {
        publisher.publishJson(
          'aop/ginga/$doc/$nodeId/${eventType}Event/state',
          {
            'emitter': 'ccws',
            'handle': handle,
            'deviceClass': deviceClass,
            'appId': doc,
            'nodeId': rawNodeId,
            'eventType': eventType,
            'action': action,
            'state': state,
            if (label != null && label.isNotEmpty) 'label': label,
            if (value != null) 'value': value.toString(),
            if (cachedProps != null && cachedProps['librasGloss'] != null)
              'librasGloss': cachedProps['librasGloss'].toString(),
            if (correlationId != null && correlationId.isNotEmpty)
              'correlationId': correlationId,
            'timestampMs': nowMs,
          },
        );
      }
      return;
    }

    if (msg['properties'] is Map) {
      _nodePropertiesByKey[cacheKey] = Map<String, dynamic>.from(
        msg['properties'] as Map,
      );
    }
    publisher.publishJson('aop/ginga/$doc/$nodeId/nodeMetadata', {
      'emitter': 'ccws',
      'handle': handle,
      'deviceClass': deviceClass,
      'appId': doc,
      'nodeId': rawNodeId,
      if (msg['type'] != null) 'type': msg['type'].toString(),
      if (msg['nodeSrc'] != null) 'nodeSrc': msg['nodeSrc'].toString(),
      if (msg['properties'] is Map)
        'properties': Map<String, dynamic>.from(msg['properties'] as Map),
      if (correlationId != null && correlationId.isNotEmpty)
        'correlationId': correlationId,
      'timestampMs': nowMs,
    });
  }

  void _publishDeviceMessage(
    String handle,
    String deviceClass,
    Map<String, dynamic> msg,
  ) {
    if (!_attached) return;
    if (_directMqttHandles.contains(handle)) return;
    final rawNodeId = msg['nodeId']?.toString();
    if (rawNodeId == null || rawNodeId.isEmpty) return;

    final doc = sanitizeMqttDocSegment(msg['appId']?.toString());
    final nodeId = sanitizeMqttSegment(rawNodeId, fallback: 'node');
    final label = msg['label']?.toString() ?? '';
    final eventType = sanitizeMqttSegment(
      msg['eventType']?.toString(),
      fallback: 'presentation',
    );
    final transition = msg['transition']?.toString() ?? 'starts';
    final correlationId = msg['correlationId']?.toString();

    final topic = label.isNotEmpty
        ? 'aop/ginga/$doc/$nodeId/${sanitizeMqttSegment(label)}/${eventType}Event/eventNotification'
        : 'aop/ginga/$doc/$nodeId/${eventType}Event/eventNotification';

    publisher.publishJson(topic, {
      'emitter': 'ccws',
      'handle': handle,
      'deviceClass': deviceClass,
      'appId': doc,
      'nodeId': rawNodeId,
      if (label.isNotEmpty) 'label': label,
      'eventType': eventType,
      'transition': transition,
      if (msg['value'] != null) 'value': msg['value'].toString(),
      if (msg['user'] != null) 'user': msg['user'].toString(),
      if (correlationId != null && correlationId.isNotEmpty)
        'correlationId': correlationId,
      'timestampMs': DateTime.now().millisecondsSinceEpoch,
    });
  }
}
