import 'dart:convert';

import 'package:http/http.dart' as http;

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

class SsdpServer {
  final String locationUrl;
  final int port;
  final String usn;
  final Duration announceInterval;
  bool get isRunning => false;
  int get boundPort => port;

  SsdpServer({
    required this.locationUrl,
    this.port = ssdpDefaultPort,
    this.usn = 'uuid:gingaf-tv30-receiver',
    this.announceInterval = const Duration(seconds: 10),
  });

  void announceAlive() {}
  void announceByebye() {}
  Future<void> start() async {}
  Future<void> stop() async {}
}

class SsdpClient {
  static Future<SsdpDiscoveryResult> discoverWithTiming({
    int port = ssdpDefaultPort,
    Duration timeout = const Duration(seconds: 2),
    String searchTarget = ssdpSearchTarget,
    bool allowFallback = true,
    http.Client? httpClient,
  }) async {
    return const SsdpDiscoveryResult(
      receivers: [],
      mSearchMs: 0.0,
      manifestMs: 0.0,
    );
  }

  static Future<List<SsdpDiscoveredReceiver>> discover({
    int port = ssdpDefaultPort,
    Duration timeout = const Duration(seconds: 2),
    String searchTarget = ssdpSearchTarget,
    bool allowFallback = true,
    http.Client? httpClient,
  }) async {
    return const [];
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
    } catch (_) {
    } finally {
      if (httpClient == null) {
        client.close();
      }
    }
    return null;
  }
}

class DiscoveryServer {
  final int port;
  final int ssdpPort;
  final Duration defaultTimeout;
  bool get isRunning => false;

  DiscoveryServer({
    this.port = discoveryDefaultPort,
    this.ssdpPort = ssdpDefaultPort,
    this.defaultTimeout = const Duration(seconds: 2),
  });

  Future<void> start() async {}
  Future<void> stop() async {}
}
