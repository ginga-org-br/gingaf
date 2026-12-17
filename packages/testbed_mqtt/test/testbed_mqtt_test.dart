import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:gingacc/gingacc.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';
import 'package:testbed_mqtt/testbed_mqtt.dart';

class _CapturedMqttMessage {
  final String topic;
  final Map<String, dynamic> payload;
  _CapturedMqttMessage(this.topic, this.payload);
}

class _FakeMqttBroker {
  late final ServerSocket _server;
  final List<_CapturedMqttMessage> messages = [];
  final StreamController<_CapturedMqttMessage> _controller =
      StreamController<_CapturedMqttMessage>.broadcast();
  int connectCount = 0;

  int get port => _server.port;
  Stream<_CapturedMqttMessage> get onMessage => _controller.stream;

  Future<void> start() async {
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((socket) {
      final buffer = <int>[];
      socket.listen((Uint8List chunk) {
        buffer.addAll(chunk);
        while (buffer.length >= 2) {
          final header = buffer[0];
          final packetType = (header >> 4) & 0x0F;
          var idx = 1;
          var multiplier = 1;
          var remainingLength = 0;
          var completeLength = false;
          while (idx < buffer.length) {
            final encodedByte = buffer[idx++];
            remainingLength += (encodedByte & 0x7F) * multiplier;
            if ((encodedByte & 0x80) == 0) {
              completeLength = true;
              break;
            }
            multiplier *= 128;
          }
          if (!completeLength || buffer.length < idx + remainingLength) {
            break;
          }
          final body = buffer.sublist(idx, idx + remainingLength);
          buffer.removeRange(0, idx + remainingLength);

          if (packetType == 1) {
            connectCount++;
            socket.add(Uint8List.fromList(const [0x20, 0x02, 0x00, 0x00]));
          } else if (packetType == 3) {
            final topicLen = (body[0] << 8) | body[1];
            final topic = utf8.decode(body.sublist(2, 2 + topicLen));
            final payloadStr = utf8.decode(body.sublist(2 + topicLen));
            final decoded =
                Map<String, dynamic>.from(jsonDecode(payloadStr) as Map);
            final captured = _CapturedMqttMessage(topic, decoded);
            messages.add(captured);
            _controller.add(captured);
          } else if (packetType == 12) {
            socket.add(Uint8List.fromList(const [0xD0, 0x00]));
          }
        }
      });
    });
  }

  Future<_CapturedMqttMessage> waitForTopic(
    String topic, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    for (final existing in messages) {
      if (existing.topic == topic) return existing;
    }
    return onMessage
        .firstWhere((m) => m.topic == topic)
        .timeout(timeout);
  }

  Future<void> stop() async {
    await _server.close();
    await _controller.close();
  }
}

