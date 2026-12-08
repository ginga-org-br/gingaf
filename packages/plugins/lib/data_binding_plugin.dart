import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide Element;
import 'package:flutter/services.dart';
import 'package:ginga_app/ncl_document.dart';
import 'package:ginga_appui/av_widget.dart';
import 'package:ginga_appui/base_widget.dart';
import 'package:ginga_appui/nclui_plugins.dart';
import 'package:ginga_appui/text_widget.dart';

import 'data_binding_controller.dart';
import 'plugin_base.dart';

extension DataBindingRegionExtension on Region {
  String? get rows => rawAttributes['rows'];
  String? get columns => rawAttributes['columns'];
  String? get scroll => rawAttributes['scroll'];
  String? get wrap => rawAttributes['wrap'];
  String? get bufferSlots => rawAttributes['bufferSlots'];
}

extension DataBindingContextExtension on Context {
  String? get dataBinding => rawAttributes['data-binding'];
  String? get updatePolicy => rawAttributes['updatePolicy'];
}

class NclTransitionSpec {
  final String id;
  final String type;
  final String subtype;
  final Duration duration;
  final String direction;

  const NclTransitionSpec({
    required this.id,
    required this.type,
    this.subtype = '',
    required this.duration,
    this.direction = 'forward',
  });

  bool get isFade => type == 'fade';

  bool get isWipe =>
      type == 'pushwipe' ||
      type == 'barwipe' ||
      type == 'slidewipe' ||
      type.contains('wipe');

  bool get isHorizontal =>
      subtype.contains('right') ||
      subtype.contains('left') ||
      subtype == 'lefttoright' ||
      subtype == 'righttoleft';

  bool get isVertical =>
      subtype.contains('bottom') ||
      subtype.contains('top') ||
      subtype == 'toptobottom' ||
      subtype == 'bottomtotop';

  bool get isReversed => direction == 'reverse';

  static NclTransitionSpec fromTransition(Transition t) {
    final normalizedType = (t.type ?? 'fade').trim().toLowerCase();
    final normalizedSubtype = (t.subtype ?? '').trim().toLowerCase();
    final normalizedDir = (t.direction ?? 'forward').trim().toLowerCase();
    final defaultMs = normalizedType == 'fade' ? 200 : 180;
    final durMs = t.durMs ?? defaultMs;
    return NclTransitionSpec(
      id: t.id ?? '',
      type: normalizedType,
      subtype: normalizedSubtype,
      duration: Duration(milliseconds: math.max(0, durMs)),
      direction: normalizedDir,
    );
  }

  static List<NclTransitionSpec> resolveList(
    NclDocument? document,
    Media? media, {
    required bool isOut,
  }) {
    if (media == null) return const [];
    if (document != null) {
      final transitions = isOut
          ? document.getTransOutForMedia(media)
          : document.getTransInForMedia(media);
      if (transitions.isNotEmpty) {
        return transitions.map(fromTransition).toList(growable: false);
      }
    }
    final prefix = isOut ? 'transOut' : 'transIn';
    final rawType = media.rawAttributes['${prefix}Type'];
    if (rawType == null || rawType.isEmpty) return const [];
    final normalizedType = rawType.trim().toLowerCase();
    final durMs = int.tryParse(media.rawAttributes['${prefix}DurMs'] ?? '') ??
        (normalizedType == 'fade' ? 200 : 180);
    return [
      NclTransitionSpec(
        id: media.rawAttributes[prefix] ?? '',
        type: normalizedType,
        subtype: (media.rawAttributes['${prefix}Subtype'] ?? '')
            .trim()
            .toLowerCase(),
        duration: Duration(milliseconds: math.max(0, durMs)),
        direction: (media.rawAttributes['${prefix}Direction'] ?? 'forward')
            .trim()
            .toLowerCase(),
      ),
    ];
  }

  static NclTransitionSpec? pickForAxis(
    List<NclTransitionSpec> specs,
    Axis axis,
  ) {
    if (specs.isEmpty) return null;
    for (final spec in specs) {
      if (axis == Axis.horizontal && spec.isHorizontal) return spec;
      if (axis == Axis.vertical && spec.isVertical) return spec;
    }
    return specs.first;
  }
}

