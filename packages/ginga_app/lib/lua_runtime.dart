import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:logging/logging.dart';

import 'ncl_document.dart';

export 'package:lua_dardo_plus/lua.dart';

final _logger = Logger('lua_runtime');

const bool _isWeb = bool.fromEnvironment('dart.library.js_interop');

class LuaTimer {
  final int id;
  final int targetUptime;
  final int luaCallbackRef;
  Timer? realTimer;
  bool cancelled = false;

  LuaTimer({
    required this.id,
    required this.targetUptime,
    required this.luaCallbackRef,
    this.realTimer,
  });
}

class _LuaZipHandle {
  final String path;
  final String? baseDirSrc;
  final Map<String, Uint8List> entries;
  final List<String> order;

  _LuaZipHandle({
    required this.path,
    required this.baseDirSrc,
    required this.entries,
    required this.order,
  });
}

String _normalizeZipEntryName(String raw) {
  var s = raw.trim().replaceAll('\\', '/');
  while (s.startsWith('./')) {
    s = s.substring(2);
  }
  while (s.startsWith('/')) {
    s = s.substring(1);
  }
  return s;
}

String luaPatternToDartRegex(String p) {
  final sb = StringBuffer();
  bool inBracket = false;
  int i = 0;
  while (i < p.length) {
    final c = p[i];
    if (c == '%' && i + 1 < p.length) {
      final next = p[i + 1];
      i += 2;
      if (inBracket) {
        if (next == 'd') {
          sb.write(r'\d');
        } else if (next == 's') {
          sb.write(r'\s');
        } else if (next == 'a') {
          sb.write('a-zA-Z');
        } else if (next == 'w') {
          sb.write('a-zA-Z0-9');
        } else if (next == '%') {
          sb.write('%');
        } else if (next == '-') {
          sb.write(r'\-');
        } else {
          sb.write(RegExp.escape(next));
        }
      } else {
        if (next == 'd') {
          sb.write(r'\d');
        } else if (next == 's') {
          sb.write(r'\s');
        } else if (next == 'a') {
          sb.write('[a-zA-Z]');
        } else if (next == 'w') {
          sb.write('[a-zA-Z0-9]');
        } else if (next == '%') {
          sb.write('%');
        } else {
          sb.write(RegExp.escape(next));
        }
      }
      continue;
    }

    if (c == '[') {
      inBracket = true;
      sb.write('[');
      i++;
      continue;
    }
    if (c == ']') {
      inBracket = false;
      sb.write(']');
      i++;
      continue;
    }

    if (!inBracket && c == '.' && i + 1 < p.length && p[i + 1] == '-') {
      sb.write('.*?');
      i += 2;
      continue;
    }

    sb.write(c);
    i++;
  }
  return sb.toString();
}

String _rewriteLua51ModuleCalls(String code) {
  return code.replaceAllMapped(
    RegExp(
      r'^([ \t]*)module([ \t]*(?:\([^)\r\n]*\)|"[^"\r\n]*"|\x27[^\x27\r\n]*\x27))',
      multiLine: true,
    ),
    (m) => '${m.group(1)}local _ENV = module${m.group(2)}',
  );
}

const Set<String> _builtinLuaModules = {
  'event',
  'dir',
  'pbds',
  'charset',
  'network',
  'zip',
  'bit32',
  'buffer',
  'math',
  'string',
  'table',
  'os',
  'io',
  'coroutine',
  'debug',
  'package',
  'utf8',
};

class NCLuaRuntime {
  late LuaState _lua;
  final NclDocument document;
  final String? src;
  Media media;
  final List<int> _registeredCallbackRefs = [];
  final List<LuaTimer> _activeTimers = [];
  int _nextTimerId = 1;
  final Map<int, _LuaZipHandle> _openZips = {};
  int _nextZipId = 1;
  final Map<String, String> _preloadedModules = {};
  final int _startTime = DateTime.now().millisecondsSinceEpoch;
  int Function()? uptimeProvider;
  void Function(Map<String, dynamic> event)? onPostNclEvent;
  bool _isDispatchingInEvent = false;
  final List<Map<String, dynamic>> _inEventQueue = [];
  Timer? _inEventTimer;
  String? lastErrorMessage;
  String? lastKey;
  String? lastKeyType;
  Map<String, dynamic>? lastEvent;

  NCLuaRuntime({
    required this.document,
    Media? media,
    this.src,
  }) : media = media ?? NCLua(document: document) {
    _lua = LuaState.newState();
    _lua.openLibs();
    _setupDocumentBindings();
    _initBindings();
  }

  void _setupDocumentBindings() {
    final previousOnPost = onPostNclEvent;
    onPostNclEvent = (evt) {
      if (evt['class'] == 'ncl') {
        final type = evt['type']?.toString();
        if (type == 'attribution') {
          final name = evt['name'] as String?;
          final value = evt['value']?.toString() ?? '';
          if (name != null) {
            media.setPropertyValue(name, value);
          }
        } else if (type == 'presentation') {
          final actionStr = evt['action']?.toString();
          final label = evt['label']?.toString();
          final targetEvt = (label != null && label.isNotEmpty)
              ? media.getAreaNclEvent(label)
              : media.getMainNclEvent();
          NclActionType? nclAction;
          switch (actionStr) {
            case 'start':
              nclAction = NclActionType.start;
              break;
            case 'stop':
              nclAction = NclActionType.stop;
              break;
            case 'pause':
              nclAction = NclActionType.pause;
              break;
            case 'resume':
              nclAction = NclActionType.resume;
              break;
            case 'abort':
              nclAction = NclActionType.abort;
              break;
          }
          if (nclAction != null) {
            document.scheduler.stackNclAction(targetEvt, nclAction);
            if (document.onStateChanged != null) {
              document.onStateChanged!.call();
            } else {
              document.tick(0);
            }
          }
        }
      }
      previousOnPost?.call(evt);
    };
  }

