import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import 'package:shelf/shelf.dart' as shelf;

import 'ccws.dart';

export 'ccws.dart';
export 'ginga_app_context.dart';
export 'ginga_config.dart';
export 'gingacc_plugins.dart';
export 'remote_device_client.dart';
export 'ssdp.dart';
export 'users.dart';

const bool _isWeb = bool.fromEnvironment('dart.library.js_interop');

bool isHttpUri(Object? source) {
  if (source is Uri) {
    return source.isScheme('http') || source.isScheme('https');
  }
  if (source is String) {
    return source.startsWith('http://') || source.startsWith('https://');
  }
  return false;
}

bool isXmlString(String? src) {
  if (src == null) return false;
  return src.trim().startsWith('<');
}

class GingaCC {
  final GingafMode gingafMode;
  String ccwsUrl;
  final String? discoveryUrl;
  GingaConfig config;
  late final CCWS ccws = CCWS(gingacc: this);

  bool get isCcwsHost =>
      gingafMode == GingafMode.appWithCcws ||
      gingafMode == GingafMode.ccwsOnly;

  bool get isCcwsClient =>
      gingafMode == GingafMode.appOnly ||
      gingafMode == GingafMode.remoteDevice;

  bool get isRemoteMirror => gingafMode == GingafMode.appOnly;
  final Map<String, GingaAppContext> _appContexts = {};
  final Map<String, Map<String, dynamic>> _appSnapshots = {};
  String? _activeAppContextId;
  final Map<String, Map<String, dynamic>> _remoteDevices = {};
  final Map<String, RemoteDeviceChannel> _remoteChannels = {};
  final StreamController<void> _remoteDevicesChangedController =
      StreamController<void>.broadcast();
  final List<Map<String, dynamic>> _forwardedMessages = [];
  final List<Map<String, dynamic>> _deviceToHostEvents = [];
  final Map<String, List<Map<String, dynamic>>> _hostToDeviceEventsByHandle =
      {};
  int _deviceEventSeq = 0;
  int _hostEventSeq = 0;
  int _lastPrimaryDeviceEventSeq = 0;
  Timer? _mirrorSyncTimer;
  bool _isPullingMirrorEvents = false;
  Future<void> _mirrorSendChain = Future<void>.value();
  int _nextRemoteDeviceIndex = 1;

  Users get users => config.users;

  Map<String, String> get systemVariables => config.variables;

  Stream<({String name, String value, String? userId})> get onVariableChanged =>
      config.onVariableChanged;

  Stream<void> get onRemoteDevicesChanged =>
      _remoteDevicesChangedController.stream;

  Map<String, Map<String, dynamic>> get remoteDevices =>
      Map.unmodifiable(_remoteDevices);

  List<RemoteDeviceChannel> get allRemoteDeviceChannels =>
      List.unmodifiable(_remoteChannels.values);

  List<Map<String, dynamic>> get forwardedMessages =>
      List.unmodifiable(_forwardedMessages);

  Map<String, Map<String, dynamic>> get appSnapshots =>
      Map.unmodifiable(_appSnapshots);

  String? get activeAppContextId => _activeAppContextId;

  Map<String, dynamic>? get activeAppSnapshot =>
      _activeAppContextId != null ? _appSnapshots[_activeAppContextId] : null;

  void saveAppContextSnapshot(
    String appContextId,
    Map<String, dynamic> snapshot,
  ) {
    _activeAppContextId = appContextId;
    _appSnapshots[appContextId] = Map<String, dynamic>.from(snapshot);
    if (isRemoteMirror) {
      unawaited(pushPrimaryAppContextSnapshot(appContextId));
    }
  }

  Map<String, dynamic>? getAppContextSnapshot([String? appContextId]) {
    final targetId = appContextId ?? _activeAppContextId;
    if (targetId == null) return null;
    final snap = _appSnapshots[targetId];
    return snap != null ? Map<String, dynamic>.from(snap) : null;
  }