class DataBindingMediaPlugin
    implements
        NclMediaPlugin,
        NclParserPlugin,
        NclTickPlugin,
        NclKeyPlugin,
        PluginBase {
  static final Expando<Map<String, DataBindingController>> _docControllers =
      Expando<Map<String, DataBindingController>>('dataBindingControllers');
  static final Expando<bool> _docPrepared =
      Expando<bool>('dataBindingPrepared');

  @override
  PluginType get type => PluginType.optional;

  @override
  String get targetTag => '*';

  @override
  (Head, Body)? parseDocument(XmlElement root, NclParser parser) => null;

  @override
  Element? parseTag(XmlElement node, NclParser parser) {
    _configureParserSchema(parser);
    return null;
  }

  static void _configureParserSchema(NclParser parser) {
    final schema = parser.schema;
    schema.addElementSyntax(
      'region',
      const ElementSyntax(
        possibleParents: ['region', 'regionBase'],
        attributes: {
          'id': attrId,
          'title': attrOptional,
          'left': attrOptional,
          'right': attrOptional,
          'top': attrOptional,
          'bottom': attrOptional,
          'height': attrOptional,
          'width': attrOptional,
          'zIndex': attrOptional,
          'rows': attrOptional,
          'columns': attrOptional,
          'scroll': attrOptional,
          'wrap': attrOptional,
          'bufferSlots': attrOptional,
        },
      ),
    );
    schema.addElementSyntax(
      'context',
      const ElementSyntax(
        possibleParents: ['body', 'context', 'switch'],
        attributes: {
          'id': attrId,
          'refer': attrOptIdref,
          'data-binding': attrOptional,
          'updatePolicy': attrOptional,
        },
      ),
    );
    schema.addElementSyntax(
      'media',
      const ElementSyntax(
        possibleParents: ['body', 'context', 'switch'],
        attributes: {
          'id': attrId,
          'src': attrOptional,
          'type': attrOptional,
          'descriptor': attrOptIdref,
          'refer': attrOptIdref,
          'instance': attrOptional,
          'updatePolicy': attrOptional,
          'rows': attrOptional,
          'columns': attrOptional,
          'scroll': attrOptional,
          'wrap': attrOptional,
          'bufferSlots': attrOptional,
        },
      ),
    );
  }

  static void ensureDocumentPrepared(NclDocument document) {
    if (_docPrepared[document] == true) return;
    _docPrepared[document] = true;

    final head = document.headChildren;
    final body = document.body;

    Descriptor? findDescriptor(String id) {
      Descriptor? search(Element parent) {
        if (parent is Descriptor && parent.id == id) return parent;
        for (final child in parent.children) {
          final res = search(child);
          if (res != null) return res;
        }
        return null;
      }

      for (final el in head) {
        final res = search(el);
        if (res != null) return res;
      }
      return null;
    }

    Region? findRegion(String id) {
      Region? search(Element parent) {
        if (parent is Region && parent.id == id) return parent;
        for (final child in parent.children) {
          final res = search(child);
          if (res != null) return res;
        }
        return null;
      }

      for (final el in head) {
        final res = search(el);
        if (res != null) return res;
      }
      return null;
    }

    Transition? findTransition(String id) {
      final trimmed = id.trim();
      if (trimmed.isEmpty) return null;
      Transition? search(Element parent) {
        if (parent is Transition && parent.id == trimmed) return parent;
        for (final child in parent.children) {
          final res = search(child);
          if (res != null) return res;
        }
        return null;
      }

      for (final el in head) {
        final res = search(el);
        if (res != null) return res;
      }
      return null;
    }

    void attachTransitionAttributes(
      Media target,
      String? rawIds,
      String prefix,
    ) {
      if (rawIds == null || rawIds.trim().isEmpty) return;
      final firstId = rawIds.split(';').first.trim();
      final trans = findTransition(firstId);
      if (trans == null) return;
      if (trans.type != null) {
        target.rawAttributes['${prefix}Type'] = trans.type!;
      }
      if (trans.subtype != null) {
        target.rawAttributes['${prefix}Subtype'] = trans.subtype!;
      }
      if (trans.durMs != null) {
        target.rawAttributes['${prefix}DurMs'] = trans.durMs!.toString();
      }
      if (trans.direction != null) {
        target.rawAttributes['${prefix}Direction'] = trans.direction!;
      }
    }

    double parsePercent(String val) {
      final trimmed = val.trim();
      if (trimmed.endsWith('%')) {
        final num =
            double.tryParse(trimmed.substring(0, trimmed.length - 1)) ?? 0.0;
        return num / 100.0;
      }
      return double.tryParse(trimmed) ?? 0.0;
    }

    (double, double, double, double) resolveBindingRegionRect(Region region) {
      final parentEl = region.parent;
      final widthVal = parsePercent(region.rawAttributes['width'] ?? '100%');
      final heightVal = parsePercent(region.rawAttributes['height'] ?? '100%');

      double leftVal = 0.0;
      if (region.rawAttributes['left'] != null) {
        leftVal = parsePercent(region.rawAttributes['left']!);
      } else if (region.rawAttributes['right'] != null) {
        leftVal =
            (1.0 - widthVal - parsePercent(region.rawAttributes['right']!))
                .clamp(0.0, 1.0);
      }

      double topVal = 0.0;
      if (region.rawAttributes['top'] != null) {
        topVal = parsePercent(region.rawAttributes['top']!);
      } else if (region.rawAttributes['bottom'] != null) {
        topVal =
            (1.0 - heightVal - parsePercent(region.rawAttributes['bottom']!))
                .clamp(0.0, 1.0);
      } else if (parentEl is Region &&
          (parentEl.rawAttributes.containsKey('rows') ||
              parentEl.rawAttributes['scroll'] == 'vertical')) {
        double cumulativeTop = 0.0;
        for (final sibling in parentEl.children.whereType<Region>()) {
          if (identical(sibling, region) ||
              (sibling.id != null && sibling.id == region.id)) {
            break;
          }
          cumulativeTop +=
              parsePercent(sibling.rawAttributes['height'] ?? '0%');
        }
        topVal = cumulativeTop.clamp(0.0, 1.0);
      }

      if (parentEl is Region) {
        final parentRect = resolveBindingRegionRect(parentEl);
        final leftAbs = parentRect.$1 + leftVal * parentRect.$3;
        final topAbs = parentRect.$2 + topVal * parentRect.$4;
        final widthAbs = widthVal * parentRect.$3;
        final heightAbs = heightVal * parentRect.$4;
        return (leftAbs, topAbs, widthAbs, heightAbs);
      }
      return (leftVal, topVal, widthVal, heightVal);
    }

    int resolveBindingRegionZIndex(Region region) {
      final zIndexStr =
          region.rawAttributes['zIndex'] ?? region.rawAttributes['zOrder'];
      if (zIndexStr != null) {
        return int.tryParse(zIndexStr) ?? 0;
      }
      final parentEl = region.parent;
      if (parentEl is Region) {
        return resolveBindingRegionZIndex(parentEl);
      }
      return 0;
    }

    void resolveDataBindingAttributes(Element el) {
      if (el is Media) {
        final descriptorId = el.rawAttributes['descriptor'];
        if (descriptorId != null) {
          final desc = findDescriptor(descriptorId);
          if (desc != null) {
            desc.rawAttributes.forEach((key, val) {
              if (key != 'id' && key != 'region') {
                el.rawAttributes.putIfAbsent(key, () => val);
              }
            });
            for (final dp in desc.descriptorParams) {
              final paramName = dp.name;
              final paramVal = dp.value;
              if (paramName != null && paramVal != null) {
                el.rawAttributes['descriptorParam.$paramName'] = paramVal;
                if (!el.children
                    .whereType<Property>()
                    .any((p) => p.name == paramName)) {
                  el.setPropertyValue(paramName, paramVal);
                }
              }
            }
            attachTransitionAttributes(el, desc.transIn, 'transIn');
            attachTransitionAttributes(el, desc.transOut, 'transOut');
          }
          final regionId = desc?.rawAttributes['region'];
          if (regionId != null) {
            final reg = findRegion(regionId);
            if (reg != null) {
              final rect = resolveBindingRegionRect(reg);
              el.rawAttributes['resolvedLeft'] =
                  '${(rect.$1 * 100).toStringAsFixed(2)}%';
              el.rawAttributes['resolvedTop'] =
                  '${(rect.$2 * 100).toStringAsFixed(2)}%';
              el.rawAttributes['resolvedWidth'] =
                  '${(rect.$3 * 100).toStringAsFixed(2)}%';
              el.rawAttributes['resolvedHeight'] =
                  '${(rect.$4 * 100).toStringAsFixed(2)}%';

              final zindex = resolveBindingRegionZIndex(reg);
              el.rawAttributes['resolvedZIndex'] = zindex.toString();

              el.rawAttributes['regionId'] = regionId;
              if (reg.rawAttributes['title'] != null) {
                el.rawAttributes['regionTitle'] = reg.rawAttributes['title']!;
              }
              if (reg.rawAttributes['left'] != null) {
                el.rawAttributes['regionLeft'] = reg.rawAttributes['left']!;
              }
              if (reg.rawAttributes['right'] != null) {
                el.rawAttributes['regionRight'] = reg.rawAttributes['right']!;
              }
              if (reg.rawAttributes['top'] != null) {
                el.rawAttributes['regionTop'] = reg.rawAttributes['top']!;
              }
              if (reg.rawAttributes['bottom'] != null) {
                el.rawAttributes['regionBottom'] = reg.rawAttributes['bottom']!;
              }
              if (reg.rawAttributes['width'] != null) {
                el.rawAttributes['regionWidth'] = reg.rawAttributes['width']!;
              }
              if (reg.rawAttributes['height'] != null) {
                el.rawAttributes['regionHeight'] = reg.rawAttributes['height']!;
              }
              if (reg.rawAttributes['zIndex'] != null) {
                el.rawAttributes['regionZIndex'] = reg.rawAttributes['zIndex']!;
              }
              if (reg.rawAttributes['rows'] != null) {
                el.rawAttributes['regionRows'] = reg.rawAttributes['rows']!;
              }
              if (reg.rawAttributes['columns'] != null) {
                el.rawAttributes['regionColumns'] =
                    reg.rawAttributes['columns']!;
              }
              if (reg.rawAttributes['scroll'] != null) {
                el.rawAttributes['regionScroll'] = reg.rawAttributes['scroll']!;
              }
              if (reg.rawAttributes['wrap'] != null) {
                el.rawAttributes['regionWrap'] = reg.rawAttributes['wrap']!;
              }
              if (reg.rawAttributes['bufferSlots'] != null) {
                el.rawAttributes['regionBufferSlots'] =
                    reg.rawAttributes['bufferSlots']!;
              }
              if (reg.parent is Region) {
                final parentReg = reg.parent as Region;
                if (parentReg.id != null) {
                  el.rawAttributes['parentRegionId'] = parentReg.id!;
                }
                if (parentReg.rawAttributes['rows'] != null) {
                  el.rawAttributes['parentRegionRows'] =
                      parentReg.rawAttributes['rows']!;
                }
                if (parentReg.rawAttributes['columns'] != null) {
                  el.rawAttributes['parentRegionColumns'] =
                      parentReg.rawAttributes['columns']!;
                }
                if (parentReg.rawAttributes['scroll'] != null) {
                  el.rawAttributes['parentRegionScroll'] =
                      parentReg.rawAttributes['scroll']!;
                }
                if (parentReg.rawAttributes['wrap'] != null) {
                  el.rawAttributes['parentRegionWrap'] =
                      parentReg.rawAttributes['wrap']!;
                }
                if (parentReg.rawAttributes['bufferSlots'] != null) {
                  el.rawAttributes['parentRegionBufferSlots'] =
                      parentReg.rawAttributes['bufferSlots']!;
                }
              }
            }
          }
        }
      }
      for (final child in el.children) {
        resolveDataBindingAttributes(child);
      }
    }

    bool stackedAny = false;

    void synthesizeBindingPorts(Context comp) {
      final existingPortComponents =
          comp.getPorts().map((p) => p.component).whereType<String>().toSet();
      final linkStartedIds = <String>{};
      for (final link in comp.getLinks()) {
        for (final bind in link.children.whereType<Bind>()) {
          final role = bind.rawAttributes['role'] ?? '';
          final compId = bind.rawAttributes['component'];
          if (role == 'start' && compId != null) {
            linkStartedIds.add(compId);
          }
        }
      }

      if (comp.rawAttributes.containsKey('data-binding')) {
        for (final media in comp.getMedias()) {
          final mediaId = media.id;
          if (mediaId == null ||
              existingPortComponents.contains(mediaId) ||
              linkStartedIds.contains(mediaId)) {
            continue;
          }
          final src = media.src ?? '';
          if (existingPortComponents.isEmpty || src.contains('{')) {
            final syntheticPort = Port(
              rawAttributes: {
                'id': '__db_port_$mediaId',
                'component': mediaId,
              },
            )..parent = comp;
            comp.children.add(syntheticPort);
            existingPortComponents.add(mediaId);
            if (comp.getMainState() == NclStateType.occurring &&
                media.getMainState() == NclStateType.sleeping) {
              document.scheduler.stackNclAction(
                media.getMainNclEvent(),
                NclActionType.start,
              );
              stackedAny = true;
            }
          }
        }
      }

      for (final childCtx in comp.getContexts()) {
        final ctxId = childCtx.id;
        if (ctxId != null &&
            !existingPortComponents.contains(ctxId) &&
            !linkStartedIds.contains(ctxId) &&
            childCtx.rawAttributes.containsKey('data-binding')) {
          final syntheticPort = Port(
            rawAttributes: {
              'id': '__db_port_$ctxId',
              'component': ctxId,
            },
          )..parent = comp;
          comp.children.add(syntheticPort);
          existingPortComponents.add(ctxId);
          if (comp.getMainState() == NclStateType.occurring &&
              childCtx.getMainState() == NclStateType.sleeping) {
            document.scheduler.stackNclAction(
              childCtx.getMainNclEvent(),
              NclActionType.start,
            );
            stackedAny = true;
          }
        }
        synthesizeBindingPorts(childCtx);
      }

      if (comp == body && existingPortComponents.isEmpty) {
        for (final media in comp.getMedias()) {
          if (media is Settings || media is UserSettings) continue;
          final mediaId = media.id;
          if (mediaId == null || existingPortComponents.contains(mediaId)) {
            continue;
          }
          final src = media.src ?? '';
          if (src.startsWith('sbtvd://') || src.contains('{')) {
            final syntheticPort = Port(
              rawAttributes: {
                'id': '__db_port_$mediaId',
                'component': mediaId,
              },
            )..parent = comp;
            comp.children.add(syntheticPort);
            existingPortComponents.add(mediaId);
            if (comp.getMainState() == NclStateType.occurring &&
                media.getMainState() == NclStateType.sleeping) {
              document.scheduler.stackNclAction(
                media.getMainNclEvent(),
                NclActionType.start,
              );
              stackedAny = true;
            }
          }
        }
      }
    }

    resolveDataBindingAttributes(body);
    synthesizeBindingPorts(body);
    if (stackedAny) {
      document.scheduler.tick(0);
    }
  }

  static Map<String, DataBindingController> controllersForDocument(
    NclDocument document,
  ) {
    ensureDocumentPrepared(document);
    var map = _docControllers[document];
    if (map == null) {
      map = <String, DataBindingController>{};
      _docControllers[document] = map;
    }
    return map;
  }

  static DataBindingController obtainController({
    required NclDocument document,
    Media? media,
    String? explicitContextId,
    Map<String, dynamic>? initialData,
  }) {
    ensureDocumentPrepared(document);
    final map = controllersForDocument(document);
    final parentCtx =
        (media?.parent is Context ? media!.parent as Context : null) ??
            (explicitContextId != null
                ? document.getContextById(explicitContextId)
                : null);
    final ctxId = explicitContextId ??
        parentCtx?.id ??
        document.currentKeyMaster ??
        media?.id ??
        'default_binding_ctx';

    final candidateMedias = <Media>[
      if (media != null) media,
      if (parentCtx != null)
        ...parentCtx.getMedias().where((m) => !identical(m, media)),
    ];

    final existing = map[ctxId];
    if (existing != null) {
      for (final m in candidateMedias) {
        existing.registerMedia(m);
      }
      if (initialData != null && initialData.isNotEmpty) {
        existing.updateData(initialData);
      }
      return existing;
    }

    final rawPolicy = parentCtx?.rawAttributes['updatePolicy'];
    final updateIntervalMs =
        NclParser.parseDurStr(rawPolicy?.trim().toLowerCase());

    final controller = DataBindingController(
      contextId: ctxId,
      updateIntervalMs: updateIntervalMs,
      initialData: initialData,
      medias: candidateMedias,
      document: document,
    );

    map[ctxId] = controller;
    return controller;
  }

  @override
  bool canHandle(String src, String? mimeType) {
    final trimmed = src.trim();
    if (trimmed.contains('{') && trimmed.contains('}')) {
      return true;
    }
    final lower = trimmed.toLowerCase();
    if (lower.endsWith('.tvbind') || lower.endsWith('.nclbind')) {
      return true;
    }
    if (mimeType == 'application/x-ginga-binding' ||
        mimeType == 'application/x-ncl-binding') {
      return true;
    }
    return false;
  }

  @override
  void onTick(Duration elapsed, NclDocument document) {
    ensureDocumentPrepared(document);
    final map = _docControllers[document];
    if (map == null || map.isEmpty) return;
    for (final ctrl in map.values) {
      if (ctrl.updateIntervalMs != null && elapsed.inMilliseconds > 0) {
        ctrl.tickStream(document.virtualClock);
      }
    }
  }

  @override
  bool onKey(String keyCode, String keyType, NclDocument document) {
    if (keyType != 'press') return false;
    ensureDocumentPrepared(document);

    final keyMaster = document.currentKeyMaster;
    final map = controllersForDocument(document);

    DataBindingController? targetController;
    Context? targetContext;

    if (keyMaster != null && keyMaster.isNotEmpty) {
      final node = document.getNodeById(keyMaster);
      if (node is Context &&
          (node.rawAttributes.containsKey('data-binding') ||
              node.getMedias().any((m) => (m.src ?? '').contains('{')))) {
        targetContext = node;
        final firstMedia = node.getMedias().firstOrNull;
        targetController = obtainController(
          document: document,
          media: firstMedia,
          explicitContextId: node.id,
        );
      } else if (node is Media && node.parent is Context) {
        final parentCtx = node.parent as Context;
        if (parentCtx.rawAttributes.containsKey('data-binding') ||
            parentCtx.getMedias().any((m) => (m.src ?? '').contains('{'))) {
          targetContext = parentCtx;
          targetController = obtainController(
            document: document,
            media: node,
            explicitContextId: parentCtx.id,
          );
        }
      } else if (map.containsKey(keyMaster)) {
        targetController = map[keyMaster];
        final ctxNode = document.getContextById(keyMaster);
        if (ctxNode != null) targetContext = ctxNode;
      }
      if (targetController == null) {
        return false;
      }
    }

    if (targetController == null && map.isNotEmpty) {
      targetController = map.values.first;
      targetContext = document.getContextById(targetController.contextId);
    }

    if (targetController == null) {
      for (final ctx in document.body.getContexts()) {
        if (ctx.rawAttributes.containsKey('data-binding') ||
            ctx.getMedias().any((m) => (m.src ?? '').contains('{'))) {
          targetContext = ctx;
          targetController = obtainController(
            document: document,
            media: ctx.getMedias().firstOrNull,
            explicitContextId: ctx.id,
          );
          break;
        }
      }
    }

    if (targetController == null) return false;

    final isSelectionKey =
        keyCode == 'ENTER' || keyCode == 'OK' || keyCode == 'SELECT';

    void syncContextDynamicMedia({required bool includeAvMedia}) {
      if (targetContext == null || targetController == null) return;
      for (final media in targetContext.getMedias()) {
        final isAv = media.mimeType.startsWith('video/') ||
            media.mimeType.startsWith('audio/');
        if (isAv && !includeAvMedia) continue;
        final rawSrc = media.rawAttributes['src'] ?? '';
        if (BindingExpression.isDynamicExpression(rawSrc)) {
          try {
            final expr = BindingExpression.parse(rawSrc);
            final resolved = expr.evaluateAsString(
              targetController.data,
              row: targetController.focusedRow,
              column: targetController.focusedCol,
              focusRow: targetController.focusedRow,
              focusColumn: targetController.focusedCol,
            );
            if (resolved.isNotEmpty) {
              media.rawAttributes['resolvedSrc'] = resolved;
              media.setPropertyValue('resolvedSrc', resolved);
            }
          } catch (_) {}
        }
      }
    }

    if (isSelectionKey) {
      syncContextDynamicMedia(includeAvMedia: true);
    }

    final handled = targetController.handleKey(keyCode);
    if (!handled) return false;

    syncContextDynamicMedia(includeAvMedia: isSelectionKey);

    if (targetContext != null && isSelectionKey) {
      for (final media in targetContext.getMedias()) {
        if (media.id != null &&
            media.getMainState() == NclStateType.occurring) {
          document.triggerSelection(media.id!, 'ENTER');
        }
      }
    }

    return true;
  }

  @override
  Widget buildWidget({
    Key? key,
    required String src,
    String? mimeType,
    Media? media,
    NclDocument? document,
    FocusNode? focusNode,
  }) {
    return DataBindingWidget(
      key: key,
      src: src,
      mimeType: mimeType,
      media: media,
      document: document,
      focusNode: focusNode,
    );
  }
}

