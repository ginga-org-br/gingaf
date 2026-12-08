# GingaF Web CDN Examples

Minimal HTML pages that boot GingaF directly from jsDelivr (`@ginga-org-br/gingaf`) without hosting `build/web/` locally.

## Player

Load `dist/gingaf.min.js` with `data-container` and `data-app` (or pass `?app=...` / `?config=...` in the page URL):

```html
<div id="ginga-container"></div>
<script
  src="https://cdn.jsdelivr.net/npm/@ginga-org-br/gingaf@0.4.1/dist/gingaf.min.js"
  data-container="#ginga-container"
  data-app="https://raw.githubusercontent.com/ginga-org-br/gingaf/refs/heads/main/examples/video.ncl"
></script>
```

## Playground

Load `dist/gingaf.min.js` with `data-playground="true"` (or serve the page under `/playground/`):

```html
<div id="ginga-container"></div>
<script
  src="https://cdn.jsdelivr.net/npm/@ginga-org-br/gingaf@0.4.1/dist/gingaf.min.js"
  data-container="#ginga-container"
  data-playground="true"
></script>
```

## Custom Element

```html
<gingaf-player
  app="https://raw.githubusercontent.com/ginga-org-br/gingaf/refs/heads/main/examples/video.ncl"
  width="100%"
  height="100vh"
></gingaf-player>
<script src="https://cdn.jsdelivr.net/npm/@ginga-org-br/gingaf@0.4.1/dist/gingaf.min.js"></script>
```
