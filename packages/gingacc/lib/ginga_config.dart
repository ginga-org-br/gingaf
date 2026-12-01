import 'dart:async';
import 'dart:convert';

import 'package:json5/json5.dart';
import 'package:path/path.dart' as p;

import 'gingacc.dart';

typedef Bounds = ({double left, double top, double width, double height});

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

List<String> extractRemoteDevicesFromSrc(String? src) {
  if (src == null || !src.contains('?')) return const [];
  final qIdx = src.indexOf('?');
  final queryPart = src.substring(qIdx + 1).split('#').first;
  try {
    final params = Uri.splitQueryString(queryPart);
    final raw = params['remoteDevices'];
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
    'app',
    'playground',
    'ccws',
    'breakpoints',
    'bounds',
    'variables',
    'users',
    'mainAv',
    'startMainAv',
    'remoteDevices',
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

  String? app;
  final String mainAv;
  final bool ccws;
  final bool startMainAv;
  final bool playground;
  final Bounds bounds;
  final List<int> breakpoints;
  final List<String> remoteDevices;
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
    this.app,
    this.ccws = false,
    this.startMainAv = false,
    this.playground = false,
    this.mainAv = defaultMainAv,
    this.bounds = defaultBounds,
    List<int>? breakpoints,
    List<String>? remoteDevices,
    Map<String, String>? variables,
    Users? users,
  })  : breakpoints =
            breakpoints != null ? List<int>.from(breakpoints) : <int>[],
        remoteDevices = remoteDevices != null
            ? remoteDevices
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
    String? app,
    String? mainAv,
    bool? ccws,
    bool? startMainAv,
    bool? playground,
    Bounds? bounds,
    List<int>? breakpoints,
    List<String>? remoteDevices,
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
      app: app ?? this.app,
      mainAv: mainAv ?? this.mainAv,
      ccws: ccws ?? this.ccws,
      startMainAv: startMainAv ?? this.startMainAv,
      playground: playground ?? this.playground,
      bounds: nextBounds,
      breakpoints: breakpoints ?? this.breakpoints,
      remoteDevices: remoteDevices ?? this.remoteDevices,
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
    final startMainAvVal =
        _parseRequiredBool(normalized, 'startMainAv', base.startMainAv);
    final playgroundVal =
        _parseRequiredBool(normalized, 'playground', base.playground);

    final boundsVal =
        normalized.containsKey('bounds') && normalized['bounds'] != null
            ? parseBounds(normalized['bounds'])
            : base.bounds;

    final breakpointsVal = normalized.containsKey('breakpoints') &&
            normalized['breakpoints'] != null
        ? parseBreakpoints(normalized['breakpoints'])
        : List<int>.from(base.breakpoints);

    final remoteDevicesVal = normalized.containsKey('remoteDevices') &&
            normalized['remoteDevices'] != null
        ? parseRemoteDevices(normalized['remoteDevices'])
        : List<String>.from(base.remoteDevices);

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
      app: appVal,
      mainAv: mainAvVal,
      ccws: ccwsVal,
      startMainAv: startMainAvVal,
      playground: playgroundVal,
      bounds: boundsVal,
      breakpoints: breakpointsVal,
      remoteDevices: remoteDevicesVal,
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
      if (app != null && app!.isNotEmpty) 'app': app,
      if (includeDefaults || playground) 'playground': playground,
      if (includeDefaults || ccws) 'ccws': ccws,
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
      if (includeDefaults || remoteDevices.isNotEmpty)
        'remoteDevices': List<String>.from(remoteDevices),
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
    final out = <String>[];
    if (configPath != null && configPath.isNotEmpty) {
      out.add('--config=$configPath');
    }
    if (app != null && app!.isNotEmpty) {
      out.add('--app=$app');
    }
    if (playground) {
      out.add('--playground=true');
    }
    if (ccws) {
      out.add('--ccws=true');
    }
    if (startMainAv) {
      out.add('--startMainAv=true');
    }
    if (mainAv != defaultMainAv) {
      out.add('--mainAv=$mainAv');
    }
    if (bounds != defaultBounds) {
      out.add('--bounds=${formatBounds(bounds)}');
    }
    if (breakpoints.isNotEmpty) {
      out.add('--breakpoints=${breakpoints.join(',')}');
    }
    if (remoteDevices.isNotEmpty) {
      out.add('--remoteDevices=${remoteDevices.join(',')}');
    }
    for (final entry in _customVariables.entries) {
      out.add('-D${entry.key}=${entry.value}');
    }
    if (users.isNotEmpty) {
      out.add('--users=${jsonEncode(_usersToJsonList())}');
    }
    return out;
  }

  Map<String, String> toQueryParameters({String? configPath}) {
    final out = <String, String>{};
    if (configPath != null && configPath.isNotEmpty) {
      out['config'] = configPath;
    }
    if (app != null && app!.isNotEmpty) {
      out['app'] = app!;
    }
    if (playground) {
      out['playground'] = 'true';
    }
    if (ccws) {
      out['ccws'] = 'true';
    }
    if (startMainAv) {
      out['startMainAv'] = 'true';
    }
    if (mainAv != defaultMainAv) {
      out['mainAv'] = mainAv;
    }
    if (bounds != defaultBounds) {
      out['bounds'] = formatBounds(bounds);
    }
    if (breakpoints.isNotEmpty) {
      out['breakpoints'] = breakpoints.join(',');
    }
    if (remoteDevices.isNotEmpty) {
      out['remoteDevices'] = remoteDevices.join(',');
    }
    final extraVars = <String, String>{};
    for (final entry in _customVariables.entries) {
      if (supportedGroups.any((g) => entry.key.startsWith(g))) {
        out[entry.key] = entry.value;
      } else {
        extraVars[entry.key] = entry.value;
      }
    }
    if (extraVars.isNotEmpty) {
      out['variables'] = jsonEncode(extraVars);
    }
    if (users.isNotEmpty) {
      out['users'] = jsonEncode(_usersToJsonList());
    }
    return out;
  }

  @override
  String toString() {
    final parts = <String>[
      'app: $app',
      if (mainAv.isNotEmpty && mainAv != defaultMainAv) 'mainAv: $mainAv',
      'ccws: $ccws',
      'startMainAv: $startMainAv',
      if (playground) 'playground: true',
      if (bounds != defaultBounds) 'bounds: ${formatBounds(bounds)}',
      if (breakpoints.isNotEmpty) 'breakpoints: $breakpoints',
      if (remoteDevices.isNotEmpty) 'remoteDevices: $remoteDevices',
      'variables: $variables',
      if (users.isNotEmpty) 'users: $users',
    ];
    return 'GingaConfig(${parts.join(', ')})';
  }
}
