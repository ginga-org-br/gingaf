import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:gingacc/ginga_config.dart';
import 'package:web/web.dart' as web;

import 'arg_parsers.dart';
import 'web_utils_web_tv30_testbed.dart' deferred as tv30_testbed;

export 'arg_parsers.dart' show buildGingaBrowserUrl;

const Map<String, List<String>> _sessionStorageAliases = {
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

Uri? getCurrentWebUri() {
  try {
    return Uri.parse(web.window.location.href);
  } catch (_) {
    return null;
  }
}

String? _getSessionStorageItem(String key) {
  try {
    final localVal = web.window.sessionStorage.getItem(key);
    if (localVal != null && localVal.isNotEmpty) return localVal;
  } catch (_) {}
  try {
    final parent = web.window.parent;
    if (parent != null && parent != web.window) {
      final parentVal = parent.sessionStorage.getItem(key);
      if (parentVal != null && parentVal.isNotEmpty) return parentVal;
    }
  } catch (_) {}
  return null;
}

void _extractHostObject(JSObject? obj, Map<String, dynamic> target) {
  if (obj == null) return;
  for (final key in GingaConfig.launchKeys) {
    if (target.containsKey(key)) continue;
    try {
      if (obj.hasProperty(key.toJS).toDart) {
        final val = obj.getProperty<JSAny?>(key.toJS)?.dartify();
        if (val != null && val.toString().trim().isNotEmpty) {
          target[key] = val;
        }
      }
    } catch (_) {}
  }
}

Map<String, dynamic> getWebHostConfigOverrides() {
  final overrides = <String, dynamic>{};

  try {
    for (final name in const ['Ginga', 'GingaApp']) {
      if (web.window.hasProperty(name.toJS).toDart) {
        _extractHostObject(
          web.window.getProperty<JSObject?>(name.toJS),
          overrides,
        );
      }
    }
  } catch (_) {}

  try {
    final parent = web.window.parent;
    if (parent != null && parent != web.window) {
      for (final name in const ['Ginga', 'GingaApp']) {
        if (parent.hasProperty(name.toJS).toDart) {
          _extractHostObject(
            parent.getProperty<JSObject?>(name.toJS),
            overrides,
          );
        }
      }
    }
  } catch (_) {}

  for (final entry in _sessionStorageAliases.entries) {
    if (overrides.containsKey(entry.key)) continue;
    for (final storageKey in entry.value) {
      final raw = _getSessionStorageItem(storageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        overrides[entry.key] = raw.trim();
        break;
      }
    }
  }

  return overrides;
}

String? lastSyncedBrowserUrl;

void updateGingaBrowserUrl(
  String selectedFile, {
  String? resolvedAppUrl,
}) {
  try {
    final newUrl = buildGingaBrowserUrl(
      web.window.location.href,
      selectedFile,
      resolvedAppUrl: resolvedAppUrl,
    );
    lastSyncedBrowserUrl = newUrl;
    web.window.history.replaceState(null, '', newUrl);
  } catch (e) {
    debugPrint('Failed to update browser URL: $e');
  }
}

void notifyParentAppExited() {
  try {
    web.window.parent?.postMessage('ginga_app_exited'.toJS, '*'.toJS);
  } catch (e) {
    debugPrint('Failed to notify parent app exited: $e');
  }
}

bool isTv30Testbed() {
  try {
    final query = Uri.parse(web.window.location.href).queryParameters;
    final tv30Param = query['tv30testbed'];
    final overlayParam = query['overlay'];
    if ((tv30Param != null &&
            (tv30Param.isEmpty || parseBoolFlag(tv30Param) == true)) ||
        (overlayParam != null &&
            (overlayParam.isEmpty || parseBoolFlag(overlayParam) == true))) {
      return true;
    }
    final parent = web.window.parent;
    if (parent != null && parent != web.window) {
      return true;
    }
  } catch (_) {}
  return false;
}

Future<void Function()?> attachTv30Testbed({
  required void Function(String nclKey) onKey,
  void Function(double time)? onTime,
  void Function(String event)? onStreamEvent,
}) async {
  if (!isTv30Testbed()) return null;
  await tv30_testbed.loadLibrary();
  return tv30_testbed.subscribeTv30Testbed(
    onKey: onKey,
    onTime: onTime,
    onStreamEvent: onStreamEvent,
  );
}
