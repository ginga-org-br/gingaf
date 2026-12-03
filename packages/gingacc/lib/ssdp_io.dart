import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';

final _logger = Logger('ginga-ssdp');

const String ssdpSearchTarget =
    'urn:schemas-sbtvd-org:service:TV3.0WebServices:1';
const String ssdpMulticastAddress = '239.255.255.250';
const int ssdpDefaultPort = 1900;
const int discoveryDefaultPort = 44643;

class SsdpDiscoveredReceiver {
  final String location;
  final String baseUrl;
  final String? secureBaseUrl;
  final String? pairingMethods;
  final String? brandName;
  final String? model;
  final String? friendlyName;
  final String? usn;

  const SsdpDiscoveredReceiver({
    required this.location,
    required this.baseUrl,
    this.secureBaseUrl,
    this.pairingMethods,
    this.brandName,
    this.model,
    this.friendlyName,
    this.usn,
  });

  String get httpBaseUrl =>
      baseUrl.startsWith('http://') || baseUrl.startsWith('https://')
          ? baseUrl
          : 'http://$baseUrl';

  Map<String, dynamic> toJson() => {
        'location': location,
        'baseUrl': baseUrl,
        'httpBaseUrl': httpBaseUrl,
        if (secureBaseUrl != null) 'secureBaseUrl': secureBaseUrl,
        if (pairingMethods != null) 'pairingMethods': pairingMethods,
        if (brandName != null) 'brandName': brandName,
        if (model != null) 'model': model,
        if (friendlyName != null) 'friendlyName': friendlyName,
        if (usn != null) 'usn': usn,
      };

  factory SsdpDiscoveredReceiver.fromJson(Map<String, dynamic> json) {
    return SsdpDiscoveredReceiver(
      location: json['location']?.toString() ?? '',
      baseUrl: json['baseUrl']?.toString() ??
          json['httpBaseUrl']?.toString() ??
          '',
      secureBaseUrl: json['secureBaseUrl']?.toString(),
      pairingMethods: json['pairingMethods']?.toString(),
      brandName: json['brandName']?.toString(),
      model: json['model']?.toString(),
      friendlyName: json['friendlyName']?.toString(),
      usn: json['usn']?.toString(),
    );
  }
}

class SsdpDiscoveryResult {
  final List<SsdpDiscoveredReceiver> receivers;
  final double mSearchMs;
  final double manifestMs;
  final bool usedFallback;

  const SsdpDiscoveryResult({
    required this.receivers,
    required this.mSearchMs,
    required this.manifestMs,
    this.usedFallback = false,
  });

  String? get ccwsUrl =>
      receivers.isNotEmpty ? receivers.first.httpBaseUrl : null;

  Map<String, dynamic> toJson() => {
        'ccwsUrl': ccwsUrl,
        'receivers': receivers.map((r) => r.toJson()).toList(),
        'mSearchMs': mSearchMs,
        'manifestMs': manifestMs,
        'usedFallback': usedFallback,
      };

  factory SsdpDiscoveryResult.fromJson(Map<String, dynamic> json) {
    final rawReceivers = json['receivers'];
    final receivers = <SsdpDiscoveredReceiver>[];
    if (rawReceivers is List) {
      for (final item in rawReceivers.whereType<Map>()) {
        receivers.add(
          SsdpDiscoveredReceiver.fromJson(Map<String, dynamic>.from(item)),
        );
      }
    }
    return SsdpDiscoveryResult(
      receivers: receivers,
      mSearchMs: (json['mSearchMs'] is num)
          ? (json['mSearchMs'] as num).toDouble()
          : double.tryParse(json['mSearchMs']?.toString() ?? '') ?? 0.0,
      manifestMs: (json['manifestMs'] is num)
          ? (json['manifestMs'] as num).toDouble()
          : double.tryParse(json['manifestMs']?.toString() ?? '') ?? 0.0,
      usedFallback: json['usedFallback'] == true,
    );
  }
}

