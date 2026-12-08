import 'dart:async';
import 'dart:convert';

import 'package:json5/json5.dart';
import 'package:path/path.dart' as p;

import 'gingacc.dart';

const String defaultTestbedMqttUrl = 'mqtt://localhost:1883';

typedef Bounds = ({double left, double top, double width, double height});

enum GingafMode {
  appWithCcws,
  ccwsOnly,
  appOnly,
  remoteDevice,
  discoveryOnly,
}

GingafMode parseGingafMode(dynamic raw) {
  if (raw is GingafMode) return raw;
  final str = raw?.toString().trim() ?? '';
  for (final mode in GingafMode.values) {
    if (mode.name == str) return mode;
  }
  throw FormatException(
    "Invalid GingafMode '$raw'. Expected one of: ${GingafMode.values.map((m) => m.name).join(', ')}",
  );
}

enum GingaControlsMode {
  full,
  playOnly,
  none,
}

GingaControlsMode parseGingaControlsMode(dynamic raw) {
  if (raw is GingaControlsMode) return raw;
  final str = raw?.toString().trim() ?? '';
  final lower = str.toLowerCase();
  for (final mode in GingaControlsMode.values) {
    if (mode.name == str || mode.name.toLowerCase() == lower) return mode;
  }
  throw FormatException(
    "Invalid GingaControlsMode '$raw'. Expected one of: ${GingaControlsMode.values.map((m) => m.name).join(', ')}",
  );
}

int parsePort(dynamic raw, {required String name}) {
  final int? parsed =
      raw is int ? raw : int.tryParse(raw?.toString().trim() ?? '');
  if (parsed == null || parsed < 0 || parsed > 65535) {
    throw FormatException("Invalid port value '$raw' for '$name'");
  }
  return parsed;
}

bool? parseBoolFlag(dynamic raw) {
  if (raw == null) return null;
  if (raw is bool) return raw;
  final lower = raw.toString().trim().toLowerCase();
  if (lower == 'true' || lower == '1' || lower == 'yes' || lower == 'on') {
    return true;
  }
  if (lower == 'false' || lower == '0' || lower == 'no' || lower == 'off') {
    return false;
  }
  return null;
}

String normalizeRemoteDeviceClass(String raw) {
  final trimmed = raw.trim();
  if (trimmed == 'acessibility') return 'accessibility';
  if (trimmed == 'html-acessibility') return 'html-accessibility';
  return trimmed;
}

List<String> parseRemoteDevices(dynamic raw) {
  if (raw == null) return <String>[];
  if (raw is List) {
    return raw
        .map((e) => normalizeRemoteDeviceClass(e.toString()))
        .where((s) => s.isNotEmpty)
        .toList();
  }
  final str = raw.toString().trim();
  if (str.isEmpty) return <String>[];
  return str
      .split(',')
      .map(normalizeRemoteDeviceClass)
      .where((s) => s.isNotEmpty)
      .toList();
}

List<int> parseBreakpoints(dynamic raw) {
  if (raw == null) return <int>[];
  final result = <int>[];
  if (raw is List) {
    for (final item in raw) {
      if (item is int) {
        result.add(item);
      } else {
        final parsed = int.tryParse(item.toString().trim());
        if (parsed == null) {
          throw FormatException('Invalid breakpoint value: $item');
        }
        result.add(parsed);
      }
    }
    return result;
  }
  final str = raw.toString().trim();
  if (str.isEmpty) return result;
  for (final part in str.split(RegExp(r'[\s,]+'))) {
    if (part.isEmpty) continue;
    final parsed = int.tryParse(part.trim());
    if (parsed == null) {
      throw FormatException('Invalid breakpoint value: $part');
    }
    result.add(parsed);
  }
  return result;
}

