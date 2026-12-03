import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:get_it/get_it.dart';
import 'package:gingacc/gingacc.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugins/plugins_registry.dart';
import 'package:testbed_mqtt/testbed_mqtt.dart';
import 'package:video_player_media_kit/video_player_media_kit.dart';

import 'args.dart';
import 'ginga.dart';

export 'args.dart';

final _logger = Logger('ginga');

Future<void> _runHeadlessCcwsOnly(GingaConfig cfg) async {
  final port = cfg.port ?? ccwsDefaultPort;
  final ssdpPort = cfg.ssdpPort ?? ssdpDefaultPort;
  final gingacc = GingaCC(
    gingafMode: GingafMode.ccwsOnly,
    ccwsUrl: 'http://localhost:$port',
    config: cfg,
  );
  await gingacc.ccws.start(
    port: port,
    ssdpPort: ssdpPort,
    enableSsdp: true,
  );
  CcwsTestbedMqttBridge? mqttBridge;
  if (cfg.testbedMqtt != null && cfg.testbedMqtt!.isNotEmpty) {
    mqttBridge = CcwsTestbedMqttBridge(
      gingacc: gingacc,
      brokerUrl: cfg.testbedMqtt,
    );
    await mqttBridge.start();
  }
  final mqttStatus = (cfg.testbedMqtt != null && cfg.testbedMqtt!.isNotEmpty)
      ? 'testbed-mqtt: ${cfg.testbedMqtt}'
      : 'testbed-mqtt: disabled';
  stdout.writeln(
    '[gingaf] Running ccwsOnly on http://0.0.0.0:${gingacc.ccws.port} '
    '(SSDP ANNOUNCE udp:${gingacc.ccws.ssdpPort ?? ssdpPort}, $mqttStatus)',
  );

  final stopCompleter = Completer<void>();
  Future<void> shutdown() async {
    if (stopCompleter.isCompleted) return;
    stdout.writeln('[gingaf] Shutting down ccwsOnly...');
    gingacc.clearRemoteDevices();
    await mqttBridge?.stop();
    await gingacc.ccws.stop();
    stopCompleter.complete();
  }

  ProcessSignal.sigint.watch().listen((_) => unawaited(shutdown()));
  if (!Platform.isWindows) {
    ProcessSignal.sigterm.watch().listen((_) => unawaited(shutdown()));
  }

  await stopCompleter.future;
  exit(0);
}

Future<void> _runHeadlessDiscoveryOnly(GingaConfig cfg) async {
  final port = cfg.port ?? discoveryDefaultPort;
  final ssdpPort = cfg.ssdpPort ?? ssdpDefaultPort;
  final server = DiscoveryServer(
    port: port,
    ssdpPort: ssdpPort,
  );
  await server.start();
  stdout.writeln(
    '[gingaf] Running discoveryOnly on http://0.0.0.0:${server.port} '
    '(SSDP M-SEARCH udp:$ssdpPort)',
  );

  final stopCompleter = Completer<void>();
  Future<void> shutdown() async {
    if (stopCompleter.isCompleted) return;
    stdout.writeln('[gingaf] Shutting down discoveryOnly...');
    await server.stop();
    stopCompleter.complete();
  }

  ProcessSignal.sigint.watch().listen((_) => unawaited(shutdown()));
  if (!Platform.isWindows) {
    ProcessSignal.sigterm.watch().listen((_) => unawaited(shutdown()));
  }

  await stopCompleter.future;
  exit(0);
}