Map<String, String> _parseHttpHeaders(String raw) {
  final headers = <String, String>{};
  final lines = raw.split(RegExp(r'\r?\n'));
  for (int i = 1; i < lines.length; i++) {
    final line = lines[i].trim();
    if (line.isEmpty) continue;
    final sep = line.indexOf(':');
    if (sep <= 0) continue;
    final key = line.substring(0, sep).trim().toLowerCase();
    final value = line.substring(sep + 1).trim();
    headers[key] = value;
  }
  return headers;
}

class SsdpServer {
  final String locationUrl;
  final int port;
  final String usn;
  final Duration announceInterval;
  RawDatagramSocket? _socket;
  Timer? _announceTimer;
  bool _running = false;

  bool get isRunning => _running;
  int get boundPort => _socket?.port ?? port;

  SsdpServer({
    required this.locationUrl,
    this.port = ssdpDefaultPort,
    this.usn = 'uuid:gingaf-tv30-receiver',
    this.announceInterval = const Duration(seconds: 10),
  });

  List<({String nt, String usn})> get _advertisedEntries => [
        (nt: ssdpSearchTarget, usn: '$usn::$ssdpSearchTarget'),
        (nt: usn, usn: usn),
      ];

  String buildNotifyMessage({
    required String nt,
    required String usn,
    required bool alive,
  }) {
    final buffer = StringBuffer()
      ..write('NOTIFY * HTTP/1.1\r\n')
      ..write('HOST: $ssdpMulticastAddress:$boundPort\r\n')
      ..write('NT: $nt\r\n')
      ..write('NTS: ${alive ? 'ssdp:alive' : 'ssdp:byebye'}\r\n')
      ..write('USN: $usn\r\n');
    if (alive) {
      buffer
        ..write('LOCATION: $locationUrl\r\n')
        ..write('CACHE-CONTROL: max-age=1800\r\n')
        ..write('SERVER: GingaF/1.0 UPnP/1.1 TV3.0WebServices/2.0\r\n');
    }
    buffer.write('\r\n');
    return buffer.toString();
  }

  String _buildSearchResponse({
    required String st,
    required String entryUsn,
  }) {
    final now = HttpDate.format(DateTime.now().toUtc());
    return 'HTTP/1.1 200 OK\r\n'
        'ST: $st\r\n'
        'USN: $entryUsn\r\n'
        'CACHE-CONTROL: max-age=1800\r\n'
        'DATE: $now\r\n'
        'SERVER: GingaF/1.0 UPnP/1.1 TV3.0WebServices/2.0\r\n'
        'EXT:\r\n'
        'LOCATION: $locationUrl\r\n'
        '\r\n';
  }

  void _sendNotify({required bool alive}) {
    final socket = _socket;
    if (socket == null) return;
    final targetPort = boundPort;
    for (final entry in _advertisedEntries) {
      final payload = utf8.encode(
        buildNotifyMessage(nt: entry.nt, usn: entry.usn, alive: alive),
      );
      try {
        socket.send(
          payload,
          InternetAddress(ssdpMulticastAddress),
          targetPort,
        );
      } catch (_) {}
      try {
        socket.send(payload, InternetAddress.loopbackIPv4, targetPort);
      } catch (_) {}
    }
  }

  void announceAlive() {
    if (!_running) return;
    _sendNotify(alive: true);
  }

  void announceByebye() {
    _sendNotify(alive: false);
  }