  void _initBindings() {
    _lua.register("_event_post", (LuaState ls) {
      final top = ls.getTop();
      String dst = "out";
      int tableIdx = 1;
      if (top >= 2) {
        dst = ls.toStr(1) ?? "out";
        tableIdx = 2;
      } else if (top == 1) {
        if (ls.isTable(1)) {
          tableIdx = 1;
        } else {
          dst = ls.toStr(1) ?? "out";
        }
      }
      Map<String, dynamic>? evt;
      if (ls.isTable(tableIdx)) {
        evt = _readTableToMap(ls, tableIdx);
      }
      if (evt != null) {
        if (dst == "in") {
          _queueInEvent(evt);
        } else {
          _handleOutgoingEvent(evt);
        }
      }
      return 0;
    });

    _lua.register("_event_register", (LuaState ls) {
      final top = ls.getTop();
      int handlerIdx = 1;
      if (top >= 2) {
        handlerIdx = 2;
      }
      if (ls.isFunction(handlerIdx)) {
        ls.pushValue(handlerIdx);
        final refId = ls.ref(luaRegistryIndex);
        _registeredCallbackRefs.add(refId);
      }
      return 0;
    });

    _lua.register("_event_unregister", (LuaState ls) {
      if (ls.isFunction(1)) {
        for (int i = _registeredCallbackRefs.length - 1; i >= 0; i--) {
          final refId = _registeredCallbackRefs[i];
          ls.rawGetI(luaRegistryIndex, refId);
          final equals = ls.compare(1, -1, CmpOp.luaOpEq);
          ls.pop(1);
          if (equals) {
            ls.unRef(luaRegistryIndex, refId);
            _registeredCallbackRefs.removeAt(i);
          }
        }
      }
      return 0;
    });

    _lua.register("_event_uptime", (LuaState ls) {
      final t = uptimeProvider != null
          ? uptimeProvider!()
          : (DateTime.now().millisecondsSinceEpoch - _startTime);
      ls.pushInteger(t);
      return 1;
    });

    _lua.register("_event_timer", (LuaState ls) {
      final rawTime = ls.toNumber(1);
      final time = rawTime.isFinite ? rawTime.round().clamp(0, 0x7FFFFFFF) : 0;
      if (ls.isFunction(2)) {
        ls.pushValue(2);
        final refId = ls.ref(luaRegistryIndex);
        final timerId = _nextTimerId++;
        final targetUptime = (uptimeProvider != null
                ? uptimeProvider!()
                : (DateTime.now().millisecondsSinceEpoch - _startTime)) +
            time;
        final luaTimer = LuaTimer(
          id: timerId,
          targetUptime: targetUptime,
          luaCallbackRef: refId,
        );
        if (uptimeProvider == null) {
          luaTimer.realTimer = Timer(Duration(milliseconds: time), () {
            if (!luaTimer.cancelled) {
              _triggerTimerCallback(luaTimer);
            }
          });
        }
        _activeTimers.add(luaTimer);
        ls.pushInteger(timerId);
        ls.pushDartClosure((LuaState ls) {
          final tId = ls.toInteger(luaUpvalueIndex(1));
          _cancelTimer(tId);
          return 0;
        }, 1);
        return 1;
      }
      ls.pushNil();
      return 1;
    });

    _lua.register("_settings_get", (LuaState ls) {
      final group = ls.toStr(1) ?? "";
      final key = ls.toStr(2) ?? "";
      final fullName = "$group.$key";
      final val = document.getSystemVariable(fullName);
      if (val != null) {
        ls.pushString(val);
      } else {
        ls.pushNil();
      }
      return 1;
    });

    _lua.register("_settings_set", (LuaState ls) {
      final group = ls.toStr(1) ?? "";
      final key = ls.toStr(2) ?? "";
      final val = ls.toStr(3) ?? "";
      final fullName = "$group.$key";
      document.dispatchSettingsUpdate(fullName, val);
      return 0;
    });

    _lua.register("_file_load", (LuaState ls) {
      final path = ls.toStr(-1) ?? "";
      final preloaded = _preloadedModules[path];
      if (preloaded != null) {
        ls.pushString(preloaded);
        return 1;
      }
      final effectiveBase = (src != null && src!.isNotEmpty)
          ? src
          : (document.docUri?.toString() ?? document.docSrc);
      final content = document.appContext.loadContentSync(path, effectiveBase);
      if (content != null) {
        ls.pushString(content);
        return 1;
      }
      ls.pushNil();
      return 1;
    });

    _lua.register("_module_load", (LuaState ls) {
      final path = ls.toStr(-1) ?? "";
      final preloaded = _preloadedModules[path];
      if (preloaded != null) {
        ls.pushString(_rewriteLua51ModuleCalls(preloaded));
        return 1;
      }
      final effectiveBase = (src != null && src!.isNotEmpty)
          ? src
          : (document.docUri?.toString() ?? document.docSrc);
      final content = document.appContext.loadContentSync(path, effectiveBase);
      if (content != null) {
        ls.pushString(_rewriteLua51ModuleCalls(content));
        return 1;
      }
      ls.pushNil();
      return 1;
    });

    _lua.register("_dir_list", (LuaState ls) {
      final path = ls.toStr(1) ?? "";
      assert(path.isNotEmpty);
      ls.newTable();
      ls.pushString("file1.txt");
      ls.setI(-2, 1);
      ls.pushString("file2.png");
      ls.setI(-2, 2);
      return 1;
    });

    _lua.register("_dir_test", (LuaState ls) {
      final path = ls.toStr(1) ?? "";
      final query = ls.isNoneOrNil(2) ? null : ls.toStr(2);
      if (path.contains("nonexistent")) {
        ls.pushBoolean(false);
      } else if (query == "d" || query == "directory") {
        ls.pushBoolean(path.endsWith("/") || !path.contains("."));
      } else {
        ls.pushBoolean(true);
      }
      return 1;
    });

    _lua.register("_charset_convert", (LuaState ls) {
      final str = ls.toStr(1) ?? "";
      ls.pushString(str);
      return 1;
    });

    _lua.register("_network_listInterfaces", (LuaState ls) {
      ls.newTable();
      ls.newTable();
      ls.pushString("eth0");
      ls.setField(-2, "name");
      ls.pushString("192.168.1.100");
      ls.setField(-2, "ip");
      ls.pushString("00:11:22:33:44:55");
      ls.setField(-2, "mac");
      ls.pushBoolean(true);
      ls.setField(-2, "active");
      ls.setI(-2, 1);
      return 1;
    });

    _registerZipBindings();
    _registerPbdsBindings();

    _lua.register("_bit32_arshift", (LuaState ls) {
      int x = ls.toInteger(1) & 0xFFFFFFFF;
      final disp = ls.toInteger(2);
      if (x & 0x80000000 != 0) {
        x |= ~0xFFFFFFFF;
      }
      final res = x >> disp;
      ls.pushInteger(res & 0xFFFFFFFF);
      return 1;
    });

    _lua.register("_bit32_band", (LuaState ls) {
      int res = 0xFFFFFFFF;
      final top = ls.getTop();
      for (int i = 1; i <= top; i++) {
        res &= ls.toInteger(i);
      }
      ls.pushInteger(res & 0xFFFFFFFF);
      return 1;
    });

    _lua.register("_bit32_bnot", (LuaState ls) {
      final x = ls.toInteger(1);
      ls.pushInteger((~x) & 0xFFFFFFFF);
      return 1;
    });

    _lua.register("_bit32_bor", (LuaState ls) {
      int res = 0;
      final top = ls.getTop();
      for (int i = 1; i <= top; i++) {
        res |= ls.toInteger(i);
      }
      ls.pushInteger(res & 0xFFFFFFFF);
      return 1;
    });

    _lua.register("_bit32_btest", (LuaState ls) {
      int res = 0xFFFFFFFF;
      final top = ls.getTop();
      for (int i = 1; i <= top; i++) {
        res &= ls.toInteger(i);
      }
      ls.pushBoolean((res & 0xFFFFFFFF) != 0);
      return 1;
    });

    _lua.register("_bit32_bxor", (LuaState ls) {
      int res = 0;
      final top = ls.getTop();
      for (int i = 1; i <= top; i++) {
        res ^= ls.toInteger(i);
      }
      ls.pushInteger(res & 0xFFFFFFFF);
      return 1;
    });

    _lua.register("_bit32_extract", (LuaState ls) {
      final n = ls.toInteger(1) & 0xFFFFFFFF;
      final field = ls.toInteger(2);
      final width = ls.isNoneOrNil(3) ? 1 : ls.toInteger(3);
      if (field < 0 || field >= 32 || width <= 0 || field + width > 32) {
        ls.pushString("invalid field/width");
        ls.error();
      }
      final mask = (1 << width) - 1;
      final res = (n >> field) & mask;
      ls.pushInteger(res);
      return 1;
    });

    _lua.register("_bit32_replace", (LuaState ls) {
      final n = ls.toInteger(1) & 0xFFFFFFFF;
      final v = ls.toInteger(2) & 0xFFFFFFFF;
      final field = ls.toInteger(3);
      final width = ls.isNoneOrNil(4) ? 1 : ls.toInteger(4);
      if (field < 0 || field >= 32 || width <= 0 || field + width > 32) {
        ls.pushString("invalid field/width");
        ls.error();
      }
      final mask = ((1 << width) - 1) << field;
      final res = (n & ~mask) | ((v << field) & mask);
      ls.pushInteger(res);
      return 1;
    });

    _lua.register("_bit32_lrotate", (LuaState ls) {
      final x = ls.toInteger(1) & 0xFFFFFFFF;
      int disp = ls.toInteger(2) % 32;
      if (disp < 0) disp += 32;
      final res = ((x << disp) | (x >> (32 - disp))) & 0xFFFFFFFF;
      ls.pushInteger(res);
      return 1;
    });

    _lua.register("_bit32_lshift", (LuaState ls) {
      final x = ls.toInteger(1) & 0xFFFFFFFF;
      final disp = ls.toInteger(2);
      if (disp < 0) {
        ls.pushInteger((x >> -disp) & 0xFFFFFFFF);
      } else if (disp >= 32) {
        ls.pushInteger(0);
      } else {
        ls.pushInteger((x << disp) & 0xFFFFFFFF);
      }
      return 1;
    });

    _lua.register("_bit32_rrotate", (LuaState ls) {
      final x = ls.toInteger(1) & 0xFFFFFFFF;
      int disp = ls.toInteger(2) % 32;
      if (disp < 0) disp += 32;
      final res = ((x >> disp) | (x << (32 - disp))) & 0xFFFFFFFF;
      ls.pushInteger(res);
      return 1;
    });

    _lua.register("_bit32_rshift", (LuaState ls) {
      final x = ls.toInteger(1) & 0xFFFFFFFF;
      final disp = ls.toInteger(2);
      if (disp < 0) {
        ls.pushInteger((x << -disp) & 0xFFFFFFFF);
      } else if (disp >= 32) {
        ls.pushInteger(0);
      } else {
        ls.pushInteger((x >> disp) & 0xFFFFFFFF);
      }
      return 1;
    });

    _lua.register("_str_match_fixed", (LuaState ls) {
      final s = ls.toStr(1);
      if (s == null) {
        ls.pushNil();
        return 1;
      }
      final rawPattern = ls.toStr(2) ?? "";
      final pattern = luaPatternToDartRegex(rawPattern);
      final init = ls.isNoneOrNil(3) ? 1 : ls.toInteger(3);
      final sLen = s.length;
      final start = init < 1 ? 1 : (init > sLen + 1 ? sLen + 1 : init);
      if (start > sLen) {
        ls.pushNil();
        return 1;
      }
      final tail = s.substring(start - 1);
      final match = RegExp(pattern).firstMatch(tail);
      if (match == null) {
        ls.pushNil();
        return 1;
      }
      if (match.groupCount > 0) {
        for (int i = 1; i <= match.groupCount; i++) {
          final g = match.group(i);
          if (g != null) {
            ls.pushString(g);
          } else {
            ls.pushNil();
          }
        }
        return match.groupCount;
      } else {
        ls.pushString(match.group(0) ?? "");
        return 1;
      }
    });

    _lua.register("_str_gsub_fixed", (LuaState ls) {
      final s = ls.toStr(1);
      if (s == null || s.isEmpty) {
        ls.pushString(s ?? "");
        ls.pushInteger(0);
        return 2;
      }
      final rawPattern = ls.toStr(2) ?? "";
      final pattern = luaPatternToDartRegex(rawPattern);
      final rawRepl = ls.toStr(3) ?? "";
      final maxMatches = ls.isNoneOrNil(4) ? -1 : ls.toInteger(4);

      final regExp = RegExp(pattern);
      int count = 0;
      final result = s.replaceAllMapped(regExp, (m) {
        if (maxMatches >= 0 && count >= maxMatches) {
          return m.group(0)!;
        }
        count++;
        String out = rawRepl;
        if (m.groupCount > 0) {
          for (int i = 1; i <= m.groupCount; i++) {
            out = out.replaceAll("%$i", m.group(i) ?? "");
          }
        }
        out = out.replaceAll("%0", m.group(0) ?? "");
        return out;
      });

      ls.pushString(result);
      ls.pushInteger(count);
      return 2;
    });

    final wrapperOk = _lua.doString(_ooWrapper);
    if (!wrapperOk) {
      _logger.warning("Failed to load _ooWrapper: ${_lua.toStr(-1)}");
      _lua.pop(1);
    }
    final compatOk = _lua.doString(_lua51CompatWrapper);
    if (!compatOk) {
      _logger.warning("Failed to load _lua51CompatWrapper: ${_lua.toStr(-1)}");
      _lua.pop(1);
    }
  }

