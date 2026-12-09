import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const rootDir = path.resolve(__dirname, '..', '..');
const distDir = path.join(rootDir, 'dist');

const browserMod = await import(pathToFileURL(path.join(distDir, 'gingaf.mjs')).href);

test('browser bundles and declaration files exist with embedded engineRevision', () => {
  assert.equal(fs.existsSync(path.join(distDir, 'gingaf.js')), true);
  assert.equal(fs.existsSync(path.join(distDir, 'gingaf.min.js')), true);
  assert.equal(fs.existsSync(path.join(distDir, 'gingaf.mjs')), true);
  assert.equal(fs.existsSync(path.join(distDir, 'gingaf.d.ts')), true);
  assert.match(browserMod.ENGINE_REVISION, /^[0-9a-f]{16,}$/i);
});

test('resolveRuntimeBase derives ./web/ from script URL and honors explicit runtimeBase', () => {
  assert.equal(
    browserMod.resolveRuntimeBase(
      'https://cdn.jsdelivr.net/npm/@ginga-org-br/gingaf@0.5.0/dist/gingaf.min.js'
    ),
    'https://cdn.jsdelivr.net/npm/@ginga-org-br/gingaf@0.5.0/dist/web/'
  );

  assert.equal(
    browserMod.resolveRuntimeBase(
      'http://localhost:3000/gingaf/gingaf.js'
    ),
    'http://localhost:3000/gingaf/web/'
  );

  assert.equal(
    browserMod.resolveRuntimeBase(
      'https://cdn.jsdelivr.net/npm/@ginga-org-br/gingaf@0.5.0/dist/gingaf.min.js',
      'https://cdn.example.com/custom-web'
    ),
    'https://cdn.example.com/custom-web/'
  );
});

test('buildHostGingaConfig and buildPlayerQuery align with LaunchAdapter single-parameter rules', () => {
  assert.deepEqual(
    browserMod.buildHostGingaConfig({ app: 'examples/video.ncl' }),
    { app: 'examples/video.ncl' }
  );
  assert.equal(
    browserMod.buildPlayerQuery({ app: 'examples/video.ncl' }).toString(),
    'app=examples%2Fvideo.ncl'
  );

  assert.deepEqual(
    browserMod.buildHostGingaConfig({ app: 'examples/video.ncl', playground: true }),
    { playground: true, app: 'examples/video.ncl' }
  );
  const pgParams = browserMod.buildPlayerQuery({ app: 'examples/video.ncl', playground: true });
  assert.equal(pgParams.has('playground'), false);
  assert.equal(pgParams.has('app'), false);
  assert.deepEqual(JSON.parse(pgParams.get('config')), {
    playground: true,
    app: 'examples/video.ncl'
  });

  assert.equal(
    browserMod.buildHostGingaConfig({ config: 'https://example.com/ginga_config.json' }),
    'https://example.com/ginga_config.json'
  );
  assert.deepEqual(
    browserMod.buildHostGingaConfig({ config: '{"port":44642}', playground: true }),
    { port: 44642, playground: true }
  );
  assert.deepEqual(
    browserMod.buildHostGingaConfig({
      app: 'examples/video.ncl',
      playground: true,
      controls: 'playOnly'
    }),
    { playground: true, controls: 'playOnly', app: 'examples/video.ncl' }
  );
  const playOnlyParams = browserMod.buildPlayerQuery({
    app: 'examples/video.ncl',
    playground: true,
    controls: 'playOnly'
  });
  assert.deepEqual(JSON.parse(playOnlyParams.get('config')), {
    playground: true,
    controls: 'playOnly',
    app: 'examples/video.ncl'
  });
  assert.equal(browserMod.buildHostGingaConfig({}), undefined);
});