  Future<void> start() async {
    if (_running) return;
    try {
      _socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
        reusePort: !Platform.isWindows,
      );
      try {
        _socket!.multicastLoopback = true;
        _socket!.joinMulticast(InternetAddress(ssdpMulticastAddress));
      } catch (e) {
        _logger.fine('Multicast join skipped: $e');
      }
      _running = true;
      _socket!.listen((RawSocketEvent event) {
        if (event != RawSocketEvent.read) return;
        final datagram = _socket?.receive();
        if (datagram == null) return;
        final text = utf8.decode(datagram.data, allowMalformed: true);
        if (!text.startsWith('M-SEARCH')) return;
        final headers = _parseHttpHeaders(text);
        final man = (headers['man'] ?? '').toLowerCase();
        if (!man.contains('ssdp:discover')) return;
        final st = (headers['st'] ?? '').replaceAll('"', '');
        for (final entry in _advertisedEntries) {
          if (st == 'ssdp:all' || st == entry.nt) {
            final response = _buildSearchResponse(
              st: st == 'ssdp:all' ? entry.nt : st,
              entryUsn: entry.usn,
            );
            _socket?.send(
              utf8.encode(response),
              datagram.address,
              datagram.port,
            );
          }
        }
      });
      announceAlive();
      if (announceInterval > Duration.zero) {
        _announceTimer = Timer.periodic(announceInterval, (_) {
          announceAlive();
        });
      }
      _logger.info(
        'SSDP announcing $ssdpSearchTarget at $locationUrl on UDP $boundPort',
      );
    } catch (e) {
      _logger.warning('Failed to start SSDP server on port $port: $e');
    }
  }

  Future<void> stop() async {
    _announceTimer?.cancel();
    _announceTimer = null;
    if (!_running) return;
    _running = false;
    announceByebye();
    _socket?.close();
    _socket = null;
  }
}

class SsdpClient {
  static Future<SsdpDiscoveryResult> discoverWithTiming({
    int port = ssdpDefaultPort,
    Duration timeout = const Duration(seconds: 2),
    String searchTarget = ssdpSearchTarget,
    bool allowFallback = true,
    http.Client? httpClient,
  }) async {
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      0,
      reuseAddress: true,
    );
    final locations = <String, String?>{};
    final firstHit = Completer<void>();
    final mSearchSw = Stopwatch()..start();
    double? firstHitMs;

    socket.listen((RawSocketEvent event) {
      if (event != RawSocketEvent.read) return;
      final datagram = socket.receive();
      if (datagram == null) return;
      final text = utf8.decode(datagram.data, allowMalformed: true);
      final isSearchResponse = text.startsWith('HTTP/1.1 200');
      final isNotify = text.startsWith('NOTIFY');
      if (!isSearchResponse && !isNotify) return;
      final headers = _parseHttpHeaders(text);
      if (isNotify && headers['nts'] != 'ssdp:alive') return;
      final location = headers['location'];
      final target = isNotify ? (headers['nt'] ?? '') : (headers['st'] ?? '');
      if (location != null &&
          location.isNotEmpty &&
          (target == searchTarget || target.isEmpty)) {
        locations[location] = headers['usn'];
        if (!firstHit.isCompleted) {
          firstHitMs = mSearchSw.elapsedMicroseconds / 1000.0;
          firstHit.complete();
        }
      }
    });

    final query = 'M-SEARCH * HTTP/1.1\r\n'
        'HOST: $ssdpMulticastAddress:$port\r\n'
        'MAN: "ssdp:discover"\r\n'
        'MX: 1\r\n'
        'ST: $searchTarget\r\n'
        '\r\n';
    final payload = utf8.encode(query);

    try {
      socket.send(payload, InternetAddress(ssdpMulticastAddress), port);
    } catch (_) {}
    try {
      socket.send(payload, InternetAddress.loopbackIPv4, port);
    } catch (_) {}

    await Future.any([
      firstHit.future.then(
        (_) => Future<void>.delayed(const Duration(milliseconds: 10)),
      ),
      Future<void>.delayed(timeout),
    ]);
    mSearchSw.stop();
    final mSearchMs = firstHitMs ?? (mSearchSw.elapsedMicroseconds / 1000.0);
    socket.close();

    var usedFallback = false;
    if (locations.isEmpty && allowFallback) {
      usedFallback = true;
      locations['http://127.0.0.1:44642/manifest'] =
          'uuid:gingaf-tv30-receiver::$searchTarget';
    }

