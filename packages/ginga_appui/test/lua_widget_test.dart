import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ginga_appui/ncl_widget.dart';

void main() {
  final sharedAssets = {
    'test.ncl': '''
<ncl>
  <body>
    <port id="init" component="lua_media"/>
    <media id="lua_media" src="test.lua"/>
  </body>
</ncl>
''',
    'test.lua': '''
local c = canvas.new("test")
c:attrColor("red")
c:drawRect("fill", 0, 0, 50, 50)
c:attrColor("blue")
c:drawRect("frame", 60, 60, 40, 40)
c:attrColor(0, 255, 0, 255)
c:drawRect("fill", 110, 110, 20, 20)
''',
  };

  testWidgets('NCL Integration Mounting Verification',
      (WidgetTester tester) async {
    final gingacc = GingaCC();
    await tester.pumpWidget(
      MaterialApp(
        home: NclWidget.fromContent(
          sharedAssets['test.ncl']!,
          src: 'test.ncl',
          virtualFiles: {
            'test.lua': sharedAssets['test.lua']!,
          },
          gingacc: gingacc,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(NclWidget), findsOneWidget);
  });

  group('LuaWidget Standalone Unit Tests', () {
    testWidgets('LuaWidget should process multiple drawing commands',
        (WidgetTester tester) async {
      final gingacc = GingaCC();
      await tester.pumpWidget(
        MaterialApp(
          home: LuaWidget.fromContent(
            sharedAssets['test.lua']!,
            src: 'test.lua',
            gingacc: gingacc,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final state = tester.state<LuaWidgetState>(find.byType(LuaWidget));

      final commands = state.canvasState.commands;
      expect(commands.length, 3);
      expect(commands[0].paint.color, const Color(0xFFFF0000));
      expect(commands[1].paint.color, const Color(0xFF0000FF));
      expect(commands[2].paint.color, const Color(0xFF00FF00));
    });

    testWidgets(
        'LuaWidget supports strict ABNT color names and rejects non-ABNT names',
        (WidgetTester tester) async {
      const luaScript = '''
local colors = {
  "white", "black", "silver", "gray",
  "red", "maroon", "fuchsia", "purple",
  "lime", "green", "yellow", "olive",
  "blue", "navy", "aqua", "teal", "clear"
}
for i, name in ipairs(colors) do
  canvas:attrColor(name)
  canvas:drawRect("fill", i * 5, 0, 4, 4)
end

local invalid = {"orange", "pink", "magenta", "cyan", "grey", "lightGray", "darkGray", "TEAL"}
for _, bad in ipairs(invalid) do
  assert(not pcall(canvas.attrColor, canvas, bad), "expected rejection for " .. bad)
end

canvas:flush()
''';
      await tester.pumpWidget(
        MaterialApp(
          home: LuaWidget.fromContent(
            luaScript,
            src: 'colors.lua',
            gingacc: GingaCC(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final state = tester.state<LuaWidgetState>(find.byType(LuaWidget));
      final rects =
          state.canvasState.commands.whereType<DrawRectCommand>().toList();
      expect(rects.length, equals(17));
      const expected = <int>[
        0xFFFFFFFF,
        0xFF000000,
        0xFFC0C0C0,
        0xFF808080,
        0xFFFF0000,
        0xFF800000,
        0xFFFF00FF,
        0xFF800080,
        0xFF00FF00,
        0xFF008000,
        0xFFFFFF00,
        0xFF808000,
        0xFF0000FF,
        0xFF000080,
        0xFF00FFFF,
        0xFF008080,
        0x00000000,
      ];
      for (var i = 0; i < expected.length; i++) {
        expect(
          rects[i].paint.color.toARGB32(),
          equals(expected[i]),
          reason: 'index $i',
        );
      }
    });

    testWidgets(
        'examples/lua/zip_list/main.ncl opens web zip and navigates entries',
        (WidgetTester tester) async {
      final candidateRoot = File('examples/lua/zip_list/main.ncl');
      final examplePath = candidateRoot.existsSync()
          ? candidateRoot.path
          : '../../examples/lua/zip_list/main.ncl';
      const webZipUrl =
          'https://raw.githubusercontent.com/Stuk/jszip/main/test/ref/all.zip';
      const allZipBase64 =
          'UEsDBAoDAAAAAJxs8Trj5ZWwDAAAAAwAAAAJAAAASGVsbG8udHh0SGVsbG8gV29ybGQK'
          'UEsDBAoDAAAAALFs8ToAAAAAAAAAAAAAAAAHAAAAaW1hZ2VzL1BLAwQKAwAAAAAVZ+o6'
          'PD/riikAAAApAAAAEAAAAGltYWdlcy9zbWlsZS5naWZHSUY4N2EFAAUAgAIAAAAA/94A'
          'LAAAAAAFAAUAAAIIjA+RZ6sKUgEAO1BLAQIUAwoDAAAAAJxs8Trj5ZWwDAAAAAwAAAAJ'
          'AAAAAAAAAAAAIICkgQAAAABIZWxsby50eHRQSwECFAMKAwAAAACxbPE6AAAAAAAAAAAA'
          'AAAABwAAAAAAAAAAABCA7UEzAAAAaW1hZ2VzL1BLAQIUAwoDAAAAABVn6jo8P+uKKQAA'
          'ACkAAAAQAAAAAAAAAAAAIICkgVgAAABpbWFnZXMvc21pbGUuZ2lmUEsFBgAAAAADAAMA'
          'qgAAAK8AAAAAAA==';
      final gingacc = GingaCC();
      gingacc.getAppContext(
        appContextId: examplePath,
        virtualFiles: {
          webZipUrl: 'data:application/zip;base64,$allZipBase64',
        },
      );
      addTearDown(() {
        gingacc.removeAppContext(examplePath);
      });
      final nclKey = GlobalKey<NclWidgetState>();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NclWidget(
              key: nclKey,
              src: examplePath,
              gingacc: gingacc,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      final luaState = tester.state<LuaWidgetState>(find.byType(LuaWidget));
      final initialTexts = luaState.canvasState.commands
          .whereType<DrawTextRectCommand>()
          .map((c) => c.text)
          .toList();
      expect(
        initialTexts.any((t) => t.contains('(2 files)')),
        isTrue,
      );
      expect(initialTexts, contains('Hello.txt'));
      expect(initialTexts, contains('images/smile.gif'));
      expect(
        initialTexts.any((t) => t.contains('Hello World')),
        isTrue,
      );

      nclKey.currentState!.handleKeyPress('CURSOR_DOWN');
      await tester.pump(const Duration(milliseconds: 50));

      final nextTexts = luaState.canvasState.commands
          .whereType<DrawTextRectCommand>()
          .map((c) => c.text)
          .toList();
      expect(
        nextTexts.any((t) => t.contains('[Binary content: 41 bytes]')),
        isTrue,
      );
    });

    testWidgets('canvas compose applies attrScale factors from source canvas',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: LuaWidget.fromContent(
              '''
              local w, h = canvas:attrSize()
              local img = canvas:new('bg.png')
              img:attrCrop(0, 0, 640, 480)
              img:attrScale(w / 640, h / 480)
              canvas:compose(10 * (w / 640), 20 * (h / 480), img)
              canvas:flush()
              ''',
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      final luaState = tester.state<LuaWidgetState>(find.byType(LuaWidget));
      final composeCmd = luaState.canvasState.commands
          .whereType<DrawComposeCommand>()
          .first;
      expect(composeCmd.imagePath, equals('bg.png'));
      expect(composeCmd.dx, equals(20.0));
      expect(composeCmd.dy, equals(30.0));
      expect(composeCmd.sw, equals(640.0));
      expect(composeCmd.sh, equals(480.0));
      expect(composeCmd.scaleX, equals(2.0));
      expect(composeCmd.scaleY, equals(1.5));
    });
  });
}
