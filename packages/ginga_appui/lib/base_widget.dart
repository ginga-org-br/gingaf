import 'package:ginga_app/ncl_document.dart';
import 'package:material_ui/material_ui.dart';

import 'ncl_widget.dart';

export 'package:gingacc/gingacc.dart';

export 'color.dart';

abstract class BaseWidget extends StatefulWidget {
  final String src;
  final String? content;
  final Map<String, String>? virtualFiles;
  final Media? media;
  final NclDocument? document;
  final GingaCC? _gingacc;

  const BaseWidget({
    super.key,
    required this.src,
    this.content,
    this.virtualFiles,
    this.media,
    this.document,
    GingaCC? gingacc,
  }) : _gingacc = gingacc;

  BaseGingaApp? get app => document;

  GingaAppContext get appContext =>
      document?.appContext ??
      gingacc.getAppContext(
        appContextId: applicationId ?? src,
        virtualFiles: virtualFiles,
      );

  GingaCC get gingacc => _gingacc ?? document?.gingacc ?? GingaCC();

  String? get applicationId => document?.applicationId;
}

abstract class MediaState<T extends BaseWidget> extends State<T> {
  Color background = Colors.transparent;
  Rect rect = Rect.zero;
  bool debug = false;
  bool visible = true;
  int alpha = 255;
  int zindex = 0;
  int zorder = 0;
  int focusIndex = 0;
  Color focusBorderColor = Colors.transparent;
  int focusBorderWidth = 0;
  int focusBorderTransparency = 0;
  bool _hasExplicitFocusBorderWidth = false;
  bool _hasExplicitTransparentFocusBorder = false;
  Color selBorderColor = Colors.transparent;
  String? id;
  String leftStr = '0%';
  String topStr = '0%';
  String widthStr = '100%';
  String heightStr = '100%';
  bool isPositioned = false;
  double soundLevel = 1.0;

  Media? _media;
  NclDocument? _document;

  Media? get media => _media ?? widget.media;
  NclDocument? get document => _document ?? widget.document;

  void setMedia(Media? newMedia, [NclDocument? newDocument]) {
    _media = newMedia;
    if (newDocument != null) {
      _document = newDocument;
    }
    parseProperties(media);
    if (mounted) {
      setState(() {});
    }
  }

  void clearMedia() {
    _media = null;
    _document = null;
    isPositioned = false;
    leftStr = '0%';
    topStr = '0%';
    widthStr = '100%';
    heightStr = '100%';
    rect = Rect.zero;
    alpha = 255;
    background = Colors.transparent;
    focusBorderColor = Colors.transparent;
    focusBorderWidth = 0;
    focusBorderTransparency = 0;
    _hasExplicitFocusBorderWidth = false;
    _hasExplicitTransparentFocusBorder = false;
    selBorderColor = Colors.transparent;
    soundLevel = 1.0;
    if (mounted) {
      setState(() {});
    }
  }

  void pause() {}

  void resume() {}

  void forward(Duration duration) {}