  void clearAppContextSnapshots([String? appContextId]) {
    if (appContextId != null) {
      _appSnapshots.remove(appContextId);
      if (_activeAppContextId == appContextId) {
        _activeAppContextId =
            _appSnapshots.keys.isNotEmpty ? _appSnapshots.keys.last : null;
      }
    } else {
      _appSnapshots.clear();
      _activeAppContextId = null;
    }
  }

  Map<String, dynamic> toSnapshotJson() {
    return {
      'currentUserId': users.currentUserId,
      'users': users.allUsers
          .map(
            (u) => {
              'id': u.id,
              'name': u.name,
              'properties': u.properties,
            },
          )
          .toList(),
      'systemVariables': Map<String, String>.from(config.variables),
      'remoteDevices': _remoteDevices.values
          .map((d) => Map<String, dynamic>.from(d))
          .toList(),
      'activeAppContextId': _activeAppContextId,
      'appSnapshots': _appSnapshots.map(
        (k, v) => MapEntry(k, Map<String, dynamic>.from(v)),
      ),
      'deviceEventSeq': _deviceEventSeq,
    };
  }

  void _reconcileRemoteDevicesFromList(
    List<dynamic> rawDevices, {
    bool removeMissing = false,
  }) {
    final seenHandles = <String>{};
    for (final item in rawDevices.whereType<Map>()) {
      final handle = item['handle']?.toString();
      final deviceClass = item['deviceClass']?.toString() ?? '';
      if (deviceClass.isEmpty) continue;
      if (handle != null && handle.isNotEmpty) {
        seenHandles.add(handle);
        if (_remoteDevices.containsKey(handle)) continue;
      }
      final supportedTypes = (item['supportedTypes'] is List)
          ? (item['supportedTypes'] as List).map((e) => e.toString()).toList()
          : <String>['text/html'];
      final rawPort = item['wsPort'];
      final wsPort = rawPort is int
          ? rawPort
          : (rawPort != null ? int.tryParse(rawPort.toString()) : null);
      registerRemoteDevice(
        deviceClass: deviceClass,
        supportedTypes: supportedTypes,
        screenSize: item['screenSize']?.toString() ?? '1280, 720',
        screenGraphicSize:
            item['screenGraphicSize']?.toString() ?? '1280, 720',
        handle: handle,
        wsPort: wsPort,
        wsUrl: item['url']?.toString(),
      );
    }
    if (removeMissing) {
      final toRemove = _remoteDevices.keys
          .where((h) => !seenHandles.contains(h))
          .toList();
      for (final h in toRemove) {
        unregisterRemoteDevice(h);
      }
    }
  }

  void restoreFromSnapshotJson(Map<String, dynamic> json) {
    final rawUsers = json['users'];
    if (rawUsers is List) {
      users.clear();
      users.importUsers(rawUsers);
    }
    final currentUserId = json['currentUserId']?.toString();
    if (currentUserId != null && currentUserId.isNotEmpty) {
      users.setCurrentUser(currentUserId);
    }
    final rawVars = json['systemVariables'];
    if (rawVars is Map) {
      for (final entry in rawVars.entries) {
        config.setVariable(entry.key.toString(), entry.value.toString());
      }
    }
    final rawDevices = json['remoteDevices'];
    if (rawDevices is List) {
      _reconcileRemoteDevicesFromList(
        rawDevices,
        removeMissing: isRemoteMirror,
      );
    }
    final rawSnaps = json['appSnapshots'];
    if (rawSnaps is Map) {
      _appSnapshots.clear();
      for (final entry in rawSnaps.entries) {
        if (entry.value is Map) {
          _appSnapshots[entry.key.toString()] =
              Map<String, dynamic>.from(entry.value as Map);
        }
      }
    }
    final activeId = json['activeAppContextId']?.toString();
    if (activeId != null && activeId.isNotEmpty) {
      _activeAppContextId = activeId;
    }
  }