test('mount boots Flutter directly into hostElement with jsDelivr/CDN URLs and click-to-unmute', async () => {
  const listeners = new Map();
  const appendedHeadNodes = [];
  let loadedOptions = null;

  const containerEl = {
    style: {},
    replaceChildren() {}
  };

  const mockVideo = { muted: true };
  const prevWindow = globalThis.window;
  const prevDocument = globalThis.document;

  const fakeWindow = {
    location: { href: 'https://ginga.org.br/player/' },
    addEventListener(type, fn) {
      listeners.set(type, fn);
    },
    _flutter: {
      loader: {
        async load(opts) {
          loadedOptions = opts;
        }
      }
    }
  };

  const fakeDocument = {
    head: {
      appendChild(node) {
        appendedHeadNodes.push(node);
      }
    },
    querySelector(selector) {
      return selector === '#ginga-container' ? containerEl : null;
    },
    querySelectorAll(selector) {
      return selector === 'video' ? [mockVideo] : [];
    },
    createElement(tag) {
      return { tagName: tag.toUpperCase(), style: {}, textContent: '' };
    }
  };

  globalThis.window = fakeWindow;
  globalThis.document = fakeDocument;

  try {
    const res = await browserMod.mount('#ginga-container', {
      app: 'https://raw.githubusercontent.com/ginga-org-br/gingaf/refs/heads/main/examples/video.ncl',
      runtimeBase: 'https://cdn.jsdelivr.net/npm/@ginga-org-br/gingaf@0.5.0/dist/web/'
    });

    assert.equal(res.mode, 'direct');
    assert.equal(res.container, containerEl);
    assert.equal(
      res.runtimeBase,
      'https://cdn.jsdelivr.net/npm/@ginga-org-br/gingaf@0.5.0/dist/web/'
    );
    assert.deepEqual(fakeWindow.GingaConfig, {
      app: 'https://raw.githubusercontent.com/ginga-org-br/gingaf/refs/heads/main/examples/video.ncl'
    });
    assert.equal(fakeWindow._flutter.buildConfig.engineRevision, browserMod.ENGINE_REVISION);
    assert.equal(loadedOptions.serviceWorkerSettings, null);
    assert.equal(
      loadedOptions.config.entrypointBaseUrl,
      'https://cdn.jsdelivr.net/npm/@ginga-org-br/gingaf@0.5.0/dist/web/'
    );
    assert.equal(
      loadedOptions.config.assetBase,
      'https://cdn.jsdelivr.net/npm/@ginga-org-br/gingaf@0.5.0/dist/web/'
    );
    assert.equal(
      loadedOptions.config.canvasKitBaseUrl,
      `https://www.gstatic.com/flutter-canvaskit/${browserMod.ENGINE_REVISION}/`
    );
    assert.equal(loadedOptions.config.hostElement, containerEl);

    const clickHandler = listeners.get('click');
    assert.equal(typeof clickHandler, 'function');
    clickHandler();
    assert.equal(mockVideo.muted, false);
    assert.ok(appendedHeadNodes.some((n) => n.tagName === 'STYLE'));
  } finally {
    globalThis.window = prevWindow;
    globalThis.document = prevDocument;
  }
});

test('mount supports optional iframe mode via playerUrl without deprecated playground query', async () => {
  let replacedChild = null;
  const containerEl = {
    style: {},
    replaceChildren(node) {
      replacedChild = node;
    }
  };
  const iframeEl = {
    src: '',
    style: {},
    allow: '',
    onload: null,
    contentWindow: {}
  };

  const prevWindow = globalThis.window;
  const prevDocument = globalThis.document;

  globalThis.window = {
    location: { href: 'http://localhost:3000/page' }
  };
  globalThis.document = {
    querySelector(selector) {
      return selector === '#player' ? containerEl : null;
    },
    createElement(tag) {
      assert.equal(tag, 'iframe');
      return iframeEl;
    }
  };

  try {
    const res = await browserMod.mount('#player', {
      playerUrl: '/gingaf/index.html',
      app: '/app/video.ncl',
      playground: true,
      width: '800px',
      height: '450px'
    });

    assert.equal(res.mode, 'iframe');
    assert.equal(res.iframe, iframeEl);
    assert.equal(replacedChild, iframeEl);

    const parsedIframeUrl = new URL(iframeEl.src);
    assert.equal(parsedIframeUrl.pathname, '/gingaf/index.html');
    assert.equal(parsedIframeUrl.searchParams.has('playground'), false);
    assert.deepEqual(JSON.parse(parsedIframeUrl.searchParams.get('config')), {
      playground: true,
      app: '/app/video.ncl'
    });

    iframeEl.onload();
    assert.deepEqual(iframeEl.contentWindow.GingaConfig, {
      playground: true,
      app: '/app/video.ncl'
    });
  } finally {
    globalThis.window = prevWindow;
    globalThis.document = prevDocument;
  }
});