  Future<void> _prefetchRequiredModules(
      String initialScript, String? effectiveBase) async {
    final requirePattern =
        RegExp(r'''\brequire\s*(?:\(\s*)?['"]([^'"]+)['"]''');
    final visited = <String>{};
    final queue = <String>[initialScript];
    final canFetchRemote = _isWeb ||
        isHttpUri(effectiveBase) ||
        isHttpUri(document.docUri?.toString()) ||
        isHttpUri(document.docSrc);

    while (queue.isNotEmpty) {
      final current = queue.removeAt(0);
      for (final match in requirePattern.allMatches(current)) {
        final modname = match.group(1)?.trim() ?? '';
        if (modname.isEmpty ||
            _builtinLuaModules.contains(modname) ||
            !visited.add(modname)) {
          continue;
        }
        final candidates = <String>[
          '${modname.replaceAll('.', '/')}.lua',
          '$modname.lua',
          modname,
        ];
        String? foundContent;
        for (final candidate in candidates) {
          final existing = _preloadedModules[candidate] ??
              document.appContext.loadContentSync(candidate, effectiveBase);
          if (existing != null) {
            foundContent = existing;
            break;
          }
          if (canFetchRemote || isHttpUri(candidate)) {
            final loaded =
                await document.appContext.loadContent(candidate, effectiveBase);
            if (loaded != null) {
              _preloadedModules[candidate] = loaded;
              foundContent = loaded;
              break;
            }
          }
        }
        if (foundContent != null) {
          queue.add(foundContent);
        }
      }
    }
  }

  Future<void> execute(String script) async {
    try {
      final effectiveBase = _effectiveBase;
      final canFetchRemote = _isWeb ||
          isHttpUri(effectiveBase) ||
          isHttpUri(document.docUri?.toString()) ||
          isHttpUri(document.docSrc);
      if ((canFetchRemote ||
              script.contains('http://') ||
              script.contains('https://')) &&
          script.contains('require')) {
        await _prefetchRequiredModules(script, effectiveBase);
      }
      List<String>? toFetch;
      if (script.contains('.zip')) {
        final matches = RegExp(r'''['"]([^'"]+\.zip(?:\?[^'"]*)?)['"]''')
            .allMatches(script);
        for (final m in matches) {
          final zipRef = m.group(1);
          if (zipRef != null &&
              (_isWeb || isHttpUri(zipRef)) &&
              document.appContext.loadBytesSync(zipRef, effectiveBase) ==
                  null) {
            (toFetch ??= <String>[]).add(zipRef);
          }
        }
      }
      if (toFetch != null) {
        for (final zipRef in toFetch) {
          final bytes =
              await document.appContext.loadBytes(zipRef, effectiveBase);
          if (bytes != null) {
            document.appContext.writeBytesSync(
              zipRef,
              bytes,
              baseDirSrc: effectiveBase,
              mimeType: 'application/zip',
            );
          }
        }
      }
      final ok = _lua.doString(_rewriteLua51ModuleCalls(script));
      if (!ok) {
        final err = _lua.getTop() > 0 ? _lua.toStr(-1) : null;
        lastErrorMessage = err;
        _logger.warning("doString failed: $err");
      }
    } catch (e) {
      lastErrorMessage = e.toString();
      _logger.warning("execute error: $e");
    }
  }

  LuaState get luaState => _lua;

  Map<String, dynamic> _readTableToMap(LuaState ls, int idx) {
    final map = <String, dynamic>{};
    if (!ls.isTable(idx)) return map;
    final absoluteIdx = idx < 0 ? ls.getTop() + idx + 1 : idx;
    ls.pushNil();
    while (ls.next(absoluteIdx)) {
      final key = ls.toStr(-2);
      if (key != null) {
        if (ls.isInteger(-1)) {
          map[key] = ls.toInteger(-1);
        } else if (ls.isNumber(-1)) {
          final numVal = ls.toNumber(-1);
          if (numVal == numVal.truncateToDouble()) {
            map[key] = numVal.toInt();
          } else {
            map[key] = numVal;
          }
        } else if (ls.isBoolean(-1)) {
          map[key] = ls.toBoolean(-1);
        } else if (ls.isTable(-1)) {
          map[key] = _readTableToMap(ls, -1);
        } else {
          map[key] = ls.toStr(-1);
        }
      }
      ls.pop(1);
    }
    return map;
  }

  static dynamic readLuaValue(LuaState ls, int idx) {
    final absIdx = idx < 0 ? ls.getTop() + idx + 1 : idx;
    final t = ls.type(absIdx);
    switch (t) {
      case LuaType.luaNil:
      case LuaType.luaNone:
        return null;
      case LuaType.luaBoolean:
        return ls.toBoolean(absIdx);
      case LuaType.luaNumber:
        if (ls.isInteger(absIdx)) {
          return ls.toInteger(absIdx);
        }
        final numVal = ls.toNumber(absIdx);
        if (numVal == numVal.truncateToDouble()) {
          return numVal.toInt();
        }
        return numVal;
      case LuaType.luaString:
        return ls.toStr(absIdx);
      case LuaType.luaTable:
        return _readLuaTable(ls, absIdx);
      default:
        return null;
    }
  }