  Future<SsdpDiscoveryResult?> discoverCcws({
    int? ssdpPort,
    Duration timeout = const Duration(seconds: 2),
    bool allowFallback = false,
  }) async {
    final effectiveSsdpPort = ssdpPort ?? config.ssdpPort ?? ssdpDefaultPort;
    SsdpDiscoveryResult? result;
    if (discoveryUrl != null && discoveryUrl!.isNotEmpty) {
      result = await SsdpClient.discoverViaHttp(
        discoveryUrl!,
        ssdpPort: effectiveSsdpPort,
        timeout: timeout,
      );
    } else if (!_isWeb) {
      result = await SsdpClient.discoverWithTiming(
        port: effectiveSsdpPort,
        timeout: timeout,
        allowFallback: allowFallback,
      );
    }
    if (result != null && result.ccwsUrl != null && result.ccwsUrl!.isNotEmpty) {
      ccwsUrl = result.ccwsUrl!;
    }
    return result;
  }

  Future<bool> pullPrimaryState([String? baseUrl]) async {
    final base = (baseUrl ?? ccwsUrl).replaceAll(RegExp(r'/+$'), '');
    try {
      final response = await http.get(Uri.parse('$base/tv3/gingacc'));
      if (response.statusCode == 200 && response.body.isNotEmpty) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) {
          restoreFromSnapshotJson(Map<String, dynamic>.from(decoded));
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  Future<bool> pushPrimaryState([String? baseUrl]) async {
    final base = (baseUrl ?? ccwsUrl).replaceAll(RegExp(r'/+$'), '');
    try {
      final response = await http.put(
        Uri.parse('$base/tv3/gingacc'),
        headers: const {'content-type': 'application/json'},
        body: jsonEncode(toSnapshotJson()),
      );
      return response.statusCode == 200;
    } catch (_) {}
    return false;
  }

  Future<bool> pushPrimaryAppContextSnapshot(
    String appContextId, [
    String? baseUrl,
  ]) async {
    final snap = _appSnapshots[appContextId];
    if (snap == null) return false;
    final base = (baseUrl ?? ccwsUrl).replaceAll(RegExp(r'/+$'), '');
    try {
      final response = await http.put(
        Uri.parse(
          '$base/tv3/gingacc/app-context/${Uri.encodeComponent(appContextId)}',
        ),
        headers: const {'content-type': 'application/json'},
        body: jsonEncode(snap),
      );
      return response.statusCode == 200;
    } catch (_) {}
    return false;
  }

  Map<String, dynamic> getDeviceEventsSnapshot({int sinceSeq = 0}) {
    return {
      'seq': _deviceEventSeq,
      'remoteDevices': _remoteDevices.values
          .map((d) => Map<String, dynamic>.from(d))
          .toList(),
      'events': _deviceToHostEvents
          .where((e) => (e['seq'] as int) > sinceSeq)
          .toList(),
    };
  }

  Map<String, dynamic> getHostEventsForDevice(
    String handle, {
    int sinceSeq = 0,
  }) {
    final list = _hostToDeviceEventsByHandle[handle] ?? const [];
    return {
      'seq': _hostEventSeq,
      'handle': handle,
      'events': list.where((e) => (e['seq'] as int) > sinceSeq).toList(),
    };
  }

  Future<bool> _postHostMessageToPrimary(
    String handle,
    Map<String, dynamic> message, [
    String? baseUrl,
  ]) async {
    final base = (baseUrl ?? ccwsUrl).replaceAll(RegExp(r'/+$'), '');
    try {
      final response = await http.post(
        Uri.parse(
          '$base/tv3/gingacc/remote-device/${Uri.encodeComponent(handle)}/send',
        ),
        headers: const {'content-type': 'application/json'},
        body: jsonEncode(message),
      );
      return response.statusCode == 200;
    } catch (_) {}
    return false;
  }

  Future<void> flushMirrorQueue() => _mirrorSendChain;

  Future<bool> pullPrimaryEvents([String? baseUrl]) async {
    if (_isPullingMirrorEvents) return false;
    _isPullingMirrorEvents = true;
    final base = (baseUrl ?? ccwsUrl).replaceAll(RegExp(r'/+$'), '');
    try {
      final response = await http.get(
        Uri.parse(
          '$base/tv3/gingacc/events?sinceSeq=$_lastPrimaryDeviceEventSeq',
        ),
      );
      if (response.statusCode == 200 && response.body.isNotEmpty) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) {
          final rawDevices = decoded['remoteDevices'];
          if (rawDevices is List) {
            _reconcileRemoteDevicesFromList(rawDevices, removeMissing: true);
          }
          final rawEvents = decoded['events'];
          if (rawEvents is List) {
            for (final evt in rawEvents.whereType<Map>()) {
              final seq = evt['seq'];
              final seqInt = seq is int
                  ? seq
                  : (seq != null ? int.tryParse(seq.toString()) ?? 0 : 0);
              final handle = evt['handle']?.toString();
              final msg = evt['message'];
              if (seqInt > _lastPrimaryDeviceEventSeq) {
                _lastPrimaryDeviceEventSeq = seqInt;
              }
              if (handle != null && msg is Map) {
                _remoteChannels[handle]
                    ?.sendToHost(Map<String, dynamic>.from(msg));
              }
            }
          }
          final topSeq = decoded['seq'];
          final topSeqInt = topSeq is int
              ? topSeq
              : (topSeq != null ? int.tryParse(topSeq.toString()) ?? 0 : 0);
          if (topSeqInt > _lastPrimaryDeviceEventSeq) {
            _lastPrimaryDeviceEventSeq = topSeqInt;
          }
          return true;
        }
      }
    } catch (_) {
    } finally {
      _isPullingMirrorEvents = false;
    }
    return false;
  }

