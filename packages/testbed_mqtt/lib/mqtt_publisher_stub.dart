import 'package:gingacc/gingacc.dart';

class TestbedMqttPublisher {
  final Uri brokerUri;
  final String clientId;

  TestbedMqttPublisher({
    String brokerUrl = defaultTestbedMqttUrl,
    String? clientId,
  })  : brokerUri = Uri.parse(brokerUrl),
        clientId = clientId ?? 'gingaf-ccws-web';

  bool get isConnected => false;
  int get publishedCount => 0;

  Future<void> start() async {}

  void publishJson(
    String topic,
    Map<String, dynamic> payload, {
    bool retain = false,
  }) {}

  Future<void> stop() async {}
}
