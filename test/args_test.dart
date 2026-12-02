import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gingacc/gingacc.dart';
import 'package:gingaf/args.dart';

void main() {
  group('Desktop CLI single-parameter JSON5 launch', () {
    test('detects no-args launch target, help flags, and --print-config',
        () async {
      final empty = await resolveGingaConfig(
        args: [],
        dartDefines: {},
        isWeb: false,
      );
      expect(empty.hasNoLaunchTarget, isTrue);
      expect(empty.isHelpRequested, isFalse);

      final helpLong = await resolveGingaConfig(
        args: ['--help'],
        dartDefines: {},
        isWeb: false,
      );
      expect(helpLong.isHelpRequested, isTrue);
      expect(helpLong.hasNoLaunchTarget, isFalse);

      final printCfg = await resolveGingaConfig(
        args: ['--print-config', '{mode:"ccwsOnly",port:44642}'],
        dartDefines: {},
        isWeb: false,
      );
      expect(printCfg.printConfig, isTrue);
      expect(printCfg.config.mode, equals(GingafMode.ccwsOnly));
      expect(printCfg.config.port, equals(44642));
    });

    test('parses inline JSON5 config and file path config', () async {
      final inline = await resolveGingaConfig(
        args: [
          '{app:"examples/video.ncl",playground:true,ccws:true,startMainAv:true,mainAv:"https://example.com/a.mp4",bounds:[10,20,640,360],breakpoints:[3,9],remoteDevicesEmbedded:["ncl-360-vr","html-accessibility"],testbedMqtt:true,variables:{"system.language":"eng","custom.k":"v"},users:[{id:"u1",name:"Alice",properties:{age:30}}]}',
        ],
        dartDefines: {},
        isWeb: false,
      );
      expect(inline.hasExplicitConfig, isTrue);
      expect(inline.config.app, equals('examples/video.ncl'));
      expect(inline.config.playground, isTrue);
      expect(inline.config.ccws, isTrue);
      expect(inline.config.startMainAv, isTrue);
      expect(inline.config.mainAv, equals('https://example.com/a.mp4'));
      expect(
        inline.config.bounds,
        equals(const (left: 10.0, top: 20.0, width: 640.0, height: 360.0)),
      );
      expect(inline.config.breakpoints, equals([3, 9]));
      expect(
        inline.config.remoteDevicesEmbedded,
        equals(['ncl-360-vr', 'html-accessibility']),
      );
      expect(inline.config.testbedMqtt, equals(defaultTestbedMqttUrl));
      expect(inline.config.variables['system.language'], equals('eng'));
      expect(inline.config.variables['custom.k'], equals('v'));
      expect(inline.config.users.getUser('u1')?.name, equals('Alice'));

      final tempDir = Directory.systemTemp.createTempSync('gingaf_cfg_test_');
      try {
        final cfgFile = File('${tempDir.path}/custom.json')
          ..writeAsStringSync(
            '{app:"examples/video.ncl",overlay:true,testbedMqtt:"mqtt://127.0.0.1:1884"}',
          );
        final fromFile = await resolveGingaConfig(
          args: [cfgFile.path],
          dartDefines: {},
          isWeb: false,
        );
        expect(fromFile.hasExplicitConfig, isTrue);
        expect(fromFile.config.overlay, isTrue);
        expect(fromFile.config.testbedMqtt, equals('mqtt://127.0.0.1:1884'));

        final explicitFlag = await resolveGingaConfig(
          args: ['--config', cfgFile.path],
          dartDefines: {},
          isWeb: false,
        );
        expect(explicitFlag.config.overlay, isTrue);
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('parses single app positional or --app and auto-discovers sibling ginga_config.json',
        () async {
      final savedCwd = Directory.current.path;
      final tempDir =
          Directory.systemTemp.createTempSync('gingaf_sibling_test_');
      try {
        final appDir = Directory('${tempDir.path}/demo')..createSync();
        final appFile = File('${appDir.path}/main.ncl')
          ..writeAsStringSync('<ncl/>');
        File('${appDir.path}/ginga_config.json').writeAsStringSync('''{
          "mainAv": "https://example.com/demo.mp4",
          "startMainAv": true,
          "breakpoints": [5, 10],
          "variables": {
            "system.language": "eng",
            "service.id": "42"
          }
        }''');

        final fromFile = await resolveGingaConfig(
          args: [appFile.path],
          dartDefines: {},
          isWeb: false,
        );
        expect(Directory.current.path, equals(savedCwd));
        expect(fromFile.config.app, equals(appFile.path));
        expect(fromFile.config.mainAv, equals('https://example.com/demo.mp4'));
        expect(fromFile.config.startMainAv, isTrue);
        expect(fromFile.config.breakpoints, equals([5, 10]));
        expect(fromFile.config.variables['system.language'], equals('eng'));

        final fromDir = await resolveGingaConfig(
          args: ['--app=${appDir.path}'],
          dartDefines: {},
          isWeb: false,
        );
        expect(fromDir.config.app, equals(appFile.path));
        expect(fromDir.config.variables['service.id'], equals('42'));
      } finally {
        Directory.current = savedCwd;
        tempDir.deleteSync(recursive: true);
      }
    });

    test('rejects passing both app and config, duplicate args, and legacy flags',
        () {
      expect(
        () => parseCliArgsToLaunchInput(
          ['--app=examples/video.ncl', '--config={overlay:true}'],
        ),
        throwsFormatException,
      );
      expect(
        () => parseCliArgsToLaunchInput(
          ['examples/video.ncl', 'ginga_config.json'],
        ),
        throwsFormatException,
      );
      expect(
        () => parseCliArgsToLaunchInput(['--playground']),
        throwsFormatException,
      );
      expect(
        () => parseCliArgsToLaunchInput(['--mode=ccwsOnly']),
        throwsFormatException,
      );
      expect(
        () => parseCliArgsToLaunchInput(['--testbed-mqtt']),
        throwsFormatException,
      );
    });

    test('round-trips GingaConfig.toCliArgs() cleanly', () async {
      final original = GingaConfig(
        mode: GingafMode.ccwsOnly,
        port: 44642,
        ssdpPort: 1900,
        testbedMqtt: 'mqtt://127.0.0.1:1884',
      );
      final roundTripped = await resolveGingaConfig(
        args: original.toCliArgs(),
        dartDefines: {},
        isWeb: false,
      );
      expect(roundTripped.config.mode, equals(GingafMode.ccwsOnly));
      expect(roundTripped.config.port, equals(44642));
      expect(roundTripped.config.ssdpPort, equals(1900));
      expect(roundTripped.config.testbedMqtt, equals('mqtt://127.0.0.1:1884'));
    });

    test('resolves compile-time --dart-define GINGA_CONFIG/GINGA_APP and prioritizes CLI',
        () async {
      final fromDefine = await resolveGingaConfig(
        args: [],
        dartDefines: {'GINGA_CONFIG': '{playground:true,app:"define.ncl"}'},
        isWeb: false,
      );
      expect(fromDefine.config.playground, isTrue);
      expect(fromDefine.config.app, equals('define.ncl'));

      final cliWins = await resolveGingaConfig(
        args: ['cli.ncl'],
        dartDefines: {'GINGA_CONFIG': '{playground:true,app:"define.ncl"}'},
        isWeb: false,
      );
      expect(cliWins.config.app, equals('cli.ncl'));
      expect(cliWins.config.playground, isFalse);

      expect(
        () => parseDefinesInput(
          {'GINGA_CONFIG': '{playground:true}', 'GINGA_APP': 'a.ncl'},
        ),
        throwsFormatException,
      );
    });
  });

  group('Web single-parameter GET and host config', () {
    test('routes /playground, /gingaf/, and /player/ paths properly', () async {
      final pg = await resolveGingaConfig(
        webUri: Uri.parse('http://localhost:5173/gingaf/playground/'),
        dartDefines: {},
        isWeb: true,
      );
      expect(pg.config.playground, isTrue);

      final pgOverride = await resolveGingaConfig(
        webUri: Uri.parse(
          'http://localhost:5173/gingaf/playground/?config={app:"video.ncl",playground:false}',
        ),
        dartDefines: {},
        isWeb: true,
      );
      expect(pgOverride.config.playground, isFalse);
      expect(pgOverride.config.app, equals('video.ncl'));

      final pgApp = await resolveGingaConfig(
        webUri: Uri.parse(
          'http://localhost:5173/gingaf/playground/?app=video.ncl',
        ),
        dartDefines: {},
        isWeb: true,
      );
      expect(pgApp.config.playground, isTrue);
      expect(pgApp.config.app, equals('video.ncl'));
    });

    test('parses inline JSON5 ?config, base64 data URI, and round-trips toQueryParameters',
        () async {
      final original = GingaConfig(
        app: 'examples/video.ncl',
        playground: true,
        ccws: true,
        startMainAv: true,
        mainAv: 'https://example.com/web.mp4',
        bounds: const (left: 0, top: 0, width: 1920, height: 1080),
        breakpoints: const [4, 12],
        remoteDevicesEmbedded: const ['ncl-360-vr', 'accessibility'],
        variables: const {'system.language': 'eng', 'customVar': '42'},
      );

      final uri = Uri(
        scheme: 'http',
        host: 'localhost',
        port: 5173,
        path: '/gingaf/',
        queryParameters: original.toQueryParameters(),
      );

      final parsed = await resolveGingaConfig(
        webUri: uri,
        dartDefines: {},
        isWeb: true,
      );

      expect(parsed.config.app, equals(original.app));
      expect(parsed.config.playground, isTrue);
      expect(parsed.config.ccws, isTrue);
      expect(parsed.config.startMainAv, isTrue);
      expect(parsed.config.mainAv, equals('https://example.com/web.mp4'));
      expect(parsed.config.bounds, equals(original.bounds));
      expect(parsed.config.breakpoints, equals([4, 12]));
      expect(parsed.config.remoteDevicesEmbedded, equals(['ncl-360-vr', 'accessibility']));
      expect(parsed.config.variables['system.language'], equals('eng'));
      expect(parsed.config.variables['customVar'], equals('42'));

      final b64 = base64Encode(
        utf8.encode(jsonEncode({'app': 'b64.ncl', 'overlay': true})),
      );
      final dataUri = Uri(
        scheme: 'http',
        host: 'localhost',
        port: 5173,
        path: '/gingaf/',
        queryParameters: {'config': 'data:application/json;base64,$b64'},
      );
      final fromData = await resolveGingaConfig(
        webUri: dataUri,
        dartDefines: {},
        isWeb: true,
      );
      expect(fromData.config.app, equals('b64.ncl'));
      expect(fromData.config.overlay, isTrue);
    });

    test('falls back to window.GingaConfig hostOverrides and rejects dual or unknown query params',
        () async {
      final fromHost = await resolveGingaConfig(
        webUri: Uri.parse('http://localhost:5173/gingaf/'),
        hostOverrides: {'app': 'host.ncl', 'overlay': true},
        dartDefines: {},
        isWeb: true,
      );
      expect(fromHost.config.app, equals('host.ncl'));
      expect(fromHost.config.overlay, isTrue);

      await expectLater(
        () => resolveGingaConfig(
          webUri: Uri.parse(
            'http://localhost:5173/gingaf/?app=a.ncl&config={overlay:true}',
          ),
          dartDefines: {},
          isWeb: true,
        ),
        throwsFormatException,
      );
      await expectLater(
        () => resolveGingaConfig(
          webUri: Uri.parse('http://localhost:5173/gingaf/?overlay=true'),
          dartDefines: {},
          isWeb: true,
        ),
        throwsFormatException,
      );
    });

    test('buildGingaBrowserUrl emits ?app or ?config JSON', () {
      final simple = buildGingaBrowserUrl(
        'http://localhost:5173/gingaf/playground/?app=old.ncl',
        'examples/video.ncl',
      );
      expect(
        simple,
        equals('http://localhost:5173/gingaf/playground/?app=examples/video.ncl'),
      );

      final withEmbedded = buildGingaBrowserUrl(
        'http://localhost:5173/gingaf/playground/',
        'multidevice/multidevice_vlibras_vr360.ncl?remoteDevicesEmbedded=ncl-360-vr,html-accessibility',
      );
      final parsedUri = Uri.parse(withEmbedded);
      expect(parsedUri.queryParameters.keys.toList(), equals(['config']));
      final map =
          jsonDecode(parsedUri.queryParameters['config']!) as Map<String, dynamic>;
      expect(map['app'], equals('multidevice/multidevice_vlibras_vr360.ncl'));
      expect(
        map['remoteDevicesEmbedded'],
        equals(['ncl-360-vr', 'html-accessibility']),
      );
    });
  });

  group('Mobile Intent, deep-link, and bundled asset launch', () {
    test('resolves Intent GINGA_CONFIG, deep-link URI, and bundled asset fallback',
        () async {
      final fromIntent = await resolveGingaConfig(
        mobileLaunch: {
          'GINGA_CONFIG':
              '{mode:"remoteDevice",remoteDevice:"ncl-360-vr",ccwsUrl:"http://192.168.0.10:44642"}',
        },
        dartDefines: {},
        isWeb: false,
        isMobile: true,
      );
      expect(fromIntent.config.mode, equals(GingafMode.remoteDevice));
      expect(fromIntent.config.remoteDevice, equals('ncl-360-vr'));
      expect(fromIntent.config.ccwsUrl, equals('http://192.168.0.10:44642'));

      final fromDeepLink = await resolveGingaConfig(
        mobileLaunch: {
          'uri':
              'gingaf://open?config={app:"https://example.com/main.ncl",overlay:true}',
        },
        dartDefines: {},
        isWeb: false,
        isMobile: true,
      );
      expect(fromDeepLink.config.app, equals('https://example.com/main.ncl'));
      expect(fromDeepLink.config.overlay, isTrue);

      final fromBundled = await resolveGingaConfig(
        mobileLaunch: {},
        bundledConfigJson: '{app:"assets/demo.ncl",playground:true}',
        dartDefines: {},
        isWeb: false,
        isMobile: true,
      );
      expect(fromBundled.config.app, equals('assets/demo.ncl'));
      expect(fromBundled.config.playground, isTrue);
    });
  });
}