  void startMirrorSync({
    Duration interval = const Duration(milliseconds: 40),
  }) {
    if (!isRemoteMirror) return;
    _mirrorSyncTimer?.cancel();
    unawaited(pullPrimaryEvents());
    _mirrorSyncTimer = Timer.periodic(interval, (_) {
      unawaited(pullPrimaryEvents());
    });
  }

  void stopMirrorSync() {
    _mirrorSyncTimer?.cancel();
    _mirrorSyncTimer = null;
  }

  Map<String, dynamic> registerRemoteDevice({
    required String deviceClass,
    required List<String> supportedTypes,
    String screenSize = '1280, 720',
    String screenGraphicSize = '1280, 720',
    String? handle,
    int? wsPort,
    String? wsUrl,
  }) {
    final portIdx = _nextRemoteDeviceIndex++;
    String effectiveHandle = handle ?? '';
    if (effectiveHandle.isEmpty) {
      var classIdx = 1;
      while (_remoteDevices.containsKey('rd-$deviceClass-$classIdx')) {
        classIdx++;
      }
      effectiveHandle = 'rd-$deviceClass-$classIdx';
    }
    final effectiveWsPort = wsPort ?? (45000 + ((portIdx - 1) % 200));
    final effectiveWsUrl = wsUrl ?? 'ws://localhost:$effectiveWsPort';
    final channel = RemoteDeviceChannel(
      deviceClass: deviceClass,
      deviceId: effectiveHandle,
      wsPort: effectiveWsPort,
      wsUrl: effectiveWsUrl,
      supportedTypes: List<String>.from(supportedTypes),
      screenSize: screenSize,
      screenGraphicSize: screenGraphicSize,
    );
    final device = {
      'handle': effectiveHandle,
      'deviceClass': deviceClass,
      'supportedTypes': List<String>.from(supportedTypes),
      'url': effectiveWsUrl,
      'wsPort': effectiveWsPort,
      'screenSize': screenSize,
      'screenGraphicSize': screenGraphicSize,
    };
    _remoteDevices[effectiveHandle] = device;
    _remoteChannels[effectiveHandle] = channel;
    if (isCcwsHost) {
      channel.addHostObserver((msg) {
        final list = _hostToDeviceEventsByHandle.putIfAbsent(
          effectiveHandle,
          () => <Map<String, dynamic>>[],
        );
        list.add({
          'seq': ++_hostEventSeq,
          'message': Map<String, dynamic>.from(msg),
        });
        if (list.length > 500) {
          list.removeAt(0);
        }
      });
      channel.onDeviceMessage.listen((msg) {
        _deviceToHostEvents.add({
          'seq': ++_deviceEventSeq,
          'handle': effectiveHandle,
          'message': Map<String, dynamic>.from(msg),
        });
        if (_deviceToHostEvents.length > 500) {
          _deviceToHostEvents.removeAt(0);
        }
      });
    } else if (isRemoteMirror) {
      channel.addHostObserver((msg) {
        final copy = Map<String, dynamic>.from(msg);
        _mirrorSendChain = _mirrorSendChain.then(
          (_) => _postHostMessageToPrimary(effectiveHandle, copy),
        );
      });
    }
    channel.onClose.listen((_) {
      _hostToDeviceEventsByHandle.remove(effectiveHandle);
      if (_remoteDevices.remove(effectiveHandle) != null) {
        _remoteChannels.remove(effectiveHandle);
        if (!_remoteDevicesChangedController.isClosed) {
          _remoteDevicesChangedController.add(null);
        }
      }
    });
    if (!_remoteDevicesChangedController.isClosed) {
      _remoteDevicesChangedController.add(null);
    }
    return device;
  }