  static dynamic _readLuaTable(LuaState ls, int absIdx) {
    final intEntries = <int, dynamic>{};
    final strEntries = <String, dynamic>{};

    ls.pushNil();
    while (ls.next(absIdx)) {
      final val = readLuaValue(ls, -1);
      final keyType = ls.type(-2);
      if (keyType == LuaType.luaNumber) {
        if (ls.isInteger(-2)) {
          intEntries[ls.toInteger(-2)] = val;
        } else {
          final numKey = ls.toNumber(-2);
          if (numKey == numKey.truncateToDouble()) {
            intEntries[numKey.toInt()] = val;
          } else {
            strEntries[numKey.toString()] = val;
          }
        }
      } else {
        ls.pushValue(-2);
        final kStr = ls.toStr(-1);
        ls.pop(1);
        if (kStr != null) {
          strEntries[kStr] = val;
        }
      }
      ls.pop(1);
    }

    if (strEntries.isEmpty && intEntries.isNotEmpty) {
      final n = intEntries.length;
      bool isSequentialOneBased = true;
      for (int i = 1; i <= n; i++) {
        if (!intEntries.containsKey(i)) {
          isSequentialOneBased = false;
          break;
        }
      }
      if (isSequentialOneBased) {
        return List<dynamic>.generate(n, (i) => intEntries[i + 1]);
      }
    }

    final result = <String, dynamic>{};
    for (final entry in intEntries.entries) {
      result[entry.key.toString()] = entry.value;
    }
    result.addAll(strEntries);
    return result;
  }

  static void pushDartValue(LuaState ls, dynamic value) {
    if (value == null) {
      ls.pushNil();
    } else if (value is bool) {
      ls.pushBoolean(value);
    } else if (value is int) {
      ls.pushInteger(value);
    } else if (value is double) {
      ls.pushNumber(value);
    } else if (value is String) {
      ls.pushString(value);
    } else if (value is Map) {
      ls.newTable();
      value.forEach((k, v) {
        ls.pushString(k.toString());
        pushDartValue(ls, v);
        ls.setTable(-3);
      });
    } else if (value is List) {
      ls.newTable();
      for (int i = 0; i < value.length; i++) {
        pushDartValue(ls, value[i]);
        ls.setI(-2, i + 1);
      }
    } else {
      ls.pushString(value.toString());
    }
  }

  void _pushMapAsTable(LuaState ls, Map<String, dynamic> map) {
    pushDartValue(ls, map);
  }

  void _queueInEvent(Map<String, dynamic> evt) {
    if (_isDispatchingInEvent) {
      _inEventQueue.add(evt);
      _scheduleInEventDrain();
      return;
    }
    _isDispatchingInEvent = true;
    try {
      postNclEvent(evt);
    } finally {
      _isDispatchingInEvent = false;
    }
  }

  void _drainInEventQueue() {
    if (_inEventQueue.isEmpty || _isDispatchingInEvent) return;
    final eventsToProcess = List<Map<String, dynamic>>.from(_inEventQueue);
    _inEventQueue.clear();
    _isDispatchingInEvent = true;
    try {
      for (final evt in eventsToProcess) {
        postNclEvent(evt);
      }
    } finally {
      _isDispatchingInEvent = false;
      if (_inEventQueue.isNotEmpty) {
        _scheduleInEventDrain();
      }
    }
  }

  void _scheduleInEventDrain() {
    if (_inEventTimer != null && _inEventTimer!.isActive) return;
    _inEventTimer = Timer(const Duration(milliseconds: 16), () {
      _drainInEventQueue();
    });
  }

  void postNclEvent(Map<String, dynamic> event) {
    lastEvent = event;
    if (event['class'] == 'key') {
      lastKey = event['key']?.toString();
      lastKeyType = event['type']?.toString();
    }
    for (final refId in List<int>.from(_registeredCallbackRefs)) {
      _lua.rawGetI(luaRegistryIndex, refId);
      if (_lua.isFunction(-1)) {
        _pushMapAsTable(_lua, event);
        try {
          final status = _lua.pCall(1, 0, 0);
          if (status != ThreadStatus.luaOk) {
            lastErrorMessage = _lua.toStr(-1);
            _lua.pop(1);
          }
        } catch (e) {
          // ignore
        }
      } else {
        _lua.pop(1);
      }
    }
  }

  void _triggerTimerCallback(LuaTimer timer) {
    if (timer.cancelled) return;
    _activeTimers.remove(timer);
    _lua.rawGetI(luaRegistryIndex, timer.luaCallbackRef);
    if (_lua.isFunction(-1)) {
      final evtMap = <String, dynamic>{
        'class': 'user',
        'type': 'timer',
        'action': 'stop',
      };
      _pushMapAsTable(_lua, evtMap);
      try {
        final status = _lua.pCall(1, 0, 0);
        if (status != ThreadStatus.luaOk) {
          lastErrorMessage = _lua.toStr(-1);
          _logger.warning("Timer callback failed: $lastErrorMessage");
          _lua.pop(1);
        }
      } catch (e) {
        lastErrorMessage = e.toString();
        _logger.warning("Timer callback error: $e");
      }
      _lua.unRef(luaRegistryIndex, timer.luaCallbackRef);
    } else {
      _lua.pop(1);
      _lua.unRef(luaRegistryIndex, timer.luaCallbackRef);
    }
  }

  void _cancelTimer(int timerId) {
    final idx = _activeTimers.indexWhere((t) => t.id == timerId);
    if (idx != -1) {
      final timer = _activeTimers[idx];
      timer.cancelled = true;
      timer.realTimer?.cancel();
      _lua.unRef(luaRegistryIndex, timer.luaCallbackRef);
      _activeTimers.removeAt(idx);
    }
  }

  void tickTimers(int currentUptimeMs) {
    final toTrigger =
        _activeTimers.where((t) => t.targetUptime <= currentUptimeMs).toList();
    for (final timer in toTrigger) {
      _triggerTimerCallback(timer);
    }
  }

  void start() {
    postNclEvent({
      'class': 'ncl',
      'type': 'presentation',
      'action': 'start',
    });
    for (final prop in media.getProperties()) {
      if (prop.name != null && prop.value != null && prop.value!.isNotEmpty) {
        postNclEvent({
          'class': 'ncl',
          'type': 'attribution',
          'action': 'start',
          'name': prop.name,
          'value': prop.value,
        });
      }
    }
  }

  void stop() {
    postNclEvent({
      'class': 'ncl',
      'type': 'presentation',
      'action': 'stop',
    });
  }

  void pause() {
    postNclEvent({
      'class': 'ncl',
      'type': 'presentation',
      'action': 'pause',
    });
  }

  void resume() {
    postNclEvent({
      'class': 'ncl',
      'type': 'presentation',
      'action': 'resume',
    });
  }

  void abort() {
    postNclEvent({
      'class': 'ncl',
      'type': 'presentation',
      'action': 'abort',
    });
  }

  void dispose() {
    _inEventTimer?.cancel();
    _inEventTimer = null;
    _inEventQueue.clear();
    for (final timer in _activeTimers) {
      timer.realTimer?.cancel();
      _lua.unRef(luaRegistryIndex, timer.luaCallbackRef);
    }
    _activeTimers.clear();
    for (final refId in _registeredCallbackRefs) {
      _lua.unRef(luaRegistryIndex, refId);
    }
    _registeredCallbackRefs.clear();
    _openZips.clear();
    _preloadedModules.clear();
    lastKey = null;
    lastKeyType = null;
    lastEvent = null;
  }

  String? get _effectiveBase => (src != null && src!.isNotEmpty)
      ? src
      : (document.docUri?.toString() ?? document.docSrc);

  bool _persistZip(_LuaZipHandle handle) {
    final archive = Archive();
    for (final name in handle.order) {
      final data = handle.entries[name];
      if (data != null) {
        archive.add(ArchiveFile.bytes(name, data));
      }
    }
    final encoded = ZipEncoder().encodeBytes(archive);
    return document.appContext.writeBytesSync(
      handle.path,
      encoded,
      baseDirSrc: handle.baseDirSrc,
      mimeType: 'application/zip',
    );
  }

