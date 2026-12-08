import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const ROOT = path.resolve(__dirname, '..');
const DIST_DIR = path.join(ROOT, 'dist');
const BUILD_WEB_DIR = path.join(ROOT, 'build', 'web');
const EXAMPLES_DIR = path.join(ROOT, 'examples');

const HOST_PORT = parseInt(process.env.PORT || '5173', 10);
const CDN_PORT = parseInt(process.env.CDN_PORT || '5174', 10);
const OFFLINE = ['1', 'true', 'yes'].includes(
  String(process.env.OFFLINE || '').trim().toLowerCase()
);

const BASE_MIME_TYPES = {
  '.js': 'application/javascript; charset=utf-8',
  '.mjs': 'application/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.wasm': 'application/wasm',
  '.ncl': 'application/xml; charset=utf-8',
  '.ncl360': 'application/x-ncl360; charset=utf-8',
  '.lua': 'text/plain; charset=utf-8',
  '.txt': 'text/plain; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.gif': 'image/gif',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.otf': 'font/otf',
  '.ttf': 'font/ttf'
};

function setCorsHeaders(res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, HEAD, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', '*');
  res.setHeader('Access-Control-Allow-Private-Network', 'true');
}

function resolveExamplePath(relPath) {
  const cleanRel = relPath.replace(/^\/+/, '');
  if (!cleanRel) return null;
  if (cleanRel.startsWith('examples/')) {
    const candidate = path.join(ROOT, cleanRel);
    if (fs.existsSync(candidate) && fs.statSync(candidate).isFile()) {
      return candidate;
    }
  }
  const exCandidate = path.join(EXAMPLES_DIR, cleanRel);
  if (fs.existsSync(exCandidate) && fs.statSync(exCandidate).isFile()) {
    return exCandidate;
  }
  return null;
}

function buildShellHtml(title, cdnBaseUrl, extraDataAttrs = '') {
  const offlineAttr = OFFLINE
    ? ` data-canvaskit-base-url="${cdnBaseUrl}/canvaskit/"`
    : '';
  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <link rel="icon" type="image/png" href="${cdnBaseUrl}/web/favicon.png?v=2">
  <title>${title}</title>
  <style>
    html,
    body,
    #ginga-container {
      margin: 0;
      padding: 0;
      width: 100%;
      height: 100%;
      overflow: hidden;
      background-color: #000000;
    }
  </style>
</head>
<body>
  <div id="ginga-container"></div>
  <script src="${cdnBaseUrl}/gingaf.min.js" data-container="#ginga-container"${offlineAttr}${extraDataAttrs}></script>
</body>
</html>`;
}

function serveFile(filePath, res, { forceHtmlPlainText = false } = {}) {
  const ext = path.extname(filePath).toLowerCase();
  const mime =
    ext === '.html' || ext === '.htm'
      ? forceHtmlPlainText
        ? 'text/plain; charset=utf-8'
        : 'text/html; charset=utf-8'
      : BASE_MIME_TYPES[ext] || 'application/octet-stream';
  res.writeHead(200, {
    'Content-Type': mime,
    'Cache-Control': 'no-cache, no-store, must-revalidate'
  });
  fs.createReadStream(filePath).pipe(res);
}

export function createCdnServer() {
  return http.createServer((req, res) => {
    setCorsHeaders(res);
    res.setHeader('X-Content-Type-Options', 'nosniff');

    if (req.method === 'OPTIONS') {
      res.writeHead(204);
      res.end();
      return;
    }

    const parsed = new URL(req.url || '/', 'http://localhost');
    const pathname = decodeURIComponent(parsed.pathname || '/');
    const rel = pathname.replace(/^\/+/, '');

    let filePath = path.join(DIST_DIR, rel);
    if (OFFLINE && rel.startsWith('canvaskit/')) {
      filePath = path.join(BUILD_WEB_DIR, rel);
    }

    if (!fs.existsSync(filePath) || !fs.statSync(filePath).isFile()) {
      res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Not Found');
      return;
    }

    serveFile(filePath, res, { forceHtmlPlainText: true });
  });
}

export function createHostServer(cdnPort = CDN_PORT) {
  return http.createServer((req, res) => {
    setCorsHeaders(res);

    if (req.method === 'OPTIONS') {
      res.writeHead(204);
      res.end();
      return;
    }

    const hostHeader = req.headers.host || `localhost:${HOST_PORT}`;
    const hostname = hostHeader.split(':')[0] || 'localhost';
    const cdnBaseUrl = `http://${hostname}:${cdnPort}`;

    const parsed = new URL(req.url || '/', `http://${hostHeader}`);
    const pathname = decodeURIComponent(parsed.pathname || '/');

    const playgroundQuery = parsed.searchParams.get('playground');
    const wantsPlayground =
      playgroundQuery !== null &&
      playgroundQuery.toLowerCase() !== 'false' &&
      playgroundQuery !== '0';

    if (wantsPlayground && !pathname.includes('/playground')) {
      const nextParams = new URLSearchParams(parsed.searchParams);
      nextParams.delete('playground');
      const queryStr = nextParams.toString();
      res.writeHead(302, {
        Location: `/gingaf/playground/${queryStr ? `?${queryStr}` : ''}`
      });
      res.end();
      return;
    }

    if (pathname === '/gingaf/playground' || pathname === '/playground') {
      res.writeHead(302, { Location: `${pathname}/${parsed.search}` });
      res.end();
      return;
    }

    if (
      pathname === '/favicon.ico' ||
      pathname === '/gingaf/favicon.ico' ||
      pathname === '/gingaf/playground/favicon.ico' ||
      pathname === '/playground/favicon.ico'
    ) {
      const faviconPath = path.join(DIST_DIR, 'web', 'favicon.png');
      if (fs.existsSync(faviconPath)) {
        serveFile(faviconPath, res);
        return;
      }
    }

    if (
      pathname === '/gingaf/playground/' ||
      pathname === '/gingaf/playground/index.html' ||
      pathname === '/playground/' ||
      pathname === '/playground/index.html'
    ) {
      res.writeHead(200, {
        'Content-Type': 'text/html; charset=utf-8',
        'Cache-Control': 'no-cache, no-store, must-revalidate'
      });
      res.end(buildShellHtml('Ginga Playground', cdnBaseUrl));
      return;
    }

    if (
      pathname === '/' ||
      pathname === '/gingaf' ||
      pathname === '/gingaf/' ||
      pathname === '/gingaf/index.html'
    ) {
      res.writeHead(200, {
        'Content-Type': 'text/html; charset=utf-8',
        'Cache-Control': 'no-cache, no-store, must-revalidate'
      });
      res.end(buildShellHtml('GingaF Player', cdnBaseUrl));
      return;
    }

    const stripPrefixes = ['/gingaf/playground/', '/playground/', '/gingaf/', '/'];
    for (const prefix of stripPrefixes) {
      if (pathname.startsWith(prefix)) {
        const rel = pathname.slice(prefix.length);
        const exCandidate = resolveExamplePath(rel);
        if (exCandidate) {
          serveFile(exCandidate, res);
          return;
        }
      }
    }

    res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('Not Found');
  });
}