class DataBindingWidget extends BaseWidget {
  final String? mimeType;
  final FocusNode? focusNode;

  const DataBindingWidget({
    super.key,
    required super.src,
    this.mimeType,
    super.media,
    super.document,
    this.focusNode,
  });

  @override
  State<DataBindingWidget> createState() => _DataBindingWidgetState();
}

class _DataBindingWidgetState extends MediaState<DataBindingWidget> {
  DataBindingController? _controller;
  BindingExpression? _expression;
  late final FocusNode _internalFocusNode;

  FocusNode get _effectiveFocusNode => widget.focusNode ?? _internalFocusNode;

  @override
  void initState() {
    super.initState();
    _internalFocusNode = FocusNode();
    _initControllerAndData();
    parseProperties(widget.media);
  }

  void _initControllerAndData() {
    final rawSrc = widget.media?.rawAttributes['src'] ?? widget.src;
    if (BindingExpression.isDynamicExpression(rawSrc)) {
      try {
        _expression = BindingExpression.parse(rawSrc);
      } catch (_) {}
    }

    if (widget.document != null) {
      _controller = DataBindingMediaPlugin.obtainController(
        document: widget.document!,
        media: widget.media,
      );
    } else {
      final rows = int.tryParse(
            widget.media?.rawAttributes['regionRows'] ??
                widget.media?.rawAttributes['rows'] ??
                '',
          ) ??
          3;
      final cols = int.tryParse(
            widget.media?.rawAttributes['regionColumns'] ??
                widget.media?.rawAttributes['columns'] ??
                '',
          ) ??
          4;
      final scroll = ScrollDirectionMode.fromString(
        widget.media?.rawAttributes['regionScroll'] ??
            widget.media?.rawAttributes['scroll'] ??
            'both',
      );
      _controller = DataBindingController(
        contextId: widget.media?.id ?? 'standalone_ctx',
        visibleRows: rows,
        visibleColumns: cols,
        scrollMode: scroll,
        medias: widget.media != null ? [widget.media!] : null,
      );
    }

    _controller?.addListener(_onControllerUpdated);
    _loadExternalDataIfNeeded();
  }

