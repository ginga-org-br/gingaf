import 'package:gingacc/ginga_config.dart';

export 'package:gingacc/ginga_config.dart'
    show
        extractRemoteDevicesFromSrc,
        formatBounds,
        normalizeRemoteDeviceClass,
        parseBoolFlag,
        parseBounds,
        parseBreakpoints,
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
  final nextParams = Map<String, String>.from(current.queryParameters);
  nextParams['app'] = appValue;
  nextParams.remove('remoteDevices');

  if (qIdx != -1) {
    final extraQuery = selectedFile.substring(qIdx + 1).split('#').first;
    final extraParams = Uri.splitQueryString(extraQuery);
    for (final entry in extraParams.entries) {
      if (!GingaConfig.launchKeys.contains(entry.key) &&
          !GingaConfig.isSupportedVariableGroupKey(entry.key)) {
        throw FormatException(
          "Unsupported query parameter '${entry.key}'. Use strict camelCase parameters.",
        );
      }
      nextParams[entry.key] = entry.value;
    }
  }

  final rawQuery = nextParams.entries.map((e) {
    final encodedKey = Uri.encodeQueryComponent(e.key);
    final encodedVal = Uri.encodeQueryComponent(e.value)
        .replaceAll('%3A', ':')
        .replaceAll('%3a', ':')
        .replaceAll('%2F', '/')
        .replaceAll('%2f', '/')
        .replaceAll('%2C', ',')
        .replaceAll('%2c', ',');
    return '$encodedKey=$encodedVal';
  }).join('&');

  return current.replace(query: rawQuery).toString();
}