  RemoteDeviceChannel? getRemoteDeviceChannel(String handle) =>
      _remoteChannels[handle];

  List<RemoteDeviceChannel> getRemoteDeviceChannelsByClass(String classId) {
    return _remoteChannels.values
        .where((c) => !c.isClosed && c.deviceClass == classId)
        .toList();
  }

  bool unregisterRemoteDevice(String handle) {
    final removedDevice = _remoteDevices.remove(handle);
    final channel = _remoteChannels.remove(handle);
    if (channel != null && !channel.isClosed) {
      unawaited(channel.close());
    }
    if (removedDevice != null && !_remoteDevicesChangedController.isClosed) {
      _remoteDevicesChangedController.add(null);
    }
    return removedDevice != null;
  }

  List<Map<String, dynamic>> getRemoteDevicesByClass(String classId) {
    return _remoteDevices.values
        .where((d) => d['deviceClass'] == classId)
        .map(
          (d) => {
            'handle': d['handle'],
            'supportedTypes': d['supportedTypes'],
            'url': d['url'],
          },
        )
        .toList();
  }

  void recordForwardedMessage(Map<String, dynamic> payload) {
    _forwardedMessages.add(payload);
  }

  Future<({int statusCode, Map<String, String> headers, String body})>
      dispatchLocalCcwsRequest({
    required String method,
    required String path,
    Map<String, String>? headers,
    String? body,
  }) async {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('http://localhost:${ccws.port}$normalizedPath');
    final request = shelf.Request(
      method.toUpperCase(),
      uri,
      headers: headers,
      body: body,
    );
    final response = await ccws.handler(request);
    final responseBody = await response.readAsString();
    return (
      statusCode: response.statusCode,
      headers: Map<String, String>.from(response.headers),
      body: responseBody,
    );
  }

  void clearRemoteDevices() {
    stopMirrorSync();
    final channels = List<RemoteDeviceChannel>.from(_remoteChannels.values);
    _remoteDevices.clear();
    _remoteChannels.clear();
    _forwardedMessages.clear();
    _deviceToHostEvents.clear();
    _hostToDeviceEventsByHandle.clear();
    _nextRemoteDeviceIndex = 1;
    for (final ch in channels) {
      if (!ch.isClosed) {
        unawaited(ch.close());
      }
    }
    if (!_remoteDevicesChangedController.isClosed) {
      _remoteDevicesChangedController.add(null);
    }
  }

