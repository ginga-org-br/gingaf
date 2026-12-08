import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import http from 'node:http';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const express = require('express');

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const rootDir = path.resolve(__dirname, '..', '..');
const pkg = JSON.parse(fs.readFileSync(path.join(rootDir, 'package.json'), 'utf8'));
const builtEntry = path.join(rootDir, pkg.main);
const builtTypes = path.join(rootDir, pkg.types);
const gingafNode = require(builtEntry);

function httpRequest(url) {
  return new Promise((resolve, reject) => {
    const req = http.get(url, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => {
        resolve({
          statusCode: res.statusCode,
          headers: res.headers,
          body: Buffer.concat(chunks).toString('utf8')
        });
      });
    });
    req.on('error', reject);
  });
}

function createFixtureAssets() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'gingaf-node-test-'));
  fs.writeFileSync(path.join(dir, 'index.html'), '<!doctype html><html><body>GingaF Test</body></html>');
  fs.writeFileSync(path.join(dir, 'main.dart.js'), 'console.log("gingaf");');
  fs.writeFileSync(path.join(dir, 'runtime.wasm'), Buffer.from([0x00, 0x61, 0x73, 0x6d]));
  fs.writeFileSync(path.join(dir, 'scene.ncl'), '<ncl id="demo"/>');
  fs.writeFileSync(path.join(dir, 'vr.ncl360'), '<ncl360 id="vr"/>');
  fs.writeFileSync(path.join(dir, 'logic.lua'), 'event.post("in", { class = "ncl" })');
  return dir;
}

test('compiled node entry and declaration exist with expected exports', () => {
  assert.equal(fs.existsSync(builtEntry), true);
  assert.equal(fs.existsSync(builtTypes), true);
  assert.equal(typeof gingafNode.getAssetsPath, 'function');
  assert.equal(typeof gingafNode.gingafMiddleware, 'function');
  assert.equal(gingafNode.gingaMiddleware, gingafNode.gingafMiddleware);
  assert.equal(typeof gingafNode.createApp, 'function');
  assert.equal(typeof gingafNode.startServer, 'function');
  assert.equal(typeof gingafNode.buildPlaygroundRedirectUrl, 'function');
});

test('getAssetsPath resolves dist/web and custom overrides', () => {
  const expectedDistWeb = path.join(rootDir, 'dist', 'web');
  assert.equal(gingafNode.getAssetsPath(), expectedDistWeb);

  const fixtureDir = createFixtureAssets();
  try {
    assert.equal(gingafNode.getAssetsPath(fixtureDir), fixtureDir);
  } finally {
    fs.rmSync(fixtureDir, { recursive: true, force: true });
  }
});

test('buildPlaygroundRedirectUrl emits single config parameter instead of deprecated playground query', () => {
  const withApp = gingafNode.buildPlaygroundRedirectUrl('/gingaf', '?app=/app/video.ncl');
  const parsedWithApp = new URL(withApp, 'http://localhost');
  assert.equal(parsedWithApp.pathname, '/gingaf/');
  assert.equal(parsedWithApp.searchParams.has('playground'), false);
  assert.equal(parsedWithApp.searchParams.has('app'), false);
  assert.deepEqual(JSON.parse(parsedWithApp.searchParams.get('config')), {
    playground: true,
    app: '/app/video.ncl'
  });

  const withoutParams = gingafNode.buildPlaygroundRedirectUrl('', '');
  const parsedWithout = new URL(withoutParams, 'http://localhost');
  assert.equal(parsedWithout.pathname, '/');
  assert.deepEqual(JSON.parse(parsedWithout.searchParams.get('config')), {
    playground: true
  });

  const withConfig = gingafNode.buildPlaygroundRedirectUrl(
    '/gingaf',
    `?config=${encodeURIComponent(JSON.stringify({ app: '/app/demo.ncl', port: 44642 }))}`
  );
  const parsedWithConfig = new URL(withConfig, 'http://localhost');
  assert.deepEqual(JSON.parse(parsedWithConfig.searchParams.get('config')), {
    app: '/app/demo.ncl',
    port: 44642,
    playground: true
  });
});

