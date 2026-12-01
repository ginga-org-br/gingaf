import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:gingacc/gingacc.dart';

import 'web_utils_stub.dart' if (dart.library.js_interop) 'web_utils_web.dart';

export 'arg_parsers.dart';

const String gingaUsageMessage = '''
Usage: gingaf [options] [APP_OR_DIR] [CONFIG_FILE]

Options:
  -h, --help                         Show this help message
  -c, --config <path|json>           Path, URL, or inline JSON config
  -a, --app <path|dir>               Application file, URL, or folder
  -p, --playground[=<true|false>]    Enable or disable playground mode
      --ccws[=<true|false>]          Enable or disable CCWS server
  -b, --breakpoints <n,n>            Comma-separated line breakpoints
      --bounds <l,t,w,h>             Graphic plane bounds
      --variables <json|k=v>         System/user variables (JSON or k=v)
  -D <k=v>                           Define a single variable
      --users <path|json>            Users JSON file, URL, or inline JSON
      --mainAv <path>                Main AV stream URL or file path
      --startMainAv[=<true|false>]   Start main AV automatically
      --remoteDevices <c,c>          Comma-separated remote device classes

Environment / --dart-define keys (strict camelCase or GINGA_<key>):
  GINGA_config, GINGA_app, GINGA_playground, GINGA_ccws,
  GINGA_breakpoints, GINGA_bounds, GINGA_variables, GINGA_users,
  GINGA_mainAv, GINGA_startMainAv, GINGA_remoteDevices
''';

typedef GingaLaunchResult = ({
  GingaConfig config,
  bool hasExplicitConfig,
  bool isHelpRequested,
  bool isStandaloneRemoteDevice,
  bool hasNoLaunchTarget,
});

const Map<String, List<String>> _envKeyAliases = {
  'config': ['GINGA_config', 'GINGA_CONFIG'],
  'app': ['GINGA_app', 'GINGA_APP'],
  'playground': ['GINGA_playground', 'GINGA_PLAYGROUND'],
  'ccws': ['GINGA_ccws', 'GINGA_CCWS'],
  'breakpoints': ['GINGA_breakpoints', 'GINGA_BREAKPOINTS'],
  'bounds': ['GINGA_bounds', 'GINGA_BOUNDS'],
  'variables': ['GINGA_variables', 'GINGA_VARIABLES'],
  'users': ['GINGA_users', 'GINGA_USERS'],
  'mainAv': ['GINGA_mainAv', 'GINGA_MAINAV'],
  'startMainAv': ['GINGA_startMainAv', 'GINGA_STARTMAINAV'],
  'remoteDevices': ['GINGA_remoteDevices', 'GINGA_REMOTEDEVICES'],
};

const Set<String> _boolKeys = {'playground', 'ccws', 'startMainAv'};

const Set<String> _webOverlayQueryKeys = {'tv30testbed', 'overlay'};

bool isHelpRequested(List<String> args) {
  return args.any((a) => a == '-h' || a == '--help');
}