  void setSystemVariable(String name, String value, {String? userId}) {
    config.setVariable(name, value, userId: userId);
    if (isRemoteMirror) {
      unawaited(pushPrimaryState());
    }
  }

  void switchCurrentUser(String userId) {
    final user = config.users.getUser(userId);
    if (user == null) return;
    final changes = config.users.diffNewCurrentUser(user);
    config.users.setCurrentUser(userId);
    config.setVariable('currentUser', user.id, userId: 'currentUser');
    config.setVariable('system.user', user.id, userId: 'currentUser');
    config.setVariable('user.id', user.id, userId: 'currentUser');
    config.setVariable('user.name', user.name, userId: 'currentUser');
    for (final entry in user.properties.entries) {
      final valStr = entry.value.toString();
      config.setVariable('user.${entry.key}', valStr, userId: 'currentUser');
      config.setVariable(entry.key, valStr, userId: 'currentUser');
    }
    for (final entry in changes.entries) {
      config.setVariable(entry.key, entry.value, userId: 'currentUser');
    }
    if (isRemoteMirror) {
      unawaited(pushPrimaryState());
    }
  }

  Uri resolveUri(String src, [String? baseDirSrc]) => resolvePathUri(
        src,
        baseDirSrc: baseDirSrc,
      );

  Future<String?> loadContent(dynamic srcOrUri, [String? baseDirSrc]) =>
      loadPathContent(
        srcOrUri,
        baseDirSrc: baseDirSrc,
      );

  String? loadContentSync(dynamic srcOrUri, [String? baseDirSrc]) =>
      loadPathContentSync(
        srcOrUri,
        baseDirSrc: baseDirSrc,
      );

  GingaAppContext getAppContext({
    String? appContextId,
    String? applicationId,
    Uri? baseUri,
    Map<String, String>? virtualFiles,
  }) {
    final id = appContextId ?? applicationId;
    if (id == null) {
      throw ArgumentError('Either appContextId or applicationId is required');
    }
    final existing = _appContexts[id];
    if (existing != null) {
      if (baseUri != null) {
        existing.baseUri = baseUri;
      }
      if (virtualFiles != null) {
        existing.setVirtualFiles(virtualFiles);
      }
      return existing;
    }
    final ctx = GingaAppContext(
      appContextId: id,
      gingacc: this,
      baseUri: baseUri,
      virtualFiles: virtualFiles,
    );
    _appContexts[id] = ctx;
    return ctx;
  }

  List<String> get appContextIds => List.unmodifiable(_appContexts.keys);

  bool hasAppContext(String appContextId) =>
      _appContexts.containsKey(appContextId);

  GingaAppContext? findAppContext(String appContextId) =>
      _appContexts[appContextId];

  void removeAppContext(String appContextId) {
    final removed = _appContexts.remove(appContextId);
    removed?.dispose();
  }

  GingaCC({
    GingaConfig? config,
    GingafMode? gingafMode,
    String? ccwsUrl,
    String? discoveryUrl,
  })  : config = config ?? GingaConfig(),
        gingafMode = gingafMode ?? config?.mode ?? GingafMode.appWithCcws,
        ccwsUrl = ccwsUrl ??
            config?.ccwsUrl ??
            'http://localhost:$ccwsDefaultPort',
        discoveryUrl = discoveryUrl ?? config?.discoveryUrl;