  bool handleKeyPress(String keyCode) => false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    parseProperties(media);
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    parseProperties(media);
  }

  void parseProperties([Media? targetMedia]) {
    final m = targetMedia ?? media;
    if (m == null) return;
    isPositioned = true;
    id = m.id;
    String? backgroundVal;
    String? boundsVal;
    String? leftVal;
    String? topVal;
    String? widthVal;
    String? heightVal;
    String? zIndexVal;
    String? transparencyVal;
    String? alphaVal;
    for (var prop in m.getProperties()) {
      if (prop.name == 'background') {
        backgroundVal = prop.value;
      } else if (prop.name == 'bounds') {
        boundsVal = prop.value;
      } else if (prop.name == 'left') {
        leftVal = prop.value;
      } else if (prop.name == 'top') {
        topVal = prop.value;
      } else if (prop.name == 'width') {
        widthVal = prop.value;
      } else if (prop.name == 'height') {
        heightVal = prop.value;
      } else if (prop.name == 'zIndex' || prop.name == 'zOrder') {
        zIndexVal = prop.value;
      } else if (prop.name == 'transparency') {
        transparencyVal = prop.value;
      } else if (prop.name == 'alpha') {
        alphaVal = prop.value;
      } else if (prop.name == 'soundLevel') {
        final slStr = prop.value?.trim() ?? '';
        if (slStr.endsWith('%')) {
          final pct = double.tryParse(slStr.substring(0, slStr.length - 1));
          if (pct != null) soundLevel = (pct / 100.0).clamp(0.0, 1.0);
        } else {
          final val = double.tryParse(slStr);
          if (val != null) {
            soundLevel = val.clamp(0.0, 1.0);
          }
        }
      }
    }

    if (boundsVal != null) {
      final boundsParts = boundsVal.split(',');
      if (boundsParts.length == 4) {
        leftStr = boundsParts[0].trim();
        topStr = boundsParts[1].trim();
        widthStr = boundsParts[2].trim();
        heightStr = boundsParts[3].trim();
      }
    } else {
      leftStr = m.rawAttributes['resolvedLeft'] ?? '0%';
      topStr = m.rawAttributes['resolvedTop'] ?? '0%';
      widthStr = m.rawAttributes['resolvedWidth'] ?? '100%';
      heightStr = m.rawAttributes['resolvedHeight'] ?? '100%';
    }
    if (leftVal != null) leftStr = leftVal;
    if (topVal != null) topStr = topVal;
    if (widthVal != null) widthStr = widthVal;
    if (heightVal != null) heightStr = heightVal;
    if (zIndexVal != null) {
      zindex = int.tryParse(zIndexVal) ?? 0;
    } else if (m.rawAttributes.containsKey('resolvedZIndex')) {
      zindex = int.tryParse(m.rawAttributes['resolvedZIndex']!) ?? 0;
    } else {
      zindex = 0;
    }
    final visibleStr = m.rawAttributes['visible'] ?? 'true';
    visible = visibleStr.toLowerCase() == 'true';

    final desc = document?.getDescriptorForMedia(m);
    if (desc != null) {
      for (final dp in desc.descriptorParams) {
        if (dp.name == 'background' && backgroundVal == null) {
          backgroundVal = dp.value;
        } else if (dp.name == 'transparency' && transparencyVal == null) {
          transparencyVal = dp.value;
        } else if (dp.name == 'alpha' && alphaVal == null) {
          alphaVal = dp.value;
        }
      }
    }
    transparencyVal ??=
        m.rawAttributes['transparency'] ?? desc?.rawAttributes['transparency'];
    alphaVal ??= m.rawAttributes['alpha'] ?? desc?.rawAttributes['alpha'];

    if (alphaVal != null) {
      alpha = tryParseNclAlpha(alphaVal) ?? 255;
    } else if (transparencyVal != null) {
      alpha = tryParseNclTransparencyToAlpha(transparencyVal) ?? 255;
    } else {
      alpha = 255;
    }

    background = parseNclColor(backgroundVal);
    final fColorStr =
        m.rawAttributes['focusBorderColor'] ?? desc?.focusBorderColor;
    var parsedFocusColor = parseNclColor(fColorStr);
    final fTransStr = m.rawAttributes['focusBorderTransparency'] ??
        desc?.focusBorderTransparency;
    if (fTransStr != null && fTransStr.trim().isNotEmpty) {
      final fAlpha = tryParseNclTransparencyToAlpha(fTransStr);
      if (fAlpha != null) {
        focusBorderTransparency = 255 - fAlpha;
        if (parsedFocusColor != Colors.transparent) {
          parsedFocusColor = parsedFocusColor.withAlpha(fAlpha);
        }
      }
    } else {
      focusBorderTransparency = 0;
    }
    focusBorderColor = parsedFocusColor;
    _hasExplicitTransparentFocusBorder =
        fColorStr?.trim().toLowerCase() == 'transparent';
    final fWidthStr =
        m.rawAttributes['focusBorderWidth'] ?? desc?.focusBorderWidth;
    final parsedFocusWidth = int.tryParse(fWidthStr?.trim() ?? '');
    _hasExplicitFocusBorderWidth = parsedFocusWidth != null;
    focusBorderWidth = parsedFocusWidth ?? 0;
    final sColorStr = m.rawAttributes['selBorderColor'] ??
        desc?.rawAttributes['selBorderColor'];
    selBorderColor = parseNclColor(sColorStr);
  }

  void syncProperties() {
    if (mounted) {
      setState(() {
        parseProperties(media);
      });
    }
  }

  double resolveDim(String val, double parentDim, [double logicalDim = 0.0]) {
    final trimmed = val.trim();
    if (trimmed.endsWith('%')) {
      final pct =
          double.tryParse(trimmed.substring(0, trimmed.length - 1)) ?? 0.0;
      return parentDim * pct / 100.0;
    }
    final px = double.tryParse(trimmed) ?? 0.0;
    if (logicalDim > 0.0 && parentDim > 0.0) {
      return px * (parentDim / logicalDim);
    }
    return px;
  }

  String get playerKey => id ?? '';

  @override
  Widget build(BuildContext context) {
    final parentNcl = NclWidget.maybeOf(context);
    final parentBounds = parentNcl?.bounds;
    final size = MediaQuery.maybeOf(context)?.size;
    final configBounds = document?.config.bounds;
    final planeWidth =
        parentBounds?.width ?? size?.width ?? (configBounds?.width ?? 1280.0);
    final planeHeight =
        parentBounds?.height ?? size?.height ?? (configBounds?.height ?? 720.0);
    final logicalWidth = (parentNcl != null && parentNcl.widget.media == null)
        ? (configBounds?.width ?? parentNcl.widget.gingacc.config.bounds.width)
        : 0.0;
    final logicalHeight = (parentNcl != null && parentNcl.widget.media == null)
        ? (configBounds?.height ??
            parentNcl.widget.gingacc.config.bounds.height)
        : 0.0;

    double left, top, width, height;
    left = resolveDim(leftStr, planeWidth, logicalWidth);
    top = resolveDim(topStr, planeHeight, logicalHeight);
    width = resolveDim(widthStr, planeWidth, logicalWidth);
    height = resolveDim(heightStr, planeHeight, logicalHeight);
    rect = Rect.fromLTWH(left, top, width, height);

    final isFocused = document?.currentFocusNodeId != null &&
        document?.currentFocusNodeId == id;
    final focusBorderDisabled =
        (_hasExplicitFocusBorderWidth && focusBorderWidth <= 0) ||
            focusBorderTransparency >= 255 ||
            _hasExplicitTransparentFocusBorder;
    final activeBorderColor = (isFocused && !focusBorderDisabled)
        ? (focusBorderColor != Colors.transparent
            ? focusBorderColor
            : Colors.yellowAccent)
        : Colors.transparent;
    final effectiveBorderWidth = (isFocused && !focusBorderDisabled)
        ? (focusBorderWidth > 0 ? focusBorderWidth.toDouble() : 4.0)
        : 0.0;

    Widget content = Visibility(
      visible: visible,
      child: Opacity(
        opacity: alpha / 255.0,
        child: Container(
          decoration: BoxDecoration(
            color: background,
            border: selBorderColor != Colors.transparent
                ? Border.all(color: selBorderColor, width: 4.0)
                : (activeBorderColor != Colors.transparent
                    ? Border.all(
                        color: activeBorderColor, width: effectiveBorderWidth)
                    : null),
          ),
          child: buildWidgetContent(context),
        ),
      ),
    );

    final desc = (document != null && media != null)
        ? document!.getDescriptorForMedia(media!)
        : null;
    final hasFocusIndex = desc?.focusIndex != null;
    final hasSelectionLink = id != null &&
        document != null &&
        document!.scheduler.getLinksForComponent(id!).any((l) => l.children
            .whereType<Bind>()
            .any((b) =>
                (b.role == 'onSelection' || b.role == 'onSelect') &&
                b.component == id));
    final canReceiveTap = hasFocusIndex || hasSelectionLink;

    if (id != null && document != null && canReceiveTap) {
      content = MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            document?.setFocus(id!);
            document?.handleSelection(id);
          },
          child: content,
        ),
      );
    }
    if (!isPositioned || rect == Rect.zero) {
      return content;
    }
    return Positioned.fromRect(
      rect: rect,
      child: content,
    );
  }

  Widget buildWidgetContent(BuildContext context);
}
