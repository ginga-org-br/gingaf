import 'package:flutter/services.dart';

import 'launch_adapter.dart';

class MobileLaunchAdapter implements LaunchAdapter {
  static const MethodChannel _channel = MethodChannel('gingaf/launch');

  final Map<String, String> dartDefines;
  final Map<String, dynamic>? mobileLaunch;
  final String? bundledConfigJson;

  const MobileLaunchAdapter({
    required this.dartDefines,
    this.mobileLaunch,
    this.bundledConfigJson,
  });

  @override
  Future<LaunchInput> readFallback() async {
    final fromDefines = parseDefinesInput(dartDefines);
    if (!fromDefines.isEmpty) return fromDefines;

    if (bundledConfigJson != null && bundledConfigJson!.trim().isNotEmpty) {
      return LaunchInput(config: bundledConfigJson);
    }

    try {
      final raw = await rootBundle.loadString('assets/ginga_config.json');
      if (raw.trim().isNotEmpty) {
        return LaunchInput(config: raw);
      }
    } catch (_) {}
    return const LaunchInput();
  }

  @override
  Future<LaunchInput> readInvocation() async {
    Map<String, dynamic>? payload = mobileLaunch;
    if (payload == null) {
      try {
        payload = await _channel.invokeMapMethod<String, dynamic>(
          'getInitialLaunch',
        );
      } catch (_) {
        payload = null;
      }
    }
    if (payload == null || payload.isEmpty) {
      return const LaunchInput();
    }

    final rawConfig = payload['GINGA_CONFIG'] ?? payload['config'];
    final rawApp = payload['GINGA_APP'] ?? payload['app'];
    final rawUri = payload['uri']?.toString().trim();

    if ((rawConfig != null && rawConfig.toString().trim().isNotEmpty) ||
        (rawApp != null && rawApp.toString().trim().isNotEmpty)) {
      final input = LaunchInput(
        app: rawApp?.toString().trim(),
        config: rawConfig,
      );
      input.validateSingleParam();
      return input;
    }

    if (rawUri != null && rawUri.isNotEmpty) {
      return parseUriLaunchInput(Uri.parse(rawUri));
    }

    return const LaunchInput();
  }
}