Bounds parseBounds(dynamic raw) {
  if (raw is Bounds) return raw;
  if (raw is Map) {
    double readNum(String key, double fallback) {
      if (!raw.containsKey(key) || raw[key] == null) return fallback;
      final v = raw[key];
      if (v is num) return v.toDouble();
      final parsed = double.tryParse(v.toString().trim());
      if (parsed == null) {
        throw FormatException('Invalid bounds.$key value: $v');
      }
      return parsed;
    }

    for (final k in raw.keys) {
      final ks = k.toString();
      if (ks != 'left' && ks != 'top' && ks != 'width' && ks != 'height') {
        throw FormatException("Format error: bad bounds key '$ks'");
      }
    }
    return (
      left: readNum('left', 0.0),
      top: readNum('top', 0.0),
      width: readNum('width', 1280.0),
      height: readNum('height', 720.0),
    );
  }
  if (raw is List) {
    if (raw.length != 4) {
      throw FormatException('Expected 4 numeric values for bounds, got $raw');
    }
    final nums = <double>[];
    for (final item in raw) {
      if (item is num) {
        nums.add(item.toDouble());
      } else {
        final parsed = double.tryParse(item.toString().trim());
        if (parsed == null) {
          throw FormatException('Invalid bounds value: $item');
        }
        nums.add(parsed);
      }
    }
    return (left: nums[0], top: nums[1], width: nums[2], height: nums[3]);
  }
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      return parseBounds(json5Decode(trimmed));
    }
    final parts = trimmed.split(',').map((s) => s.trim()).toList();
    if (parts.length != 4) {
      throw FormatException(
        'Expected bounds as "left,top,width,height", got "$raw"',
      );
    }
    final nums = parts.map((part) {
      final parsed = double.tryParse(part);
      if (parsed == null) {
        throw FormatException('Invalid bounds component "$part" in "$raw"');
      }
      return parsed;
    }).toList();
    return (left: nums[0], top: nums[1], width: nums[2], height: nums[3]);
  }
  throw FormatException('Invalid bounds value: $raw');
}

String formatBounds(Bounds bounds) {
  String fmt(double v) => v == v.truncateToDouble() ? '${v.toInt()}' : '$v';
  return '${fmt(bounds.left)},${fmt(bounds.top)},${fmt(bounds.width)},${fmt(bounds.height)}';
}

Map<String, String> parseVariables(dynamic raw) {
  final out = <String, String>{};
  void extractFromMap(Map map, [String prefix = '']) {
    for (final entry in map.entries) {
      final key = entry.key.toString();
      final value = entry.value;
      final fullKey = prefix.isEmpty ? key : '$prefix$key';
      if (value is Map) {
        extractFromMap(value, '$fullKey.');
      } else if (value != null) {
        out[fullKey] = value.toString();
      }
    }
  }

  void parseEntryString(String entry) {
    final trimmed = entry.trim();
    if (trimmed.isEmpty) return;
    final eqIdx = trimmed.indexOf('=');
    if (eqIdx <= 0) {
      throw FormatException('Invalid variable assignment "$trimmed"');
    }
    final key = trimmed.substring(0, eqIdx).trim();
    final val = trimmed.substring(eqIdx + 1).trim();
    if (key.isEmpty) {
      throw FormatException('Invalid variable assignment "$trimmed"');
    }
    out[key] = val;
  }

  if (raw == null) return out;
  if (raw is Map) {
    extractFromMap(raw);
    return out;
  }
  if (raw is List) {
    for (final item in raw) {
      parseEntryString(item.toString());
    }
    return out;
  }
  final str = raw.toString().trim();
  if (str.isEmpty) return out;
  if (str.startsWith('{')) {
    final decoded = json5Decode(str);
    if (decoded is! Map) {
      throw const FormatException('Expected a JSON object for variables');
    }
    extractFromMap(decoded);
    return out;
  }
  for (final part in str.split(',')) {
    parseEntryString(part);
  }
  return out;
}

List<String> extractRemoteDevicesEmbeddedFromSrc(String? src) {
  if (src == null || !src.contains('?')) return const [];
  final qIdx = src.indexOf('?');
  final queryPart = src.substring(qIdx + 1).split('#').first;
  try {
    final params = Uri.splitQueryString(queryPart);
    final raw = params['remoteDevicesEmbedded'];
    if (raw == null || raw.trim().isEmpty) return const [];
    return parseRemoteDevices(raw);
  } catch (_) {
    return const [];
  }
}