  Future<void> _loadExternalDataIfNeeded() async {
    final ctrl = _controller;
    if (ctrl == null ||
        ctrl.hasLoadedExternalData ||
        ctrl.isLoadingExternalData) {
      return;
    }
    final parentCtx = widget.media?.parent is Context
        ? widget.media!.parent as Context
        : null;
    final dataBindingPath = parentCtx?.rawAttributes['data-binding'] ??
        widget.media?.rawAttributes['data-binding'];
    if (dataBindingPath == null || dataBindingPath.isEmpty) return;

    ctrl.markExternalDataLoading(true);
    try {
      final content = await widget.appContext.loadContent(dataBindingPath);
      if (content != null && content.trim().isNotEmpty) {
        ctrl.executeLua(content);
        ctrl.markExternalDataLoaded();
      } else {
        ctrl.markExternalDataLoading(false);
      }
    } catch (_) {
      ctrl.markExternalDataLoading(false);
    }
  }

  void _onControllerUpdated() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant DataBindingWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.src != widget.src || oldWidget.media != widget.media) {
      _controller?.removeListener(_onControllerUpdated);
      _initControllerAndData();
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onControllerUpdated);
    _internalFocusNode.dispose();
    super.dispose();
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (widget.document != null) {
      return KeyEventResult.ignored;
    }
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    String? mapped;
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      mapped = 'CURSOR_RIGHT';
    } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      mapped = 'CURSOR_LEFT';
    } else if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      mapped = 'CURSOR_DOWN';
    } else if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      mapped = 'CURSOR_UP';
    } else if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.select) {
      mapped = 'ENTER';
    }
    if (mapped != null) {
      _controller?.handleKey(mapped);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  String _resolveBoundVideoSrc(DataBindingController ctrl) {
    final propResolved = widget.media
        ?.getProperties()
        .where((p) => p.name == 'resolvedSrc')
        .map((p) => p.value)
        .whereType<String>()
        .firstOrNull;
    final attrResolved = widget.media?.rawAttributes['resolvedSrc'];
    if (propResolved != null && propResolved.isNotEmpty) {
      return propResolved;
    }
    if (attrResolved != null && attrResolved.isNotEmpty) {
      return attrResolved;
    }
    if (ctrl.data.isNotEmpty && _expression != null) {
      final evaluated = _expression!.evaluateAsString(
        ctrl.data,
        row: ctrl.focusedRow,
        column: ctrl.focusedCol,
        focusRow: ctrl.focusedRow,
        focusColumn: ctrl.focusedCol,
        fallback: '',
      );
      if (evaluated.isNotEmpty) {
        widget.media?.rawAttributes['resolvedSrc'] = evaluated;
        widget.media?.setPropertyValue('resolvedSrc', evaluated);
        return evaluated;
      }
    }
    return '';
  }

  List<NclTransitionSpec> _transInSpecs() => NclTransitionSpec.resolveList(
        widget.document,
        widget.media,
        isOut: false,
      );

  List<NclTransitionSpec> _transOutSpecs() => NclTransitionSpec.resolveList(
        widget.document,
        widget.media,
        isOut: true,
      );

  @override
  Widget buildWidgetContent(BuildContext context) {
    final ctrl = _controller;
    if (ctrl == null) {
      return const SizedBox.shrink();
    }

    final transInList = _transInSpecs();
    final transOutList = _transOutSpecs();

    final mime = widget.media?.mimeType ?? widget.mimeType ?? '';
    if (mime.startsWith('video/')) {
      final resolvedSrc = _resolveBoundVideoSrc(ctrl);
      if (resolvedSrc.isEmpty) {
        return const ColoredBox(color: Colors.black);
      }
      final transIn = transInList.firstOrNull;
      final transOut = transOutList.firstOrNull;
      final delta = ctrl.lastFocusColDelta != 0
          ? ctrl.lastFocusColDelta
          : ctrl.lastFocusRowDelta;
      final player = ColoredBox(
        key: ValueKey<String>('bound_av_slot_$resolvedSrc'),
        color: Colors.black,
        child: AVWidget(
          key: ValueKey<String>('bound_av_widget_$resolvedSrc'),
          src: resolvedSrc,
          document: widget.document,
        ),
      );
      return _InPlaceTransitionSlot(
        transIn: transIn,
        transOut: transOut,
        directionDelta: delta,
        child: player,
      );
    }

    final effectiveExpr =
        _expression ?? BindingExpression.parse('{items[row][column]}');
    final content = _buildExpressionRegionView(
      ctrl,
      effectiveExpr,
      transInList: transInList,
      transOutList: transOutList,
    );

    if (widget.document != null && widget.focusNode == null) {
      return content;
    }

    return Focus(
      focusNode: _effectiveFocusNode,
      onKeyEvent: _handleKeyEvent,
      child: content,
    );
  }

  Widget _buildExpressionRegionView(
    DataBindingController ctrl,
    BindingExpression expr, {
    required List<NclTransitionSpec> transInList,
    required List<NclTransitionSpec> transOutList,
  }) {
    if (expr.usesFocusOnly) {
      return _buildInPlaceFocusSlot(
        ctrl,
        expr,
        transIn: transInList.firstOrNull,
        transOut: transOutList.firstOrNull,
      );
    }

    final explicitRegRows =
        int.tryParse(widget.media?.rawAttributes['regionRows'] ?? '');
    final parentRegRows =
        int.tryParse(widget.media?.rawAttributes['parentRegionRows'] ?? '');

    if (expr.usesRow && !expr.usesColumn) {
      if (explicitRegRows == null && parentRegRows != null) {
        return _buildSingleRowHeader(
          ctrl,
          expr,
          transIn: NclTransitionSpec.pickForAxis(transInList, Axis.vertical),
          transOut: NclTransitionSpec.pickForAxis(transOutList, Axis.vertical),
        );
      }
      final regRows = explicitRegRows ?? ctrl.visibleRows;
      return _buildVerticalRail(
        ctrl,
        expr,
        regRows,
        transIn: NclTransitionSpec.pickForAxis(transInList, Axis.vertical),
        transOut: NclTransitionSpec.pickForAxis(transOutList, Axis.vertical),
      );
    }

    if (!expr.usesRow && expr.usesColumn) {
      final regCols = int.tryParse(
            widget.media?.rawAttributes['regionColumns'] ?? '',
          ) ??
          ctrl.visibleColumns;
      return _buildHorizontalRail(
        ctrl,
        expr,
        regCols,
        railRowIndex: ctrl.railRowIndexForMedia(widget.media, expr),
        transIn: NclTransitionSpec.pickForAxis(transInList, Axis.horizontal),
        transOut: NclTransitionSpec.pickForAxis(transOutList, Axis.horizontal),
      );
    }

    final regRows = explicitRegRows ?? parentRegRows ?? ctrl.visibleRows;
    final regCols = int.tryParse(
          widget.media?.rawAttributes['regionColumns'] ??
              widget.media?.rawAttributes['parentRegionColumns'] ??
              '',
        ) ??
        ctrl.visibleColumns;
    return _build2DMatrixSlotView(
      ctrl,
      expr,
      regRows,
      regCols,
      transInList: transInList,
      transOutList: transOutList,
    );
  }

  BoxDecoration? _buildCellDecoration({required bool isFocused}) {
    final cellBg = background != Colors.transparent ? background : null;
    final hasFocusBorder = isFocused &&
        focusBorderColor != Colors.transparent &&
        focusBorderWidth > 0;
    final cellBorder = hasFocusBorder
        ? Border.all(
            color: focusBorderColor,
            width: focusBorderWidth.toDouble(),
          )
        : null;
    if (cellBg == null && cellBorder == null) {
      return null;
    }
    return BoxDecoration(
      color: cellBg,
      border: cellBorder,
    );
  }

  Widget _buildInPlaceFocusSlot(
    DataBindingController ctrl,
    BindingExpression expr, {
    NclTransitionSpec? transIn,
    NclTransitionSpec? transOut,
  }) {
    final label = expr.evaluateAsString(
      ctrl.data,
      row: ctrl.focusedRow,
      column: ctrl.focusedCol,
      focusRow: ctrl.focusedRow,
      focusColumn: ctrl.focusedCol,
    );
    final delta = ctrl.lastFocusColDelta != 0
        ? ctrl.lastFocusColDelta
        : ctrl.lastFocusRowDelta;

    return _InPlaceTransitionSlot(
      transIn: transIn,
      transOut: transOut,
      directionDelta: delta,
      child: Container(
        key: ValueKey<String>(
          'focus_slot_${ctrl.focusedRow}_${ctrl.focusedCol}_$label',
        ),
        alignment: Alignment.centerLeft,
        decoration: _buildCellDecoration(isFocused: false),
        child: TextWidget(
          src: label,
          media: widget.media,
          document: widget.document,
          embedded: true,
          maxLines: 2,
        ),
      ),
    );
  }

  Widget _buildSingleRowHeader(
    DataBindingController ctrl,
    BindingExpression expr, {
    NclTransitionSpec? transIn,
    NclTransitionSpec? transOut,
  }) {
    final label = expr.evaluateAsString(
      ctrl.data,
      row: ctrl.focusedRow,
      column: ctrl.focusedCol,
      focusRow: ctrl.focusedRow,
      focusColumn: ctrl.focusedCol,
    );

    return _InPlaceTransitionSlot(
      transIn: transIn,
      transOut: transOut,
      directionDelta: ctrl.lastFocusRowDelta,
      defaultAxis: Axis.vertical,
      child: Container(
        key: ValueKey<String>('row_header_${ctrl.focusedRow}_$label'),
        alignment: Alignment.centerLeft,
        decoration: _buildCellDecoration(isFocused: false),
        child: TextWidget(
          src: label,
          media: widget.media,
          document: widget.document,
          embedded: true,
          maxLines: 1,
        ),
      ),
    );
  }

  Widget _buildVerticalRail(
    DataBindingController ctrl,
    BindingExpression expr,
    int visibleCount, {
    NclTransitionSpec? transIn,
    NclTransitionSpec? transOut,
  }) {
    final hasTransitions = transIn != null || transOut != null;
    return _SlidingAxisViewport(
      axis: Axis.vertical,
      viewportStart: ctrl.viewportRowStart,
      visibleCount: visibleCount,
      totalCount: ctrl.totalRows,
      bufferSlots: hasTransitions ? ctrl.bufferSlots : 0,
      focusedIndex: ctrl.focusedRow,
      stepDelta: ctrl.lastViewportRowDelta,
      transIn: transIn,
      transOut: transOut,
      itemBuilder: (context, r, isFocused) {
        final label = expr.evaluateAsString(
          ctrl.data,
          row: r,
          column: ctrl.focusedCol,
          focusRow: ctrl.focusedRow,
          focusColumn: ctrl.focusedCol,
        );
        return GestureDetector(
          onTap: () {
            while (ctrl.focusedRow < r) {
              ctrl.handleKey('CURSOR_DOWN');
            }
            while (ctrl.focusedRow > r) {
              ctrl.handleKey('CURSOR_UP');
            }
          },
          child: Container(
            alignment: Alignment.centerLeft,
            decoration: _buildCellDecoration(isFocused: isFocused),
            child: TextWidget(
              src: label,
              media: widget.media,
              document: widget.document,
              embedded: true,
              maxLines: 1,
            ),
          ),
        );
      },
    );
  }

  Widget _buildHorizontalRail(
    DataBindingController ctrl,
    BindingExpression expr,
    int visibleCount, {
    int? railRowIndex,
    NclTransitionSpec? transIn,
    NclTransitionSpec? transOut,
  }) {
    final effectiveRow = railRowIndex ?? ctrl.focusedRow;
    final startCol = railRowIndex != null
        ? ctrl.rowColOffsetForRow(railRowIndex)
        : ctrl.viewportColStart;
    final maxCols = ctrl.totalColumnsForRow(effectiveRow);
    final isActiveRow =
        railRowIndex == null || (ctrl.focusedRow == railRowIndex);
    final hasTransitions = transIn != null || transOut != null;

    return _SlidingAxisViewport(
      axis: Axis.horizontal,
      viewportStart: startCol,
      visibleCount: visibleCount,
      totalCount: maxCols,
      bufferSlots: hasTransitions ? ctrl.bufferSlots : 0,
      focusedIndex: isActiveRow ? ctrl.focusedCol : null,
      stepDelta: railRowIndex != null
          ? ctrl.lastColDeltaForRow(railRowIndex)
          : ctrl.lastViewportColDelta,
      transIn: transIn,
      transOut: transOut,
      enableFocusScale: hasTransitions,
      itemBuilder: (context, c, isFocused) {
        final label = expr.evaluateAsString(
          ctrl.data,
          row: effectiveRow,
          column: c,
          focusRow: ctrl.focusedRow,
          focusColumn: ctrl.focusedCol,
        );
        return Container(
          alignment: Alignment.center,
          decoration: _buildCellDecoration(isFocused: isFocused),
          child: TextWidget(
            src: label,
            media: widget.media,
            document: widget.document,
            embedded: true,
            textAlign: TextAlign.center,
            maxLines: 2,
          ),
        );
      },
    );
  }

  Widget _build2DMatrixSlotView(
    DataBindingController ctrl,
    BindingExpression expr,
    int visibleRows,
    int visibleCols, {
    required List<NclTransitionSpec> transInList,
    required List<NclTransitionSpec> transOutList,
  }) {
    final transInV = NclTransitionSpec.pickForAxis(transInList, Axis.vertical);
    final transOutV =
        NclTransitionSpec.pickForAxis(transOutList, Axis.vertical);
    final transInH =
        NclTransitionSpec.pickForAxis(transInList, Axis.horizontal);
    final transOutH =
        NclTransitionSpec.pickForAxis(transOutList, Axis.horizontal);
    final hasVTrans = transInV != null || transOutV != null;
    final hasHTrans = transInH != null || transOutH != null;

    return _SlidingAxisViewport(
      axis: Axis.vertical,
      viewportStart: ctrl.viewportRowStart,
      visibleCount: visibleRows,
      totalCount: ctrl.totalRows,
      bufferSlots: hasVTrans ? ctrl.bufferSlots : 0,
      focusedIndex: ctrl.focusedRow,
      stepDelta: ctrl.lastViewportRowDelta,
      transIn: transInV,
      transOut: transOutV,
      itemBuilder: (context, r, isRowFocused) {
        final startCol = ctrl.hasIndependentRowHorizontalScroll
            ? ctrl.rowColOffsetForRow(r)
            : ctrl.viewportColStart;
        final maxCols = ctrl.totalColumnsForRow(r);

        return _SlidingAxisViewport(
          key: ValueKey<String>('matrix_row_$r'),
          axis: Axis.horizontal,
          viewportStart: startCol,
          visibleCount: visibleCols,
          totalCount: maxCols,
          bufferSlots: hasHTrans ? ctrl.bufferSlots : 0,
          focusedIndex: isRowFocused ? ctrl.focusedCol : null,
          stepDelta: ctrl.hasIndependentRowHorizontalScroll
              ? ctrl.lastColDeltaForRow(r)
              : ctrl.lastViewportColDelta,
          transIn: transInH,
          transOut: transOutH,
          enableFocusScale:
              hasHTrans && ctrl.hasIndependentRowHorizontalScroll,
          itemBuilder: (context, c, isFocused) {
            final slot = ctrl.slotPool.acquireSlot(r, c);
            final label = expr.evaluateAsString(
              ctrl.data,
              row: r,
              column: c,
              focusRow: ctrl.focusedRow,
              focusColumn: ctrl.focusedCol,
            );
            slot.bind(
              logicalRow: r,
              logicalCol: c,
            );

            return GestureDetector(
              key: ValueKey<String>('slot_pool_${slot.poolSlotId}'),
              onTap: () {
                while (ctrl.focusedRow < r) {
                  ctrl.handleKey('CURSOR_DOWN');
                }
                while (ctrl.focusedRow > r) {
                  ctrl.handleKey('CURSOR_UP');
                }
                while (ctrl.focusedCol < c) {
                  ctrl.handleKey('CURSOR_RIGHT');
                }
                while (ctrl.focusedCol > c) {
                  ctrl.handleKey('CURSOR_LEFT');
                }
                if (widget.document != null) {
                  widget.document!.handleKey('ENTER');
                } else {
                  ctrl.handleKey('ENTER');
                }
              },
              child: Container(
                alignment: Alignment.center,
                decoration: _buildCellDecoration(isFocused: isFocused),
                child: TextWidget(
                  src: label,
                  media: widget.media,
                  document: widget.document,
                  embedded: true,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _InPlaceTransitionSlot extends StatelessWidget {
  final NclTransitionSpec? transIn;
  final NclTransitionSpec? transOut;
  final int directionDelta;
  final Axis defaultAxis;
  final Widget child;

  const _InPlaceTransitionSlot({
    required this.transIn,
    required this.transOut,
    required this.directionDelta,
    this.defaultAxis = Axis.horizontal,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final activeIn = transIn ?? transOut;
    if (activeIn == null) return child;
    final activeOut = transOut ?? activeIn;
    final inDur = activeIn.duration;
    final outDur = activeOut.duration;
    if (inDur == Duration.zero && outDur == Duration.zero) {
      return child;
    }

    return ClipRect(
      child: AnimatedSwitcher(
        duration: inDur,
        reverseDuration: outDur,
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (currentChild, previousChildren) {
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              ...previousChildren,
              if (currentChild != null) currentChild,
            ],
          );
        },
        transitionBuilder: (slotChild, animation) {
          if (activeIn.isWipe) {
            final isVertical = activeIn.isVertical ||
                (!activeIn.isHorizontal && defaultAxis == Axis.vertical);
            final rawSign = directionDelta < 0 ? -1.0 : 1.0;
            final sign = activeIn.isReversed ? -rawSign : rawSign;
            final isEntering = slotChild.key == child.key;
            final beginOffset = isVertical
                ? Offset(0.0, isEntering ? sign : -sign)
                : Offset(isEntering ? sign : -sign, 0.0);
            final slideAnim = Tween<Offset>(
              begin: beginOffset,
              end: Offset.zero,
            ).animate(animation);
            return SlideTransition(
              position: slideAnim,
              child: FadeTransition(
                opacity: animation,
                child: slotChild,
              ),
            );
          }
          return FadeTransition(
            opacity: animation,
            child: slotChild,
          );
        },
        child: child,
      ),
    );
  }
}

class _SlidingAxisViewport extends StatefulWidget {
  final Axis axis;
  final int viewportStart;
  final int visibleCount;
  final int totalCount;
  final int bufferSlots;
  final int? focusedIndex;
  final int stepDelta;
  final NclTransitionSpec? transIn;
  final NclTransitionSpec? transOut;
  final bool enableFocusScale;
  final Widget Function(BuildContext context, int index, bool isFocused)
      itemBuilder;

  const _SlidingAxisViewport({
    super.key,
    required this.axis,
    required this.viewportStart,
    required this.visibleCount,
    required this.totalCount,
    required this.bufferSlots,
    required this.focusedIndex,
    required this.stepDelta,
    required this.transIn,
    required this.transOut,
    this.enableFocusScale = false,
    required this.itemBuilder,
  });

  @override
  State<_SlidingAxisViewport> createState() => _SlidingAxisViewportState();
}

class _SlidingAxisViewportState extends State<_SlidingAxisViewport>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  late double _visualOffset;
  double _animBegin = 0.0;
  double _animEnd = 0.0;

  @override
  void initState() {
    super.initState();
    _visualOffset = widget.viewportStart.toDouble();
    _animBegin = _visualOffset;
    _animEnd = _visualOffset;
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    )..addListener(_onTick);
  }

  void _onTick() {
    final t = Curves.easeOutCubic.transform(_animController.value);
    setState(() {
      _visualOffset = _animBegin + (_animEnd - _animBegin) * t;
    });
  }

  NclTransitionSpec? _activeTransitionForMove(double targetOffset) {
    final isBackward = targetOffset < _visualOffset || widget.stepDelta < 0;
    if (isBackward) {
      return widget.transOut ?? widget.transIn;
    }
    return widget.transIn ?? widget.transOut;
  }

  @override
  void didUpdateWidget(covariant _SlidingAxisViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    final targetOffset = widget.viewportStart.toDouble();
    if (widget.viewportStart != oldWidget.viewportStart) {
      final activeTrans = _activeTransitionForMove(targetOffset);
      if (activeTrans == null || activeTrans.duration == Duration.zero) {
        _animController.stop();
        _animBegin = targetOffset;
        _animEnd = targetOffset;
        _visualOffset = targetOffset;
      } else {
        _animBegin = _visualOffset;
        _animEnd = targetOffset;
        _animController.duration = activeTrans.duration;
        _animController.forward(from: 0.0);
      }
    } else if (!_animController.isAnimating && _visualOffset != targetOffset) {
      _visualOffset = targetOffset;
    }
  }

  @override
  void dispose() {
    _animController.removeListener(_onTick);
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visCount = math.max(1, widget.visibleCount);
    final total = widget.totalCount;
    if (total <= 0) return const SizedBox.shrink();

    final buf = math.max(0, widget.bufferSlots);
    final minIdx = math.max(0, _visualOffset.floor() - buf);
    final maxIdx = math.min(total - 1, _visualOffset.ceil() + visCount + buf - 1);
    final useEdgeFade = (widget.transIn?.isFade ?? false) ||
        (widget.transOut?.isFade ?? false);

    return ClipRect(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isHorizontal = widget.axis == Axis.horizontal;
          final extent =
              isHorizontal ? constraints.maxWidth : constraints.maxHeight;
          final crossExtent =
              isHorizontal ? constraints.maxHeight : constraints.maxWidth;
          if (!extent.isFinite || extent <= 0) {
            return const SizedBox.shrink();
          }

          final effectiveDivisor = math.min(visCount, math.max(1, total));
          final slotExtent = extent /
              (total < visCount && !_animController.isAnimating
                  ? effectiveDivisor
                  : visCount);

          final regularChildren = <Widget>[];
          Widget? focusedChild;

          for (int i = minIdx; i <= maxIdx; i++) {
            final isFocused = widget.focusedIndex == i;
            final relPos = i - _visualOffset;
            final isOffscreen = relPos <= -0.99 || relPos >= visCount - 0.01;
            Widget itemWidget = widget.itemBuilder(context, i, isFocused);

            if (widget.enableFocusScale) {
              itemWidget = AnimatedScale(
                scale: isFocused ? 1.04 : 0.96,
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: isFocused ? 1.0 : 0.82,
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutCubic,
                  child: itemWidget,
                ),
              );
            }

            if (useEdgeFade) {
              double edgeAlpha = 1.0;
              if (relPos < 0.0) {
                edgeAlpha = (1.0 + relPos).clamp(0.0, 1.0);
              } else if (relPos > visCount - 1) {
                edgeAlpha = (visCount - relPos).clamp(0.0, 1.0);
              }
              itemWidget = Opacity(
                opacity: edgeAlpha,
                child: itemWidget,
              );
            }

            if (isOffscreen) {
              itemWidget = IgnorePointer(child: itemWidget);
            }

            final positioned = isHorizontal
                ? Positioned(
                    key: ValueKey<String>('axis_h_slot_$i'),
                    left: relPos * slotExtent,
                    top: 0,
                    width: slotExtent,
                    height: crossExtent.isFinite ? crossExtent : null,
                    child: itemWidget,
                  )
                : Positioned(
                    key: ValueKey<String>('axis_v_slot_$i'),
                    left: 0,
                    top: relPos * slotExtent,
                    width: crossExtent.isFinite ? crossExtent : null,
                    height: slotExtent,
                    child: itemWidget,
                  );

            if (isFocused && widget.enableFocusScale) {
              focusedChild = positioned;
            } else {
              regularChildren.add(positioned);
            }
          }

          if (focusedChild != null) {
            regularChildren.add(focusedChild);
          }

          return Stack(
            clipBehavior: Clip.hardEdge,
            children: regularChildren,
          );
        },
      ),
    );
  }
}