void main(List<String> args) async {
  Logger.root.level = Level.ALL;
  Logger.root.onRecord.listen((record) {
    final msg =
        '[${record.loggerName}] ${record.level.name}: ${record.message}';
    if (kIsWeb) {
      debugPrint(msg);
    } else {
      stdout.writeln(msg);
    }
  });

  if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
    WidgetsFlutterBinding.ensureInitialized();
  }

  final GingaLaunchResult launch;
  try {
    launch = await resolveGingaConfig(args: args);
  } on FormatException catch (e) {
    _logger.severe('Invalid launch configuration: ${e.message}');
    if (!kIsWeb) {
      stderr.writeln('Error: ${e.message}\n');
      stderr.write(gingaUsageMessage);
      exit(1);
    }
    return;
  }

  if (!kIsWeb && launch.isHelpRequested) {
    stdout.write(gingaUsageMessage);
    exit(0);
  }

  if (!kIsWeb && launch.printConfig) {
    stdout.writeln(launch.config.toJson(pretty: true));
    exit(0);
  }

  if (!kIsWeb && launch.config.mode == GingafMode.ccwsOnly) {
    await _runHeadlessCcwsOnly(launch.config);
    return;
  }

  if (!kIsWeb && launch.config.mode == GingafMode.discoveryOnly) {
    await _runHeadlessDiscoveryOnly(launch.config);
    return;
  }

  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb && (Platform.isWindows || Platform.isLinux)) {
    VideoPlayerMediaKit.ensureInitialized(
      windows: Platform.isWindows,
      linux: Platform.isLinux,
    );
  }

  if (!kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
    try {
      ProcessSignal.sigint.watch().listen((_) {
        exit(0);
      });
    } catch (_) {}
  }

  try {
    registerAllPlugins(GetIt.instance);
  } catch (_) {}

  if (!kIsWeb && launch.hasNoLaunchTarget) {
    stderr.write(gingaUsageMessage);
    exit(1);
  }

  if (launch.isStandaloneRemoteDevice) {
    final deviceClass = launch.config.remoteDevice ?? 'ncl-360-vr';
    final hasExplicitCcws =
        launch.config.ccwsUrl != null && launch.config.ccwsUrl!.isNotEmpty;
    final hasDiscoveryUrl = launch.config.discoveryUrl != null &&
        launch.config.discoveryUrl!.isNotEmpty;
    final useSsdpDiscovery = !hasExplicitCcws && (!kIsWeb || hasDiscoveryUrl);
    final gingacc = GingaCC(
      gingafMode: GingafMode.remoteDevice,
      ccwsUrl: launch.config.ccwsUrl,
      discoveryUrl: launch.config.discoveryUrl,
      config: launch.config,
    );
    final remoteKey = GlobalKey<RemoteDevicePlayerWidgetState>();
    runApp(
      MaterialApp(
        title: 'gingaf-remote',
        home: Scaffold(
          backgroundColor: const Color(0xFF1E1E1E),
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: const BoxDecoration(
                    color: Color(0xFF252526),
                    border: Border(
                      bottom: BorderSide(color: Color(0xFF2D2D2D), width: 1),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Remote Device class_id=$deviceClass',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFCCCCCC),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        key: const Key('standalone_remote_restart_button'),
                        tooltip: 'Restart Companion',
                        icon: const Icon(Icons.restart_alt_rounded, size: 14),
                        color: const Color(0xFF9E9E9E),
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 22, minHeight: 22),
                        onPressed: () => remoteKey.currentState?.restart(),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: RemoteDevicePlayerWidget(
                    key: remoteKey,
                    gingacc: gingacc,
                    deviceClass: deviceClass,
                    useSsdpDiscovery: useSsdpDiscovery,
                    ssdpPort: launch.config.ssdpPort ?? ssdpDefaultPort,
                    discoveryUrl: launch.config.discoveryUrl,
                    baseUrl: launch.config.ccwsUrl,
                    useRealWebSocket: true,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return;
  }

  final effectiveMode = launch.config.mode == GingafMode.appOnly
      ? GingafMode.appOnly
      : GingafMode.appWithCcws;
  final gingacc = GingaCC(
    gingafMode: effectiveMode,
    ccwsUrl: launch.config.ccwsUrl,
    discoveryUrl: launch.config.discoveryUrl,
    config: launch.config,
  );
  if (effectiveMode == GingafMode.appOnly) {
    final hasExplicitCcws =
        launch.config.ccwsUrl != null && launch.config.ccwsUrl!.isNotEmpty;
    if (!hasExplicitCcws) {
      await gingacc.discoverCcws(
        ssdpPort: launch.config.ssdpPort ?? ssdpDefaultPort,
      );
    }
    await gingacc.pullPrimaryState();
  }

  _logger.info(gingacc.config.toString());

  final gingaKey = GlobalKey<GingaState>();

  if (!kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
    try {
      stdin.transform(utf8.decoder).transform(const LineSplitter()).listen(
          (line) {
        final trimmed = line.trim();
        final lower = trimmed.toLowerCase();
        if (lower == 'continue' || lower == 'c' || lower == 'resume') {
          _logger.info('[Controller] Resuming presentation');
          gingaKey.currentState?.resume();
        } else if (lower == 'pause' || lower == 'p') {
          _logger.info('[Controller] Pausing presentation');
          gingaKey.currentState?.pause();
        } else if (lower == 'forward' || lower == 'f') {
          gingaKey.currentState?.forward2s();
        } else if (lower == 'toggle' || lower == 't') {
          gingaKey.currentState?.togglePause();
        } else if (lower.startsWith('bp ') ||
            lower.startsWith('breakpoints ')) {
          final parts = trimmed.substring(trimmed.indexOf(' ') + 1);
          final lines = parts
              .split(RegExp(r'[\s,]+'))
              .map((s) => int.tryParse(s.trim()))
              .whereType<int>()
              .toList();
          _logger.info('[Controller] Updated breakpoints: $lines');
          gingaKey.currentState?.setBreakpoints(lines);
        }
      }, onError: (e) {
        _logger.warning('[Controller] stdin listener error: $e');
      });
    } catch (e) {
      _logger.warning('[Controller] Could not listen to stdin: $e');
    }
  }

  runApp(Ginga(
    key: gingaKey,
    gingacc: gingacc,
  ));
}
