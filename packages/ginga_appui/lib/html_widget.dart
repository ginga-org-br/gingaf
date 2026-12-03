import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:logging/logging.dart';
import 'package:webview_all/webview_all.dart';

import 'base_widget.dart';

export 'package:ginga_app/html_app.dart';

final _logger = Logger('ginga-html');

class HtmlWidget extends BaseWidget {
  final Map<String, void Function(JavaScriptMessage)>? javaScriptChannels;

  const HtmlWidget({
    super.key,
    required super.src,
    super.media,
    super.document,
    super.gingacc,
    this.javaScriptChannels,
  });

  const HtmlWidget.fromContent(
    String content, {
    super.key,
    super.src = 'index.html',
    super.virtualFiles,
    super.media,
    super.document,
    super.gingacc,
    this.javaScriptChannels,
  }) : super(content: content);

  @override
  State<HtmlWidget> createState() => HtmlWidgetState();
}

class HtmlWidgetState extends MediaState<HtmlWidget> {
  WebViewController? _controller;
  bool _initialized = false;
  bool _pageLoaded = false;
  bool _loadStarted = false;
  bool _isPaused = false;
  final List<Map<String, dynamic>> _pendingRemoteMetadata = [];
  bool get isPaused => _isPaused;
  WebViewController? get controller => _controller;

  @override
  void pause() {
    if (_isPaused) return;
    _isPaused = true;
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void resume() {
    if (!_isPaused) return;
    _isPaused = false;
    if (mounted) {
      setState(() {});
    }
  }

  void togglePause() {
    if (_isPaused) {
      resume();
    } else {
      pause();
    }
  }

  Future<void> dispatchRemoteMetadata(Map<String, dynamic> message) async {
    if (_controller == null || !_initialized || (!_kIsWebOrTest && !_pageLoaded)) {
      _pendingRemoteMetadata.add(Map<String, dynamic>.from(message));
      return;
    }
    try {
      final encoded = jsonEncode(message);
      await _controller!.runJavaScript(
        'window.postMessage(${jsonEncode(encoded)}, "*");',
      );
    } catch (_) {}
  }

  bool get _kIsWebOrTest =>
      kIsWeb || Platform.environment.containsKey('FLUTTER_TEST');

  Future<void> _flushPendingRemoteMetadata() async {
    if (_controller == null ||
        !_initialized ||
        (!_kIsWebOrTest && !_pageLoaded) ||
        _pendingRemoteMetadata.isEmpty) {
      return;
    }
    final pending = List<Map<String, dynamic>>.from(_pendingRemoteMetadata);
    _pendingRemoteMetadata.clear();
    for (final msg in pending) {
      await dispatchRemoteMetadata(msg);
    }
  }

  @override
  void initState() {
    super.initState();
    _logger.info("Starting HTML application: ${widget.src}");
    try {
      if (kIsWeb || Platform.isAndroid || Platform.isIOS) {
        _controller = WebViewController();
      } else {
        try {
          _controller = WebViewController.fromPlatformCreationParams(
            const PlatformWebViewControllerCreationParams(
              sessionMode: WebViewSessionMode.isolatedIncognito,
            ),
          );
        } on UnsupportedError {
          _controller = WebViewController();
        }
      }
      _controller!.setBackgroundColor(const Color(0x00000000));

      if (!kIsWeb) {
        _controller?.setJavaScriptMode(JavaScriptMode.unrestricted);
        _controller?.setNavigationDelegate(
          NavigationDelegate(
            onPageFinished: (_) {
              _pageLoaded = true;
              if (mounted) {
                unawaited(_flushPendingRemoteMetadata());
              }
            },
          ),
        );
        widget.javaScriptChannels?.forEach((name, callback) {
          _controller?.addJavaScriptChannel(name, onMessageReceived: callback);
        });
      }
    } catch (e) {
      _logger.warning("Could not initialize WebViewController: $e");
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loadStarted) {
      _loadStarted = true;
      _loadHTML();
    }
  }

  Future<void> _loadHTML() async {
    if (_controller == null) return;
    try {
      final ctx = widget.appContext;
      final gingacc = widget.gingacc;
      if (gingacc.isCcwsHost) {
        await gingacc.ccws.start(enableSsdp: !gingacc.config.playground);
        assert(gingacc.ccws.isRunning);
      }
      final base = (widget.media?.uri.isNotEmpty == true)
          ? widget.media!.uri
          : (widget.document?.baseUri?.toString() ?? widget.document?.docSrc);
      final uri = ctx.resolveUri(widget.src, base);
      final isRemoteHttp = uri.isScheme('http') || uri.isScheme('https');
      final loadedContent = (widget.content != null || !isRemoteHttp || kIsWeb)
          ? (widget.content ?? await ctx.loadContent(widget.src, base))
          : null;
      var loadedFromFile = false;
      if (!kIsWeb && (uri.isScheme('file') || !uri.hasScheme)) {
        final filePath = uri.isScheme('file')
            ? uri.toFilePath()
            : Uri.decodeComponent(uri.path);
        final file = File(filePath).absolute;
        if (file.existsSync()) {
          final rawContent = await file.readAsString();
          final targetContent = loadedContent ?? rawContent;
          final injectedContent = gingacc.ccws.injectCcwsFetch(targetContent);
          if (injectedContent == rawContent &&
              !rawContent.contains('vlibras.gov.br')) {
            await _controller!.loadFile(file.path);
            loadedFromFile = true;
          }
        }
      }
      if (!loadedFromFile) {
        if (!kIsWeb && isRemoteHttp && widget.content == null) {
          await _controller!.loadRequest(uri);
        } else if (loadedContent != null && loadedContent.isNotEmpty) {
          final content = gingacc.ccws.injectCcwsFetch(loadedContent);
          await _controller!.loadHtmlString(
            content,
            baseUrl: isRemoteHttp ? uri.toString() : null,
          );
        } else if (isRemoteHttp) {
          await _controller!.loadRequest(uri);
        } else {
          final content = gingacc.ccws.injectCcwsFetch('');
          await _controller!.loadHtmlString(content);
        }
      }
      if (mounted) {
        setState(() => _initialized = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            unawaited(_flushPendingRemoteMetadata());
          }
        });
      }
    } catch (e) {
      _logger.severe("Error loading ${widget.src}: $e");
      final errorHtml = """
        <!DOCTYPE html>
        <html>
        <body>
          <h1>Ginga HTML Runtime</h1>
          <p>Error loading: ${widget.src}</p>
          <p style='color: red;'>$e</p>
        </body>
        </html>
      """;
      try {
        await _controller?.loadHtmlString(errorHtml);
      } catch (_) {}
      if (mounted) {
        setState(() => _initialized = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            unawaited(_flushPendingRemoteMetadata());
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _logger.info("Stopping HTML application: ${widget.src}");
    super.dispose();
  }

  @override
  Widget buildWidgetContent(BuildContext context) {
    if (_controller == null) {
      return Container(
        color: Colors.white,
        child: const Center(
          child: Text(
            "HtmlWidget",
            style: TextStyle(color: Colors.black),
          ),
        ),
      );
    }
    return Container(
      color: Colors.white,
      child: _initialized
          ? WebViewWidget(controller: _controller!)
          : const Center(child: CircularProgressIndicator()),
    );
  }
}
