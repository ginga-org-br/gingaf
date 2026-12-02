import 'package:shelf/shelf.dart';

import 'remote_device_client.dart';

abstract class CcwsRoutePlugin {
  String get route;
  String get httpMethod;
  Future<Response> handleRequest(Request request);
}

abstract class CcwsEventObserver {
  void onRemoteDeviceRegistered(
    Map<String, dynamic> device,
    RemoteDeviceChannel channel,
  ) {}

  void onRemoteDeviceUnregistered(String handle) {}

  void onContextUpdated(Map<String, dynamic> snapshot) {}

  void onAppContextSaved(String appId, Map<String, dynamic> snapshot) {}
}