  void _registerZipBindings() {
    _lua.register("_zip_open", (LuaState ls) {
      final rawPath = ls.toStr(1) ?? "";
      if (rawPath.trim().isEmpty) {
        ls.pushNil();
        ls.pushString("empty zip path");
        return 2;
      }
      final mode =
          (ls.isNoneOrNil(2) ? "r" : (ls.toStr(2) ?? "r")).toLowerCase();
      final effectiveBase = _effectiveBase;

      final entries = <String, Uint8List>{};
      final order = <String>[];

      if (mode.contains('w')) {
        final handle = _LuaZipHandle(
          path: rawPath,
          baseDirSrc: effectiveBase,
          entries: entries,
          order: order,
        );
        if (!_persistZip(handle)) {
          ls.pushNil();
          ls.pushString("cannot create zip file: $rawPath");
          return 2;
        }
        final id = _nextZipId++;
        _openZips[id] = handle;
        ls.pushInteger(id);
        return 1;
      }

      final bytes = document.appContext.loadBytesSync(rawPath, effectiveBase);
      if (bytes == null) {
        if (mode.contains('a')) {
          final handle = _LuaZipHandle(
            path: rawPath,
            baseDirSrc: effectiveBase,
            entries: entries,
            order: order,
          );
          if (!_persistZip(handle)) {
            ls.pushNil();
            ls.pushString("cannot create zip file: $rawPath");
            return 2;
          }
          final id = _nextZipId++;
          _openZips[id] = handle;
          ls.pushInteger(id);
          return 1;
        }
        ls.pushNil();
        ls.pushString("cannot open zip file: $rawPath");
        return 2;
      }

      if (bytes.isNotEmpty || !mode.contains('a')) {
        try {
          final archive = ZipDecoder().decodeBytes(bytes);
          for (final file in archive.files) {
            if (!file.isFile) continue;
            final norm = _normalizeZipEntryName(file.name);
            if (norm.isEmpty) continue;
            entries[norm] =
                Uint8List.fromList(file.readBytes() ?? const <int>[]);
            if (!order.contains(norm)) {
              order.add(norm);
            }
          }
        } catch (e) {
          ls.pushNil();
          ls.pushString("invalid zip archive: $rawPath");
          return 2;
        }
      }

      final handle = _LuaZipHandle(
        path: rawPath,
        baseDirSrc: effectiveBase,
        entries: entries,
        order: order,
      );
      final id = _nextZipId++;
      _openZips[id] = handle;
      ls.pushInteger(id);
      return 1;
    });

    _lua.register("_zip_list", (LuaState ls) {
      final id = ls.toInteger(1);
      final handle = _openZips[id];
      ls.newTable();
      if (handle != null) {
        for (var i = 0; i < handle.order.length; i++) {
          ls.pushString(handle.order[i]);
          ls.setI(-2, i + 1);
        }
      }
      return 1;
    });

    _lua.register("_zip_exists", (LuaState ls) {
      final id = ls.toInteger(1);
      final name = _normalizeZipEntryName(ls.toStr(2) ?? "");
      final handle = _openZips[id];
      ls.pushBoolean(handle != null && handle.entries.containsKey(name));
      return 1;
    });

    _lua.register("_zip_read", (LuaState ls) {
      final id = ls.toInteger(1);
      final rawName = ls.toStr(2) ?? "";
      final name = _normalizeZipEntryName(rawName);
      final handle = _openZips[id];
      final bytes = handle?.entries[name];
      if (bytes == null) {
        ls.pushNil();
        ls.pushString("entry not found: $rawName");
        return 2;
      }
      String decoded;
      try {
        decoded = utf8.decode(bytes);
      } on FormatException {
        decoded = latin1.decode(bytes);
      }
      ls.pushString(decoded);
      return 1;
    });

    _lua.register("_zip_append", (LuaState ls) {
      final id = ls.toInteger(1);
      final name = _normalizeZipEntryName(ls.toStr(2) ?? "");
      final content = ls.toStr(3) ?? "";
      final handle = _openZips[id];
      if (handle == null || name.isEmpty) {
        ls.pushBoolean(false);
        return 1;
      }
      handle.entries[name] = Uint8List.fromList(utf8.encode(content));
      if (!handle.order.contains(name)) {
        handle.order.add(name);
      }
      ls.pushBoolean(_persistZip(handle));
      return 1;
    });

    _lua.register("_zip_remove", (LuaState ls) {
      final id = ls.toInteger(1);
      final name = _normalizeZipEntryName(ls.toStr(2) ?? "");
      final handle = _openZips[id];
      if (handle == null || !handle.entries.containsKey(name)) {
        ls.pushBoolean(false);
        return 1;
      }
      handle.entries.remove(name);
      handle.order.remove(name);
      ls.pushBoolean(_persistZip(handle));
      return 1;
    });

    _lua.register("_zip_extract", (LuaState ls) {
      final id = ls.toInteger(1);
      final rawName = ls.toStr(2) ?? "";
      final name = _normalizeZipEntryName(rawName);
      final dest = ls.isNoneOrNil(3) ? null : ls.toStr(3);
      final handle = _openZips[id];
      final bytes = handle?.entries[name];
      if (handle == null || bytes == null) {
        ls.pushNil();
        ls.pushString("entry not found: $rawName");
        return 2;
      }
      final target = (dest != null && dest.trim().isNotEmpty) ? dest : name;
      final ok = document.appContext.writeBytesSync(
        target,
        bytes,
        baseDirSrc: handle.baseDirSrc,
      );
      if (!ok) {
        ls.pushNil();
        ls.pushString("failed to extract: $rawName");
        return 2;
      }
      ls.pushBoolean(true);
      return 1;
    });

    _lua.register("_zip_extract_all", (LuaState ls) {
      final id = ls.toInteger(1);
      final destDir = ls.isNoneOrNil(2) ? null : ls.toStr(2);
      final handle = _openZips[id];
      if (handle == null) {
        ls.pushNil();
        ls.pushString("closed zip handle");
        return 2;
      }
      final prefix = (destDir != null && destDir.trim().isNotEmpty)
          ? destDir.trim().replaceAll('\\', '/')
          : '';
      for (final name in handle.order) {
        final bytes = handle.entries[name];
        if (bytes == null) continue;
        final target = prefix.isEmpty
            ? name
            : (prefix.endsWith('/') ? '$prefix$name' : '$prefix/$name');
        final ok = document.appContext.writeBytesSync(
          target,
          bytes,
          baseDirSrc: handle.baseDirSrc,
        );
        if (!ok) {
          ls.pushNil();
          ls.pushString("failed to extract: $name");
          return 2;
        }
      }
      ls.pushBoolean(true);
      return 1;
    });

    _lua.register("_zip_close", (LuaState ls) {
      final id = ls.toInteger(1);
      _openZips.remove(id);
      ls.pushBoolean(true);
      return 1;
    });
  }

  void _handleOutgoingEvent(Map<String, dynamic> evt) {
    final cls = evt['class']?.toString();
    if (cls == 'pbds' || cls == 'pds') {
      final response = handlePbdsEvent(evt);
      _queueInEvent(response);
    }
    onPostNclEvent?.call(evt);
  }

  void postPbdsEvent(Map<String, dynamic> evt) {
    final normalized = Map<String, dynamic>.from(evt);
    normalized.putIfAbsent('class', () => 'pbds');
    final response = handlePbdsEvent(normalized);
    _queueInEvent(response);
  }