class GingaConfig {
  static const String defaultMainAv =
      "https://flutter.github.io/assets-for-api-docs/assets/videos/butterfly.mp4";
  static const Bounds defaultBounds = (
    left: 0.0,
    top: 0.0,
    width: 1280.0,
    height: 720.0,
  );

  static const List<String> supportedGroups = [
    'system.',
    'user.',
    'default.',
    'service.',
    'si.',
    'channel.',
    'shared.',
  ];

  static const Set<String> schemaKeys = {
    'mode',
    'app',
    'playground',
    'controls',
    'ccws',
    'ccwsUrl',
    'discoveryUrl',
    'port',
    'ssdpPort',
    'overlay',
    'breakpoints',
    'bounds',
    'variables',
    'users',
    'mainAv',
    'startMainAv',
    'remoteDevice',
    'remoteDevicesEmbedded',
    'testbedMqtt',
  };

  static const Set<String> launchKeys = {
    'config',
    ...schemaKeys,
  };

  static bool isSupportedVariableGroupKey(String key) {
    return supportedGroups.any(
      (g) =>
          key == g || key == g.substring(0, g.length - 1) || key.startsWith(g),
    );
  }

  static void validateMap(
    Map<dynamic, dynamic> map, {
    bool allowConfigKey = false,
  }) {
    final allowed = allowConfigKey ? launchKeys : schemaKeys;
    for (final key in map.keys) {
      final keyStr = key.toString();
      if (allowed.contains(keyStr)) continue;
      if (isSupportedVariableGroupKey(keyStr)) continue;
      throw FormatException("Format error: bad key '$keyStr'");
    }
  }

  static Map<String, String> defaultVariablesForBounds(Bounds bounds) => {
        'system.language': 'por',
        'system.screenSize': '${bounds.width.toInt()},${bounds.height.toInt()}',
        'system.screenGraphicSize':
            '${bounds.width.toInt()},${bounds.height.toInt()}',
      };

  static Map<String, dynamic> normalizeLayerMap(
    Map<dynamic, dynamic> raw, {
    bool allowConfigKey = false,
  }) {
    validateMap(raw, allowConfigKey: allowConfigKey);
    final normalized = <String, dynamic>{};
    final vars = <String, String>{};

    void extractGroupMap(Map map, String prefix) {
      for (final entry in map.entries) {
        final key = entry.key.toString();
        final val = entry.value;
        final fullKey = '$prefix$key';
        if (val is Map) {
          extractGroupMap(val, '$fullKey.');
        } else if (val != null) {
          vars[fullKey] = val.toString();
        }
      }
    }

    if (raw.containsKey('variables') && raw['variables'] != null) {
      vars.addAll(parseVariables(raw['variables']));
    }

    for (final entry in raw.entries) {
      final key = entry.key.toString();
      final val = entry.value;
      if (key == 'variables') continue;
      if (schemaKeys.contains(key) || (allowConfigKey && key == 'config')) {
        normalized[key] = val;
        continue;
      }
      for (final group in supportedGroups) {
        final groupName = group.substring(0, group.length - 1);
        if ((key == groupName || key == group) && val is Map) {
          extractGroupMap(val, group);
          break;
        }
        if (key.startsWith(group) && val != null && val is! Map) {
          vars[key] = val.toString();
          break;
        }
      }
    }

    if (vars.isNotEmpty) {
      normalized['variables'] = vars;
    }
    return normalized;
  }

  static Map<String, dynamic> mergeMaps(
    Iterable<Map<dynamic, dynamic>> layersFromLowestToHighest, {
    bool allowConfigKey = false,
  }) {
    final merged = <String, dynamic>{};
    final mergedVars = <String, String>{};

    for (final layer in layersFromLowestToHighest) {
      if (layer.isEmpty) continue;
      final normalized =
          normalizeLayerMap(layer, allowConfigKey: allowConfigKey);
      for (final entry in normalized.entries) {
        if (entry.key == 'variables') {
          if (entry.value is Map) {
            for (final vEntry in (entry.value as Map).entries) {
              mergedVars[vEntry.key.toString()] = vEntry.value.toString();
            }
          }
        } else if (entry.value != null) {
          merged[entry.key] = entry.value;
        }
      }
    }

    if (mergedVars.isNotEmpty) {
      merged['variables'] = mergedVars;
    }
    return merged;
  }

