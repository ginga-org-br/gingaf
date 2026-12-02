import 'dart:async';

class RemoteWsConnection {
  bool get isOpen => false;

  Stream<dynamic> get stream => const Stream.empty();

  static Future<RemoteWsConnection> connect(String url) {
    throw UnsupportedError('WebSocket is not supported on this platform');
  }

  void send(String data) {}

  Future<void> close() async {}
}
