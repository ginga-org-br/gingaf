<ncl id="sportsApp" xmlns="http://www.ncl.org.br/NCL3.0/EDTV">
<head>
  <regionBase>
    <region id="videoPlane" left="0%" top="0%" width="72%" height="80%" zIndex="1" />
    <region id="telemetryRail" right="0%" top="0%" width="28%" height="100%" rows="5" scroll="vertical" bufferSlots="2" zIndex="2" />
    <region id="cameraBar" left="0%" bottom="0%" width="72%" height="20%" columns="4" scroll="horizontal" bufferSlots="2" zIndex="2" />
  </regionBase>
  <transitionBase>
    <transition id="tReuseFade" type="fade" subtype="crossfade" dur="0.2s" />
    <transition id="tSlideH" type="pushWipe" subtype="fromRight" dur="0.15s" />
    <transition id="tSlideV" type="pushWipe" subtype="fromBottom" dur="0.15s" />
  </transitionBase>
  <descriptorBase>
    <descriptor id="vidDesc" region="videoPlane" transIn="tReuseFade" transOut="tReuseFade" />
    <descriptor id="statDesc" region="telemetryRail" transIn="tSlideV" transOut="tSlideV" />
    <descriptor id="camDesc" region="cameraBar" focusBorderColor="white" focusBorderWidth="2" transIn="tSlideH" transOut="tSlideH" />
  </descriptorBase>
  <connectorBase>
    <causalConnector id="onSelectionStart">
      <simpleCondition role="onSelection" />
      <simpleAction role="start" />
    </causalConnector>
  </connectorBase>
</head>
<body>
  <port id="pSports" component="sportsCtx" />
  <media id="settings" type="application/x-ginga-settings">
    <property name="service.currentKeyMaster" value="sportsCtx" />
  </media>
  <context id="sportsCtx" data-binding="sports_overlay.lua" updatePolicy="3s">
    <port id="pVid" component="mainMatch" />
    <port id="pStat" component="statItem" />
    <port id="pCam" component="camThumbnail" />
    <media id="mainMatch" src="{cameras[focusColumn].video}" descriptor="vidDesc" type="video/mp4" />
    <media id="statItem" src="data:text/plain,{stats[row].value}" descriptor="statDesc" type="text/plain" />
    <media id="camThumbnail" src="{cameras[column].preview}" descriptor="camDesc" type="image/png" />
    <link id="lnSelect" xconnector="onSelectionStart">
      <bind role="onSelection" component="camThumbnail" />
      <bind role="start" component="mainMatch" />
    </link>
  </context>
</body>
</ncl>
