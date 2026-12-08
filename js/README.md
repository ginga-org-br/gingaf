# @ginga-org-br/gingaf JavaScript Package

[![](https://img.shields.io/badge/License-MIT-yellow.svg)](../LICENSE)

JavaScript and TypeScript entry points for the `@ginga-org-br/gingaf` npm and jsDelivr package.

## Entry Points

The package provides two separate entry points targeting different runtimes and module formats:

- **`browser/gingaf.ts` (`dist/gingaf.js`, `dist/gingaf.min.js`, `dist/gingaf.mjs`)**: Browser IIFE and ESM loader for `<script>` tags, jsDelivr CDN, and browser bundlers. It uses browser DOM APIs (`window`, `document`, `customElements`, `_flutter.loader`) to boot the Flutter Web runtime directly into a container element (loading CanvasKit from Google CDN) or via an optional iframe (`playerUrl`), with zero Node.js dependencies.
- **`node/index.ts` (`dist/node/index.js`)**: Node.js CommonJS module for server-side applications. It imports `fs`, `path`, and `express` to serve the staged Flutter Web runtime (`dist/web/`) and loader scripts from disk as Express middleware (`gingafMiddleware`, `createApp`, `startServer`, `getAssetsPath`).

### Why the Filenames Differ

Because the browser bundle and the Node.js module target incompatible runtimes, they are built as separate artifacts and routed automatically by `package.json`:

- **Browser / jsDelivr (`dist/gingaf.js`, `dist/gingaf.min.js`)**: Named `gingaf` because CDN `<script>` tags reference the file directly (and jsDelivr resolves `https://cdn.jsdelivr.net/npm/@ginga-org-br/gingaf@<version>` via the `"jsdelivr": "dist/gingaf.min.js"` field).
- **Node.js (`dist/node/index.js`)**: Node.js consumers import the package name (`@ginga-org-br/gingaf`) rather than an internal filename, so `package.json` maps `"main"` and `"exports"["."]` to `dist/node/index.js` following standard Node/TypeScript convention.

## Browser Usage (jsDelivr CDN)

Mount directly into a container element via script attributes:

```html
<div id="ginga-container"></div>
<script
  src="https://cdn.jsdelivr.net/npm/@ginga-org-br/gingaf@0.4.1/dist/gingaf.min.js"
  data-container="#ginga-container"
  data-app="https://raw.githubusercontent.com/ginga-org-br/gingaf/refs/heads/main/examples/video.ncl"
></script>
```

Or use the `<gingaf-player>` custom element:

```html
<gingaf-player
  app="https://raw.githubusercontent.com/ginga-org-br/gingaf/refs/heads/main/examples/video.ncl"
  width="100%"
  height="100vh"
></gingaf-player>
<script src="https://cdn.jsdelivr.net/npm/@ginga-org-br/gingaf@0.4.1/dist/gingaf.min.js"></script>
```

Or mount programmatically:

```html
<div id="ginga-container"></div>
<script src="https://cdn.jsdelivr.net/npm/@ginga-org-br/gingaf@0.4.1/dist/gingaf.min.js"></script>
<script>
  GingaF.mount('#ginga-container', {
    app: 'https://raw.githubusercontent.com/ginga-org-br/gingaf/refs/heads/main/examples/video.ncl'
  });
</script>
```

## Node.js / Express Usage

Install the package alongside Express:

```bash
npm install @ginga-org-br/gingaf express
```

Mount `gingafMiddleware()` in an Express server:

```js
const express = require('express');
const { gingafMiddleware } = require('@ginga-org-br/gingaf');

const app = express();
app.use('/gingaf', gingafMiddleware());
app.listen(3000);
```
