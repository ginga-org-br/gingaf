import 'dart:convert';
import 'dart:io';

import 'package:gingacc/gingacc.dart';
import 'package:test/test.dart';

void main() {
  group('GingaConfig strict camelCase schema', () {
    test('constructor initializes defaults and variables', () {
      final config = GingaConfig();
      expect(config.app, isNull);
      expect(config.playground, isFalse);
      expect(config.ccws, isFalse);
      expect(config.startMainAv, isFalse);
      expect(config.mainAv, equals(GingaConfig.defaultMainAv));
      expect(config.bounds, equals(GingaConfig.defaultBounds));
      expect(config.breakpoints, isEmpty);
      expect(config.remoteDevicesEmbedded, isEmpty);
      expect(config.variables['system.language'], equals('por'));
      expect(config.variables['system.screenSize'], equals('1280,720'));
      expect(config.variables['system.screenGraphicSize'], equals('1280,720'));
      expect(config.users.isEmpty, isTrue);
    });

    test('constructor accepts all strict camelCase named parameters', () {
      final users = Users('{"id": "u1", "name": "Alice"}');
      final config = GingaConfig(
        app: 'examples/video.ncl',
        playground: true,
        ccws: true,
        startMainAv: true,
        mainAv: 'custom.mp4',
        bounds: const (left: 10.0, top: 20.0, width: 1920.0, height: 1080.0),
        breakpoints: const [4, 12],
        remoteDevicesEmbedded: const ['ncl-360-vr', 'accessibility'],
        variables: const {'system.language': 'eng', 'user.age': '30'},
        users: users,
      );
      expect(config.app, equals('examples/video.ncl'));
      expect(config.playground, isTrue);
      expect(config.ccws, isTrue);
      expect(config.startMainAv, isTrue);
      expect(config.mainAv, equals('custom.mp4'));
      expect(config.bounds.width, equals(1920.0));
      expect(config.bounds.height, equals(1080.0));
      expect(config.breakpoints, equals([4, 12]));
      expect(config.remoteDevicesEmbedded, equals(['ncl-360-vr', 'accessibility']));
      expect(config.variables['system.language'], equals('eng'));
      expect(config.variables['user.age'], equals('30'));
      expect(config.variables['system.screenSize'], equals('1920,1080'));
      expect(config.users.getUser('u1')?.name, equals('Alice'));
    });

    test('fromJson parses complete strict camelCase JSON', () async {
      const json = '''
      {
        "app": "main.ncl",
        "playground": true,
        "ccws": true,
        "startMainAv": true,
        "mainAv": "video.mp4",
        "bounds": {"left": 10, "top": 20, "width": 1920, "height": 1080},
        "breakpoints": [5, 15],
        "remoteDevicesEmbedded": ["ncl-360-vr", "accessibility"],
        "users": [
          {"id": "u1", "name": "Bob", "properties": {"age": 30}}
        ],
        "variables": {
          "system.language": "eng",
          "user.age": "30",
          "default.font": "sans",
          "service.id": "svc_01",
          "si.ts": "2",
          "channel.num": "10",
          "shared.key": "val"
        }
      }
      ''';
      final config = await GingaConfig.fromJson(json);
      expect(config.app, equals('main.ncl'));
      expect(config.playground, isTrue);
      expect(config.ccws, isTrue);
      expect(config.startMainAv, isTrue);
      expect(config.mainAv, equals('video.mp4'));
      expect(
        config.bounds,
        equals(const (left: 10.0, top: 20.0, width: 1920.0, height: 1080.0)),
      );
      expect(config.breakpoints, equals([5, 15]));
      expect(config.remoteDevicesEmbedded, equals(['ncl-360-vr', 'accessibility']));
      expect(config.users.getUser('u1')?.name, equals('Bob'));
      expect(config.variables['system.language'], equals('eng'));
      expect(config.getGroup('system')['language'], equals('eng'));
      expect(config.getGroup('user')['age'], equals('30'));
      expect(config.getGroup('default')['font'], equals('sans'));
      expect(config.getGroup('service')['id'], equals('svc_01'));
      expect(config.getGroup('si')['ts'], equals('2'));
      expect(config.getGroup('channel')['num'], equals('10'));
      expect(config.getGroup('shared')['key'], equals('val'));
    });

    test('fromJson parses bounds from map, list, or l,t,w,h string', () async {
      final fromMap = await GingaConfig.fromJson(
        '{"bounds": {"left": 10, "top": 20, "width": 1280, "height": 720}}',
      );
      expect(
        fromMap.bounds,
        equals(const (left: 10.0, top: 20.0, width: 1280.0, height: 720.0)),
      );

      final fromList = await GingaConfig.fromJson(
        '{"bounds": [5, 15, 1920, 1080]}',
      );
      expect(
        fromList.bounds,
        equals(const (left: 5.0, top: 15.0, width: 1920.0, height: 1080.0)),
      );

      final fromString = await GingaConfig.fromJson(
        '{"bounds": "0,0,800,600"}',
      );
      expect(
        fromString.bounds,
        equals(const (left: 0.0, top: 0.0, width: 800.0, height: 600.0)),
      );
      expect(fromString.variables['system.screenSize'], equals('800,600'));
    });

    test('fromJson parses nested variable groups and JSON5 syntax', () async {
      const json = '''
      {
        startMainAv: true,
        mainAv: 'custom.mp4',
        system: { language: 'eng' },
        user: { name: 'Alice' },
        'service.name': 'TV HD',
      }
      ''';
      final config = await GingaConfig.fromJson(json);
      expect(config.startMainAv, isTrue);
      expect(config.mainAv, equals('custom.mp4'));
      expect(config.variables['system.language'], equals('eng'));
      expect(config.variables['user.name'], equals('Alice'));
      expect(config.variables['service.name'], equals('TV HD'));
    });

    test('fromJson parses data URI and empty string', () async {
      const dataUri =
          'data:application/json,{"variables":{"system.language":"deu"}}';
      final config = await GingaConfig.fromJson(dataUri);
      expect(config.variables['system.language'], equals('deu'));

      final emptyCfg = await GingaConfig.fromJson('');
      expect(emptyCfg.variables['system.language'], equals('por'));
    });

    test(
        'fromJson rejects legacy, hyphenated, and unknown keys with FormatException',
        () async {
      const rejectedInputs = [
        '{"appSrc": "main.ncl"}',
        '{"mainAvSrc": "video.mp4"}',
        '{"startWithCCWS": true}',
        '{"startWithMainAv": true}',
        '{"enablePlayground": true}',
        '{"graphicPlaneBounds": [0, 0, 1280, 720]}',
        '{"graphicPlaneWidth": 1920}',
        '{"graphicPlaneHeight": 1080}',
        '{"systemVariables": {"system.language": "eng"}}',
        '{"envVariables": {"system.language": "eng"}}',
        '{"usersDataJson": []}',
        '{"userDataJson": []}',
        '{"remote-devices": "ncl-360-vr"}',
        '{"remote_devices": "ncl-360-vr"}',
        '{"main-av": "video.mp4"}',
        '{"enableMainAv": true}',
        '{"enableCCWS": true}',
        '{"unknownKey": 123}',
        '{bad json}',
      ];

      for (final raw in rejectedInputs) {
        await expectLater(
          () => GingaConfig.fromJson(raw),
          throwsA(isA<FormatException>()),
          reason: 'Expected FormatException for: $raw',
        );
      }
    });

    test('toJson <-> fromJson round-trips all fields accurately', () async {
      final original = GingaConfig(
        app: 'examples/multidevice/main.ncl',
        playground: true,
        ccws: true,
        startMainAv: true,
        mainAv: 'https://example.com/stream.mp4',
        bounds: const (left: 16.0, top: 8.0, width: 1920.0, height: 1080.0),
        breakpoints: const [3, 9, 27],
        remoteDevicesEmbedded: const ['ncl-360-vr', 'accessibility'],
        variables: const {
          'system.language': 'spa',
          'channel.num': '42',
          'customKey': 'customVal',
        },
        users:
            Users('[{"id": "u1", "name": "Maria", "properties": {"age": 28}}]'),
      );

      final encoded = original.toJson();
      final decoded = await GingaConfig.fromJson(encoded);

      expect(decoded.app, equals(original.app));
      expect(decoded.playground, equals(original.playground));
      expect(decoded.ccws, equals(original.ccws));
      expect(decoded.startMainAv, equals(original.startMainAv));
      expect(decoded.mainAv, equals(original.mainAv));
      expect(decoded.bounds, equals(original.bounds));
      expect(decoded.breakpoints, equals(original.breakpoints));
      expect(decoded.remoteDevicesEmbedded, equals(original.remoteDevicesEmbedded));
      expect(decoded.variables['system.language'], equals('spa'));
      expect(decoded.variables['channel.num'], equals('42'));
      expect(decoded.variables['customKey'], equals('customVal'));
      expect(decoded.users.getUser('u1')?.name, equals('Maria'));
      expect(decoded.users.getUserProperty('u1', 'age'), equals(28));
    });

    test('toCliArgs and toQueryParameters emit single-parameter JSON or app',
        () {
      final appOnly = GingaConfig(app: 'examples/video.ncl');
      expect(appOnly.toCliArgs(), equals(['examples/video.ncl']));
      expect(appOnly.toQueryParameters(), equals({'app': 'examples/video.ncl'}));

      final cfg = GingaConfig(
        app: 'examples/video.ncl',
        playground: true,
        ccws: true,
        startMainAv: true,
        mainAv: 'custom.mp4',
        bounds: const (left: 0, top: 0, width: 1920, height: 1080),
        breakpoints: const [4, 8],
        remoteDevicesEmbedded: const ['ncl-360-vr', 'accessibility'],
        variables: const {'system.language': 'eng', 'custom': 'val'},
      );

      expect(
        cfg.toCliArgs(configPath: 'ginga_config.json'),
        equals(['ginga_config.json']),
      );
      expect(
        cfg.toQueryParameters(configPath: 'ginga_config.json'),
        equals({'config': 'ginga_config.json'}),
      );

      final cli = cfg.toCliArgs();
      expect(cli.length, equals(1));
      final cliMap = jsonDecode(cli.single) as Map<String, dynamic>;
      expect(cliMap['app'], equals('examples/video.ncl'));
      expect(cliMap['playground'], isTrue);
      expect(cliMap['ccws'], isTrue);
      expect(cliMap['startMainAv'], isTrue);
      expect(cliMap['mainAv'], equals('custom.mp4'));
      expect(cliMap['breakpoints'], equals([4, 8]));
      expect(cliMap['remoteDevicesEmbedded'], equals(['ncl-360-vr', 'accessibility']));
      expect(cliMap['variables'], equals({'system.language': 'eng', 'custom': 'val'}));

      final query = cfg.toQueryParameters();
      expect(query.keys.toList(), equals(['config']));
      final queryMap = jsonDecode(query['config']!) as Map<String, dynamic>;
      expect(queryMap, equals(cliMap));
    });

    test(
        'loads sibling ginga_config.json and users without mutating Directory.current',
        () async {
      final savedCwd = Directory.current.path;
      final tempDir =
          Directory.systemTemp.createTempSync('ginga_config_sibling_test_');
      try {
        final appDir = Directory('${tempDir.path}/my_app')..createSync();
        final appFile = File('${appDir.path}/main.ncl')
          ..writeAsStringSync('<ncl/>');
        File('${appDir.path}/users.json').writeAsStringSync(
          '[{"id": "u1", "name": "Joao", "properties": {"age": 35}}]',
        );
        File('${appDir.path}/ginga_config.json').writeAsStringSync('''{
          "mainAv": "https://example.com/sibling.mp4",
          "startMainAv": true,
          "ccws": true,
          "users": "users.json",
          "variables": {
            "system.language": "eng",
            "channel.num": "7"
          }
        }''');

        final gingacc = GingaCC();
        final cfg = await gingacc.loadConfig(
          null,
          appFile.path,
          {
            'variables': {'system.language': 'spa'}
          },
        );

        expect(Directory.current.path, equals(savedCwd));
        expect(cfg.app, equals(appFile.path));
        expect(cfg.mainAv, equals('https://example.com/sibling.mp4'));
        expect(cfg.startMainAv, isTrue);
        expect(cfg.ccws, isTrue);
        expect(cfg.users.getUser('u1')?.name, equals('Joao'));
        expect(cfg.variables['system.language'], equals('spa'));
        expect(cfg.variables['channel.num'], equals('7'));
      } finally {
        Directory.current = savedCwd;
        tempDir.deleteSync(recursive: true);
      }
    });

    test(
        'resolves app directory target with sibling ginga_config.json without mutating cwd',
        () async {
      final savedCwd = Directory.current.path;
      final tempDir =
          Directory.systemTemp.createTempSync('ginga_config_dir_target_');
      try {
        final appDir = Directory('${tempDir.path}/folder_app')..createSync();
        final appFile = File('${appDir.path}/main.ncl')
          ..writeAsStringSync('<ncl/>');
        File('${appDir.path}/ginga_config.json').writeAsStringSync(
          '{"app": "main.ncl", "mainAv": "https://example.com/dir.mp4", "breakpoints": [10]}',
        );

        final gingacc = GingaCC();
        final cfg = await gingacc.loadConfig(null, appDir.path);

        expect(Directory.current.path, equals(savedCwd));
        expect(cfg.app, equals(appFile.path));
        expect(cfg.mainAv, equals('https://example.com/dir.mp4'));
        expect(cfg.breakpoints, equals([10]));
      } finally {
        Directory.current = savedCwd;
        tempDir.deleteSync(recursive: true);
      }
    });

    test('helper parsers handle valid variants and reject malformed inputs', () {
      expect(parseBoolFlag(null), isNull);
      expect(parseBoolFlag(true), isTrue);
      expect(parseBoolFlag(false), isFalse);
      for (final truthy in ['true', 'TRUE', '1', 'yes', 'on', ' true ']) {
        expect(parseBoolFlag(truthy), isTrue, reason: truthy);
      }
      for (final falsy in ['false', 'FALSE', '0', 'no', 'off', ' 0 ']) {
        expect(parseBoolFlag(falsy), isFalse, reason: falsy);
      }
      expect(parseBoolFlag('maybe'), isNull);

      expect(
        parseBounds({'width': '1920'}),
        equals(const (left: 0.0, top: 0.0, width: 1920.0, height: 720.0)),
      );
      expect(
        parseBounds('{left: 5, top: 10, width: 800, height: 600}'),
        equals(const (left: 5.0, top: 10.0, width: 800.0, height: 600.0)),
      );
      expect(
        parseBounds('[1, "2", 640, 360]'),
        equals(const (left: 1.0, top: 2.0, width: 640.0, height: 360.0)),
      );
      expect(
        formatBounds(const (left: 0.5, top: 0.0, width: 1280.0, height: 720.5)),
        equals('0.5,0,1280,720.5'),
      );
      for (final badBounds in <dynamic>[
        {'x': 10},
        {'width': 'nan_val'},
        [1, 2, 3],
        [1, 2, 3, 'bad'],
        '10,20',
        '10,20,foo,720',
        42,
      ]) {
        expect(
          () => parseBounds(badBounds),
          throwsA(isA<FormatException>()),
          reason: '$badBounds',
        );
      }

      expect(parseBreakpoints(null), isEmpty);
      expect(parseBreakpoints(''), isEmpty);
      expect(parseBreakpoints('4, 8   15'), equals([4, 8, 15]));
      expect(parseBreakpoints([3, '9']), equals([3, 9]));
      expect(() => parseBreakpoints('4,bad'), throwsA(isA<FormatException>()));
      expect(() => parseBreakpoints(['bad']), throwsA(isA<FormatException>()));

      expect(
        parseVariables(['system.language=eng', 'user.age=21']),
        equals({'system.language': 'eng', 'user.age': '21'}),
      );
      expect(
        parseVariables("{system: {language: 'spa'}, channel: {num: 9}}"),
        equals({'system.language': 'spa', 'channel.num': '9'}),
      );
      expect(
        parseVariables('system.language=fra,service.id=3'),
        equals({'system.language': 'fra', 'service.id': '3'}),
      );
      for (final badVar in ['missing_eq', '=no_key', '[1,2]']) {
        expect(
          () => parseVariables(badVar),
          throwsA(isA<FormatException>()),
          reason: badVar,
        );
      }

      expect(normalizeRemoteDeviceClass(' acessibility '), equals('accessibility'));
      expect(
        extractRemoteDevicesEmbeddedFromSrc(
          'examples/main.ncl?remoteDevicesEmbedded=ncl-360-vr,acessibility#frag',
        ),
        equals(['ncl-360-vr', 'accessibility']),
      );
      expect(extractRemoteDevicesEmbeddedFromSrc('examples/main.ncl'), isEmpty);
      expect(extractRemoteDevicesEmbeddedFromSrc(null), isEmpty);
    });

    test('copyWith, setVariable stream, toJson variants, and toString work accurately',
        () async {
      final base = GingaConfig(app: 'a.ncl');
      final resized = base.copyWith(
        bounds: const (left: 0, top: 0, width: 1920, height: 1080),
        playground: true,
      );
      expect(resized.variables['system.screenSize'], equals('1920,1080'));
      expect(resized.variables['system.screenGraphicSize'], equals('1920,1080'));
      expect(resized.playground, isTrue);

      final customVars = base.copyWith(
        bounds: const (left: 0, top: 0, width: 1920, height: 1080),
        variables: {'system.screenSize': 'custom', 'system.language': 'eng'},
      );
      expect(customVars.variables['system.screenSize'], equals('custom'));

      final events = <({String name, String value, String? userId})>[];
      final sub = base.onVariableChanged.listen(events.add);
      base.setVariable('user.age', '33', userId: 'u1');
      await sub.cancel();
      expect(base.variables['user.age'], equals('33'));
      expect(events, equals([(name: 'user.age', value: '33', userId: 'u1')]));

      final fullMap = resized.toJsonMap(includeDefaults: true);
      expect(fullMap['ccws'], isFalse);
      expect(fullMap['startMainAv'], isFalse);
      expect(fullMap['mainAv'], equals(GingaConfig.defaultMainAv));
      expect(resized.toJson(pretty: true), contains('\n  "app": "a.ncl"'));
      expect(resized.toString(), contains('"playground":true'));
    });

    test('fromMap and decodeJsonToMap validate types, quotes, and HTTP relative paths',
        () async {
      for (final invalidMap in <Map<String, dynamic>>[
        {'app': 123},
        {'mainAv': 456},
        {'ccws': 'not_a_bool'},
        {'playground': 'invalid'},
        {'startMainAv': 'invalid'},
      ]) {
        await expectLater(
          () => GingaConfig.fromMap(invalidMap),
          throwsA(isA<FormatException>()),
          reason: '$invalidMap',
        );
      }

      final unquoted = await GingaConfig.fromJson(
        '\'{"app": "quoted.ncl", "playground": true}\'',
      );
      expect(unquoted.app, equals('quoted.ncl'));
      expect(unquoted.playground, isTrue);

      await expectLater(
        () => GingaConfig.fromJson('[1, 2, 3]'),
        throwsA(isA<FormatException>()),
      );
      await expectLater(
        () => GingaConfig.fromJson('/nonexistent_path/ginga_config.json'),
        throwsA(isA<FormatException>()),
      );

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) {
        if (req.uri.path == '/apps/demo/ginga_config.json') {
          req.response
            ..statusCode = 200
            ..write('{"app": "sub/main.ncl", "users": "users.json"}');
        } else if (req.uri.path == '/apps/demo/users.json') {
          req.response
            ..statusCode = 200
            ..write('[{"id": "u9", "name": "HttpUser"}]');
        } else {
          req.response.statusCode = 404;
        }
        req.response.close();
      });

      final httpCfgUrl =
          'http://127.0.0.1:${server.port}/apps/demo/ginga_config.json';
      final httpCfg = await GingaConfig.fromJson(httpCfgUrl);
      expect(
        httpCfg.app,
        equals('http://127.0.0.1:${server.port}/apps/demo/sub/main.ncl'),
      );
      expect(httpCfg.users.getUser('u9')?.name, equals('HttpUser'));
    });

    test(
        'loadConfig resolves directory fallbacks (index.ncl, single .ncl) and ccws default',
        () async {
      final tempDir =
          Directory.systemTemp.createTempSync('ginga_dir_fallbacks_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final indexDir = Directory('${tempDir.path}/with_index')..createSync();
      final indexFile = File('${indexDir.path}/index.ncl')
        ..writeAsStringSync('<ncl/>');

      final singleDir = Directory('${tempDir.path}/with_single')..createSync();
      final singleFile = File('${singleDir.path}/custom_only.ncl')
        ..writeAsStringSync('<ncl/>');

      final explicitFalseDir = Directory('${tempDir.path}/ccws_off')
        ..createSync();
      final explicitFalseApp = File('${explicitFalseDir.path}/main.ncl')
        ..writeAsStringSync('<ncl/>');
      File('${explicitFalseDir.path}/ginga_config.json')
          .writeAsStringSync('{"ccws": false}');

      final cc = GingaCC();
      final cfgIndex = await cc.loadConfig(null, indexDir.path);
      expect(cfgIndex.app, equals(indexFile.path));
      expect(cfgIndex.ccws, isTrue);

      final cfgSingle = await cc.loadConfig(null, singleDir.path);
      expect(cfgSingle.app, equals(singleFile.path));
      expect(cfgSingle.ccws, isTrue);

      final cfgCcwsOff = await cc.loadConfig(null, explicitFalseApp.path);
      expect(cfgCcwsOff.app, equals(explicitFalseApp.path));
      expect(cfgCcwsOff.ccws, isFalse);
    });

    test('parses, copies, and serializes controls mode accurately', () async {
      expect(GingaConfig().controls, equals(GingaControlsMode.full));
      expect(GingaConfig().toJsonMap().containsKey('controls'), isFalse);
      expect(
        GingaConfig().toJsonMap(includeDefaults: true)['controls'],
        equals('full'),
      );

      expect(parseGingaControlsMode('full'), equals(GingaControlsMode.full));
      expect(
        parseGingaControlsMode('playOnly'),
        equals(GingaControlsMode.playOnly),
      );
      expect(
        parseGingaControlsMode('playonly'),
        equals(GingaControlsMode.playOnly),
      );
      expect(parseGingaControlsMode('none'), equals(GingaControlsMode.none));
      expect(
        () => parseGingaControlsMode('minimal'),
        throwsA(isA<FormatException>()),
      );

      final parsed = await GingaConfig.fromMap({
        'playground': true,
        'controls': 'playOnly',
        'app': 'examples/main.ncl',
      });
      expect(parsed.controls, equals(GingaControlsMode.playOnly));
      expect(parsed.toJsonMap()['controls'], equals('playOnly'));

      final copied = parsed.copyWith(controls: GingaControlsMode.none);
      expect(copied.controls, equals(GingaControlsMode.none));
      expect(copied.toJsonMap()['controls'], equals('none'));

      await expectLater(
        () => GingaConfig.fromMap({'controls': 'invalid'}),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
