# gingaf

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](./LICENSE)
[![Documentation](https://img.shields.io/badge/docs-ginga.org.br-blue.svg)](https://ginga-org-br.github.io/gingaf/docs)

`gingaf` is an MIT-licensed, multi-platform implementation of the interactive TV middleware Ginga standardised by ITU-T and SBTVD.

You can use `gingaf` to develop Ginga applications on the web or desktop using the its `ginga-playground` (hosted at [ginga.org.br/gingaf/playground](https://ginga.org.br/gingaf/playground)), or on desktop with the Visual Studio Code extension [ginga-code](https://github.com/ginga-org-br/ginga-code).

## Architecture

The repository is organized as a monorepo: the root directory contains the Flutter host application, alongside `packages/gingacc` (configuration, users, and CCWS), `packages/ginga_app` (NCL headless execution engine), `packages/ginga_appui` (NCL and visual widgets), `packages/plugins` (media and rule plugins), `packages/playground` (built-in editor, catalog, LSP, and DAP), `packages/testbed_mqtt` (opt-in testbed MQTT telemetry bridge), and `node` (npm distribution package).

<img src="dartdoc/architecture.svg" width="480">

## Selected Applications

<table>
  <tbody>
    <tr>
      <td align="center" width="50%">
        <img src="https://alanlivio.github.io/paper-webmedia26-gingaf/slides/assets/gifs/video.ncl.gif" /><br />
        NCL with basic links (<a href="https://ginga.org.br/gingaf/playground/?app=video.ncl">video.ncl</a>)
      </td>
      <td align="center" width="50%">
        <img src="https://alanlivio.github.io/paper-webmedia26-gingaf/slides/assets/gifs/video_grid.ncl.gif" /><br />
        NCL with videos grid (<a href="https://ginga.org.br/gingaf/playground/?app=video_grid.ncl">video_grid.ncl</a>)
      </td>
    </tr>
    <tr>
      <td align="center" width="50%">
        <img src="https://alanlivio.github.io/paper-webmedia26-gingaf/slides/assets/gifs/emb_ncl.ncl.gif" /><br />
        NCL embedded with NCL (<a href="https://ginga.org.br/gingaf/playground/?app=emb_ncl.ncl">emb_ncl.ncl</a>)
      </td>
      <td align="center" width="50%">
        <img src="https://alanlivio.github.io/paper-webmedia26-gingaf/slides/assets/gifs/focus_nav.ncl.gif" /><br />
        NCL with focus navigation and selection (<a href="https://ginga.org.br/gingaf/playground/?app=focus_nav.ncl">focus_nav.ncl</a>)
      </td>
    </tr>
    <tr>
      <td align="center" width="50%">
        <img src="https://alanlivio.github.io/paper-webmedia26-gingaf/slides/assets/gifs/lua_canvas.ncl.gif" /><br />
        NCL with lua canvas drawing and keys (<a href="https://ginga.org.br/gingaf/playground/?app=lua_canvas.ncl">lua_canvas.ncl</a>)
      </td>
      <td align="center" width="50%">
        <img src="https://alanlivio.github.io/paper-webmedia26-gingaf/slides/assets/gifs/current_service.html.gif" /><br />
        HTML with CCWS /current-service/ (<a href="https://ginga.org.br/gingaf/playground/?app=current_service.html">current_service.html</a>)
      </td>
    </tr>
    <tr>
      <td align="center" width="50%">
        <img src="https://alanlivio.github.io/paper-webmedia26-gingaf/slides/assets/gifs/emb_html.ncl.gif" /><br />
        NCL with embedded HTML document (<a href="https://ginga.org.br/gingaf/playground/?app=emb_html.ncl">emb_html.ncl</a>)
      </td>
      <td align="center" width="50%">
        <img src="https://raw.githubusercontent.com/alanlivio/paper-webmedia26-gingaf/main/slides/assets/gifs/multiuser_profile.gif" /><br />
        NCL with multi-user profile switching and targeted advertising (<a href="https://ginga.org.br/gingaf/playground/?app=multiuser_profile/main.ncl">multiuser_profile/main.ncl</a>)
      </td>
    </tr>
  </tbody>
</table>

## Multi-platform Demos

<table>
  <tbody>
    <tr>
      <td align="center" width="50%">
        <img src="https://alanlivio.github.io/paper-webmedia26-gingaf/assets/gifs/windows.gif" /><br />
        Windows
      </td>
      <td align="center" width="50%">
        <img src="https://alanlivio.github.io/paper-webmedia26-gingaf/assets/gifs/android.gif" /><br />
        Android
      </td>
    </tr>
    <tr>
      <td align="center" width="50%">
        <img src="https://alanlivio.github.io/paper-webmedia26-gingaf/assets/gifs/chrome.gif" /><br />
        Chrome
      </td>
      <td align="center" width="50%">
        <img src="https://alanlivio.github.io/paper-webmedia26-gingaf/assets/gifs/cli.gif" /><br />
        CLI (headless execution)
      </td>
    </tr>
    <tr>
      <td align="center" width="50%">
        <img src="https://alanlivio.github.io/paper-webmedia26-ecosystem/assets/gifs/playground-desktop.gif" /><br />
        Playground (Desktop)
      </td>
      <td align="center" width="50%">
        <img src="https://alanlivio.github.io/paper-webmedia26-ecosystem/assets/gifs/playground-web.gif" /><br />
        Playground (Web)
      </td>
    </tr>
  </tbody>
</table>

## Launch application from Visual Studio Code

<img src="https://alanlivio.github.io/paper-webmedia26-ecosystem/slides/assets/gifs/vscode-launch.gif">

## Usage

`gingaf` accepts a single launch target across Desktop CLI, Web GET (`?app=...`), Mobile Intent/deep-links, and `--dart-define`: either an **`app`** value — which accepts a local/catalog file path or a full HTTP/HTTPS URL (for example, `?app=https://raw.githubusercontent.com/ginga-org-br/gingaf/refs/heads/main/examples/video.ncl`) and automatically loads a sibling `ginga_config.json` if present — or a self-contained JSON5 **`config`** (inline `{...}`, `.json`/`.json5` file, URL, or `data:` URI). When passing `config`, specify `app` (path or URL) inside the JSON5 object.

### `mode` Config

<table>
  <thead>
    <tr>
      <th>Value</th>
      <th>Platform</th>
      <th>Description</th>
      <th>SSDP Role</th>
      <th>Entry Point</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td rowspan="2"><code>appWithCcws</code> <em>(default)</em></td>
      <td>Native</td>
      <td>Embedded server (<code>127.0.0.1:44642</code>)</td>
      <td><strong>SSDP ANNOUNCE</strong> (UDP <code>1900</code>)</td>
      <td><code>gingaf examples/video.ncl</code>, <code>gingaf &lt;ncl_url&gt;</code>, or <code>gingaf '{mode:"appWithCcws",app:"examples/video.ncl"}'</code></td>
    </tr>
    <tr>
      <td>Web</td>
      <td>Embedded server (in-page <code>postMessage</code>)</td>
      <td>None</td>
      <td><code>index.html?app=video.ncl</code> or <code>index.html?app=&lt;ncl_url&gt;</code></td>
    </tr>
    <tr>
      <td><code>ccwsOnly</code></td>
      <td>Native</td>
      <td>Headless server (<code>0.0.0.0:44642</code>, optional <code>testbedMqtt</code>)</td>
      <td><strong>SSDP ANNOUNCE</strong> (UDP <code>1900</code>)</td>
      <td><code>gingaf '{mode:"ccwsOnly",port:44642,ssdpPort:1900,testbedMqtt:true}'</code></td>
    </tr>
    <tr>
      <td rowspan="2"><code>appOnly</code></td>
      <td>Native</td>
      <td rowspan="2">App client (state &amp; control via <code>ccwsUrl</code>)</td>
      <td><strong>SSDP M-SEARCH</strong> (if <code>ccwsUrl</code> omitted)</td>
      <td><code>gingaf '{mode:"appOnly",app:"&lt;ncl_url&gt;",ccwsUrl:"http://localhost:44642"}'</code></td>
    </tr>
    <tr>
      <td>Web</td>
      <td><strong>SSDP M-SEARCH</strong> via <code>discoveryUrl</code> (if <code>ccwsUrl</code> omitted)</td>
      <td><code>index.html?config={mode:'appOnly',app:'&lt;ncl_url&gt;',ccwsUrl:'http://localhost:44642'}</code></td>
    </tr>
    <tr>
      <td rowspan="2"><code>remoteDevice</code></td>
      <td>Native</td>
      <td rowspan="2">Companion client (<code>/tv3/remote-device</code> + WS) offering rendering for MIME types <code>application/x-ginga-ncl</code>, <code>text/html</code>, and <code>application/x-ncl360</code>.</td>
      <td><strong>SSDP M-SEARCH</strong> (if <code>ccwsUrl</code> omitted)</td>
      <td><code>gingaf '{mode:"remoteDevice",remoteDevice:"ncl-360-vr"}'</code></td>
    </tr>
    <tr>
      <td>Web</td>
      <td><strong>SSDP M-SEARCH</strong> via <code>discoveryUrl</code> (if <code>ccwsUrl</code> omitted)</td>
      <td><code>index.html?config={mode:'remoteDevice',remoteDevice:'ncl-360-vr',discoveryUrl:'http://localhost:44643'}</code></td>
    </tr>
    <tr>
      <td><code>discoveryOnly</code></td>
      <td>Native</td>
      <td>Discovery service (reads <code>/manifest</code>)</td>
      <td><strong>SSDP M-SEARCH</strong> (UDP <code>1900</code>)</td>
      <td><code>gingaf '{mode:"discoveryOnly",port:44643,ssdpPort:1900}'</code></td>
    </tr>
  </tbody>
</table>

### Config Options for `appWithCcws` and `appOnly` Modes

<table>
  <thead>
    <tr>
      <th>Value</th>
      <th>Platform</th>
      <th>Description</th>
      <th>Entry Point</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <th colspan="4" align="left"><code>playground</code></th>
    </tr>
    <tr>
      <td rowspan="2"><code>true/false</code></td>
      <td>Native</td>
      <td rowspan="2">Opens the built-in IDE, example catalog, and live preview alongside the player.</td>
      <td><code>gingaf '{playground:true,app:"examples/video.ncl"}'</code></td>
    </tr>
    <tr>
      <td>Web</td>
      <td><code>/playground/</code>, <code>/playground/?app=&lt;path_or_url&gt;</code>, or <code>index.html?config={playground:true}</code></td>
    </tr>
    <tr>
      <th colspan="4" align="left"><code>remoteDevicesEmbedded</code></th>
    </tr>
    <tr>
      <td rowspan="2"><code>ncl-*</code>, <code>html-*</code></td>
      <td>Native</td>
      <td rowspan="2">Launches embedded in-page companion views directly inside the player (no CCWS is used): <code>ncl-*</code> opens an <code>NclApp</code> and <code>html-*</code> opens an <code>HtmlApp</code> delivered from the main app.</td>
      <td><code>gingaf '{app:"&lt;ncl_url&gt;",remoteDevicesEmbedded:["ncl-360-vr","html-accessibility"]}'</code></td>
    </tr>
    <tr>
      <td>Web</td>
      <td><code>index.html?config={app:'&lt;ncl_url&gt;',remoteDevicesEmbedded:['ncl-360-vr','html-accessibility']}</code></td>
    </tr>
    <tr>
      <th colspan="4" align="left"><code>overlay</code></th>
    </tr>
    <tr>
      <td><code>true/false</code></td>
      <td>Web</td>
      <td>Renders the player with a transparent background for broadcast/AoP compositing.</td>
      <td><code>index.html?config={app:'&lt;ncl_url&gt;',overlay:true}</code></td>
    </tr>
  </tbody>
</table>