Map<String, dynamic> parseCliArgsToMap(List<String> args) {
  final result = <String, dynamic>{};
  final variables = <String, String>{};
  String? positionalApp;
  String? positionalConfig;

  bool parseStrictCliBool(String raw, String flag) {
    final parsed = parseBoolFlag(raw);
    if (parsed == null) {
      throw FormatException("Invalid boolean value '$raw' for $flag");
    }
    return parsed;
  }

  void addVariables(String raw) {
    variables.addAll(parseVariables(raw));
  }

  const shortToCanonical = {
    '-c': 'config',
    '-a': 'app',
    '-p': 'playground',
    '-b': 'breakpoints',
  };

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '-h' || arg == '--help') {
      continue;
    }

    if (arg == '-D') {
      if (i + 1 >= args.length) {
        throw const FormatException('Missing value for -D');
      }
      addVariables(args[++i]);
      continue;
    }
    if (arg.startsWith('-D=')) {
      addVariables(arg.substring(3));
      continue;
    }
    if (arg.startsWith('-D') && arg.length > 2) {
      addVariables(arg.substring(2));
      continue;
    }

    if (arg.startsWith('--')) {
      final eqIdx = arg.indexOf('=');
      final rawFlag = eqIdx != -1 ? arg.substring(0, eqIdx) : arg;
      final inlineVal = eqIdx != -1 ? arg.substring(eqIdx + 1) : null;
      final name = rawFlag.substring(2);

      if (name.startsWith('no-') || name.contains('-')) {
        throw FormatException(
          "Unsupported flag '$rawFlag'. Use strict camelCase flags (e.g. --playground=false, --remoteDevices, --mainAv).",
        );
      }

      if (!GingaConfig.launchKeys.contains(name)) {
        throw FormatException("Unknown flag '$rawFlag'");
      }

      if (_boolKeys.contains(name)) {
        result[name] =
            inlineVal != null ? parseStrictCliBool(inlineVal, rawFlag) : true;
        continue;
      }

      final value = inlineVal ??
          (i + 1 < args.length
              ? args[++i]
              : throw FormatException("Missing value for '$rawFlag'"));

      if (name == 'variables') {
        addVariables(value);
      } else {
        result[name] = value;
      }
      continue;
    }

    if (arg.startsWith('-') && arg.length >= 2) {
      final eqIdx = arg.indexOf('=');
      final rawFlag = eqIdx != -1 ? arg.substring(0, eqIdx) : arg;
      final inlineVal = eqIdx != -1 ? arg.substring(eqIdx + 1) : null;
      final canonical = shortToCanonical[rawFlag];
      if (canonical == null) {
        throw FormatException("Unknown flag '$rawFlag'");
      }

      if (_boolKeys.contains(canonical)) {
        result[canonical] =
            inlineVal != null ? parseStrictCliBool(inlineVal, rawFlag) : true;
        continue;
      }

      final value = inlineVal ??
          (i + 1 < args.length
              ? args[++i]
              : throw FormatException("Missing value for '$rawFlag'"));
      result[canonical] = value;
      continue;
    }

    if (positionalApp == null && !result.containsKey('app')) {
      positionalApp = arg;
    } else if (positionalConfig == null && !result.containsKey('config')) {
      positionalConfig = arg;
    } else {
      throw FormatException("Unexpected positional argument '$arg'");
    }
  }

  if (positionalApp != null && positionalApp.toLowerCase().endsWith('.json')) {
    positionalConfig ??= positionalApp;
    positionalApp = null;
  }

  if (positionalApp != null && !result.containsKey('app')) {
    result['app'] = positionalApp;
  }
  if (positionalConfig != null && !result.containsKey('config')) {
    result['config'] = positionalConfig;
  }
  if (variables.isNotEmpty) {
    result['variables'] = variables;
  }

  return result;
}

Map<String, dynamic> parseEnvToMap(
  Map<String, String> environment, {
  bool allowBareKeys = false,
}) {
  final result = <String, dynamic>{};
  final variables = <String, String>{};

  for (final entry in _envKeyAliases.entries) {
    final canonical = entry.key;
    final candidates = [
      ...entry.value,
      if (allowBareKeys) canonical,
    ];
    String? rawVal;
    for (final key in candidates) {
      final candidate = environment[key];
      if (candidate != null && candidate.trim().isNotEmpty) {
        rawVal = candidate.trim();
        break;
      }
    }
    if (rawVal == null) continue;
    if (_boolKeys.contains(canonical)) {
      final parsed = parseBoolFlag(rawVal);
      if (parsed == null) {
        throw FormatException(
          "Invalid boolean value '$rawVal' for '$canonical'",
        );
      }
      result[canonical] = parsed;
    } else if (canonical == 'variables') {
      variables.addAll(parseVariables(rawVal));
    } else {
      result[canonical] = rawVal;
    }
  }

  if (allowBareKeys) {
    for (final entry in environment.entries) {
      final key = entry.key;
      final val = entry.value.trim();
      if (val.isEmpty) continue;
      if (GingaConfig.isSupportedVariableGroupKey(key) &&
          key.contains('.') &&
          !_envKeyAliases.containsKey(key)) {
        variables[key] = val;
      }
    }
  }

  if (variables.isNotEmpty) {
    result['variables'] = variables;
  }

  return result;
}

