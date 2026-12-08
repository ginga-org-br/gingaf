import 'dart:convert';

import 'package:gingacc/ginga_config.dart';
import 'package:json5/json5.dart';

export 'package:gingacc/ginga_config.dart'
    show
        GingaControlsMode,
        extractRemoteDevicesEmbeddedFromSrc,
        formatBounds,
        normalizeRemoteDeviceClass,
        parseBoolFlag,
        parseBounds,
        parseBreakpoints,
        parseGingaControlsMode,
        parseGingafMode,
        parsePort,
        parseRemoteDevices,
        parseVariables;

String buildGingaBrowserUrl(
  String currentHref,
  String selectedFile, {
  String? resolvedAppUrl,
}) {
  final current = Uri.parse(currentHref);
  final qIdx = selectedFile.indexOf('?');
  final rawPath = qIdx != -1 ? selectedFile.substring(0, qIdx) : selectedFile;
  final appValue = (resolvedAppUrl != null && resolvedAppUrl.isNotEmpty)
      ? resolvedAppUrl.split('?').first
      : rawPath;

  final configMap = <String, dynamic>{};
  final rawCurrentConfig = current.queryParameters['config']?.trim();
  if (rawCurrentConfig != null && rawCurrentConfig.startsWith('{')) {
    try {
      final decoded = json5Decode(rawCurrentConfig);
      if (decoded is Map) {
        configMap.addAll(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
  }

  configMap.remove('remoteDevicesEmbedded');
  configMap['app'] = appValue;

  if (qIdx != -1) {
    final extraQuery = selectedFile.substring(qIdx + 1).split('#').first;
    final extraParams = Uri.splitQueryString(extraQuery);
    for (final entry in extraParams.entries) {
      if (!GingaConfig.launchKeys.contains(entry.key) &&
          !GingaConfig.isSupportedVariableGroupKey(entry.key)) {
        throw FormatException(
          "Unsupported query parameter '${entry.key}'. Use valid GingaConfig keys.",
        );
      }
      if (entry.key == 'remoteDevicesEmbedded') {
        configMap[entry.key] = parseRemoteDevices(entry.value);
      } else {
        configMap[entry.key] = entry.value;
      }
    }
  }

  final String rawQuery;
  if (configMap.length == 1 && configMap.containsKey('app')) {
    final encodedApp = Uri.encodeQueryComponent(appValue)
        .replaceAll('%3A', ':')
        .replaceAll('%3a', ':')
        .replaceAll('%2F', '/')
        .replaceAll('%2f', '/');
    rawQuery = 'app=$encodedApp';
  } else {
    rawQuery = 'config=${Uri.encodeQueryComponent(jsonEncode(configMap))}';
  }

  return current.replace(query: rawQuery).toString();
}
