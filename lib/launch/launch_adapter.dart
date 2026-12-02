import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:gingacc/gingacc.dart';

import '../web_utils_stub.dart'
    if (dart.library.js_interop) '../web_utils_web.dart';
import 'launch_desktop.dart';
import 'launch_mobile.dart';
import 'launch_web.dart';

const String gingaUsageMessage = '''
Usage: gingaf [options] <APP_OR_CONFIG>

Pass a single target: either an application path/URL or a JSON5 config
(inline {...}, .json/.json5 file, URL, or data: URI). When using config,
set "app" inside the JSON5 object.

Options:
  -h, --help                Show this help message
  -a, --app <path|url|dir>  Application file, URL, or directory
  -c, --config <json5|path> Self-contained JSON5 config, file path, or URL
      --print-config        Print resolved GingaConfig JSON and exit

Compile-time --dart-define keys (mutually exclusive):
  GINGA_CONFIG              Self-contained JSON5 config, file path, or URL
  GINGA_APP                 Application file, URL, or directory

Examples:
  gingaf examples/video.ncl
  gingaf examples/multiuser_profile/ginga_config.json
  gingaf '{mode:"ccwsOnly",port:44642,ssdpPort:1900,testbedMqtt:true}'
  gingaf '{playground:true,app:"examples/video.ncl"}'
''';

typedef GingaLaunchResult = ({
  GingaConfig config,
  bool hasExplicitConfig,
  bool isHelpRequested,
  bool isStandaloneRemoteDevice,
  bool hasNoLaunchTarget,
  bool printConfig,
});

class LaunchInput {
  final String? app;
  final dynamic config;
  final bool printConfig;
  final bool? playgroundRouteDefault;

  const LaunchInput({
    this.app,
    this.config,
    this.printConfig = false,
    this.playgroundRouteDefault,
  });

  bool get hasApp => app != null && app!.trim().isNotEmpty;

  bool get hasConfig =>
      config != null &&
      !(config is String && config.trim().isEmpty) &&
      !(config is Map && config.isEmpty);

  bool get isEmpty => !hasApp && !hasConfig;

  void validateSingleParam() {
    if (hasApp && hasConfig) {
      throw const FormatException(
        'Pass either app or config, not both; when using config, set "app" inside it.',
      );
    }
  }
}

abstract class LaunchAdapter {
  Future<LaunchInput> readFallback();
  Future<LaunchInput> readInvocation();
}

bool isHelpRequested(List<String> args) {
  return args.any((a) => a == '-h' || a == '--help');
}

bool isConfigTarget(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return false;
  if (trimmed.startsWith('{') ||
      trimmed.startsWith('[') ||
      trimmed.startsWith('data:')) {
    return true;
  }
  final pathOnly = trimmed.split('?').first.split('#').first.toLowerCase();
  return pathOnly.endsWith('.json') || pathOnly.endsWith('.json5');
}

Map<String, String> readCompileTimeDefines() {
  const cfg = String.fromEnvironment('GINGA_CONFIG');
  const app = String.fromEnvironment('GINGA_APP');
  return <String, String>{
    if (cfg.isNotEmpty) 'GINGA_CONFIG': cfg,
    if (app.isNotEmpty) 'GINGA_APP': app,
  };
}

LaunchInput parseDefinesInput(Map<String, String> defines) {
  final cfg = defines['GINGA_CONFIG']?.trim();
  final app = defines['GINGA_APP']?.trim();
  final input = LaunchInput(
    app: (app != null && app.isNotEmpty) ? app : null,
    config: (cfg != null && cfg.isNotEmpty) ? cfg : null,
  );
  input.validateSingleParam();
  return input;
}

LaunchInput parseUriLaunchInput(Uri uri) {
  bool? playgroundDefault;
  final cleanPath = uri.path.replaceAll(RegExp(r'/index\.html$'), '');
  if (uri.path.contains('/playground')) {
    playgroundDefault = true;
  } else if (cleanPath.endsWith('/gingaf') ||
      cleanPath.endsWith('/gingaf/') ||
      cleanPath.endsWith('/player') ||
      cleanPath.endsWith('/player/')) {
    playgroundDefault = false;
  }

  String? app;
  String? config;
  for (final entry in uri.queryParameters.entries) {
    final key = entry.key;
    final val = entry.value.trim();
    if (key == 'config') {
      if (val.isNotEmpty) config = val;
    } else if (key == 'app') {
      if (val.isNotEmpty) app = val;
    } else {
      throw FormatException(
        "Unsupported query parameter '$key'. Use either 'app' or JSON5 'config'.",
      );
    }
  }

  final input = LaunchInput(
    app: app,
    config: config,
    playgroundRouteDefault: playgroundDefault,
  );
  input.validateSingleParam();
  return input;
}

bool _detectMobilePlatform() {
  if (kIsWeb) return false;
  try {
    return Platform.isAndroid || Platform.isIOS;
  } catch (_) {
    return false;
  }
}