  FutureOr<GingaConfig> loadConfig([
    dynamic configOrSrc,
    String? appSrc,
    Map<String, dynamic>? cliOverrides,
    Map<String, dynamic>? envOverrides,
    Map<String, dynamic>? hostOverrides,
  ]) {
    final hasOverrides = (cliOverrides != null && cliOverrides.isNotEmpty) ||
        (envOverrides != null && envOverrides.isNotEmpty) ||
        (hostOverrides != null && hostOverrides.isNotEmpty);
    if (configOrSrc is GingaConfig && !hasOverrides) {
      if (appSrc != null) {
        configOrSrc.app = appSrc;
      }
      config = configOrSrc;
      return config;
    }
    if (configOrSrc == null && appSrc == null && !hasOverrides) {
      config = GingaConfig();
      return config;
    }
    return _resolveLayeredConfig(
      configOrSrc: configOrSrc,
      appSrc: appSrc,
      cliOverrides: cliOverrides,
      envOverrides: envOverrides,
      hostOverrides: hostOverrides,
    ).then((cfg) {
      config = cfg;
      return cfg;
    });
  }

  String _stripQueryAndFragment(String raw) {
    final hashIdx = raw.indexOf('#');
    final withoutHash = hashIdx != -1 ? raw.substring(0, hashIdx) : raw;
    final qIdx = withoutHash.indexOf('?');
    return qIdx != -1 ? withoutHash.substring(0, qIdx) : withoutHash;
  }

  String? _findDefaultAppInDirectory(Directory dir) {
    for (final candidate in const ['main.ncl', 'index.ncl', 'index.html']) {
      final f = File(path.join(dir.path, candidate));
      if (f.existsSync()) {
        return f.path;
      }
    }
    try {
      final entries = dir.listSync().whereType<File>().where((f) {
        final lower = f.path.toLowerCase();
        return lower.endsWith('.ncl') ||
            lower.endsWith('.html') ||
            lower.endsWith('.htm');
      }).toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      if (entries.length == 1) {
        return entries.first.path;
      }
    } catch (_) {}
    return null;
  }

