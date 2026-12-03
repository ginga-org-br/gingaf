import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gingaf/args.dart';
import 'package:ginga_app/ncl_document.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plugins/ncl360_math.dart';

void main() {
  group('Standalone Multi-Device Remote Player Tests', () {
    test(
        'parses standalone remote player JSON5 config across CLI, dart-define, and web',
        () async {
      expect(ssdpDefaultPort, 1900);
      expect(
        ssdpSearchTarget,
        'urn:schemas-sbtvd-org:service:TV3.0WebServices:1',
      );

      final parsed = await resolveGingaConfig(
        args: ['{remoteDevice:"ncl-360-vr"}'],
        dartDefines: {},
        isWeb: false,
      );
      expect(parsed.config.remoteDevice, 'ncl-360-vr');
      expect(parsed.isStandaloneRemoteDevice, isTrue);

      final parsedDefine = await resolveGingaConfig(
        args: [],
        dartDefines: {
          'GINGA_CONFIG': '{remoteDevice:"accessibility"}',
        },
        isWeb: false,
      );
      expect(parsedDefine.config.remoteDevice, 'accessibility');
      expect(parsedDefine.isStandaloneRemoteDevice, isTrue);

      final parsedMulti = await resolveGingaConfig(
        args: ['{remoteDevicesEmbedded:["ncl-360-vr","accessibility"]}'],
        dartDefines: {},
        isWeb: false,
      );
      expect(
        parsedMulti.config.remoteDevicesEmbedded,
        ['ncl-360-vr', 'accessibility'],
      );

      final parsedMultiWeb = await resolveGingaConfig(
        args: [],
        dartDefines: {},
        webUri: Uri.parse(
          'http://localhost:5173/playground?config={remoteDevicesEmbedded:["ncl-360-vr","accessibility"]}',
        ),
        isWeb: true,
      );
      expect(
        parsedMultiWeb.config.remoteDevicesEmbedded,
        ['ncl-360-vr', 'accessibility'],
      );

      final parsedRemoteMode = await resolveGingaConfig(
        args: [
          '{mode:"remoteDevice",remoteDevice:"html-accessibility",discoveryUrl:"http://localhost:44643"}',
        ],
        dartDefines: {},
        isWeb: false,
      );
      expect(parsedRemoteMode.config.mode, GingafMode.remoteDevice);
      expect(parsedRemoteMode.config.remoteDevice, 'html-accessibility');
      expect(parsedRemoteMode.config.discoveryUrl, 'http://localhost:44643');
      expect(parsedRemoteMode.isStandaloneRemoteDevice, isTrue);
      expect(parsedRemoteMode.hasNoLaunchTarget, isFalse);

      final parsedAppOnly = await resolveGingaConfig(
        args: [],
        dartDefines: {},
        webUri: Uri.parse(
          'http://localhost:8081/gingaf-web/index.html?config={mode:"appOnly",app:"/media/video.ncl",overlay:true,ccwsUrl:"http://localhost:44642"}',
        ),
        isWeb: true,
      );
      expect(parsedAppOnly.config.mode, GingafMode.appOnly);
      expect(parsedAppOnly.config.overlay, isTrue);
      expect(parsedAppOnly.config.ccwsUrl, 'http://localhost:44642');

      final parsedEmbedded = await resolveGingaConfig(
        args: [
          '{app:"examples/multidevice/multidevice_vlibras_vr360.ncl",remoteDevicesEmbedded:["ncl-360-vr","html-acessibility"]}',
        ],
        dartDefines: {},
        isWeb: false,
      );
      expect(
        parsedEmbedded.config.remoteDevicesEmbedded,
        ['ncl-360-vr', 'html-accessibility'],
      );

      final parsedCcwsOnly = await resolveGingaConfig(
        args: ['{mode:"ccwsOnly",port:44642,ssdpPort:1900,testbedMqtt:true}'],
        dartDefines: {},
        isWeb: false,
      );
      expect(parsedCcwsOnly.config.mode, GingafMode.ccwsOnly);
      expect(parsedCcwsOnly.config.port, 44642);
      expect(parsedCcwsOnly.config.ssdpPort, 1900);
      expect(parsedCcwsOnly.config.testbedMqtt, defaultTestbedMqttUrl);
      expect(parsedCcwsOnly.hasNoLaunchTarget, isFalse);

      final parsedDiscoveryOnly = await resolveGingaConfig(
        args: ['{mode:"discoveryOnly",port:44643,ssdpPort:1900}'],
        dartDefines: {},
        isWeb: false,
      );
      expect(parsedDiscoveryOnly.config.mode, GingafMode.discoveryOnly);
      expect(parsedDiscoveryOnly.config.port, 44643);
      expect(parsedDiscoveryOnly.config.ssdpPort, 1900);
      expect(parsedDiscoveryOnly.hasNoLaunchTarget, isFalse);
    });

    test(
        'standalone ncl-360-vr and html-accessibility VLibras remote players discover main screen via SSDP and co-execute over real CCWS HTTP+WebSocket',
        () async {
      final vrAsset = File('examples/multidevice/vr360_companion.ncl360');
      final vlibrasAsset = File('examples/multidevice/vlibras_companion.html');
      expect(vrAsset.existsSync(), isTrue);
      expect(vlibrasAsset.existsSync(), isTrue);

      final html = vlibrasAsset.readAsStringSync();
      expect(html, contains('https://vlibras.gov.br/app/vlibras-plugin.js'));
      expect(html, contains('VLibras.Widget'));
      expect(html, contains('vw-plugin-wrapper'));
      expect(html, contains('playVlibrasGloss'));
      expect(html, contains("'html-accessibility'"));
      expect(html, isNot(contains('require(')));
      expect(html, isNot(contains('node_modules')));

      final ssdpListener = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
        reuseAddress: true,
        reusePort: !Platform.isWindows,
      );
      final testSsdpPort = ssdpListener.port;
      try {
        ssdpListener.joinMulticast(InternetAddress(ssdpMulticastAddress));
      } catch (_) {}
      addTearDown(ssdpListener.close);

      final aliveAnnounce = Completer<String>();
      final byebyeAnnounce = Completer<String>();
      ssdpListener.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = ssdpListener.receive();
        if (dg == null) return;
        final text = utf8.decode(dg.data, allowMalformed: true);
        if (text.startsWith('NOTIFY') &&
            text.contains('NT: $ssdpSearchTarget')) {
          if (text.contains('NTS: ssdp:alive') && !aliveAnnounce.isCompleted) {
            aliveAnnounce.complete(text);
          } else if (text.contains('NTS: ssdp:byebye') &&
              !byebyeAnnounce.isCompleted) {
            byebyeAnnounce.complete(text);
          }
        }
      });

      final mainScreenCc = GingaCC();
      final vrCompanionCc = GingaCC();
      final vlibrasCompanionCc = GingaCC();
      await mainScreenCc.ccws.start(ssdpPort: testSsdpPort);
      addTearDown(() async {
        mainScreenCc.clearRemoteDevices();
        await mainScreenCc.ccws.stop();
      });

      final aliveMsg =
          await aliveAnnounce.future.timeout(const Duration(seconds: 2));
      expect(aliveMsg, contains('NOTIFY * HTTP/1.1'));
      expect(aliveMsg, contains('NT: $ssdpSearchTarget'));
      expect(aliveMsg, contains('NTS: ssdp:alive'));
      expect(
        aliveMsg,
        contains(
            'LOCATION: http://127.0.0.1:${mainScreenCc.ccws.port}/manifest'),
      );
      expect(aliveMsg, contains('CACHE-CONTROL: max-age=1800'));

      final boundSsdpPort = mainScreenCc.ccws.ssdpPort;
      expect(boundSsdpPort, equals(testSsdpPort));
      expect(mainScreenCc.ccws.ssdpServer?.isRunning, isTrue);

      final vrClient = RemoteDeviceClient(
        gingacc: vrCompanionCc,
        deviceClass: 'ncl-360-vr',
        supportedTypes: const ['application/x-ncl360'],
        useSsdpDiscovery: true,
        ssdpPort: boundSsdpPort!,
        screenSize: '2064, 2208',
        screenGraphicSize: '2064, 2208',
      );
      final vlibrasClient = RemoteDeviceClient(
        gingacc: vlibrasCompanionCc,
        deviceClass: 'html-accessibility',
        supportedTypes: defaultRemoteDeviceSupportedTypes,
        useSsdpDiscovery: true,
        ssdpPort: boundSsdpPort,
        screenSize: '390, 844',
        screenGraphicSize: '390, 844',
      );
      addTearDown(() async {
        await vrClient.dispose();
        await vlibrasClient.dispose();
      });

      expect(await vrClient.register(), isTrue);
      expect(await vlibrasClient.register(), isTrue);
      expect(vrClient.mSearchMs, isNotNull);
      expect(vrClient.manifestMs, isNotNull);
      expect(vrClient.registerMs, isNotNull);
      expect(vrClient.wsConnectMs, isNotNull);
      expect(
        vrClient.discoveredReceiver?.location,
        'http://127.0.0.1:${mainScreenCc.ccws.port}/manifest',
      );
      expect(
        vrClient.discoveredReceiver?.baseUrl,
        '127.0.0.1:${mainScreenCc.ccws.port}',
      );
      expect(vrClient.discoveredReceiver?.brandName, 'GingaF');
      expect(vrClient.discoveredReceiver?.pairingMethods, 'open');
      expect(
        vlibrasClient.discoveredReceiver?.baseUrl,
        '127.0.0.1:${mainScreenCc.ccws.port}',
      );
      expect(vrClient.wsUrl, startsWith('ws://localhost:45'));
      expect(vlibrasClient.wsUrl, startsWith('ws://localhost:45'));

      final vrNodes = <Map<String, dynamic>>[];
      final vlibrasNodes = <Map<String, dynamic>>[];
      final vlibrasGlosses = <String>[];
      final vrStarted = Completer<void>();
      final vlibrasStarted = Completer<void>();
      final secondGlossArrived = Completer<void>();

      vrClient.onNodeMetadata.listen(vrNodes.add);
      vrClient.onActionMetadata.listen((m) {
        if (m['eventType'] == 'presentation' &&
            m['action'] == 'start' &&
            !vrStarted.isCompleted) {
          vrStarted.complete();
        }
      });

      vlibrasClient.onNodeMetadata.listen((m) {
        vlibrasNodes.add(m);
        final props = m['properties'];
        if (props is List) {
          for (final p in props.whereType<Map>()) {
            if (p['name'] == 'librasGloss') {
              vlibrasGlosses.add(p['value'].toString());
            }
          }
        }
      });
      vlibrasClient.onActionMetadata.listen((m) {
        if (m['eventType'] == 'presentation' &&
            m['action'] == 'start' &&
            !vlibrasStarted.isCompleted) {
          vlibrasStarted.complete();
        } else if (m['eventType'] == 'attribution' &&
            m['action'] == 'set' &&
            m['label'] == 'librasGloss') {
          vlibrasGlosses.add(m['value'].toString());
          if (!secondGlossArrived.isCompleted) {
            secondGlossArrived.complete();
          }
        }
      });

      final mainDoc = await NclDocument.fromSrc(
        'examples/multidevice/multidevice_vlibras_vr360.ncl',
        gingacc: mainScreenCc,
      );
      mainDoc.start();
      mainDoc.tick(100);
      await Future.wait([vrStarted.future, vlibrasStarted.future])
          .timeout(const Duration(seconds: 2));

      expect(mainDoc.getSystemVariable('ncl-360-vr.devNumber'), '1');
      expect(
        mainDoc.getSystemVariable('ncl-360-vr.screenSize(1)'),
        '2064, 2208',
      );
      expect(mainDoc.getSystemVariable('html-accessibility.devNumber'), '1');
      expect(
        mainDoc.getSystemVariable('html-accessibility.screenSize(1)'),
        '390, 844',
      );

      expect(
        vrNodes.any(
          (m) =>
              m['nodeId'] == 'scene360' &&
              m['nodeSrc'].toString().endsWith('vr360_companion.ncl360') &&
              m['type'] == 'application/x-ncl360',
        ),
        isTrue,
      );
      expect(
        vlibrasNodes.any(
          (m) =>
              m['nodeId'] == 'vlibrasStream' &&
              m['nodeSrc'].toString().endsWith('vlibras_companion.html') &&
              m['type'] == 'text/html',
        ),
        isTrue,
      );

      mainDoc.tick(2100);
      await secondGlossArrived.future.timeout(const Duration(seconds: 2));
      expect(
        vlibrasGlosses,
        equals([
          'BORBOLETA',
          'BORBOLETA',
        ]),
      );

      vrClient.sendTransitionMetadata(
        nodeId: 'scene360',
        appId: mainDoc.applicationId,
        eventType: 'view',
        transition: 'starts',
        label: 'hotspot1',
      );
      vlibrasClient.sendTransitionMetadata(
        nodeId: 'vlibrasStream',
        appId: mainDoc.applicationId,
        eventType: 'selection',
        transition: 'starts',
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(
        mainDoc.getMediaById('infoOverlay')?.getMainState(),
        NclStateType.occurring,
      );
      expect(
        mainDoc.getMediaById('tvAck')?.getMainState(),
        NclStateType.occurring,
      );

      const hotspotCoord = SphericalCoordinate(
        polar: 0.0,
        azimuthal: 0.0,
        radius: 1.0,
      );
      final vrHostChannel =
          mainScreenCc.getRemoteDeviceChannelsByClass('ncl-360-vr').first;
      final infoOverlayMedia = mainDoc.getMediaById('infoOverlay')!;
      Completer<void>? pendingGaze;
      String? expectedGazeTransition;
      final gazeSub = vrHostChannel.onDeviceMessage.listen((msg) {
        final cue = pendingGaze;
        if (msg['eventType'] == 'view' &&
            msg['label'] == 'hotspot1' &&
            msg['transition'] == expectedGazeTransition &&
            cue != null &&
            !cue.isCompleted) {
          cue.complete();
        }
      });

      const gazeIterations = 30;
      final gazeSw = Stopwatch()..start();
      for (var i = 0; i < gazeIterations; i++) {
        final yaw = i.isEven ? 180.0 : 0.0;
        final inView = hotspotCoord.isInView(
          cameraYaw: yaw,
          cameraPitch: 0.0,
          fov: 90.0,
        );
        final transition = inView ? 'starts' : 'stops';
        expectedGazeTransition = transition;
        final cue = Completer<void>();
        pendingGaze = cue;
        vrClient.sendTransitionMetadata(
          nodeId: 'scene360',
          appId: mainDoc.applicationId,
          eventType: 'view',
          transition: transition,
          label: 'hotspot1',
        );
        await cue.future.timeout(const Duration(seconds: 2));
        await Future<void>.delayed(Duration.zero);
        expect(
          infoOverlayMedia.getMainState(),
          inView ? NclStateType.occurring : NclStateType.sleeping,
        );
      }
      gazeSw.stop();
      await gazeSub.cancel();
      final meanGazeRoundTripMs =
          gazeSw.elapsedMicroseconds / 1000.0 / gazeIterations;
      expect(meanGazeRoundTripMs, lessThan(50.0));

      final vlibrasMedia = mainDoc.getMediaById('vlibrasStream')!;
      Completer<void>? pendingGloss;
      String? expectedGloss;
      final glossSub = vlibrasClient.onActionMetadata.listen((msg) {
        final cue = pendingGloss;
        if (msg['eventType'] == 'attribution' &&
            msg['action'] == 'set' &&
            msg['label'] == 'librasGloss' &&
            msg['value'] == expectedGloss &&
            cue != null &&
            !cue.isCompleted) {
          cue.complete();
        }
      });

      const glossIterations = 20;
      final glossSw = Stopwatch()..start();
      for (var i = 0; i < glossIterations; i++) {
        final cueGloss = 'GLOSA DISTRIBUTED CUE-$i';
        expectedGloss = cueGloss;
        final cue = Completer<void>();
        pendingGloss = cue;
        mainDoc.dispatchPropertyUpdate(
          vlibrasMedia,
          'librasGloss',
          cueGloss,
        );
        await cue.future.timeout(const Duration(seconds: 2));
      }
      glossSw.stop();
      await glossSub.cancel();
      final meanGlossLatencyMs =
          glossSw.elapsedMicroseconds / 1000.0 / glossIterations;
      expect(meanGlossLatencyMs, lessThan(20.0));

      await vrClient.deregister();
      await vlibrasClient.deregister();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        mainDoc.getMediaById('scene360')?.getMainState(),
        NclStateType.sleeping,
      );
      expect(
        mainDoc.getMediaById('vlibrasStream')?.getMainState(),
        NclStateType.sleeping,
      );
      expect(mainDoc.getSystemVariable('ncl-360-vr.devNumber'), '0');
      expect(mainDoc.getSystemVariable('html-accessibility.devNumber'), '0');

      mainDoc.stop();
      await mainScreenCc.ccws.stop();

      final byebyeMsg =
          await byebyeAnnounce.future.timeout(const Duration(seconds: 2));
      expect(byebyeMsg, contains('NOTIFY * HTTP/1.1'));
      expect(byebyeMsg, contains('NT: $ssdpSearchTarget'));
      expect(byebyeMsg, contains('NTS: ssdp:byebye'));
      expect(byebyeMsg, isNot(contains('LOCATION:')));
    });

    test(
        'dynamic replication (RD00/RD01) and excess explicit class_id(2) sleeping behavior',
        () async {
      final cc = GingaCC();
      final reg1 = cc.registerRemoteDevice(
        deviceClass: 'html-accessibility',
        supportedTypes: ['text/html'],
        screenSize: '390, 844',
      );
      final reg2 = cc.registerRemoteDevice(
        deviceClass: 'html-accessibility',
        supportedTypes: ['text/html'],
        screenSize: '820, 1180',
      );
      final ch1 = cc.getRemoteDeviceChannel(reg1['handle'] as String)!;
      final ch2 = cc.getRemoteDeviceChannel(reg2['handle'] as String)!;

      final glosses1 = <String>[];
      final glosses2 = <String>[];
      ch1.onHostMessage.listen((m) {
        if (m['eventType'] == 'attribution' && m['label'] == 'librasGloss') {
          glosses1.add('${m['nodeId']}:${m['value']}');
        }
      });
      ch2.onHostMessage.listen((m) {
        if (m['eventType'] == 'attribution' && m['label'] == 'librasGloss') {
          glosses2.add('${m['nodeId']}:${m['value']}');
        }
      });

      final doc = await NclDocument.fromSrc(
        'examples/multidevice/multidevice_vlibras_vr360.ncl',
        gingacc: cc,
      );
      doc.start();
      doc.tick(100);
      doc.tick(2100);
      await Future<void>.delayed(Duration.zero);

      expect(doc.getSystemVariable('html-accessibility.devNumber'), '2');
      expect(doc.getSystemVariable('html-accessibility.screenSize(1)'),
          '390, 844');
      expect(doc.getSystemVariable('html-accessibility.screenSize(2)'),
          '820, 1180');
      expect(doc.getMediaById('vlibrasStream'), isNull);
      expect(doc.getMediaById('vlibrasStreamRD00'), isNotNull);
      expect(doc.getMediaById('vlibrasStreamRD01'), isNotNull);
      expect(
        glosses1,
        contains('vlibrasStreamRD00:BORBOLETA'),
      );
      expect(
        glosses2,
        contains('vlibrasStreamRD01:BORBOLETA'),
      );

      await ch1.close();
      await Future<void>.delayed(Duration.zero);
      expect(
        doc.getMediaById('vlibrasStreamRD00')?.getMainState(),
        NclStateType.sleeping,
      );
      expect(
        doc.getMediaById('vlibrasStreamRD01')?.getMainState(),
        NclStateType.occurring,
      );
      expect(doc.getSystemVariable('html-accessibility.devNumber'), '1');
      doc.stop();
      cc.clearRemoteDevices();

      const explicitIndexNcl = '''
<ncl id="explicitVlibras">
  <head>
    <connectorBase>
      <causalConnector id="onBeginStart">
        <simpleCondition role="onBegin"/>
        <simpleAction role="start"/>
      </causalConnector>
    </connectorBase>
  </head>
  <body>
    <port id="p0" component="vlibras1"/>
    <media id="vlibras1" type="text/html" src="vlibras_companion.html">
      <property name="device" value="html-accessibility(1)"/>
    </media>
    <media id="vlibras2" type="text/html" src="vlibras_companion.html">
      <property name="device" value="html-accessibility(2)"/>
    </media>
    <link xconnector="onBeginStart">
      <bind role="onBegin" component="vlibras1"/>
      <bind role="start" component="vlibras2"/>
    </link>
  </body>
</ncl>
''';
      cc.registerRemoteDevice(
        deviceClass: 'html-accessibility',
        supportedTypes: ['text/html'],
      );
      final explicitDoc = NclDocument.fromContent(
        explicitIndexNcl,
        appSrc: 'explicit_vlibras.ncl',
        gingacc: cc,
      );
      explicitDoc.start();
      explicitDoc.tick(100);
      expect(
        explicitDoc.getMediaById('vlibras1')?.getMainState(),
        NclStateType.occurring,
      );
      expect(
        explicitDoc.getMediaById('vlibras2')?.getMainState(),
        NclStateType.sleeping,
      );
      explicitDoc.stop();
      cc.clearRemoteDevices();
    });

    test(
        'ccwsOnly + discoveryOnly bridge remoteDevice companions with gingaf running in appOnly',
        () async {
      final ssdpSocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
        reuseAddress: true,
        reusePort: !Platform.isWindows,
      );
      final testSsdpPort = ssdpSocket.port;
      ssdpSocket.close();

      final ccwsDaemon = GingaCC(gingafMode: GingafMode.ccwsOnly);
      await ccwsDaemon.ccws.start(
        port: 0,
        ssdpPort: testSsdpPort,
      );
      final discoveryServer = DiscoveryServer(
        port: 0,
        ssdpPort: testSsdpPort,
      );
      await discoveryServer.start();
      addTearDown(() async {
        await discoveryServer.stop();
        ccwsDaemon.clearRemoteDevices();
        await ccwsDaemon.ccws.stop();
      });

      final discoveryUrl = 'http://127.0.0.1:${discoveryServer.port}';
      final vrClient = RemoteDeviceClient(
        gingacc: GingaCC(gingafMode: GingafMode.remoteDevice),
        deviceClass: 'ncl-360-vr',
        supportedTypes: defaultRemoteDeviceSupportedTypes,
        useSsdpDiscovery: true,
        ssdpPort: testSsdpPort,
        discoveryUrl: discoveryUrl,
        screenSize: '2064, 2208',
        screenGraphicSize: '2064, 2208',
      );
      final vlibrasClient = RemoteDeviceClient(
        gingacc: GingaCC(gingafMode: GingafMode.remoteDevice),
        deviceClass: 'html-accessibility',
        supportedTypes: defaultRemoteDeviceSupportedTypes,
        useSsdpDiscovery: true,
        ssdpPort: testSsdpPort,
        discoveryUrl: discoveryUrl,
        screenSize: '390, 844',
        screenGraphicSize: '390, 844',
      );
      addTearDown(() async {
        await vrClient.dispose();
        await vlibrasClient.dispose();
      });

      expect(await vrClient.register(), isTrue);
      expect(await vlibrasClient.register(), isTrue);
      expect(vrClient.mSearchMs, isNotNull);
      expect(vrClient.manifestMs, isNotNull);
      expect(vrClient.registerMs, isNotNull);
      expect(vrClient.wsConnectMs, isNotNull);

      final vrStarted = Completer<void>();
      final vlibrasStarted = Completer<void>();
      vrClient.onActionMetadata.listen((m) {
        if (m['eventType'] == 'presentation' &&
            m['action'] == 'start' &&
            !vrStarted.isCompleted) {
          vrStarted.complete();
        }
      });
      vlibrasClient.onActionMetadata.listen((m) {
        if (m['eventType'] == 'presentation' &&
            m['action'] == 'start' &&
            !vlibrasStarted.isCompleted) {
          vlibrasStarted.complete();
        }
      });

      final appOnlyCc = GingaCC(
        gingafMode: GingafMode.appOnly,
        discoveryUrl: discoveryUrl,
      );
      addTearDown(appOnlyCc.clearRemoteDevices);

      final appDiscovery = await appOnlyCc.discoverCcws(ssdpPort: testSsdpPort);
      expect(appDiscovery, isNotNull);
      expect(appOnlyCc.ccwsUrl, 'http://127.0.0.1:${ccwsDaemon.ccws.port}');

      expect(await appOnlyCc.pullPrimaryState(), isTrue);
      expect(appOnlyCc.remoteDevices.length, 2);

      final mainDoc = await NclDocument.fromSrc(
        'examples/multidevice/multidevice_vlibras_vr360.ncl',
        gingacc: appOnlyCc,
      );
      mainDoc.start();
      mainDoc.tick(100);
      await appOnlyCc.flushMirrorQueue();

      await Future.wait([vrStarted.future, vlibrasStarted.future])
          .timeout(const Duration(seconds: 2));

      expect(mainDoc.getSystemVariable('ncl-360-vr.devNumber'), '1');
      expect(mainDoc.getSystemVariable('html-accessibility.devNumber'), '1');

      vrClient.sendTransitionMetadata(
        nodeId: 'scene360',
        appId: mainDoc.applicationId,
        eventType: 'view',
        transition: 'starts',
        label: 'hotspot1',
      );
      vlibrasClient.sendTransitionMetadata(
        nodeId: 'vlibrasStream',
        appId: mainDoc.applicationId,
        eventType: 'selection',
        transition: 'starts',
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(await appOnlyCc.pullPrimaryEvents(), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(
        mainDoc.getMediaById('infoOverlay')?.getMainState(),
        NclStateType.occurring,
      );
      expect(
        mainDoc.getMediaById('tvAck')?.getMainState(),
        NclStateType.occurring,
      );

      mainDoc.stop();
    });

    test(
        'Android VM remote device config and host rewriting map loopback CCWS/WS to 10.0.2.2',
        () async {
      final parsedMobile = await resolveGingaConfig(
        isWeb: false,
        isMobile: true,
        mobileLaunch: {
          'GINGA_CONFIG':
              '{"mode":"remoteDevice","remoteDevice":"ncl-360-vr","discoveryUrl":"http://10.0.2.2:44643"}',
        },
      );
      expect(parsedMobile.config.mode, GingafMode.remoteDevice);
      expect(parsedMobile.config.remoteDevice, 'ncl-360-vr');
      expect(parsedMobile.config.discoveryUrl, 'http://10.0.2.2:44643');
      expect(parsedMobile.isStandaloneRemoteDevice, isTrue);
      expect(parsedMobile.hasNoLaunchTarget, isFalse);

      final mockClient = MockClient((req) async {
        if (req.url.path == '/discover') {
          return http.Response(
            jsonEncode({
              'ccwsUrl': 'http://127.0.0.1:44642',
              'receivers': [
                {
                  'location': 'http://127.0.0.1:44642/manifest',
                  'baseUrl': '127.0.0.1:44642',
                  'httpBaseUrl': 'http://127.0.0.1:44642',
                  'secureBaseUrl': 'https://127.0.0.1:44642',
                },
              ],
              'mSearchMs': 2.5,
              'manifestMs': 1.2,
              'usedFallback': false,
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final discovery = await SsdpClient.discoverViaHttp(
        'http://10.0.2.2:44643',
        httpClient: mockClient,
      );
      expect(discovery, isNotNull);
      expect(discovery!.ccwsUrl, 'http://10.0.2.2:44642');
      expect(
        discovery.receivers.first.location,
        'http://10.0.2.2:44642/manifest',
      );
      expect(
        discovery.receivers.first.secureBaseUrl,
        'https://10.0.2.2:44642',
      );
    });
  });
}
