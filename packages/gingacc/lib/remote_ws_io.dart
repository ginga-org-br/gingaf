import 'dart:async';
import 'dart:io';

class RemoteWsConnection {
  final WebSocket _socket;

  RemoteWsConnection._(this._socket);

  bool get isOpen => _socket.readyState == WebSocket.open;

  Stream<dynamic> get stream => _socket;

  static Future<RemoteWsConnection> connect(String url) async {
    final socket = await WebSocket.connect(url);
    return RemoteWsConnection._(socket);
  }

  void send(String data) {
    if (isOpen) {
      _socket.add(data);
    }
  }

  Future<void> close() async {
    await _socket.close();
  }
}