  final GingafMode mode;
  String? app;
  final String mainAv;
  final bool ccws;
  final String? ccwsUrl;
  final String? discoveryUrl;
  final int? port;
  final int? ssdpPort;
  final bool overlay;
  final bool startMainAv;
  final bool playground;
  final GingaControlsMode controls;
  final Bounds bounds;
  final List<int> breakpoints;
  final String? remoteDevice;
  final List<String> remoteDevicesEmbedded;
  final String? testbedMqtt;
  final Map<String, String> variables;
  final Users users;
  final StreamController<({String name, String value, String? userId})>
      _variableController =
      StreamController<({String name, String value, String? userId})>.broadcast(
    sync: true,
  );

  Stream<({String name, String value, String? userId})> get onVariableChanged =>
      _variableController.stream;

  void setVariable(String name, String value, {String? userId}) {
    variables[name] = value;
    _variableController.add((name: name, value: value, userId: userId));
  }

  GingaConfig({
    this.mode = GingafMode.appWithCcws,
    this.app,
    this.ccws = false,
    this.ccwsUrl,
    this.discoveryUrl,
    this.port,
    this.ssdpPort,
    this.overlay = false,
    this.startMainAv = false,
    this.playground = false,
    this.controls = GingaControlsMode.full,
    this.mainAv = defaultMainAv,
    this.bounds = defaultBounds,
    List<int>? breakpoints,
    String? remoteDevice,
    List<String>? remoteDevicesEmbedded,
    this.testbedMqtt,
    Map<String, String>? variables,
    Users? users,
  })  : remoteDevice = (remoteDevice != null && remoteDevice.trim().isNotEmpty)
            ? normalizeRemoteDeviceClass(remoteDevice)
            : null,
        breakpoints =
            breakpoints != null ? List<int>.from(breakpoints) : <int>[],
        remoteDevicesEmbedded = remoteDevicesEmbedded != null
            ? remoteDevicesEmbedded
                .map(normalizeRemoteDeviceClass)
                .where((s) => s.isNotEmpty)
                .toList()
            : <String>[],
        variables = {
          ...defaultVariablesForBounds(bounds),
          ...?variables,
        },
        users = users ?? Users();

  GingaConfig copyWith({
    GingafMode? mode,
    String? app,
    String? mainAv,
    bool? ccws,
    String? ccwsUrl,
    String? discoveryUrl,
    int? port,
    int? ssdpPort,
    bool? overlay,
    bool? startMainAv,
    bool? playground,
    GingaControlsMode? controls,
    Bounds? bounds,
    List<int>? breakpoints,
    String? remoteDevice,
    List<String>? remoteDevicesEmbedded,
    String? testbedMqtt,
    Map<String, String>? variables,
    Users? users,
  }) {
    final nextBounds = bounds ?? this.bounds;
    final nextVars = variables ?? Map<String, String>.from(this.variables);
    if (bounds != null && variables == null) {
      nextVars['system.screenSize'] =
          '${nextBounds.width.toInt()},${nextBounds.height.toInt()}';
      nextVars['system.screenGraphicSize'] =
          '${nextBounds.width.toInt()},${nextBounds.height.toInt()}';
    }
    return GingaConfig(
      mode: mode ?? this.mode,
      app: app ?? this.app,
      mainAv: mainAv ?? this.mainAv,
      ccws: ccws ?? this.ccws,
      ccwsUrl: ccwsUrl ?? this.ccwsUrl,
      discoveryUrl: discoveryUrl ?? this.discoveryUrl,
      port: port ?? this.port,
      ssdpPort: ssdpPort ?? this.ssdpPort,
      overlay: overlay ?? this.overlay,
      startMainAv: startMainAv ?? this.startMainAv,
      playground: playground ?? this.playground,
      controls: controls ?? this.controls,
      bounds: nextBounds,
      breakpoints: breakpoints ?? this.breakpoints,
      remoteDevice: remoteDevice ?? this.remoteDevice,
      remoteDevicesEmbedded:
          remoteDevicesEmbedded ?? this.remoteDevicesEmbedded,
      testbedMqtt: testbedMqtt ?? this.testbedMqtt,
      variables: nextVars,
      users: users ?? this.users,
    );
  }

