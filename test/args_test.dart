import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gingacc/gingacc.dart';
import 'package:gingaf/main.dart';

void main() {
  group('Desktop CLI & VS Code args', () {
    test('detects no-args launch target and help flags on desktop', () async {
      final empty = await resolveGingaConfig(
        args: [],
        environment: {},
        dartDefines: {},
        isWeb: false,
      );
      expect(empty.hasNoLaunchTarget, isTrue);
      expect(empty.isStandaloneRemoteDevice, isFalse);
      expect(empty.isHelpRequested, isFalse);

      final helpLong = await resolveGingaConfig(
        args: ['--help'],
        environment: {},
        dartDefines: {},
        isWeb: false,
      );
      expect(helpLong.isHelpRequested, isTrue);
      expect(isHelpRequested(['-h']), isTrue);
      expect(isHelpRequested(['--app', 'main.ncl']), isFalse);
    });

    test('parses every strict camelCase CLI flag', () async {
      final res = await resolveGingaConfig(
        args: [
          '--app',
          'examples/video.ncl',
          '--playground=true',
          '--ccws=false',
          '--breakpoints',
          '4,12',
          '--bounds=10,20,1920,1080',
          '--variables',
          '{"system.language": "eng", "service.id": "9"}',
          '-D',
          'user.age=30',
          '-Dchannel.num=5',
          '--users',
          '[{"id":"u1","name":"Alice"}]',
          '--mainAv',
          'https://example.com/stream.mp4',
          '--startMainAv=true',
          '--remoteDevices=ncl-360-vr,accessibility',
        ],
        environment: {},
        dartDefines: {},
        isWeb: false,
      );

      final cfg = res.config;
      expect(cfg.app, equals('examples/video.ncl'));
      expect(cfg.playground, isTrue);
      expect(cfg.ccws, isFalse);
      expect(cfg.breakpoints, equals([4, 12]));
      expect(
        cfg.bounds,
        equals(const (left: 10.0, top: 20.0, width: 1920.0, height: 1080.0)),
      );
      expect(cfg.variables['system.language'], equals('eng'));
      expect(cfg.variables['service.id'], equals('9'));
      expect(cfg.variables['user.age'], equals('30'));
      expect(cfg.variables['channel.num'], equals('5'));
      expect(cfg.users.getUser('u1')?.name, equals('Alice'));
      expect(cfg.mainAv, equals('https://example.com/stream.mp4'));
      expect(cfg.startMainAv, isTrue);
      expect(cfg.remoteDevices, equals(['ncl-360-vr', 'accessibility']));
      expect(res.hasNoLaunchTarget, isFalse);
      expect(res.isStandaloneRemoteDevice, isFalse);
    });

    test('parses short aliases and inline =false boolean flags', () async {
      final res = await resolveGingaConfig(
        args: [
          '-a=main.ncl',
          '-p=false',
          '-b=3,7',
          '--ccws=true',
          '--startMainAv=false',
        ],
        environment: {},
        dartDefines: {},
        isWeb: false,
      );

      expect(res.config.app, equals('main.ncl'));
      expect(res.config.playground, isFalse);
      expect(res.config.breakpoints, equals([3, 7]));
      expect(res.config.ccws, isTrue);
      expect(res.config.startMainAv, isFalse);
    });

    test('parses --config inline JSON and file path', () async {
      final inline = await resolveGingaConfig(
        args: [
          '-c',
          '{"app": "inline.ncl", "startMainAv": true, "mainAv": "inline.mp4"}',
        ],
        environment: {},
        dartDefines: {},
        isWeb: false,
      );
      expect(inline.hasExplicitConfig, isTrue);
      expect(inline.hasNoLaunchTarget, isFalse);
      expect(inline.config.app, equals('inline.ncl'));
      expect(inline.config.startMainAv, isTrue);
      expect(inline.config.mainAv, equals('inline.mp4'));
    });

    test('parses positional <app.ncl>, <ginga_config.json>, and <app-dir>/',
        () async {
      final savedCwd = Directory.current.path;
      final tempDir = Directory.systemTemp.createTempSync('ginga_pos_test_');
      try {
        final cfgFile = File('${tempDir.path}/ginga_config.json')
          ..writeAsStringSync(
            '{"startMainAv": true, "mainAv": "https://example.com/pos.mp4"}',
          );
        final appDir = Directory('${tempDir.path}/sample_dir')..createSync();
        final dirMain = File('${appDir.path}/main.ncl')
          ..writeAsStringSync('<ncl/>');
        File('${appDir.path}/ginga_config.json').writeAsStringSync(
          '{"mainAv": "https://example.com/dir_main.mp4", "breakpoints": [8]}',
        );

        final posApp = await resolveGingaConfig(
          args: ['examples/video.ncl'],
          environment: {},
          dartDefines: {},
          isWeb: false,
        );
        expect(posApp.config.app, equals('examples/video.ncl'));

        final posJson = await resolveGingaConfig(
          args: [cfgFile.path],
          environment: {},
          dartDefines: {},
          isWeb: false,
        );
        expect(posJson.hasExplicitConfig, isTrue);
        expect(posJson.hasNoLaunchTarget, isFalse);
        expect(posJson.config.startMainAv, isTrue);
        expect(posJson.config.mainAv, equals('https://example.com/pos.mp4'));

        final posDir = await resolveGingaConfig(
          args: ['${appDir.path}/'],
          environment: {},
          dartDefines: {},
          isWeb: false,
        );
        expect(Directory.current.path, equals(savedCwd));
        expect(posDir.config.app, equals(dirMain.path));
        expect(
          posDir.config.mainAv,
          equals('https://example.com/dir_main.mp4'),
        );
        expect(posDir.config.breakpoints, equals([8]));
      } finally {
        Directory.current = savedCwd;
        tempDir.deleteSync(recursive: true);
      }
    });

    test('detects standalone remote device mode', () async {
      final standalone = await resolveGingaConfig(
        args: ['--remoteDevices=ncl-360-vr'],
        environment: {},
        dartDefines: {},
        isWeb: false,
      );
      expect(standalone.isStandaloneRemoteDevice, isTrue);
      expect(standalone.hasNoLaunchTarget, isFalse);
      expect(standalone.config.remoteDevices, equals(['ncl-360-vr']));
    });

    test('round-trips GingaConfig.toCliArgs() cleanly', () async {
      final original = GingaConfig(
        app: 'examples/video.ncl',
        playground: true,
        ccws: true,
        startMainAv: true,
        mainAv: 'https://example.com/rt.mp4',
        bounds: const (left: 0, top: 0, width: 1920, height: 1080),
        breakpoints: const [5, 12],
        remoteDevices: const ['ncl-360-vr', 'accessibility'],
        variables: const {'system.language': 'eng', 'user.age': '25'},
        users: Users('[{"id":"u1","name":"Bob"}]'),
      );

      final roundTripped = await resolveGingaConfig(
        args: original.toCliArgs(),
        environment: {},
        dartDefines: {},
        isWeb: false,
      );

      expect(roundTripped.config.app, equals(original.app));
      expect(roundTripped.config.playground, equals(original.playground));
      expect(roundTripped.config.ccws, equals(original.ccws));
      expect(roundTripped.config.startMainAv, equals(original.startMainAv));
      expect(roundTripped.config.mainAv, equals(original.mainAv));
      expect(roundTripped.config.bounds, equals(original.bounds));
      expect(roundTripped.config.breakpoints, equals(original.breakpoints));
      expect(roundTripped.config.remoteDevices, equals(original.remoteDevices));
      expect(roundTripped.config.variables['system.language'], equals('eng'));
      expect(roundTripped.config.variables['user.age'], equals('25'));
      expect(roundTripped.config.users.getUser('u1')?.name, equals('Bob'));
    });

    test('rejects non-camelCase, --no-*, legacy, and unknown CLI flags', () {
      const badArgsList = [
        ['--remote-devices=ncl-360-vr'],
        ['--remote-device=ncl-360-vr'],
        ['--main-av=video.mp4'],
        ['--start-main-av'],
        ['--no-playground'],
        ['--no-ccws'],
        ['--appSrc=main.ncl'],
        ['--enablePlayground'],
        ['--unknownFlag=1'],
        ['-x'],
        ['--playground=invalidBool'],
      ];

      for (final badArgs in badArgsList) {
        expect(
          () => parseCliArgsToMap(badArgs),
          throwsA(isA<FormatException>()),
          reason: 'Expected FormatException for CLI args: $badArgs',
        );
      }
    });
  });

  group('flutter run & IDE (--dart-define, --dart-define-from-file, OS env)',
      () {
    test(
        'resolves GINGA_<camelCase>, GINGA_<UPPERCASE>, and bare dart-define keys',
        () async {
      final fromOsCamel = await resolveGingaConfig(
        args: [],
        environment: {
          'GINGA_app': 'env_app.ncl',
          'GINGA_playground': 'true',
          'GINGA_mainAv': 'env.mp4',
          'GINGA_startMainAv': 'true',
          'GINGA_breakpoints': '2,6',
          'GINGA_bounds': '0,0,1920,1080',
          'GINGA_remoteDevices': 'ncl-360-vr',
          'GINGA_variables': 'system.language=eng',
        },
        dartDefines: {},
        isWeb: false,
      );
      expect(fromOsCamel.config.app, equals('env_app.ncl'));
      expect(fromOsCamel.config.playground, isTrue);
      expect(fromOsCamel.config.mainAv, equals('env.mp4'));
      expect(fromOsCamel.config.startMainAv, isTrue);
      expect(fromOsCamel.config.breakpoints, equals([2, 6]));
      expect(fromOsCamel.config.bounds.width, equals(1920.0));
      expect(fromOsCamel.config.remoteDevices, equals(['ncl-360-vr']));
      expect(fromOsCamel.config.variables['system.language'], equals('eng'));

      final fromDefineFile = await resolveGingaConfig(
        args: [],
        environment: {},
        dartDefines: {
          'app': 'define_file.ncl',
          'playground': 'false',
          'ccws': 'true',
          'mainAv': 'define.mp4',
          'startMainAv': 'true',
          'remoteDevices': 'accessibility',
          'system.language': 'fra',
        },
        isWeb: false,
      );
      expect(fromDefineFile.config.app, equals('define_file.ncl'));
      expect(fromDefineFile.config.playground, isFalse);
      expect(fromDefineFile.config.ccws, isTrue);
      expect(fromDefineFile.config.mainAv, equals('define.mp4'));
      expect(fromDefineFile.config.startMainAv, isTrue);
      expect(fromDefineFile.config.remoteDevices, equals(['accessibility']));
      expect(fromDefineFile.config.variables['system.language'], equals('fra'));

      final fromUpperEnv = await resolveGingaConfig(
        args: [],
        environment: {
          'GINGA_APP': 'upper_app.ncl',
          'GINGA_PLAYGROUND': 'true',
          'GINGA_CCWS': 'true',
          'GINGA_MAINAV': 'upper.mp4',
          'GINGA_STARTMAINAV': 'true',
          'GINGA_BREAKPOINTS': '3,9',
          'GINGA_BOUNDS': '0,0,1280,720',
          'GINGA_REMOTEDEVICES': 'ncl-360-vr,acessibility',
          'GINGA_USERS': '[{"id":"u2","name":"UpperUser"}]',
          'GINGA_VARIABLES': 'service.id=77',
        },
        dartDefines: {},
        isWeb: false,
      );
      expect(fromUpperEnv.config.app, equals('upper_app.ncl'));
      expect(fromUpperEnv.config.playground, isTrue);
      expect(fromUpperEnv.config.ccws, isTrue);
      expect(fromUpperEnv.config.mainAv, equals('upper.mp4'));
      expect(fromUpperEnv.config.startMainAv, isTrue);
      expect(fromUpperEnv.config.breakpoints, equals([3, 9]));
      expect(
        fromUpperEnv.config.remoteDevices,
        equals(['ncl-360-vr', 'accessibility']),
      );
      expect(fromUpperEnv.config.users.getUser('u2')?.name, equals('UpperUser'));
      expect(fromUpperEnv.config.variables['service.id'], equals('77'));

      final camelBeatsUpper = parseEnvToMap({
        'GINGA_app': 'camel.ncl',
        'GINGA_APP': 'upper.ncl',
      });
      expect(camelBeatsUpper['app'], equals('camel.ncl'));
      expect(
        () => parseEnvToMap({'GINGA_playground': 'not_bool'}),
        throwsA(isA<FormatException>()),
      );
    });

    test(
        'enforces strict precedence: CLI > dartDefines > OS env > host > config',
        () async {
      final tempDir = Directory.systemTemp.createTempSync('ginga_prec_test_');
      try {
        final cfgFile = File('${tempDir.path}/ginga_config.json')
          ..writeAsStringSync('''{
            "app": "json_app.ncl",
            "mainAv": "json.mp4",
            "playground": false,
            "ccws": true,
            "breakpoints": [1],
            "variables": {
              "system.language": "por",
              "service.id": "json_svc",
              "channel.num": "1"
            }
          }''');

        final res = await resolveGingaConfig(
          args: ['--breakpoints=99', '-Dsystem.language=cli'],
          environment: {
            'GINGA_config': cfgFile.path,
            'GINGA_mainAv': 'os_env.mp4',
            'GINGA_variables': 'channel.num=2,system.language=os',
          },
          dartDefines: {
            'mainAv': 'define.mp4',
            'playground': 'true',
          },
          hostOverrides: {
            'mainAv': 'host.mp4',
            'app': 'host_app.ncl',
          },
          isWeb: false,
        );

        expect(res.config.breakpoints, equals([99]));
        expect(res.config.variables['system.language'], equals('cli'));
        expect(res.config.mainAv, equals('define.mp4'));
        expect(res.config.playground, isTrue);
        expect(res.config.variables['channel.num'], equals('2'));
        expect(res.config.app, equals('host_app.ncl'));
        expect(res.config.variables['service.id'], equals('json_svc'));
        expect(res.config.ccws, isTrue);
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    });
  });

  group('Web platform (Uri.base, query params, URL sync, host fallback)', () {
    test('routes /playground, /gingaf/, and /player/ paths properly', () async {
      final pg = await resolveGingaConfig(
        webUri: Uri.parse('http://localhost:5173/gingaf/playground/'),
        environment: {},
        dartDefines: {},
        isWeb: true,
      );
      expect(pg.config.playground, isTrue);

      final pgOverride = await resolveGingaConfig(
        webUri: Uri.parse(
          'http://localhost:5173/gingaf/playground/?app=video.ncl&playground=false',
        ),
        environment: {},
        dartDefines: {},
        isWeb: true,
      );
      expect(pgOverride.config.playground, isFalse);
      expect(pgOverride.config.app, equals('video.ncl'));

      final gingafPlayer = await resolveGingaConfig(
        webUri: Uri.parse('http://localhost:5173/gingaf/?app=video.ncl'),
        environment: {},
        dartDefines: {},
        isWeb: true,
      );
      expect(gingafPlayer.config.playground, isFalse);

      final playerPath = await resolveGingaConfig(
        webUri: Uri.parse('http://localhost:5173/player/index.html?app=a.ncl'),
        environment: {},
        dartDefines: {},
        isWeb: true,
      );
      expect(playerPath.config.playground, isFalse);
    });

    test(
        'parses strict camelCase query params and round-trips toQueryParameters',
        () async {
      final original = GingaConfig(
        app: 'examples/video.ncl',
        playground: true,
        ccws: true,
        startMainAv: true,
        mainAv: 'https://example.com/web.mp4',
        bounds: const (left: 0, top: 0, width: 1920, height: 1080),
        breakpoints: const [4, 12],
        remoteDevices: const ['ncl-360-vr', 'accessibility'],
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
        environment: {},
        dartDefines: {},
        isWeb: true,
      );

      expect(parsed.config.app, equals(original.app));
      expect(parsed.config.playground, isTrue);
      expect(parsed.config.ccws, isTrue);
      expect(parsed.config.startMainAv, isTrue);
      expect(parsed.config.mainAv, equals(original.mainAv));
      expect(parsed.config.bounds, equals(original.bounds));
      expect(parsed.config.breakpoints, equals(original.breakpoints));
      expect(parsed.config.remoteDevices, equals(original.remoteDevices));
      expect(parsed.config.variables['system.language'], equals('eng'));
      expect(parsed.config.variables['customVar'], equals('42'));
    });

    test('falls back to web hostOverrides when query params are absent',
        () async {
      final res = await resolveGingaConfig(
        webUri: Uri.parse('http://localhost:5173/gingaf/'),
        environment: {},
        dartDefines: {},
        hostOverrides: {
          'app': '/app/host.ncl',
          'remoteDevices': 'accessibility',
          'mainAv': 'host.mp4',
        },
        isWeb: true,
      );
      expect(res.config.app, equals('/app/host.ncl'));
      expect(res.config.remoteDevices, equals(['accessibility']));
      expect(res.config.mainAv, equals('host.mp4'));
      expect(res.config.playground, isFalse);

      final urlWins = await resolveGingaConfig(
        webUri: Uri.parse(
          'http://localhost:5173/gingaf/?app=/app/url.ncl&mainAv=url.mp4',
        ),
        environment: {},
        dartDefines: {},
        hostOverrides: {
          'app': '/app/host.ncl',
          'mainAv': 'host.mp4',
          'remoteDevices': 'accessibility',
        },
        isWeb: true,
      );
      expect(urlWins.config.app, equals('/app/url.ncl'));
      expect(urlWins.config.mainAv, equals('url.mp4'));
      expect(urlWins.config.remoteDevices, equals(['accessibility']));
    });

    test(
        'rejects hyphenated and legacy web query parameters with FormatException',
        () {
      const badUrls = [
        'http://localhost:5173/playground?remote-devices=ncl-360-vr',
        'http://localhost:5173/gingaf/?ginga_app=video.ncl',
        'http://localhost:5173/gingaf/?ginga_playground=true',
        'http://localhost:5173/gingaf/?appSrc=video.ncl',
        'http://localhost:5173/gingaf/?main-av=video.mp4',
        'http://localhost:5173/gingaf/?tv30=1',
        'http://localhost:5173/gingaf/?transparent=1',
        'http://localhost:5173/gingaf/?overlay=badBool',
        'http://localhost:5173/gingaf/?tv30testbed=badBool',
        'http://localhost:5173/gingaf/?unknownParam=1',
      ];

      for (final rawUrl in badUrls) {
        expect(
          () => parseWebUriToMap(Uri.parse(rawUrl)),
          throwsA(isA<FormatException>()),
          reason: 'Expected FormatException for URL: $rawUrl',
        );
      }

      expect(
        () => buildGingaBrowserUrl(
          'http://localhost:5173/playground',
          'multidevice/main.ncl?remote-devices=ncl-360-vr',
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('buildGingaBrowserUrl emits strict camelCase query parameters', () {
      final url = buildGingaBrowserUrl(
        'http://localhost:5173/playground',
        'multidevice/main.ncl?remoteDevices=ncl-360-vr,accessibility',
        resolvedAppUrl:
            'http://localhost:5173/examples/multidevice/main.ncl?remoteDevices=ncl-360-vr,accessibility',
      );
      expect(
        url,
        equals(
          'http://localhost:5173/playground?app=http://localhost:5173/examples/multidevice/main.ncl&remoteDevices=ncl-360-vr,accessibility',
        ),
      );
    });

    test(
        'supports URL fragment params, valueless booleans, overlay flags, and positional pairs',
        () async {
      final fragAndOverlay = await resolveGingaConfig(
        webUri: Uri.parse(
          'http://localhost:5173/gingaf/?tv30testbed=1&overlay=true&playground&ccws&startMainAv#app=frag.ncl&mainAv=frag.mp4&system.language=ita',
        ),
        environment: {},
        dartDefines: {},
        isWeb: true,
      );
      expect(fragAndOverlay.config.app, equals('frag.ncl'));
      expect(fragAndOverlay.config.mainAv, equals('frag.mp4'));
      expect(fragAndOverlay.config.playground, isTrue);
      expect(fragAndOverlay.config.ccws, isTrue);
      expect(fragAndOverlay.config.startMainAv, isTrue);
      expect(fragAndOverlay.config.variables['system.language'], equals('ita'));

      final queryBeatsFrag = parseWebUriToMap(
        Uri.parse('http://localhost:5173/gingaf/?app=query.ncl#app=frag.ncl'),
      );
      expect(queryBeatsFrag['app'], equals('query.ncl'));

      expect(
        () => parseWebUriToMap(
          Uri.parse('http://localhost:5173/gingaf/?playground=badBool'),
        ),
        throwsA(isA<FormatException>()),
      );

      final twoPos = parseCliArgsToMap([
        'examples/video.ncl',
        'examples/sbtvd/ginga_config.json',
        '-D=channel.num=12',
      ]);
      expect(twoPos['app'], equals('examples/video.ncl'));
      expect(twoPos['config'], equals('examples/sbtvd/ginga_config.json'));
      expect((twoPos['variables'] as Map)['channel.num'], equals('12'));

      for (final incomplete in const [
        ['--app'],
        ['-a'],
        ['-D'],
        ['a.ncl', 'b.json', 'extra_arg'],
      ]) {
        expect(
          () => parseCliArgsToMap(incomplete),
          throwsA(isA<FormatException>()),
          reason: '$incomplete',
        );
      }
    });
  });

  group('Sibling ginga_config.json auto-discovery via resolveGingaConfig', () {
    test(
        'loads sibling ginga_config.json without mutating cwd and preserves non-overridden fields',
        () async {
      final savedCwd = Directory.current.path;
      final tempDir =
          Directory.systemTemp.createTempSync('ginga_resolve_sibling_');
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

        final res = await resolveGingaConfig(
          args: [appFile.path, '--playground', '-Dsystem.language=deu'],
          environment: {},
          dartDefines: {},
          isWeb: false,
        );

        expect(Directory.current.path, equals(savedCwd));
        expect(res.config.app, equals(appFile.path));
        expect(res.config.playground, isTrue);
        expect(res.config.mainAv, equals('https://example.com/demo.mp4'));
        expect(res.config.startMainAv, isTrue);
        expect(res.config.breakpoints, equals([5, 10]));
        expect(res.config.variables['system.language'], equals('deu'));
        expect(res.config.variables['service.id'], equals('42'));
      } finally {
        Directory.current = savedCwd;
        tempDir.deleteSync(recursive: true);
      }
    });
  });
}