Map<String, String> _readCompileTimeDefines() {
  final defines = <String, String>{};

  void addIfNonEmpty(String key, String value) {
    if (value.isNotEmpty) {
      defines[key] = value;
    }
  }

  addIfNonEmpty('GINGA_config', const String.fromEnvironment('GINGA_config'));
  addIfNonEmpty('GINGA_CONFIG', const String.fromEnvironment('GINGA_CONFIG'));
  addIfNonEmpty('config', const String.fromEnvironment('config'));

  addIfNonEmpty('GINGA_app', const String.fromEnvironment('GINGA_app'));
  addIfNonEmpty('GINGA_APP', const String.fromEnvironment('GINGA_APP'));
  addIfNonEmpty('app', const String.fromEnvironment('app'));

  addIfNonEmpty(
    'GINGA_playground',
    const String.fromEnvironment('GINGA_playground'),
  );
  addIfNonEmpty(
    'GINGA_PLAYGROUND',
    const String.fromEnvironment('GINGA_PLAYGROUND'),
  );
  addIfNonEmpty('playground', const String.fromEnvironment('playground'));

  addIfNonEmpty('GINGA_ccws', const String.fromEnvironment('GINGA_ccws'));
  addIfNonEmpty('GINGA_CCWS', const String.fromEnvironment('GINGA_CCWS'));
  addIfNonEmpty('ccws', const String.fromEnvironment('ccws'));

  addIfNonEmpty(
    'GINGA_breakpoints',
    const String.fromEnvironment('GINGA_breakpoints'),
  );
  addIfNonEmpty(
    'GINGA_BREAKPOINTS',
    const String.fromEnvironment('GINGA_BREAKPOINTS'),
  );
  addIfNonEmpty('breakpoints', const String.fromEnvironment('breakpoints'));

  addIfNonEmpty('GINGA_bounds', const String.fromEnvironment('GINGA_bounds'));
  addIfNonEmpty('GINGA_BOUNDS', const String.fromEnvironment('GINGA_BOUNDS'));
  addIfNonEmpty('bounds', const String.fromEnvironment('bounds'));

  addIfNonEmpty(
    'GINGA_variables',
    const String.fromEnvironment('GINGA_variables'),
  );
  addIfNonEmpty(
    'GINGA_VARIABLES',
    const String.fromEnvironment('GINGA_VARIABLES'),
  );
  addIfNonEmpty('variables', const String.fromEnvironment('variables'));

  addIfNonEmpty('GINGA_users', const String.fromEnvironment('GINGA_users'));
  addIfNonEmpty('GINGA_USERS', const String.fromEnvironment('GINGA_USERS'));
  addIfNonEmpty('users', const String.fromEnvironment('users'));

  addIfNonEmpty('GINGA_mainAv', const String.fromEnvironment('GINGA_mainAv'));
  addIfNonEmpty('GINGA_MAINAV', const String.fromEnvironment('GINGA_MAINAV'));
  addIfNonEmpty('mainAv', const String.fromEnvironment('mainAv'));

  addIfNonEmpty(
    'GINGA_startMainAv',
    const String.fromEnvironment('GINGA_startMainAv'),
  );
  addIfNonEmpty(
    'GINGA_STARTMAINAV',
    const String.fromEnvironment('GINGA_STARTMAINAV'),
  );
  addIfNonEmpty('startMainAv', const String.fromEnvironment('startMainAv'));

  addIfNonEmpty(
    'GINGA_remoteDevices',
    const String.fromEnvironment('GINGA_remoteDevices'),
  );
  addIfNonEmpty(
    'GINGA_REMOTEDEVICES',
    const String.fromEnvironment('GINGA_REMOTEDEVICES'),
  );
  addIfNonEmpty(
    'remoteDevices',
    const String.fromEnvironment('remoteDevices'),
  );

  return defines;
}

Map<String, String> _fragmentParams(Uri uri) {
  if (!uri.hasFragment || !uri.fragment.contains('=')) return const {};
  try {
    return Uri.splitQueryString(uri.fragment);
  } catch (_) {
    return const {};
  }
}