  Map<String, String> getGroup(String group) {
    final prefix = group.endsWith('.') ? group : '$group.';
    final result = <String, String>{};
    for (final entry in variables.entries) {
      if (entry.key.startsWith(prefix)) {
        result[entry.key.substring(prefix.length)] = entry.value;
      }
    }
    return result;
  }

  static Future<Map<String, dynamic>> decodeJsonToMap(
    String jsonOrSrc, {
    String? baseDirSrc,
    GingaCC? gingacc,
  }) async {
    gingacc ??= GingaCC();
    var trimmed = jsonOrSrc.trim();
    if (trimmed.isEmpty) {
      return <String, dynamic>{};
    }
    if ((trimmed.startsWith('"') && trimmed.endsWith('"')) ||
        (trimmed.startsWith("'") && trimmed.endsWith("'"))) {
      final unquoted = trimmed.substring(1, trimmed.length - 1).trim();
      if (unquoted.startsWith('{') || unquoted.startsWith('[')) {
        trimmed = unquoted;
      }
    }

    String jsonString;
    String? configSourceBase;
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      jsonString = trimmed;
      configSourceBase = baseDirSrc;
    } else if (trimmed.startsWith('data:')) {
      final loaded = await gingacc.loadContent(trimmed);
      if (loaded == null) {
        throw FormatException('Failed to load GingaConfig from $jsonOrSrc');
      }
      jsonString = loaded.trim();
      configSourceBase = baseDirSrc;
    } else {
      final uri = gingacc.resolveUri(trimmed, baseDirSrc);
      final loaded = (await gingacc.loadContent(uri)) ??
          (await gingacc.loadContent(trimmed));
      if (loaded == null) {
        throw FormatException('Failed to load GingaConfig from $jsonOrSrc');
      }
      jsonString = loaded.trim();
      configSourceBase = isHttpUri(uri)
          ? uri.toString()
          : (uri.isScheme('file') ? uri.toFilePath() : trimmed);
    }

    final dynamic decoded;
    try {
      decoded = json5Decode(jsonString);
    } catch (e) {
      if (e is FormatException) rethrow;
      throw FormatException(e.toString());
    }
    if (decoded is! Map) {
      throw const FormatException('Expected a JSON object for GingaConfig');
    }

    final normalized = normalizeLayerMap(decoded);

    if (configSourceBase != null &&
        configSourceBase.isNotEmpty &&
        normalized['users'] is String) {
      final usersRaw = (normalized['users'] as String).trim();
      if (usersRaw.isNotEmpty &&
          !usersRaw.startsWith('{') &&
          !usersRaw.startsWith('[')) {
        normalized['users'] = await _loadUsers(
          usersRaw,
          baseDirSrc: configSourceBase,
          gingacc: gingacc,
        );
      }
    }

    if (configSourceBase != null &&
        configSourceBase.isNotEmpty &&
        normalized['app'] is String) {
      final rawApp = (normalized['app'] as String).trim();
      if (rawApp.isNotEmpty &&
          !isXmlString(rawApp) &&
          !isHttpUri(rawApp) &&
          !rawApp.startsWith('file:') &&
          !rawApp.startsWith('data:') &&
          !p.isAbsolute(rawApp)) {
        if (isHttpUri(configSourceBase)) {
          normalized['app'] =
              gingacc.resolveUri(rawApp, configSourceBase).toString();
        } else {
          final baseDir = p.dirname(configSourceBase);
          normalized['app'] = p.normalize(p.join(baseDir, rawApp));
        }
      }
    }