    final results = <SsdpDiscoveredReceiver>[];
    final sortedLocations = locations.entries.toList()
      ..sort((a, b) {
        final aDefault = a.key.contains(':44642/') ? 0 : 1;
        final bDefault = b.key.contains(':44642/') ? 0 : 1;
        return aDefault.compareTo(bDefault);
      });
    final client = httpClient ?? http.Client();
    final manifestSw = Stopwatch()..start();
    try {
      for (final entry in sortedLocations) {
        final location = entry.key;
        final usn = entry.value;
        try {
          final res = await client.get(Uri.parse(location));
          if (res.statusCode == 200) {
            final lowerHeaders = <String, String>{};
            res.headers.forEach((k, v) {
              lowerHeaders[k.toLowerCase()] = v;
            });
            final parsedLoc = Uri.tryParse(location);
            final fallbackHostPort = parsedLoc != null
                ? '${parsedLoc.host}:${parsedLoc.hasPort ? parsedLoc.port : 44642}'
                : '127.0.0.1:44642';
            final baseUrl = lowerHeaders['server-baseurl'] ?? fallbackHostPort;
            results.add(
              SsdpDiscoveredReceiver(
                location: location,
                baseUrl: baseUrl,
                secureBaseUrl: lowerHeaders['server-securebaseurl'],
                pairingMethods: lowerHeaders['server-pairingmethods'],
                brandName: lowerHeaders['device-brandname'],
                model: lowerHeaders['device-model'],
                friendlyName: lowerHeaders['device-friendlyname'],
                usn: usn,
              ),
            );
          }
        } catch (e) {
          _logger.warning('Failed to fetch SSDP manifest at $location: $e');
        }
      }
    } finally {
      manifestSw.stop();
      if (httpClient == null) {
        client.close();
      }
    }

    return SsdpDiscoveryResult(
      receivers: results,
      mSearchMs: mSearchMs,
      manifestMs:
          results.isEmpty ? 0.0 : (manifestSw.elapsedMicroseconds / 1000.0),
      usedFallback: usedFallback,
    );
  }

  static Future<List<SsdpDiscoveredReceiver>> discover({
    int port = ssdpDefaultPort,
    Duration timeout = const Duration(seconds: 2),
    String searchTarget = ssdpSearchTarget,
    bool allowFallback = true,
    http.Client? httpClient,
  }) async {
    final result = await discoverWithTiming(
      port: port,
      timeout: timeout,
      searchTarget: searchTarget,
      allowFallback: allowFallback,
      httpClient: httpClient,
    );
    return result.receivers;
  }

  static bool _isLoopbackHost(String host) {
    final lower = host.trim().toLowerCase();
    return lower == 'localhost' || lower == '127.0.0.1' || lower == '::1';
  }

  static String _rewriteLoopbackUrlHost(String rawUrl, String targetHost) {
    if (rawUrl.isEmpty || _isLoopbackHost(targetHost)) return rawUrl;
    final hasScheme = rawUrl.contains('://');
    final parsed = Uri.tryParse(hasScheme ? rawUrl : 'http://$rawUrl');
    if (parsed == null || !_isLoopbackHost(parsed.host)) return rawUrl;
    final rewritten = parsed.replace(host: targetHost);
    if (hasScheme) return rewritten.toString();
    return rewritten.hasPort
        ? '${rewritten.host}:${rewritten.port}${rewritten.path}'
        : '${rewritten.host}${rewritten.path}';
  }

  static SsdpDiscoveryResult _rewriteResultHostIfNeeded(
    SsdpDiscoveryResult result,
    Uri discoveryUri,
  ) {
    final targetHost = discoveryUri.host;
    if (targetHost.isEmpty || _isLoopbackHost(targetHost)) return result;
    final rewrittenReceivers = result.receivers.map((r) {
      return SsdpDiscoveredReceiver(
        location: _rewriteLoopbackUrlHost(r.location, targetHost),
        baseUrl: _rewriteLoopbackUrlHost(r.baseUrl, targetHost),
        secureBaseUrl: r.secureBaseUrl != null
            ? _rewriteLoopbackUrlHost(r.secureBaseUrl!, targetHost)
            : null,
        pairingMethods: r.pairingMethods,
        brandName: r.brandName,
        model: r.model,
        friendlyName: r.friendlyName,
        usn: r.usn,
      );
    }).toList();
    return SsdpDiscoveryResult(
      receivers: rewrittenReceivers,
      mSearchMs: result.mSearchMs,
      manifestMs: result.manifestMs,
      usedFallback: result.usedFallback,
    );
  }

  static Future<SsdpDiscoveryResult?> discoverViaHttp(
    String discoveryUrl, {
    int? ssdpPort,
    Duration? timeout,
    http.Client? httpClient,
  }) async {
    final base = discoveryUrl.replaceAll(RegExp(r'/+$'), '');
    final query = <String, String>{
      if (ssdpPort != null) 'ssdpPort': '$ssdpPort',
      if (timeout != null) 'timeoutMs': '${timeout.inMilliseconds}',
    };
    final baseUri = Uri.parse(
      base.endsWith('/discover') ? base : '$base/discover',
    );
    final uri = query.isEmpty ? baseUri : baseUri.replace(queryParameters: query);
    final client = httpClient ?? http.Client();
    try {
      final res = await client.get(uri);
      if (res.statusCode == 200 && res.body.isNotEmpty) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) {
          final result = SsdpDiscoveryResult.fromJson(
            Map<String, dynamic>.from(decoded),
          );
          return _rewriteResultHostIfNeeded(result, baseUri);
        }
      }
    } catch (e) {
      _logger.warning('Failed to query discovery service at $uri: $e');
    } finally {
      if (httpClient == null) {
        client.close();
      }
    }
    return null;
  }
}