export function startCdnServer(cdnPort = CDN_PORT) {
  if (!fs.existsSync(path.join(DIST_DIR, 'gingaf.min.js'))) {
    throw new Error('Missing dist/gingaf.min.js. Run "make build-js" first.');
  }

  const cdnServer = createCdnServer();

  return new Promise((resolve, reject) => {
    cdnServer.on('error', reject);
    cdnServer.listen(cdnPort, () => {
      const actualCdnPort = cdnServer.address().port;
      resolve({ cdnServer, cdnPort: actualCdnPort });
    });
  });
}

export function startServers(hostPort = HOST_PORT, cdnPort = CDN_PORT) {
  if (!fs.existsSync(path.join(DIST_DIR, 'gingaf.min.js'))) {
    throw new Error('Missing dist/gingaf.min.js. Run "make build-js" first.');
  }

  const cdnServer = createCdnServer();

  return new Promise((resolve, reject) => {
    cdnServer.on('error', reject);
    cdnServer.listen(cdnPort, () => {
      const actualCdnPort = cdnServer.address().port;
      const hostServer = createHostServer(actualCdnPort);
      hostServer.on('error', (err) => {
        cdnServer.close(() => reject(err));
      });
      hostServer.listen(hostPort, () => {
        const actualHostPort = hostServer.address().port;
        resolve({ cdnServer, hostServer, cdnPort: actualCdnPort, hostPort: actualHostPort });
      });
    });
  });
}

function parseCliArgs(argv) {
  let cdnOnly = false;
  let hostPort = HOST_PORT;
  let cdnPort = CDN_PORT;
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '--cdn-only') {
      cdnOnly = true;
    } else if (arg === '--port' && i + 1 < argv.length) {
      hostPort = parseInt(argv[++i], 10);
    } else if (arg === '--cdn-port' && i + 1 < argv.length) {
      cdnPort = parseInt(argv[++i], 10);
    }
  }
  return { cdnOnly, hostPort, cdnPort };
}

const isDirectRun =
  process.argv[1] && path.resolve(process.argv[1]) === path.resolve(__filename);

if (isDirectRun) {
  const { cdnOnly, hostPort, cdnPort } = parseCliArgs(process.argv.slice(2));
  const runner = cdnOnly
    ? startCdnServer(cdnPort).then(({ cdnPort: p }) => {
        console.log(`GINGAF_CDN_READY=http://127.0.0.1:${p}/gingaf.min.js`);
      })
    : startServers(hostPort, cdnPort);
  runner.catch((err) => {
    console.error(err instanceof Error ? err.message : err);
    process.exit(1);
  });
}