    return normalized;
  }

  static Future<Users> _loadUsers(
    dynamic usersObj, {
    String? baseDirSrc,
    GingaCC? gingacc,
  }) async {
    final users = Users();
    if (usersObj == null) return users;
    if (usersObj is Users) return usersObj;
    if (usersObj is String) {
      final trimmedUsers = usersObj.trim();
      if (trimmedUsers.isEmpty) return users;
      if (trimmedUsers.startsWith('{') || trimmedUsers.startsWith('[')) {
        users.loadUserData(trimmedUsers);
      } else {
        final cc = gingacc ?? GingaCC();
        final uri = cc.resolveUri(trimmedUsers, baseDirSrc);
        final loaded =
            (await cc.loadContent(uri)) ?? (await cc.loadContent(trimmedUsers));
        if (loaded != null && loaded.isNotEmpty) {
          users.loadUserData(loaded);
        }
      }
      return users;
    }
    if (usersObj is List) {
      users.importUsers(usersObj);
      return users;
    }
    if (usersObj is Map<String, dynamic>) {
      users.loadUserData(jsonEncode(usersObj));
      return users;
    }
    if (usersObj is Map) {
      users.loadUserData(jsonEncode(Map<String, dynamic>.from(usersObj)));
      return users;
    }
    throw FormatException('Invalid users value: $usersObj');
  }

  static bool _parseRequiredBool(
    Map<String, dynamic> map,
    String key,
    bool fallback,
  ) {
    if (!map.containsKey(key) || map[key] == null) return fallback;
    final parsed = parseBoolFlag(map[key]);
    if (parsed == null) {
      throw FormatException("Invalid boolean value for '$key': ${map[key]}");
    }
    return parsed;
  }

  static Future<GingaConfig> fromMap(
    Map<dynamic, dynamic> map, {
    String? baseDirSrc,
    GingaCC? gingacc,
    GingaConfig? defaults,
  }) async {
    final normalized = normalizeLayerMap(map);
    final base = defaults ?? GingaConfig();

    final modeVal =
        normalized.containsKey('mode') && normalized['mode'] != null
            ? parseGingafMode(normalized['mode'])
            : base.mode;

    final String? appVal;
    if (normalized.containsKey('app')) {
      final rawApp = normalized['app'];
      if (rawApp != null && rawApp is! String) {
        throw FormatException("Invalid string value for 'app': $rawApp");
      }
      appVal = rawApp as String?;
    } else {
      appVal = base.app;
    }

    final String? ccwsUrlVal;
    if (normalized.containsKey('ccwsUrl')) {
      final rawUrl = normalized['ccwsUrl'];
      if (rawUrl != null && rawUrl is! String) {
        throw FormatException("Invalid string value for 'ccwsUrl': $rawUrl");
      }
      final trimmed = (rawUrl as String?)?.trim();
      ccwsUrlVal = (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
    } else {
      ccwsUrlVal = base.ccwsUrl;
    }

    final String? discoveryUrlVal;
    if (normalized.containsKey('discoveryUrl')) {
      final rawUrl = normalized['discoveryUrl'];
      if (rawUrl != null && rawUrl is! String) {
        throw FormatException(
          "Invalid string value for 'discoveryUrl': $rawUrl",
        );
      }
      final trimmed = (rawUrl as String?)?.trim();
      discoveryUrlVal =
          (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
    } else {
      discoveryUrlVal = base.discoveryUrl;
    }

    final int? portVal =
        normalized.containsKey('port') && normalized['port'] != null
            ? parsePort(normalized['port'], name: 'port')
            : base.port;

    final int? ssdpPortVal =
        normalized.containsKey('ssdpPort') && normalized['ssdpPort'] != null
            ? parsePort(normalized['ssdpPort'], name: 'ssdpPort')
            : base.ssdpPort;

    final String? remoteDeviceVal;
    if (normalized.containsKey('remoteDevice')) {
      final rawRd = normalized['remoteDevice'];
      if (rawRd != null && rawRd is! String) {
        throw FormatException(
          "Invalid string value for 'remoteDevice': $rawRd",
        );
      }
      final trimmed = (rawRd as String?)?.trim();
      remoteDeviceVal = (trimmed != null && trimmed.isNotEmpty)
          ? normalizeRemoteDeviceClass(trimmed)
          : null;
    } else {
      remoteDeviceVal = base.remoteDevice;
    }

    final String mainAvVal;
    if (normalized.containsKey('mainAv') && normalized['mainAv'] != null) {
      final rawMainAv = normalized['mainAv'];
      if (rawMainAv is! String) {
        throw FormatException("Invalid string value for 'mainAv': $rawMainAv");
      }
      mainAvVal = rawMainAv;
    } else {
      mainAvVal = base.mainAv;
    }

    final ccwsVal = _parseRequiredBool(normalized, 'ccws', base.ccws);
    final overlayVal = _parseRequiredBool(normalized, 'overlay', base.overlay);
    final startMainAvVal =
        _parseRequiredBool(normalized, 'startMainAv', base.startMainAv);
    final playgroundVal =
        _parseRequiredBool(normalized, 'playground', base.playground);
    final controlsVal =
        normalized.containsKey('controls') && normalized['controls'] != null
            ? parseGingaControlsMode(normalized['controls'])
            : base.controls;

    final boundsVal =
        normalized.containsKey('bounds') && normalized['bounds'] != null
            ? parseBounds(normalized['bounds'])
            : base.bounds;

    final breakpointsVal = normalized.containsKey('breakpoints') &&
            normalized['breakpoints'] != null
        ? parseBreakpoints(normalized['breakpoints'])
        : List<int>.from(base.breakpoints);

    final remoteDevicesEmbeddedVal =
        normalized.containsKey('remoteDevicesEmbedded') &&
                normalized['remoteDevicesEmbedded'] != null
            ? parseRemoteDevices(normalized['remoteDevicesEmbedded'])
            : List<String>.from(base.remoteDevicesEmbedded);

    final String? testbedMqttVal;
    if (normalized.containsKey('testbedMqtt')) {
      final rawMqtt = normalized['testbedMqtt'];
      if (rawMqtt == null) {
        testbedMqttVal = null;
      } else if (rawMqtt is bool) {
        testbedMqttVal = rawMqtt ? defaultTestbedMqttUrl : null;
      } else if (rawMqtt is String) {
        final trimmed = rawMqtt.trim();
        final asBool = parseBoolFlag(trimmed);
        if (trimmed.isEmpty || asBool == false) {
          testbedMqttVal = null;
        } else if (asBool == true) {
          testbedMqttVal = defaultTestbedMqttUrl;
        } else {
          testbedMqttVal = trimmed;
        }
      } else {
        throw FormatException(
          "Invalid value for 'testbedMqtt': $rawMqtt",
        );
      }
    } else {
      testbedMqttVal = base.testbedMqtt;
    }

    final envVars = Map<String, String>.from(
      defaults != null ? base.variables : defaultVariablesForBounds(boundsVal),
    );
    if (normalized.containsKey('bounds')) {
      envVars['system.screenSize'] =
          '${boundsVal.width.toInt()},${boundsVal.height.toInt()}';
      envVars['system.screenGraphicSize'] =
          '${boundsVal.width.toInt()},${boundsVal.height.toInt()}';
    }
    if (normalized['variables'] is Map) {
      for (final entry in (normalized['variables'] as Map).entries) {
        envVars[entry.key.toString()] = entry.value.toString();
      }
    }

    final usersVal =
        normalized.containsKey('users') && normalized['users'] != null
            ? await _loadUsers(
                normalized['users'],
                baseDirSrc: baseDirSrc,
                gingacc: gingacc,
              )
            : base.users;

    return GingaConfig(
      mode: modeVal,
      app: appVal,
      mainAv: mainAvVal,
      ccws: ccwsVal,
      ccwsUrl: ccwsUrlVal,
      discoveryUrl: discoveryUrlVal,
      port: portVal,
      ssdpPort: ssdpPortVal,
      overlay: overlayVal,
      startMainAv: startMainAvVal,
      playground: playgroundVal,
      controls: controlsVal,
      bounds: boundsVal,
      breakpoints: breakpointsVal,
      remoteDevice: remoteDeviceVal,
      remoteDevicesEmbedded: remoteDevicesEmbeddedVal,
      testbedMqtt: testbedMqttVal,
      variables: envVars,
      users: usersVal,
    );
  }

  static Future<GingaConfig> fromJson(
    String jsonOrSrc, [
    String? baseDirSrc,
    GingaCC? gingacc,
  ]) async {
    final trimmed = jsonOrSrc.trim();
    if (trimmed.isEmpty) {
      return GingaConfig();
    }
    final map = await decodeJsonToMap(
      trimmed,
      baseDirSrc: baseDirSrc,
      gingacc: gingacc,
    );
    return fromMap(map, baseDirSrc: baseDirSrc, gingacc: gingacc);
  }

  Map<String, String> get _customVariables {
    final defaults = defaultVariablesForBounds(bounds);
    final custom = <String, String>{};
    for (final entry in variables.entries) {
      if (defaults[entry.key] != entry.value) {
        custom[entry.key] = entry.value;
      }
    }
    return custom;
  }

  List<Map<String, dynamic>> _usersToJsonList() {
    return users.allUsers
        .map(
          (u) => <String, dynamic>{
            'id': u.id,
            'name': u.name,
            if (u.properties.isNotEmpty) 'properties': u.properties,
          },
        )
        .toList();
  }

  Map<String, dynamic> toJsonMap({bool includeDefaults = false}) {
    final customVars = _customVariables;
    return <String, dynamic>{
      if (includeDefaults || mode != GingafMode.appWithCcws) 'mode': mode.name,
      if (app != null && app!.isNotEmpty) 'app': app,
      if (includeDefaults || playground) 'playground': playground,
      if (includeDefaults || controls != GingaControlsMode.full)
        'controls': controls.name,
      if (includeDefaults || ccws) 'ccws': ccws,
      if (ccwsUrl != null && ccwsUrl!.isNotEmpty) 'ccwsUrl': ccwsUrl,
      if (discoveryUrl != null && discoveryUrl!.isNotEmpty)
        'discoveryUrl': discoveryUrl,
      if (port != null) 'port': port,
      if (ssdpPort != null) 'ssdpPort': ssdpPort,
      if (includeDefaults || overlay) 'overlay': overlay,
      if (includeDefaults || startMainAv) 'startMainAv': startMainAv,
      if (includeDefaults || mainAv != defaultMainAv) 'mainAv': mainAv,
      if (includeDefaults || bounds != defaultBounds)
        'bounds': <String, double>{
          'left': bounds.left,
          'top': bounds.top,
          'width': bounds.width,
          'height': bounds.height,
        },
      if (includeDefaults || breakpoints.isNotEmpty)
        'breakpoints': List<int>.from(breakpoints),
      if (remoteDevice != null && remoteDevice!.isNotEmpty)
        'remoteDevice': remoteDevice,
      if (includeDefaults || remoteDevicesEmbedded.isNotEmpty)
        'remoteDevicesEmbedded': List<String>.from(remoteDevicesEmbedded),
      if (testbedMqtt != null && testbedMqtt!.isNotEmpty)
        'testbedMqtt': testbedMqtt,
      if (includeDefaults)
        'variables': Map<String, String>.from(variables)
      else if (customVars.isNotEmpty)
        'variables': customVars,
      if (users.isNotEmpty) 'users': _usersToJsonList(),
    };
  }

  String toJson({bool includeDefaults = false, bool pretty = false}) {
    final map = toJsonMap(includeDefaults: includeDefaults);
    if (pretty) {
      return const JsonEncoder.withIndent('  ').convert(map);
    }
    return jsonEncode(map);
  }

  List<String> toCliArgs({String? configPath}) {
    if (configPath != null && configPath.isNotEmpty) {
      return [configPath];
    }
    final map = toJsonMap();
    if (map.isEmpty) return const [];
    if (map.length == 1 && map.containsKey('app')) {
      return [map['app'].toString()];
    }
    return [jsonEncode(map)];
  }

  Map<String, String> toQueryParameters({String? configPath}) {
    if (configPath != null && configPath.isNotEmpty) {
      return {'config': configPath};
    }
    final map = toJsonMap();
    if (map.isEmpty) return const {};
    if (map.length == 1 && map.containsKey('app')) {
      return {'app': map['app'].toString()};
    }
    return {'config': jsonEncode(map)};
  }

  @override
  String toString() => 'GingaConfig(${toJson()})';
}
