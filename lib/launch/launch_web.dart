import '../web_utils_stub.dart'
    if (dart.library.js_interop) '../web_utils_web.dart';
import 'launch_adapter.dart';

class WebLaunchAdapter implements LaunchAdapter {
  final Uri? webUri;
  final Map<String, dynamic>? hostConfig;
  final Map<String, String> dartDefines;

  const WebLaunchAdapter({
    this.webUri,
    this.hostConfig,
    required this.dartDefines,
  });

  Uri? _resolveUri() {
    if (webUri != null) return webUri;
    try {
      return getCurrentWebUri() ?? Uri.base;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<LaunchInput> readFallback() async {
    final host = hostConfig ?? getWebHostConfigOverrides();
    if (host.isNotEmpty) {
      if (host.length == 1 && host.containsKey('config')) {
        return LaunchInput(config: host['config']);
      }
      if (host.length == 1 && host.containsKey('app') && host['app'] is String) {
        return LaunchInput(app: host['app'] as String);
      }
      return LaunchInput(config: host);
    }
    return parseDefinesInput(dartDefines);
  }

  @override
  Future<LaunchInput> readInvocation() async {
    final uri = _resolveUri();
    if (uri == null) return const LaunchInput();
    return parseUriLaunchInput(uri);
  }
}