  Future<GingaConfig> _resolveLayeredConfig({
    dynamic configOrSrc,
    String? appSrc,
    Map<String, dynamic>? cliOverrides,
    Map<String, dynamic>? envOverrides,
    Map<String, dynamic>? hostOverrides,
  }) async {
    final cliLayer = cliOverrides != null
        ? GingaConfig.normalizeLayerMap(cliOverrides, allowConfigKey: true)
        : <String, dynamic>{};
    final envLayer = envOverrides != null
        ? GingaConfig.normalizeLayerMap(envOverrides, allowConfigKey: true)
        : <String, dynamic>{};
    final hostLayer = hostOverrides != null
        ? GingaConfig.normalizeLayerMap(hostOverrides, allowConfigKey: true)
        : <String, dynamic>{};

    final cliConfig = cliLayer.remove('config')?.toString().trim();
    final envConfig = envLayer.remove('config')?.toString().trim();
    final hostConfig = hostLayer.remove('config')?.toString().trim();
    final argConfig = configOrSrc is String ? configOrSrc.trim() : null;

    String? firstNonEmpty(List<String?> values) {
      for (final v in values) {
        if (v != null && v.isNotEmpty) return v;
      }
      return null;
    }

    final explicitConfig =
        firstNonEmpty([cliConfig, envConfig, hostConfig, argConfig]);

    final rawAppOverride = firstNonEmpty([
      cliLayer['app']?.toString().trim(),
      appSrc?.trim(),
      envLayer['app']?.toString().trim(),
      hostLayer['app']?.toString().trim(),
    ]);

    String? effectiveAppDir;
    String? fallbackDirApp;
    String? cleanCandidateApp;

    if (rawAppOverride != null && !isXmlString(rawAppOverride)) {
      cleanCandidateApp = _stripQueryAndFragment(rawAppOverride);
      if (!_isWeb &&
          !isHttpUri(cleanCandidateApp) &&
          !cleanCandidateApp.startsWith('file:') &&
          !cleanCandidateApp.startsWith('data:')) {
        final dir = Directory(cleanCandidateApp);
        if (dir.existsSync()) {
          effectiveAppDir = dir.path;
          fallbackDirApp = _findDefaultAppInDirectory(dir);
        }
      }
    }

    Map<String, dynamic> configLayer = <String, dynamic>{};
    String? configBaseDir = effectiveAppDir ?? cleanCandidateApp;

    if (explicitConfig != null) {
      configLayer = await GingaConfig.decodeJsonToMap(
        explicitConfig,
        baseDirSrc: configBaseDir,
        gingacc: this,
      );
      if (!explicitConfig.startsWith('{') &&
          !explicitConfig.startsWith('[') &&
          !explicitConfig.startsWith('data:')) {
        configBaseDir = explicitConfig;
      }
    } else if (effectiveAppDir != null) {
      final siblingFile = File(path.join(effectiveAppDir, 'ginga_config.json'));
      if (siblingFile.existsSync()) {
        configLayer = await GingaConfig.decodeJsonToMap(
          siblingFile.path,
          baseDirSrc: effectiveAppDir,
          gingacc: this,
        );
        configBaseDir = siblingFile.path;
      }
    } else if (cleanCandidateApp != null && cleanCandidateApp.isNotEmpty) {
      final configUri = resolveUri('ginga_config.json', cleanCandidateApp);
      final siblingContent = await loadContent(configUri);
      if (siblingContent != null) {
        configLayer = await GingaConfig.decodeJsonToMap(
          configUri.toString(),
          baseDirSrc: cleanCandidateApp,
          gingacc: this,
        );
        configBaseDir = isHttpUri(configUri)
            ? configUri.toString()
            : (configUri.isScheme('file')
                ? configUri.toFilePath()
                : cleanCandidateApp);
      }
    }

    if (effectiveAppDir != null) {
      final resolvedAppFromDir =
          configLayer['app']?.toString() ?? fallbackDirApp;
      if (resolvedAppFromDir != null && resolvedAppFromDir.isNotEmpty) {
        if (cliLayer['app']?.toString().trim() == rawAppOverride) {
          cliLayer['app'] = resolvedAppFromDir;
        }
        if (envLayer['app']?.toString().trim() == rawAppOverride) {
          envLayer['app'] = resolvedAppFromDir;
        }
        if (hostLayer['app']?.toString().trim() == rawAppOverride) {
          hostLayer['app'] = resolvedAppFromDir;
        }
      } else {
        if (cliLayer['app']?.toString().trim() == rawAppOverride) {
          cliLayer.remove('app');
        }
        if (envLayer['app']?.toString().trim() == rawAppOverride) {
          envLayer.remove('app');
        }
        if (hostLayer['app']?.toString().trim() == rawAppOverride) {
          hostLayer.remove('app');
        }
      }
    }

    final appArgLayer =
        (appSrc != null && appSrc.trim().isNotEmpty && effectiveAppDir == null)
            ? <String, dynamic>{'app': appSrc.trim()}
            : (effectiveAppDir != null &&
                    appSrc != null &&
                    !cliLayer.containsKey('app') &&
                    !configLayer.containsKey('app') &&
                    fallbackDirApp != null)
                ? <String, dynamic>{'app': fallbackDirApp}
                : <String, dynamic>{};

    final hasLaunchApp = rawAppOverride != null || configLayer['app'] != null;
    final defaultLayer = <String, dynamic>{
      if (hasLaunchApp && explicitConfig == null && configLayer.isEmpty)
        'ccws': true,
    };

    final merged = GingaConfig.mergeMaps([
      defaultLayer,
      configLayer,
      hostLayer,
      envLayer,
      appArgLayer,
      cliLayer,
    ]);

    if (!merged.containsKey('remoteDevicesEmbedded') &&
        merged['app'] is String) {
      final fromSrc =
          extractRemoteDevicesEmbeddedFromSrc(merged['app'] as String);
      if (fromSrc.isNotEmpty) {
        merged['remoteDevicesEmbedded'] = fromSrc;
      }
    }

    return GingaConfig.fromMap(
      merged,
      baseDirSrc: configBaseDir,
      gingacc: this,
    );
  }
}