Map<String, dynamic> parseWebUriToMap(Uri uri) {
  final result = <String, dynamic>{};
  final variables = <String, String>{};

  final cleanPath = uri.path.replaceAll(RegExp(r'/index\.html$'), '');
  if (uri.path.contains('/playground')) {
    result['playground'] = true;
  } else if (cleanPath.endsWith('/gingaf') ||
      cleanPath.endsWith('/gingaf/') ||
      cleanPath.endsWith('/player') ||
      cleanPath.endsWith('/player/')) {
    result['playground'] = false;
  }

  final combinedParams = <String, String>{
    ..._fragmentParams(uri),
    ...uri.queryParameters,
  };

  for (final entry in combinedParams.entries) {
    final key = entry.key;
    final val = entry.value.trim();

    if (_webOverlayQueryKeys.contains(key)) {
      if (val.isNotEmpty && parseBoolFlag(val) == null) {
        throw FormatException(
          "Invalid boolean value '$val' for query parameter '$key'",
        );
      }
      continue;
    }

    if (GingaConfig.launchKeys.contains(key)) {
      if (_boolKeys.contains(key)) {
        if (val.isEmpty) {
          result[key] = true;
        } else {
          final parsed = parseBoolFlag(val);
          if (parsed == null) {
            throw FormatException(
              "Invalid boolean value '$val' for query parameter '$key'",
            );
          }
          result[key] = parsed;
        }
      } else if (key == 'variables') {
        if (val.isNotEmpty) {
          variables.addAll(parseVariables(val));
        }
      } else if (val.isNotEmpty) {
        result[key] = val;
      }
      continue;
    }

    if (GingaConfig.isSupportedVariableGroupKey(key) && key.contains('.')) {
      variables[key] = val;
      continue;
    }

    throw FormatException(
      "Unsupported query parameter '$key'. Use strict camelCase parameters.",
    );
  }

  if (variables.isNotEmpty) {
    result['variables'] = variables;
  }

  return result;
}

Uri? _safeBaseUri() {
  try {
    return getCurrentWebUri() ?? Uri.base;
  } catch (_) {
    return null;
  }
}

Future<GingaLaunchResult> resolveGingaConfig({
  GingaCC? gingacc,
  List<String> args = const [],
  Map<String, String>? environment,
  Map<String, String>? dartDefines,
  Uri? webUri,
  Map<String, dynamic>? hostOverrides,
  bool? isWeb,
}) async {
  final cc = gingacc ?? GingaCC();
  final effectiveIsWeb = isWeb ?? kIsWeb;

  if (isHelpRequested(args)) {
    return (
      config: cc.config,
      hasExplicitConfig: false,
      isHelpRequested: true,
      isStandaloneRemoteDevice: false,
      hasNoLaunchTarget: false,
    );
  }

  final cliMap = parseCliArgsToMap(args);
  final effectiveWebUri = webUri ?? (effectiveIsWeb ? _safeBaseUri() : null);
  final webMap = effectiveWebUri != null
      ? parseWebUriToMap(effectiveWebUri)
      : <String, dynamic>{};
  final layer1 = GingaConfig.mergeMaps(
    [webMap, cliMap],
    allowConfigKey: true,
  );

  final osEnvMap = environment != null
      ? parseEnvToMap(environment)
      : (!effectiveIsWeb
          ? parseEnvToMap(Platform.environment)
          : const <String, dynamic>{});
  final defineSource = dartDefines ??
      (environment == null
          ? _readCompileTimeDefines()
          : const <String, String>{});
  final definesMap = parseEnvToMap(defineSource, allowBareKeys: true);
  final layer2 = GingaConfig.mergeMaps(
    [osEnvMap, definesMap],
    allowConfigKey: true,
  );

  final layer3 = hostOverrides != null
      ? GingaConfig.normalizeLayerMap(hostOverrides, allowConfigKey: true)
      : (effectiveIsWeb
          ? getWebHostConfigOverrides()
          : const <String, dynamic>{});

  final hasExplicitConfig =
      (layer1['config']?.toString().trim().isNotEmpty ?? false) ||
          (layer2['config']?.toString().trim().isNotEmpty ?? false) ||
          (layer3['config']?.toString().trim().isNotEmpty ?? false);

  final cfg = await cc.loadConfig(
    null,
    null,
    layer1,
    layer2,
    layer3,
  );

  final hasApp = cfg.app != null && cfg.app!.trim().isNotEmpty;
  final isStandaloneRemoteDevice = !cfg.playground &&
      !hasApp &&
      !hasExplicitConfig &&
      cfg.remoteDevices.length == 1;
  final hasNoLaunchTarget = !cfg.playground &&
      !hasApp &&
      !hasExplicitConfig &&
      !isStandaloneRemoteDevice;

  return (
    config: cfg,
    hasExplicitConfig: hasExplicitConfig,
    isHelpRequested: false,
    isStandaloneRemoteDevice: isStandaloneRemoteDevice,
    hasNoLaunchTarget: hasNoLaunchTarget,
  );
}