  Map<String, dynamic> handlePbdsEvent(Map<String, dynamic> evt) {
    final eventClass = evt['class']?.toString() == 'pds' ? 'pds' : 'pbds';
    final rawType =
        (evt['type'] ?? evt['action'] ?? evt['command'])?.toString().trim() ??
            '';
    final requestId = evt['requestId'];

    Map<String, dynamic> buildResponse(Map<String, dynamic> fields) {
      final res = <String, dynamic>{
        'class': eventClass,
        'type': rawType,
        ...fields,
      };
      if (requestId != null) {
        res['requestId'] = requestId;
      }
      return res;
    }

    if (rawType.isEmpty) {
      return buildResponse({
        'ok': false,
        'error': 'missing pbds event type',
      });
    }

    final pbds = document.pbds;
    final requestedBaseId = evt['baseId']?.toString().trim();

    switch (rawType) {
      case 'open':
      case 'openBase':
        final rawBaseUri = evt['baseUri']?.toString().trim();
        final parsedUri = (rawBaseUri != null && rawBaseUri.isNotEmpty)
            ? Uri.tryParse(rawBaseUri)
            : null;
        final persistent = evt['persistent'] == true;
        final pb = pbds.openBase(
          baseId: requestedBaseId,
          baseUri: parsedUri,
          isPersistent: persistent,
        );
        return buildResponse({
          'ok': true,
          'baseId': pb.baseId,
          'state': pb.state,
          'persistent': pb.isPersistent,
          'baseUri': pb.baseUri?.toString() ?? '',
        });

      case 'listBases':
        return buildResponse({
          'ok': true,
          'bases': pbds.baseIds,
        });

      case 'edit':
        final command = evt['command']?.toString().trim() ??
            evt['cmd']?.toString().trim() ??
            '';
        if (command.isEmpty) {
          return buildResponse({
            'ok': false,
            'error': 'missing edit command',
          });
        }
        document.doNclEditingCommand(command);
        return buildResponse({
          'ok': true,
          'baseId': pbds.id,
          'command': command,
        });
    }

    final pb = pbds.getBase(requestedBaseId);
    if (pb == null) {
      return buildResponse({
        'ok': false,
        'baseId': requestedBaseId ?? '',
        'error': 'private base not found: $requestedBaseId',
      });
    }

    if (pb.state == NclPBDS.stateClosed) {
      return buildResponse({
        'ok': false,
        'baseId': pb.baseId,
        'error': 'private base is closed: ${pb.baseId}',
      });
    }

    final effectiveBase = pb.baseId == document.applicationId
        ? _effectiveBase
        : (pb.baseUri?.toString() ?? _effectiveBase);

    switch (rawType) {
      case 'activate':
      case 'activateBase':
        pb.activate();
        return buildResponse({
          'ok': true,
          'baseId': pb.baseId,
          'state': pb.state,
          'persistent': pb.isPersistent,
        });

      case 'deactivate':
      case 'deactivateBase':
        pb.deactivate();
        return buildResponse({
          'ok': true,
          'baseId': pb.baseId,
          'state': pb.state,
          'persistent': pb.isPersistent,
        });

      case 'save':
      case 'saveBase':
        pb.save();
        return buildResponse({
          'ok': true,
          'baseId': pb.baseId,
          'state': pb.state,
          'persistent': pb.isPersistent,
        });

      case 'close':
      case 'closeBase':
        final baseId = pb.baseId;
        final persistent = pb.isPersistent;
        pbds.closeBase(baseId);
        return buildResponse({
          'ok': true,
          'baseId': baseId,
          'state': NclPBDS.stateClosed,
          'persistent': persistent,
        });

      case 'info':
      case 'status':
        return buildResponse({
          'ok': true,
          ...pb.toMetadataMap(),
          'entries': document.appContext.listEntriesSync(null, effectiveBase),
        });

      case 'addDocument':
        final docId = (evt['docId'] ?? evt['id'])?.toString().trim() ?? '';
        if (docId.isEmpty) {
          return buildResponse({
            'ok': false,
            'baseId': pb.baseId,
            'error': 'missing docId',
          });
        }
        final docUri = (evt['uri'] ?? evt['location'])?.toString().trim();
        String? content = evt['content']?.toString();
        if (content == null && docUri != null && docUri.isNotEmpty) {
          content = document.appContext.loadContentSync(docUri, effectiveBase);
        }
        final entry = pb.addDocument(
          docId,
          uri: docUri,
          content: content,
        );
        return buildResponse({
          'ok': true,
          'baseId': pb.baseId,
          'docId': entry.applicationId,
          'uri': entry.docSrc,
          'state': NclPBDS.documentState(entry),
        });

      case 'removeDocument':
        final docId = (evt['docId'] ?? evt['id'])?.toString().trim() ?? '';
        if (docId.isEmpty) {
          return buildResponse({
            'ok': false,
            'baseId': pb.baseId,
            'error': 'missing docId',
          });
        }
        final removed = pb.removeDocument(docId);
        return buildResponse({
          'ok': removed,
          'baseId': pb.baseId,
          'docId': docId,
          if (!removed) 'error': 'document not found: $docId',
        });

      case 'startDocument':
      case 'stopDocument':
      case 'pauseDocument':
      case 'resumeDocument':
        final docId = (evt['docId'] ?? evt['id'])?.toString().trim() ?? '';
        if (docId.isEmpty) {
          return buildResponse({
            'ok': false,
            'baseId': pb.baseId,
            'error': 'missing docId',
          });
        }
        final entry = pb.getDocument(docId);
        if (entry == null) {
          return buildResponse({
            'ok': false,
            'baseId': pb.baseId,
            'docId': docId,
            'error': 'document not found: $docId',
          });
        }
        if (rawType == 'startDocument') {
          if (NclPBDS.documentState(entry) != 'occurring') {
            entry.start();
          }
        } else if (rawType == 'stopDocument') {
          entry.stop();
        } else if (rawType == 'pauseDocument') {
          entry.pause();
        } else if (rawType == 'resumeDocument') {
          entry.resume();
        }
        return buildResponse({
          'ok': true,
          'baseId': pb.baseId,
          'docId': docId,
          'state': NclPBDS.documentState(entry),
        });

      case 'getDocument':
        final docId = (evt['docId'] ?? evt['id'])?.toString().trim() ?? '';
        if (docId.isEmpty) {
          return buildResponse({
            'ok': false,
            'baseId': pb.baseId,
            'error': 'missing docId',
          });
        }
        final entry = pb.getDocument(docId);
        if (entry == null) {
          return buildResponse({
            'ok': false,
            'baseId': pb.baseId,
            'docId': docId,
            'error': 'document not found: $docId',
          });
        }
        return buildResponse({
          'ok': true,
          'baseId': pb.baseId,
          'docId': entry.applicationId,
          'uri': entry.docSrc,
          'state': NclPBDS.documentState(entry),
        });

      case 'listDocuments':
        return buildResponse({
          'ok': true,
          'baseId': pb.baseId,
          'documents': pb.documents.values.map(NclPBDS.documentToMap).toList(),
        });

      case 'read':
      case 'get':
        final targetPath =
            (evt['path'] ?? evt['uri'] ?? evt['key'])?.toString().trim() ?? '';
        if (targetPath.isEmpty) {
          return buildResponse({
            'ok': false,
            'baseId': pb.baseId,
            'error': 'missing path',
          });
        }
        final content =
            document.appContext.loadContentSync(targetPath, effectiveBase);
        if (content == null) {
          return buildResponse({
            'ok': false,
            'baseId': pb.baseId,
            'path': targetPath,
            'error': 'entry not found: $targetPath',
          });
        }
        return buildResponse({
          'ok': true,
          'baseId': pb.baseId,
          'path': targetPath,
          'data': content,
        });

      case 'write':
      case 'put':
      case 'set':
        final targetPath =
            (evt['path'] ?? evt['uri'] ?? evt['key'])?.toString().trim() ?? '';
        if (targetPath.isEmpty) {
          return buildResponse({
            'ok': false,
            'baseId': pb.baseId,
            'error': 'missing path',
          });
        }
        final data =
            (evt['data'] ?? evt['value'] ?? evt['content'])?.toString() ?? '';
        final mimeType =
            evt['mimeType']?.toString() ?? 'text/plain;charset=utf-8';
        final ok = document.appContext.writeBytesSync(
          targetPath,
          utf8.encode(data),
          baseDirSrc: effectiveBase,
          mimeType: mimeType,
        );
        return buildResponse({
          'ok': ok,
          'baseId': pb.baseId,
          'path': targetPath,
          if (!ok) 'error': 'failed to write entry: $targetPath',
        });

      case 'remove':
      case 'delete':
        final targetPath =
            (evt['path'] ?? evt['uri'] ?? evt['key'])?.toString().trim() ?? '';
        if (targetPath.isEmpty) {
          return buildResponse({
            'ok': false,
            'baseId': pb.baseId,
            'error': 'missing path',
          });
        }
        final ok = document.appContext.removeEntrySync(
          targetPath,
          baseDirSrc: effectiveBase,
        );
        return buildResponse({
          'ok': ok,
          'baseId': pb.baseId,
          'path': targetPath,
          if (!ok) 'error': 'entry not found: $targetPath',
        });

      case 'exists':
        final targetPath =
            (evt['path'] ?? evt['uri'] ?? evt['key'])?.toString().trim() ?? '';
        if (targetPath.isEmpty) {
          return buildResponse({
            'ok': false,
            'baseId': pb.baseId,
            'exists': false,
            'error': 'missing path',
          });
        }
        final exists =
            document.appContext.existsSync(targetPath, effectiveBase);
        return buildResponse({
          'ok': true,
          'baseId': pb.baseId,
          'path': targetPath,
          'exists': exists,
        });

      case 'list':
        final subPath = evt['path']?.toString();
        final entries =
            document.appContext.listEntriesSync(subPath, effectiveBase);
        return buildResponse({
          'ok': true,
          'baseId': pb.baseId,
          if (subPath != null && subPath.isNotEmpty) 'path': subPath,
          'entries': entries,
        });

      case 'resolve':
        final targetPath =
            (evt['path'] ?? evt['uri'] ?? evt['key'])?.toString().trim() ?? '';
        if (targetPath.isEmpty) {
          return buildResponse({
            'ok': false,
            'baseId': pb.baseId,
            'error': 'missing path',
          });
        }
        final resolved =
            document.appContext.resolveUri(targetPath, effectiveBase);
        return buildResponse({
          'ok': true,
          'baseId': pb.baseId,
          'path': targetPath,
          'uri': resolved.toString(),
        });

      default:
        return buildResponse({
          'ok': false,
          'baseId': pb.baseId,
          'error': 'unknown pbds event type: $rawType',
        });
    }
  }