class DiscoveryServer {
  final int _port;
  final int ssdpPort;
  final Duration defaultTimeout;
  HttpServer? _server;
  bool _running = false;

  int get port => _server?.port ?? _port;
  bool get isRunning => _running;

  static const _corsHeaders = {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, OPTIONS',
    'Access-Control-Allow-Headers': '*',
    'Access-Control-Allow-Private-Network': 'true',
  };

  DiscoveryServer({
    int port = discoveryDefaultPort,
    this.ssdpPort = ssdpDefaultPort,
    this.defaultTimeout = const Duration(seconds: 2),
  }) : _port = port;

  Future<void> start() async {
    if (_running) return;
    _server = await HttpServer.bind(InternetAddress.anyIPv4, _port);
    _server!.idleTimeout = null;
    _running = true;
    _logger.info(
      'Discovery service listening on http://0.0.0.0:$port (SSDP M-SEARCH UDP $ssdpPort)',
    );
    unawaited(_server!.forEach(_handleRequest));
  }

  Future<void> _handleRequest(HttpRequest request) async {
    _corsHeaders.forEach(request.response.headers.set);
    if (request.method == 'OPTIONS') {
      request.response.statusCode = HttpStatus.ok;
      await request.response.close();
      return;
    }

    final reqPath = request.uri.path;
    if (request.method == 'GET' && reqPath == '/health') {
      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'status': 'ok',
          'mode': 'discoveryOnly',
          'port': port,
          'ssdpPort': ssdpPort,
        }),
      );
      await request.response.close();
      return;
    }

    if (request.method == 'GET' &&
        (reqPath == '/discover' || reqPath == '/discover/')) {
      final qp = request.uri.queryParameters;
      final effectiveSsdpPort =
          int.tryParse(qp['ssdpPort'] ?? '') ?? ssdpPort;
      final timeoutMs = int.tryParse(qp['timeoutMs'] ?? '');
      final timeout = (timeoutMs != null && timeoutMs > 0)
          ? Duration(milliseconds: timeoutMs)
          : defaultTimeout;
      final allowFallback = qp['fallback'] == 'true';

      final result = await SsdpClient.discoverWithTiming(
        port: effectiveSsdpPort,
        timeout: timeout,
        allowFallback: allowFallback,
      );
      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(result.toJson()));
      await request.response.close();
      return;
    }

    request.response.statusCode = HttpStatus.notFound;
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode({'error': 'Not found'}));
    await request.response.close();
  }

  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    final srv = _server;
    _server = null;
    await srv?.close(force: true);
  }
}
