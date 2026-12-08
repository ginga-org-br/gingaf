import 'package:ginga_app/ncl_document.dart';
import 'package:test/test.dart';

void main() {
  group('NclScheduler Variable Resolution Tests', () {
    test(r'resolves $qualquerNome from matching bind role', () {
      const xml = '''
<ncl>
  <head>
    <connectorBase>
      <causalConnector id="onBeginSet">
        <connectorParam name="var"/>
        <simpleCondition role="onBegin"/>
        <simpleAction role="set" value="\$var"/>
      </causalConnector>
    </connectorBase>
  </head>
  <body>
    <port id="p1" component="m1"/>
    <media id="srcMedia" type="text/plain">
      <property name="srcProp" value="hello"/>
    </media>
    <media id="m1" type="video/mp4"/>
    <media id="dstMedia" type="text/plain">
      <property name="dstProp" value="initial"/>
    </media>
    <link xconnector="onBeginSet">
      <bind role="onBegin" component="m1"/>
      <bind role="getValue" component="srcMedia" interface="srcProp"/>
      <bind role="set" component="dstMedia" interface="dstProp">
        <bindParam name="var" value="\$getValue"/>
      </bind>
    </link>
  </body>
</ncl>
''';
      final doc = NclDocument.fromContent(xml);
      doc.start();
      expect(doc.getPropertyValue(doc.getNodeById('dstMedia')!, 'dstProp'),
          'hello');
    });

    test('resolves multiple gets and sets in a single link', () {
      const xml = '''
<ncl>
  <head>
    <connectorBase>
      <causalConnector id="onBeginSet">
        <connectorParam name="var"/>
        <simpleCondition role="onBegin"/>
        <simpleAction role="set" value="\$var" max="unbounded" qualifier="par"/>
      </causalConnector>
    </connectorBase>
  </head>
  <body>
    <port id="p1" component="m1"/>
    <media id="uSettings" type="application/x-ncl-settings">
      <property name="id" value="u1"/>
      <property name="name" value="Alice"/>
      <property name="gender" value="female"/>
      <property name="age" value="25"/>
    </media>
    <media id="m1" type="video/mp4"/>
    <media id="mUserLua" type="text/plain">
      <property name="userId" value=""/>
      <property name="userName" value=""/>
      <property name="userGender" value=""/>
      <property name="userAge" value=""/>
    </media>
    <link xconnector="onBeginSet">
      <bind role="onBegin" component="m1"/>
      <bind role="get" component="uSettings" interface="id"/>
      <bind role="get" component="uSettings" interface="name"/>
      <bind role="get" component="uSettings" interface="gender"/>
      <bind role="get" component="uSettings" interface="age"/>
      <bind role="set" component="mUserLua" interface="userId">
        <bindParam name="var" value="\$get"/>
      </bind>
      <bind role="set" component="mUserLua" interface="userName">
        <bindParam name="var" value="\$get"/>
      </bind>
      <bind role="set" component="mUserLua" interface="userGender">
        <bindParam name="var" value="\$get"/>
      </bind>
      <bind role="set" component="mUserLua" interface="userAge">
        <bindParam name="var" value="\$get"/>
      </bind>
    </link>
  </body>
</ncl>
''';
      final doc = NclDocument.fromContent(xml);
      doc.start();
      final luaNode = doc.getNodeById('mUserLua')!;
      expect(doc.getPropertyValue(luaNode, 'userId'), 'u1');
      expect(doc.getPropertyValue(luaNode, 'userName'), 'Alice');
      expect(doc.getPropertyValue(luaNode, 'userGender'), 'female');
      expect(doc.getPropertyValue(luaNode, 'userAge'), '25');
    });

    test('resolves distinct role names per property', () {
      const xml = '''
<ncl>
  <head>
    <connectorBase>
      <causalConnector id="onBeginSet">
        <connectorParam name="var"/>
        <simpleCondition role="onBegin"/>
        <simpleAction role="set" value="\$var" max="unbounded" qualifier="par"/>
      </causalConnector>
    </connectorBase>
  </head>
  <body>
    <port id="p1" component="m1"/>
    <media id="srcNode" type="text/plain">
      <property name="alpha" value="100"/>
      <property name="beta" value="200"/>
    </media>
    <media id="m1" type="video/mp4"/>
    <media id="dstNode" type="text/plain">
      <property name="propA" value="0"/>
      <property name="propB" value="0"/>
    </media>
    <link xconnector="onBeginSet">
      <bind role="onBegin" component="m1"/>
      <bind role="getAlpha" component="srcNode" interface="alpha"/>
      <bind role="getBeta" component="srcNode" interface="beta"/>
      <bind role="set" component="dstNode" interface="propA">
        <bindParam name="var" value="\$getAlpha"/>
      </bind>
      <bind role="set" component="dstNode" interface="propB">
        <bindParam name="var" value="\$getBeta"/>
      </bind>
    </link>
  </body>
</ncl>
''';
      final doc = NclDocument.fromContent(xml);
      doc.start();
      final dst = doc.getNodeById('dstNode')!;
      expect(doc.getPropertyValue(dst, 'propA'), '100');
      expect(doc.getPropertyValue(dst, 'propB'), '200');
    });

    test('does not perform attribution if variable value cannot be obtained',
        () {
      const xml = '''
<ncl>
  <head>
    <connectorBase>
      <causalConnector id="onBeginSet">
        <connectorParam name="var"/>
        <simpleCondition role="onBegin"/>
        <simpleAction role="set" value="\$var"/>
      </causalConnector>
    </connectorBase>
  </head>
  <body>
    <port id="p1" component="m1"/>
    <media id="m1" type="video/mp4"/>
    <media id="dstNode" type="text/plain">
      <property name="targetProp" value="unchanged"/>
    </media>
    <link xconnector="onBeginSet">
      <bind role="onBegin" component="m1"/>
      <bind role="set" component="dstNode" interface="targetProp">
        <bindParam name="var" value="\$missingRole"/>
      </bind>
    </link>
  </body>
</ncl>
''';
      final doc = NclDocument.fromContent(xml);
      doc.start();
      final dst = doc.getNodeById('dstNode')!;
      expect(doc.getPropertyValue(dst, 'targetProp'), 'unchanged');
    });

    test('resolves variable in onSelection trigger', () {
      const xml = '''
<ncl>
  <head>
    <connectorBase>
      <causalConnector id="onSelectSet">
        <connectorParam name="var"/>
        <simpleCondition role="onSelection"/>
        <simpleAction role="set" value="\$var"/>
      </causalConnector>
    </connectorBase>
  </head>
  <body>
    <port id="p1" component="mBtn"/>
    <media id="mBtn" type="image/png"/>
    <media id="source" type="text/plain">
      <property name="val" value="active"/>
    </media>
    <media id="target" type="text/plain">
      <property name="status" value="idle"/>
    </media>
    <link xconnector="onSelectSet">
      <bind role="onSelection" component="mBtn"/>
      <bind role="getValue" component="source" interface="val"/>
      <bind role="set" component="target" interface="status">
        <bindParam name="var" value="\$getValue"/>
      </bind>
    </link>
  </body>
</ncl>
''';
      final doc = NclDocument.fromContent(xml);
      doc.start();
      final targetNode = doc.getNodeById('target')!;
      expect(doc.getPropertyValue(targetNode, 'status'), 'idle');
      doc.triggerSelection('mBtn', 'ENTER');
      doc.tick(0);
      expect(doc.getPropertyValue(targetNode, 'status'), 'active');
    });
  });

  group('NclScheduler Connector Expressions, LinkParam, and Timing Tests', () {
    test('evaluates compoundStatement with operator and isNegated', () {
      String buildXml(String aVal, String bVal) => '''
<ncl>
  <head>
    <connectorBase>
      <causalConnector id="onBeginNotBoth">
        <compoundCondition operator="and">
          <simpleCondition role="onBegin"/>
          <compoundStatement operator="and" isNegated="true">
            <assessmentStatement comparator="eq">
              <attributeAssessment role="checkA" attributeType="nodeProperty" eventType="attribution"/>
              <valueAssessment value="yes"/>
            </assessmentStatement>
            <assessmentStatement comparator="eq">
              <attributeAssessment role="checkB" attributeType="nodeProperty" eventType="attribution"/>
              <valueAssessment value="yes"/>
            </assessmentStatement>
          </compoundStatement>
        </compoundCondition>
        <simpleAction role="start"/>
      </causalConnector>
    </connectorBase>
  </head>
  <body>
    <port id="p1" component="m1"/>
    <media id="m1" type="text/plain">
      <property name="a" value="$aVal"/>
      <property name="b" value="$bVal"/>
    </media>
    <media id="m2" type="text/plain"/>
    <link xconnector="onBeginNotBoth">
      <bind role="onBegin" component="m1"/>
      <bind role="checkA" component="m1" interface="a"/>
      <bind role="checkB" component="m1" interface="b"/>
      <bind role="start" component="m2"/>
    </link>
  </body>
</ncl>
''';

      final blockedDoc = NclDocument.fromContent(buildXml('yes', 'yes'));
      blockedDoc.start();
      expect(
        blockedDoc.getNodeById('m2')!.getMainState(),
        NclStateType.sleeping,
      );

      final allowedDoc = NclDocument.fromContent(buildXml('yes', 'no'));
      allowedDoc.start();
      expect(
        allowedDoc.getNodeById('m2')!.getMainState(),
        NclStateType.occurring,
      );
    });

    test('evaluates two-attribute assessmentStatement with optional offset',
        () {
      String buildXml(String leftVal, String rightVal) => '''
<ncl>
  <head>
    <connectorBase>
      <causalConnector id="onBeginCompareTwoAttrs">
        <compoundCondition operator="and">
          <simpleCondition role="onBegin"/>
          <assessmentStatement comparator="eq">
            <attributeAssessment role="lhs" attributeType="nodeProperty" eventType="attribution" offset="1"/>
            <attributeAssessment role="rhs" attributeType="nodeProperty" eventType="attribution"/>
          </assessmentStatement>
        </compoundCondition>
        <simpleAction role="start"/>
      </causalConnector>
    </connectorBase>
  </head>
  <body>
    <port id="p1" component="m1"/>
    <media id="m1" type="text/plain">
      <property name="score" value="$leftVal"/>
    </media>
    <media id="mRef" type="text/plain">
      <property name="target" value="$rightVal"/>
    </media>
    <media id="mReward" type="text/plain"/>
    <link xconnector="onBeginCompareTwoAttrs">
      <bind role="onBegin" component="m1"/>
      <bind role="lhs" component="m1" interface="score"/>
      <bind role="rhs" component="mRef" interface="target"/>
      <bind role="start" component="mReward"/>
    </link>
  </body>
</ncl>
''';

      final mismatchDoc = NclDocument.fromContent(buildXml('3', '5'));
      mismatchDoc.start();
      expect(
        mismatchDoc.getNodeById('mReward')!.getMainState(),
        NclStateType.sleeping,
      );

      final matchDoc = NclDocument.fromContent(buildXml('4', '5'));
      matchDoc.start();
      expect(
        matchDoc.getNodeById('mReward')!.getMainState(),
        NclStateType.occurring,
      );
    });

    test(
        'resolves linkParam for valueAssessment, set value, keyCode, and duration',
        () {
      const xml = '''
<ncl>
  <head>
    <connectorBase>
      <causalConnector id="onKeyCheckAndSet">
        <connectorParam name="btn"/>
        <connectorParam name="expected"/>
        <connectorParam name="nextVal"/>
        <connectorParam name="dur"/>
        <compoundCondition operator="and">
          <simpleCondition role="onSelection" key="\$btn"/>
          <assessmentStatement comparator="eq">
            <attributeAssessment role="check" attributeType="nodeProperty" eventType="attribution"/>
            <valueAssessment value="\$expected"/>
          </assessmentStatement>
        </compoundCondition>
        <simpleAction role="set" value="\$nextVal" duration="\$dur"/>
      </causalConnector>
    </connectorBase>
  </head>
  <body>
    <port id="p1" component="m1"/>
    <media id="m1" type="text/plain">
      <property name="mode" value="ready"/>
      <property name="status" value="idle"/>
    </media>
    <link xconnector="onKeyCheckAndSet">
      <linkParam name="btn" value="RED"/>
      <linkParam name="expected" value="ready"/>
      <linkParam name="nextVal" value="done"/>
      <linkParam name="dur" value="1s"/>
      <bind role="onSelection" component="m1"/>
      <bind role="check" component="m1" interface="mode"/>
      <bind role="set" component="m1" interface="status"/>
    </link>
  </body>
</ncl>
''';
      final doc = NclDocument.fromContent(xml);
      doc.start();
      final m1 = doc.getNodeById('m1')!;

      doc.triggerSelection('m1', 'BLUE');
      doc.tick(1000);
      expect(doc.getPropertyValue(m1, 'status'), 'idle');

      doc.triggerSelection('m1', 'RED');
      doc.tick(500);
      expect(doc.getPropertyValue(m1, 'status'), 'idle');

      doc.tick(500);
      expect(doc.getPropertyValue(m1, 'status'), 'done');
    });

    test(
        'schedules literal simpleAction delay, custom \$param delay via linkParam, and repeat/repeatDelay',
        () {
      const xml = '''
<ncl>
  <head>
    <connectorBase>
      <causalConnector id="onBeginLiteralDelay">
        <simpleCondition role="onBegin"/>
        <simpleAction role="start" delay="2s"/>
      </causalConnector>
      <causalConnector id="onBeginCustomDelay">
        <connectorParam name="wait"/>
        <simpleCondition role="onBegin"/>
        <simpleAction role="start" delay="\$wait"/>
      </causalConnector>
      <causalConnector id="onBeginRepeatStart">
        <simpleCondition role="onBegin"/>
        <simpleAction role="start" delay="500ms" repeat="3" repeatDelay="1s"/>
      </causalConnector>
    </connectorBase>
  </head>
  <body>
    <port id="p1" component="m1"/>
    <media id="m1" type="text/plain"/>
    <media id="mLiteral" type="text/plain"/>
    <media id="mCustom" type="text/plain"/>
    <media id="mPulse" type="text/plain">
      <property name="explicitDur" value="400ms"/>
    </media>
    <link xconnector="onBeginLiteralDelay">
      <bind role="onBegin" component="m1"/>
      <bind role="start" component="mLiteral"/>
    </link>
    <link xconnector="onBeginCustomDelay">
      <linkParam name="wait" value="1500ms"/>
      <bind role="onBegin" component="m1"/>
      <bind role="start" component="mCustom"/>
    </link>
    <link xconnector="onBeginRepeatStart">
      <bind role="onBegin" component="m1"/>
      <bind role="start" component="mPulse"/>
    </link>
  </body>
</ncl>
''';
      final doc = NclDocument.fromContent(xml);
      doc.start();

      final mLiteral = doc.getNodeById('mLiteral')!;
      final mCustom = doc.getNodeById('mCustom')!;
      final mPulse = doc.getNodeById('mPulse')!;

      expect(mLiteral.getMainState(), NclStateType.sleeping);
      expect(mCustom.getMainState(), NclStateType.sleeping);
      expect(mPulse.getMainState(), NclStateType.sleeping);

      doc.tick(500);
      expect(mPulse.getMainState(), NclStateType.occurring);
      expect(mCustom.getMainState(), NclStateType.sleeping);
      expect(mLiteral.getMainState(), NclStateType.sleeping);

      doc.tick(400);
      expect(mPulse.getMainState(), NclStateType.sleeping);

      doc.tick(600);
      expect(mCustom.getMainState(), NclStateType.occurring);
      expect(mPulse.getMainState(), NclStateType.occurring);
      expect(mLiteral.getMainState(), NclStateType.sleeping);

      doc.tick(400);
      expect(mPulse.getMainState(), NclStateType.sleeping);

      doc.tick(100);
      expect(mLiteral.getMainState(), NclStateType.occurring);

      doc.tick(500);
      expect(mPulse.getMainState(), NclStateType.occurring);

      doc.tick(400);
      expect(mPulse.getMainState(), NclStateType.sleeping);

      doc.tick(1000);
      expect(mPulse.getMainState(), NclStateType.sleeping);
    });
  });
}