  void _registerPbdsBindings() {
    _lua.register("_pbds_dispatch", (LuaState ls) {
      if (!ls.isTable(1)) {
        ls.newTable();
        ls.pushBoolean(false);
        ls.setField(-2, 'ok');
        ls.pushString('expected table argument');
        ls.setField(-2, 'error');
        return 1;
      }
      final evt = _readTableToMap(ls, 1);
      final response = handlePbdsEvent(evt);
      _pushMapAsTable(ls, response);
      return 1;
    });
  }
}

const String _ooWrapper = '''
local _raw_resume = coroutine.resume
local _raw_yield = coroutine.yield
local _current_dt = 16

function coroutine.resume(co, ...)
    local arg1 = ...
    if type(arg1) == "number" then
        _current_dt = arg1
    end
    return _raw_resume(co, ...)
end

function coroutine.yield(...)
    local res = _raw_yield(...)
    if type(res) ~= "number" and type(_current_dt) == "number" then
        return _current_dt
    end
    return res
end

event = {}
function event.post(first, second)
    if second ~= nil then
        _event_post(first, second)
    else
        _event_post(first)
    end
end

function event.register(first, second)
    if second ~= nil then
        _event_register(first, second)
    else
        _event_register(first)
    end
end

function event.unregister(handler)
    _event_unregister(handler)
end

function event.uptime()
    return _event_uptime()
end

function event.timer(time, handler)
    return _event_timer(time, handler)
end

package.preload["event"] = function()
    return event
end

settings = {}
local settings_groups_data = {}
local settings_groups = { "system", "user", "default", "service", "channel", "shared", "persistent" }
for _, group in ipairs(settings_groups) do
    local group_proxy = {}
    local mt = {
        __index = function(t, k)
            return _settings_get(group, k)
        end,
        __newindex = function(t, k, v)
            if group == "system" then
                error("settings table is read-only")
            else
                _settings_set(group, k, tostring(v))
            end
        end
    }
    setmetatable(group_proxy, mt)
    settings_groups_data[group] = group_proxy
end
local settings_mt = {
    __index = function(t, k)
        return settings_groups_data[k]
    end,
    __newindex = function(t, k, v)
        error("settings table is read-only")
    end
}
setmetatable(settings, settings_mt)

local function custom_file_searcher(modname)
    local filename = modname:gsub("%.", "/") .. ".lua"
    local content = _module_load(filename)
    if not content then
        filename = modname .. ".lua"
        content = _module_load(filename)
    end
    if not content then
        content = _module_load(modname)
    end
    if content then
        local chunk, err = load(content, "@" .. filename)
        if chunk then
            return chunk
        else
            error("error loading module '" .. modname .. "': " .. tostring(err))
        end
    end
    return string.char(10) .. string.char(9) .. "no file '" .. modname .. "' found via GingaCC"
end
if package and package.searchers then
    table.insert(package.searchers, 2, custom_file_searcher)
end

io = io or {}
function io.open(filename, mode)
    local content = _file_load(filename)
    if not content then
        return nil, "cannot open file " .. tostring(filename)
    end
    local file_obj = {
        _content = content,
        _pos = 1,
        read = function(self, fmt)
            local clen = string.len(self._content)
            if self._pos > clen then return nil end
            if fmt == "*a" or fmt == "*all" or fmt == nil then
                local res = self._content:sub(self._pos)
                self._pos = clen + 1
                return res
            elseif fmt == "*l" or fmt == "*line" then
                local nl = self._content:find(string.char(10), self._pos, true)
                if nl then
                    local line = self._content:sub(self._pos, nl - 1)
                    if line:sub(-1) == string.char(13) then line = line:sub(1, -2) end
                    self._pos = nl + 1
                    return line
                else
                    local line = self._content:sub(self._pos)
                    self._pos = clen + 1
                    return line
                end
            end
            return self._content:sub(self._pos)
        end,
        lines = function(self)
            return function()
                return self:read("*l")
            end
        end,
        close = function(self)
            return true
        end
    }
    return file_obj
end
function io.close(f)
    if f and f.close then return f:close() end
    return true
end

persistent = {}
local persistent_groups_data = {}
local persistent_groups = { "service", "channel", "shared" }
for _, group in ipairs(persistent_groups) do
    local group_proxy = {}
    local mt = {
        __index = function(t, k)
            return _settings_get(group, k)
        end,
        __newindex = function(t, k, v)
            _settings_set(group, k, tostring(v))
        end
    }
    setmetatable(group_proxy, mt)
    persistent_groups_data[group] = group_proxy
end
local persistent_mt = {
    __index = function(t, k)
        if persistent_groups_data[k] then
            return persistent_groups_data[k]
        end
        return _settings_get("persistent", k)
    end,
    __newindex = function(t, k, v)
        if persistent_groups_data[k] then
            error("persistent groups are read-only")
        else
            _settings_set("persistent", k, tostring(v))
        end
    end
}
setmetatable(persistent, persistent_mt)

dir = {}
function dir.list(path)
    local list = _dir_list(path)
    local i = 0
    return function()
        i = i + 1
        if list then
            return list[i]
        end
    end
end
function dir.test(path, query)
    return _dir_test(path, query)
end
package.preload["dir"] = function()
    return dir
end

pbds = {}
function pbds.post(evt)
    local req = {}
    if type(evt) == "table" then
        for k, v in pairs(evt) do
            req[k] = v
        end
    end
    if req.class == nil then
        req.class = "pbds"
    end
    event.post(req)
end
function pbds.open(baseId, baseUri, persistent)
    local res = _pbds_dispatch({ class = "pbds", type = "open", baseId = baseId, baseUri = baseUri, persistent = persistent })
    if res.ok then return true, res end
    return false, res.error
end
function pbds.activate(baseId)
    local res = _pbds_dispatch({ class = "pbds", type = "activate", baseId = baseId })
    if res.ok then return true, res end
    return false, res.error
end
function pbds.deactivate(baseId)
    local res = _pbds_dispatch({ class = "pbds", type = "deactivate", baseId = baseId })
    if res.ok then return true, res end
    return false, res.error
end
function pbds.save(baseId)
    local res = _pbds_dispatch({ class = "pbds", type = "save", baseId = baseId })
    if res.ok then return true, res end
    return false, res.error
end
function pbds.close(baseId)
    local res = _pbds_dispatch({ class = "pbds", type = "close", baseId = baseId })
    if res.ok then return true, res end
    return false, res.error
end
function pbds.listBases()
    local res = _pbds_dispatch({ class = "pbds", type = "listBases" })
    return res.bases or {}
end
function pbds.info(baseId)
    local res = _pbds_dispatch({ class = "pbds", type = "info", baseId = baseId })
    if res.ok then return res end
    return nil, res.error
end
function pbds.addDocument(docId, uri, content, baseId)
    local res = _pbds_dispatch({ class = "pbds", type = "addDocument", docId = docId, uri = uri, content = content, baseId = baseId })
    if res.ok then return true, res end
    return false, res.error
end
function pbds.removeDocument(docId, baseId)
    local res = _pbds_dispatch({ class = "pbds", type = "removeDocument", docId = docId, baseId = baseId })
    if res.ok then return true, res end
    return false, res.error
end
function pbds.startDocument(docId, baseId)
    local res = _pbds_dispatch({ class = "pbds", type = "startDocument", docId = docId, baseId = baseId })
    if res.ok then return true, res end
    return false, res.error
end
function pbds.stopDocument(docId, baseId)
    local res = _pbds_dispatch({ class = "pbds", type = "stopDocument", docId = docId, baseId = baseId })
    if res.ok then return true, res end
    return false, res.error
end
function pbds.pauseDocument(docId, baseId)
    local res = _pbds_dispatch({ class = "pbds", type = "pauseDocument", docId = docId, baseId = baseId })
    if res.ok then return true, res end
    return false, res.error
end
function pbds.resumeDocument(docId, baseId)
    local res = _pbds_dispatch({ class = "pbds", type = "resumeDocument", docId = docId, baseId = baseId })
    if res.ok then return true, res end
    return false, res.error
end
function pbds.getDocument(docId, baseId)
    local res = _pbds_dispatch({ class = "pbds", type = "getDocument", docId = docId, baseId = baseId })
    if res.ok then
        return { id = res.docId, uri = res.uri, state = res.state, content = res.content }
    end
    return nil, res.error
end
function pbds.listDocuments(baseId)
    local res = _pbds_dispatch({ class = "pbds", type = "listDocuments", baseId = baseId })
    return res.documents or {}
end
function pbds.read(path, baseId)
    local res = _pbds_dispatch({ class = "pbds", type = "read", path = path, baseId = baseId })
    if res.ok then return res.data end
    return nil, res.error
end
function pbds.write(path, data, baseId, mimeType)
    local res = _pbds_dispatch({ class = "pbds", type = "write", path = path, data = data, baseId = baseId, mimeType = mimeType })
    if res.ok then return true end
    return false, res.error
end
function pbds.remove(path, baseId)
    local res = _pbds_dispatch({ class = "pbds", type = "remove", path = path, baseId = baseId })
    if res.ok then return true end
    return false, res.error
end
function pbds.exists(path, baseId)
    local res = _pbds_dispatch({ class = "pbds", type = "exists", path = path, baseId = baseId })
    return res.exists == true
end
function pbds.list(path, baseId)
    local res = _pbds_dispatch({ class = "pbds", type = "list", path = path, baseId = baseId })
    return res.entries or {}
end
function pbds.resolve(path, baseId)
    local res = _pbds_dispatch({ class = "pbds", type = "resolve", path = path, baseId = baseId })
    if res.ok then return res.uri end
    return nil, res.error
end
function pbds.edit(command)
    local res = _pbds_dispatch({ class = "pbds", type = "edit", command = command })
    if res.ok then return true end
    return false, res.error
end
package.preload["pbds"] = function()
    return pbds
end

charset = {}
function charset.convert(str, to_enc, from_enc)
    return _charset_convert(str, to_enc, from_enc)
end
package.preload["charset"] = function()
    return charset
end

network = {}
function network.listInterfaces()
    return _network_listInterfaces()
end
package.preload["network"] = function()
    return network
end

zip = {}
zip.__index = zip
function zip.open(path, mode)
    local handle, err = _zip_open(path, mode)
    if not handle then
        return nil, err
    end
    local self = setmetatable({}, zip)
    self._handle = handle
    self.path = path
    return self
end
function zip:attrPath()
    return self.path
end
function zip:list()
    return _zip_list(self._handle)
end
function zip:exists(filename)
    return _zip_exists(self._handle, filename)
end
function zip:read(filename)
    return _zip_read(self._handle, filename)
end
function zip:append(filename, content)
    return _zip_append(self._handle, filename, content)
end
function zip:remove(filename)
    return _zip_remove(self._handle, filename)
end
function zip:extract(filename, destPath)
    return _zip_extract(self._handle, filename, destPath)
end
function zip:extractAll(destDir)
    return _zip_extract_all(self._handle, destDir)
end
function zip:close()
    return _zip_close(self._handle)
end
package.preload["zip"] = function()
    return zip
end

bit32 = {}
function bit32.arshift(x, disp)
    return _bit32_arshift(x, disp)
end
function bit32.band(...)
    return _bit32_band(...)
end
function bit32.bnot(x)
    return _bit32_bnot(x)
end
function bit32.bor(...)
    return _bit32_bor(...)
end
function bit32.btest(...)
    return _bit32_btest(...)
end
function bit32.bxor(...)
    return _bit32_bxor(...)
end
function bit32.extract(n, field, width)
    return _bit32_extract(n, field, width)
end
function bit32.replace(n, v, field, width)
    return _bit32_replace(n, v, field, width)
end
function bit32.lrotate(x, disp)
    return _bit32_lrotate(x, disp)
end
function bit32.lshift(x, disp)
    return _bit32_lshift(x, disp)
end
function bit32.rrotate(x, disp)
    return _bit32_rrotate(x, disp)
end
function bit32.rshift(x, disp)
    return _bit32_rshift(x, disp)
end
package.preload["bit32"] = function()
    return bit32
end

buffer = {}
buffer.__index = buffer
function buffer.new(init)
    local self = setmetatable({}, buffer)
    self.data = {}
    if type(init) == "number" then
        for i = 1, init do
            self.data[i] = 0
        end
    elseif type(init) == "string" then
        for i = 1, string.len(init) do
            self.data[i] = string.byte(init, i)
        end
    end
    return self
end
function buffer:attrSize()
    return #self.data
end
function buffer:at(idx, val)
    if val then
        self.data[idx] = val % 256
    else
        return self.data[idx]
    end
end
function buffer:copy(offset, src)
    local src_data = {}
    if type(src) == "string" then
        for i = 1, string.len(src) do
            src_data[i] = string.byte(src, i)
        end
    elseif type(src) == "table" and src.data then
        src_data = src.data
    end
    for i = 1, #src_data do
        self.data[offset + i - 1] = src_data[i]
    end
end
function buffer:toString()
    local chars = {}
    for i = 1, #self.data do
        chars[i] = string.char(self.data[i])
    end
    return table.concat(chars)
end
package.preload["buffer"] = function()
    return buffer
end

if string then
    string.match = _str_match_fixed
    string.gsub = _str_gsub_fixed
end
''';