void main() {
  group('testbed_mqtt CcwsTestbedMqttBridge', () {
    test('does not connect to broker when bridge is not attached', () async {
      final broker = _FakeMqttBroker();
      await broker.start();
      final cc = GingaCC(
        gingafMode: GingafMode.ccwsOnly,
        config: GingaConfig(mode: GingafMode.ccwsOnly),
      );
      await cc.ccws.start(port: 0, enableSsdp: false);
      try {
        expect(broker.connectCount, equals(0));
      } finally {
        await cc.ccws.stop();
        await broker.stop();
      }
    });

    test(
        'publishes registration, metadata, actions, transitions, and context when attached',
        () async {
      final broker = _FakeMqttBroker();
      await broker.start();
      final cc = GingaCC(
        gingafMode: GingafMode.ccwsOnly,
        config: GingaConfig(
          mode: GingafMode.ccwsOnly,
          testbedMqtt: 'mqtt://127.0.0.1:${broker.port}',
        ),
      );
      final bridge = CcwsTestbedMqttBridge(gingacc: cc);
      await cc.ccws.start(port: 0, enableSsdp: false);
      await bridge.start();
      final baseUrl = 'http://127.0.0.1:${cc.ccws.port}';

      try {
        expect(bridge.isAttached, isTrue);

        final regRes = await http.post(
          Uri.parse('$baseUrl/tv3/remote-device'),
          headers: const {'content-type': 'application/json'},
          body: jsonEncode({
            'deviceClass': 'ncl-360-vr',
            'supportedTypes': ['application/x-ncl360'],
          }),
        );
        expect(regRes.statusCode, equals(200));
        final regBody = jsonDecode(regRes.body) as Map<String, dynamic>;
        final handle = regBody['handle'] as String;

        final regMsg =
            await broker.waitForTopic('aop/ginga/remote-device/registered');
        expect(regMsg.payload['handle'], equals(handle));
        expect(regMsg.payload['deviceClass'], equals('ncl-360-vr'));
        expect(regMsg.payload['devNumber'], equals(1));

        await http.post(
          Uri.parse('$baseUrl/tv3/gingacc/remote-device/$handle/send'),
          headers: const {'content-type': 'application/json'},
          body: jsonEncode({
            'nodeId': 'scene360',
            'appId':
                'http://localhost:8081/media/multidevice/multidevice_vlibras_vr360.ncl',
            'type': 'application/x-ncl360',
            'properties': {'device': 'ncl-360-vr'},
          }),
        );
        await broker.waitForTopic(
          'aop/ginga/multidevice_vlibras_vr360/scene360/nodeMetadata',
        );

        await http.post(
          Uri.parse('$baseUrl/tv3/gingacc/remote-device/$handle/send'),
          headers: const {'content-type': 'application/json'},
          body: jsonEncode({
            'nodeId': 'scene360',
            'appId':
                'http://localhost:8081/media/multidevice/multidevice_vlibras_vr360.ncl',
            'eventType': 'presentation',
            'action': 'start',
          }),
        );
        final stateMsg = await broker.waitForTopic(
          'aop/ginga/multidevice_vlibras_vr360/scene360/presentationEvent/state',
        );
        expect(stateMsg.payload['nodeId'], equals('scene360'));
        expect(stateMsg.payload['state'], equals('occurring'));

        await http.post(
          Uri.parse('$baseUrl/tv3/gingacc/remote-device/$handle/transition'),
          headers: const {'content-type': 'application/json'},
          body: jsonEncode({
            'nodeId': 'scene360',
            'label': 'hotspot1',
            'appId':
                'http://localhost:8081/media/multidevice/multidevice_vlibras_vr360.ncl',
            'eventType': 'view',
            'transition': 'starts',
          }),
        );
        final viewMsg = await broker.waitForTopic(
          'aop/ginga/multidevice_vlibras_vr360/scene360/hotspot1/viewEvent/eventNotification',
        );
        expect(viewMsg.payload['eventType'], equals('view'));
        expect(viewMsg.payload['transition'], equals('starts'));
        expect(viewMsg.payload['label'], equals('hotspot1'));

        await http.put(
          Uri.parse('$baseUrl/tv3/gingacc/app-context/main_switch'),
          headers: const {'content-type': 'application/json'},
          body: jsonEncode({'state': 'occurring'}),
        );
        final appCtxMsg = await broker.waitForTopic(
          'aop/ginga/app-context/main_switch/state',
        );
        expect(appCtxMsg.payload['state'], equals('occurring'));

        await http.delete(Uri.parse('$baseUrl/tv3/remote-device/$handle'));
        final unregMsg =
            await broker.waitForTopic('aop/ginga/remote-device/unregistered');
        expect(unregMsg.payload['handle'], equals(handle));
        expect(unregMsg.payload['devNumber'], equals(0));
      } finally {
        await bridge.stop();
        await cc.ccws.stop();
        await broker.stop();
      }
    });

    test(
        'direct companion MQTT publishing avoids CCWS duplicates and preserves metrics and correlationId',
        () async {
      final broker = _FakeMqttBroker();
      await broker.start();
      final cc = GingaCC(
        gingafMode: GingafMode.ccwsOnly,
        config: GingaConfig(
          mode: GingafMode.ccwsOnly,
          testbedMqtt: 'mqtt://127.0.0.1:${broker.port}',
        ),
      );
      final bridge = CcwsTestbedMqttBridge(gingacc: cc);
      await cc.ccws.start(port: 0, enableSsdp: false);
      await bridge.start();
      final baseUrl = 'http://127.0.0.1:${cc.ccws.port}';
      final companionBridge = CompanionTestbedMqttBridge(
        deviceClass: 'ncl-360-vr',
        brokerUrl: 'mqtt://127.0.0.1:${broker.port}',
      );
      await companionBridge.start();

      try {
        final regRes = await http.post(
          Uri.parse('$baseUrl/tv3/remote-device'),
          headers: const {'content-type': 'application/json'},
          body: jsonEncode({
            'deviceClass': 'ncl-360-vr',
            'supportedTypes': ['application/x-ncl360'],
            'directMqtt': true,
            'metrics': {'mSearchMs': 2.4, 'manifestMs': 4.1},
          }),
        );
        expect(regRes.statusCode, equals(200));
        final handle = (jsonDecode(regRes.body) as Map)['handle'] as String;
        companionBridge.handle = handle;

        final regMsg =
            await broker.waitForTopic('aop/ginga/remote-device/registered');
        expect(regMsg.payload['emitter'], equals('ccws'));
        expect(regMsg.payload['directMqtt'], isTrue);
        expect((regMsg.payload['metrics'] as Map)['mSearchMs'], equals(2.4));

        await http.post(
          Uri.parse('$baseUrl/tv3/gingacc/remote-device/$handle/send'),
          headers: const {'content-type': 'application/json'},
          body: jsonEncode({
            'nodeId': 'scene360',
            'appId': 'multidevice_vlibras_vr360.ncl',
            'eventType': 'presentation',
            'action': 'start',
            'correlationId': 'tc01-s4',
          }),
        );
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(
          broker.messages.where((m) =>
              m.topic ==
              'aop/ginga/multidevice_vlibras_vr360/scene360/presentationEvent/state'),
          isEmpty,
        );

        companionBridge.publishNodeState(
          appId: 'multidevice_vlibras_vr360.ncl',
          nodeId: 'scene360',
          action: 'start',
          correlationId: 'tc01-s4',
        );
        final stateMsg = await broker.waitForTopic(
          'aop/ginga/multidevice_vlibras_vr360/scene360/presentationEvent/state',
        );
        expect(stateMsg.payload['emitter'], equals('companion'));
        expect(stateMsg.payload['correlationId'], equals('tc01-s4'));
        expect(stateMsg.payload['state'], equals('occurring'));

        companionBridge.publishEventNotification(
          appId: 'multidevice_vlibras_vr360.ncl',
          nodeId: 'scene360',
          eventType: 'view',
          transition: 'starts',
          label: 'hotspot1',
          correlationId: 'tc01-s6',
        );
        final viewMsg = await broker.waitForTopic(
          'aop/ginga/multidevice_vlibras_vr360/scene360/hotspot1/viewEvent/eventNotification',
        );
        expect(viewMsg.payload['emitter'], equals('companion'));
        expect(viewMsg.payload['correlationId'], equals('tc01-s6'));
      } finally {
        await companionBridge.stop();
        await bridge.stop();
        await cc.ccws.stop();
        await broker.stop();
      }
    });
  });
}
