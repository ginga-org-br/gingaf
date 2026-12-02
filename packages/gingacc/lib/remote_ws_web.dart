import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

class RemoteWsConnection {
  final web.WebSocket _socket;
  final StreamController<dynamic> _controller = StreamController<dynamic>();
  bool _closed = false;

  RemoteWsConnection._(this._socket) {
    _socket.addEventListener(
      'message',
      (web.MessageEvent event) {
        if (!_closed && !_controller.isClosed) {
          _controller.add(event.data?.dartify());
        }
      }.toJS,
    );
    _socket.addEventListener(
      'close',
      (web.Event _) {
        if (!_closed) {
          _closed = true;
          if (!_controller.isClosed) {
            _controller.close();
          }
        }
      }.toJS,
    );
    _socket.addEventListener(
      'error',
      (web.Event _) {
        if (!_closed && !_controller.isClosed) {
          _controller.addError(StateError('WebSocket error'));
        }
      }.toJS,
    );
  }

  bool get isOpen => !_closed && _socket.readyState == web.WebSocket.OPEN;

  Stream<dynamic> get stream => _controller.stream;

  static Future<RemoteWsConnection> connect(String url) async {
    final socket = web.WebSocket(url);
    final opened = Completer<void>();

    socket.addEventListener(
      'open',
      (web.Event _) {
        if (!opened.isCompleted) {
          opened.complete();
        }
      }.toJS,
    );
    socket.addEventListener(
      'error',
      (web.Event _) {
        if (!opened.isCompleted) {
          opened.completeError(
            StateError('Failed to connect WebSocket to $url'),
          );
        }
      }.toJS,
    );
    socket.addEventListener(
      'close',
      (web.Event _) {
        if (!opened.isCompleted) {
          opened.completeError(
            StateError('WebSocket closed before open: $url'),
          );
        }
      }.toJS,
    );

    await opened.future;
    return RemoteWsConnection._(socket);
  }

  void send(String data) {
    if (isOpen) {
      _socket.send(data.toJS);
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      _socket.close();
    } catch (_) {}
    if (!_controller.isClosed) {
      await _controller.close();
    }
  }
}
