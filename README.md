# gingaf

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](./LICENSE)
[![Documentation](https://img.shields.io/badge/docs-ginga.org.br-blue.svg)](https://ginga-org-br.github.io/gingaf/docs)

`gingaf` is a multi-platform implementation (desktop, mobile, jsDelivr, Node.js) of the Ginga TV middleware. You can use the hosted [ginga.org.br/gingaf/playground](https://ginga.org.br/gingaf/playground) for web development or the Visual Studio Code extension [ginga-code](https://github.com/ginga-org-br/ginga-code) for desktop development.

## Architecture

The repository is organized as a monorepo: the root directory contains the Flutter host application, alongside `packages/gingacc` (configuration, users, and CCWS), `packages/ginga_app` (headless execution engine), `packages/ginga_appui` (visual widgets),  `packages/playground` (built-in editor, catalog, LSP, and DAP), and `js` (`@ginga-org-br/gingaf` jsDelivr and Node.js distribution package).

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

`gingaf` accepts a single launch target across Desktop CLI, Web GET (`?app=...`), Mobile Intent/deep-links, and `--dart-define`: either an **`app`** value (a local/catalog file path or full HTTP/HTTPS URL, automatically loading a sibling `ginga_config.json` if present) or a self-contained JSON5 **`config`** (inline `{...}`, `.json`/`.json5` file, URL, or `data:` URI). When passing `config`, specify `app` (path or URL) inside the JSON5 object.

| Param | Description | Entry Point |
| :--- | :--- | :--- |
| `mode`<br>`appWithCcws` *(default)* | Embedded CCWS server (`127.0.0.1:44642` on Native; in-page `postMessage` on Web). **SSDP:** `ANNOUNCE` (UDP `1900`) on Native; none on Web. | **Native:** `gingaf examples/video.ncl`, `gingaf <url>`, or `gingaf '{mode: "appWithCcws", app: "examples/video.ncl"}'`<br>**Web:** `?app=video.ncl` or `?app=<url>` |
| `mode`<br>`ccwsOnly` | Headless CCWS server (`0.0.0.0:44642`, optional `testbedMqtt`). **SSDP:** `ANNOUNCE` (UDP `1900`). | **Native:** `gingaf '{mode: "ccwsOnly", port: 44642, ssdpPort: 1900, testbedMqtt: true}'` |
| `mode`<br>`appOnly` | App client (state & control via `ccwsUrl`). **SSDP:** `M-SEARCH` on Native (or via `discoveryUrl` on Web) when `ccwsUrl` is omitted. | **Native:** `gingaf '{mode: "appOnly", app: "<url>", ccwsUrl: "http://localhost:44642"}'`<br>**Web:** `?config={mode: 'appOnly', app: '<url>', ccwsUrl: 'http://localhost:44642'}` |
| `mode`<br>`remoteDevice` | Companion client (`/tv3/remote-device` + WS) for `application/x-ginga-ncl`, `text/html`, and `application/x-ncl360`. **SSDP:** `M-SEARCH` on Native (or via `discoveryUrl` on Web) when `ccwsUrl` is omitted. | **Native:** `gingaf '{mode: "remoteDevice", remoteDevice: "ncl-360-vr"}'`<br>**Web:** `?config={mode: 'remoteDevice', remoteDevice: 'ncl-360-vr', discoveryUrl: 'http://localhost:44643'}` |
| `mode`<br>`discoveryOnly` | Discovery service (reads `/manifest`). **SSDP:** `M-SEARCH` (UDP `1900`). | **Native:** `gingaf '{mode: "discoveryOnly", port: 44643, ssdpPort: 1900}'` |
| `playground`<br>`true` / `false` | Opens the built-in IDE, example catalog, and live preview alongside the player (`appWithCcws` / `appOnly`). | **Native:** `gingaf '{playground: true, app: "examples/video.ncl"}'`<br>**Web:** `/playground/`, `/playground/?app=<url>`, or `?config={playground: true}` |
| `controls`<br>`full` / `playOnly` / `none` | Controls top bar actions (`full` default, `playOnly` for Play/Stop only beside title, `none` to hide top bar). | **Native:** `gingaf '{playground: true, controls: "playOnly", app: "<url>"}'`<br>**Web:** `/playground/?config={controls: 'playOnly', app: '<url>'}` |
| `remoteDevicesEmbedded`<br>`ncl-*`, `html-*` | Embedded in-page companion views without CCWS (`ncl-*` opens `NclApp`, `html-*` opens `HtmlApp`). | **Native:** `gingaf '{app: "<url>", remoteDevicesEmbedded: ["ncl-360-vr", "html-accessibility"]}'`<br>**Web:** `?config={app: '<url>', remoteDevicesEmbedded: ['ncl-360-vr', 'html-accessibility']}` |
| `overlay`<br>`true` / `false` | Transparent background for broadcast/AoP compositing (`appWithCcws` / `appOnly`). | **Web:** `?config={app: '<url>', overlay: true}` |