test('gingafMiddleware serves MIME types, CORS headers, loader scripts, /web assets, and playground redirect', async () => {
  const fixtureDir = createFixtureAssets();
  const app = express();
  app.use('/gingaf', gingafNode.gingafMiddleware({ assetsPath: fixtureDir }));

  const server = await new Promise((resolve) => {
    const s = app.listen(0, () => resolve(s));
  });
  const port = server.address().port;
  const base = `http://127.0.0.1:${port}/gingaf`;

  try {
    const indexRes = await httpRequest(`${base}/index.html`);
    assert.equal(indexRes.statusCode, 200);
    assert.equal(indexRes.headers['access-control-allow-origin'], '*');
    assert.equal(indexRes.headers['access-control-allow-private-network'], 'true');
    assert.match(indexRes.body, /GingaF Test/);

    const loaderRes = await httpRequest(`${base}/gingaf.js`);
    assert.equal(loaderRes.statusCode, 200);
    assert.match(loaderRes.headers['content-type'], /application\/javascript/);
    assert.equal(loaderRes.headers['access-control-allow-origin'], '*');

    const loaderMinRes = await httpRequest(`${base}/gingaf.min.js`);
    assert.equal(loaderMinRes.statusCode, 200);
    assert.match(loaderMinRes.headers['content-type'], /application\/javascript/);

    const webAssetRes = await httpRequest(`${base}/web/main.dart.js`);
    assert.equal(webAssetRes.statusCode, 200);
    assert.match(webAssetRes.body, /gingaf/);

    const wasmRes = await httpRequest(`${base}/runtime.wasm`);
    assert.equal(wasmRes.statusCode, 200);
    assert.match(wasmRes.headers['content-type'], /application\/wasm/);

    const nclRes = await httpRequest(`${base}/scene.ncl`);
    assert.equal(nclRes.statusCode, 200);
    assert.match(nclRes.headers['content-type'], /application\/xml/);

    const ncl360Res = await httpRequest(`${base}/vr.ncl360`);
    assert.equal(ncl360Res.statusCode, 200);
    assert.match(ncl360Res.headers['content-type'], /application\/x-ncl360/);

    const luaRes = await httpRequest(`${base}/logic.lua`);
    assert.equal(luaRes.statusCode, 200);
    assert.match(luaRes.headers['content-type'], /text\/plain/);

    const pgRes = await httpRequest(`${base}/playground/?app=/app/video.ncl`);
    assert.equal(pgRes.statusCode, 302);
    const pgTarget = new URL(pgRes.headers.location, 'http://localhost');
    assert.equal(pgTarget.pathname, '/gingaf/');
    assert.equal(pgTarget.searchParams.has('playground'), false);
    assert.deepEqual(JSON.parse(pgTarget.searchParams.get('config')), {
      playground: true,
      app: '/app/video.ncl'
    });

    const pgNoSlashRes = await httpRequest(`${base}/playground?app=/app/video.ncl`);
    assert.equal(pgNoSlashRes.statusCode, 302);
    const pgNoSlashTarget = new URL(pgNoSlashRes.headers.location, 'http://localhost');
    assert.deepEqual(JSON.parse(pgNoSlashTarget.searchParams.get('config')), {
      playground: true,
      app: '/app/video.ncl'
    });
  } finally {
    await new Promise((resolve) => server.close(resolve));
    fs.rmSync(fixtureDir, { recursive: true, force: true });
  }
});

test('startServer binds ephemeral port, serves dist/web assets and SPA fallback', async () => {
  const app = await gingafNode.startServer(0);

  try {
    assert.equal(typeof app.port, 'number');
    assert.ok(app.port > 0);
    assert.ok(app.server);

    const rootRes = await httpRequest(`http://127.0.0.1:${app.port}/`);
    assert.equal(rootRes.statusCode, 200);
    assert.match(rootRes.body, /flutter/i);

    const mainJsRes = await httpRequest(`http://127.0.0.1:${app.port}/main.dart.js`);
    assert.equal(mainJsRes.statusCode, 200);
    assert.ok(mainJsRes.body.length > 1000);

    const fallbackRes = await httpRequest(`http://127.0.0.1:${app.port}/unknown/route`);
    assert.equal(fallbackRes.statusCode, 200);
    assert.match(fallbackRes.body, /flutter/i);
  } finally {
    await new Promise((resolve) => app.server.close(resolve));
  }
});