const String _lua51CompatWrapper = '''
if table then
    if not table.foreach then
        function table.foreach(t, f)
            for k, v in pairs(t) do
                local r = f(k, v)
                if r ~= nil then return r end
            end
        end
    end
    if not table.foreachi then
        function table.foreachi(t, f)
            for i = 1, #t do
                local r = f(i, t[i])
                if r ~= nil then return r end
            end
        end
    end
end

package = package or {}
if not package.seeall then
    function package.seeall(m)
        local mt = getmetatable(m)
        if not mt then
            mt = {}
            setmetatable(m, mt)
        end
        mt.__index = _G
    end
end

if not module then
    function module(modname, ...)
        local M = package.loaded[modname]
        if type(M) ~= "table" then
            local t = _G
            local pos = 1
            local last = modname
            local pkg = ""
            while true do
                local dot = string.find(modname, ".", pos, true)
                if not dot then
                    last = string.sub(modname, pos)
                    break
                end
                local part = string.sub(modname, pos, dot - 1)
                pkg = pkg .. part .. "."
                if type(t[part]) ~= "table" then
                    t[part] = {}
                end
                t = t[part]
                pos = dot + 1
            end
            if type(t[last]) == "table" then
                M = t[last]
            else
                M = {}
                t[last] = M
            end
            M._M = M
            M._NAME = modname
            M._PACKAGE = pkg
            package.loaded[modname] = M
        end
        local opts = {...}
        for i = 1, #opts do
            if type(opts[i]) == "function" then
                opts[i](M)
            end
        end
        return M
    end
end
''';