Future<GingaLaunchResult> resolveGingaConfig({
  GingaCC? gingacc,
  List<String> args = const [],
  Map<String, String>? dartDefines,
  Uri? webUri,
  Map<String, dynamic>? hostOverrides,
  Map<String, dynamic>? mobileLaunch,
  String? bundledConfigJson,
  bool? isWeb,
  bool? isMobile,
  LaunchAdapter? adapter,
}) async {
  final cc = gingacc ?? GingaCC();
  final effectiveIsWeb = isWeb ?? kIsWeb;
  final effectiveIsMobile =
      isMobile ?? (!effectiveIsWeb && _detectMobilePlatform());

  if (!effectiveIsWeb && isHelpRequested(args)) {
    return (
      config: cc.config,
      hasExplicitConfig: false,
      isHelpRequested: true,
      isStandaloneRemoteDevice: false,
      hasNoLaunchTarget: false,
      printConfig: false,
    );
  }

  final defines = dartDefines ?? readCompileTimeDefines();
  final LaunchAdapter effectiveAdapter;
  if (adapter != null) {
    effectiveAdapter = adapter;
  } else if (effectiveIsWeb) {
    effectiveAdapter = WebLaunchAdapter(
      webUri: webUri,
      hostConfig: hostOverrides,
      dartDefines: defines,
    );
  } else if (effectiveIsMobile) {
    effectiveAdapter = MobileLaunchAdapter(
      dartDefines: defines,
      mobileLaunch: mobileLaunch,
      bundledConfigJson: bundledConfigJson,
    );
  } else {
    effectiveAdapter = DesktopLaunchAdapter(
      args: args,
      dartDefines: defines,
    );
  }

  final invocation = await effectiveAdapter.readInvocation();
  invocation.validateSingleParam();
  final fallback = await effectiveAdapter.readFallback();
  fallback.validateSingleParam();

  final chosen = !invocation.isEmpty ? invocation : fallback;
  final playgroundRouteDefault =
      invocation.playgroundRouteDefault ?? fallback.playgroundRouteDefault;
  final printConfig = invocation.printConfig || fallback.printConfig;

  GingaConfig cfg;
  bool hasExplicitConfig = false;

  if (chosen.hasConfig) {
    hasExplicitConfig = true;
    final rawConfig = chosen.config;
    final Map<String, dynamic> decodedMap;
    if (rawConfig is Map) {
      decodedMap = GingaConfig.normalizeLayerMap(rawConfig);
    } else if (rawConfig is String) {
      decodedMap = await GingaConfig.decodeJsonToMap(
        rawConfig,
        gingacc: cc,
      );
    } else {
      throw FormatException('Invalid config value: $rawConfig');
    }
    if (playgroundRouteDefault != null &&
        !decodedMap.containsKey('playground')) {
      decodedMap['playground'] = playgroundRouteDefault;
    }
    final parsed = await GingaConfig.fromMap(decodedMap, gingacc: cc);
    if (parsed.app != null && parsed.app!.trim().isNotEmpty) {
      cfg = await cc.loadConfig(parsed, parsed.app);
    } else {
      cc.config = parsed;
      cfg = parsed;
    }
  } else if (chosen.hasApp) {
    final loaded = await cc.loadConfig(null, chosen.app);
    if (playgroundRouteDefault != null && !loaded.playground && playgroundRouteDefault) {
      cfg = loaded.copyWith(playground: true);
      cc.config = cfg;
    } else {
      cfg = loaded;
    }
  } else if (playgroundRouteDefault == true) {
    cfg = GingaConfig(playground: true);
    cc.config = cfg;
  } else {
    cfg = cc.config;
  }

  final hasApp = cfg.app != null && cfg.app!.trim().isNotEmpty;
  final hasRemoteDevice =
      cfg.remoteDevice != null && cfg.remoteDevice!.trim().isNotEmpty;

  final isStandaloneRemoteDevice = cfg.mode == GingafMode.remoteDevice ||
      (cfg.mode == GingafMode.appWithCcws &&
          !cfg.playground &&
          !hasApp &&
          hasRemoteDevice);

  final bool hasNoLaunchTarget;
  if (cfg.mode == GingafMode.ccwsOnly || cfg.mode == GingafMode.discoveryOnly) {
    hasNoLaunchTarget = false;
  } else if (cfg.mode == GingafMode.remoteDevice) {
    hasNoLaunchTarget = !hasRemoteDevice;
  } else {
    hasNoLaunchTarget = !cfg.playground &&
        !hasApp &&
        !hasExplicitConfig &&
        !isStandaloneRemoteDevice;
  }

  return (
    config: cfg,
    hasExplicitConfig: hasExplicitConfig,
    isHelpRequested: false,
    isStandaloneRemoteDevice: isStandaloneRemoteDevice,
    hasNoLaunchTarget: hasNoLaunchTarget,
    printConfig: printConfig,
  );
}
