import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:json5/json5.dart';
import 'package:web/web.dart' as web;

import 'arg_parsers.dart';
import 'web_utils_web_tv30_testbed.dart' deferred as tv30_testbed;

export 'arg_parsers.dart' show buildGingaBrowserUrl;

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

Map<String, dynamic>? _readJsConfigFromWindow(web.Window target) {
  try {
    if (!target.hasProperty('GingaConfig'.toJS).toDart) return null;
    final raw = target.getProperty<JSAny?>('GingaConfig'.toJS)?.dartify();
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    if (raw is String && raw.trim().isNotEmpty) {
      return {'config': raw.trim()};
    }
  } catch (_) {}
  return null;
}

Map<String, dynamic> getWebHostConfigOverrides() {
  final own = _readJsConfigFromWindow(web.window);
  if (own != null && own.isNotEmpty) return own;

  try {
    final parent = web.window.parent;
    if (parent != null && parent != web.window) {
      final fromParent = _readJsConfigFromWindow(parent);
      if (fromParent != null && fromParent.isNotEmpty) return fromParent;
    }
  } catch (_) {}

  final storedConfig = _getSessionStorageItem('GINGA_CONFIG');
  if (storedConfig != null && storedConfig.trim().isNotEmpty) {
    return {'config': storedConfig.trim()};
  }

  final storedApp = _getSessionStorageItem('GINGA_APP');
  if (storedApp != null && storedApp.trim().isNotEmpty) {
    return {'app': storedApp.trim()};
  }

  return const {};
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
    final uri = Uri.parse(web.window.location.href);
    final rawConfig = uri.queryParameters['config']?.trim();
    if (rawConfig != null && rawConfig.startsWith('{')) {
      final decoded = json5Decode(rawConfig);
      if (decoded is Map) {
        if (parseBoolFlag(decoded['playground']) == true) {
          return false;
        }
        if (parseBoolFlag(decoded['overlay']) == true) {
          return true;
        }
      }
    }
    final hostOverrides = getWebHostConfigOverrides();
    if (parseBoolFlag(hostOverrides['playground']) == true) {
      return false;
    }
    if (parseBoolFlag(hostOverrides['overlay']) == true) {
      return true;
    }
  } catch (_) {}
  return false;
}

Future<void Function()?> attachTv30Testbed({
  bool? enabled,
  required void Function(String nclKey) onKey,
  void Function(double time)? onTime,
  void Function(String event)? onStreamEvent,
}) async {
  if (!(enabled ?? isTv30Testbed())) return null;
  await tv30_testbed.loadLibrary();
  return tv30_testbed.subscribeTv30Testbed(
    onKey: onKey,
    onTime: onTime,
    onStreamEvent: onStreamEvent,
  );
}
