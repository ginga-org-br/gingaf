import path from 'path';
import fs from 'fs';
import type { Server } from 'http';
import type { Express, Handler } from 'express';

export interface GingaMiddlewareOptions {
  assetsPath?: string;
  distPath?: string;
}

export interface GingaServerApp extends Express {
  server: Server;
  port: number;
}

export function getDistPath(customPath?: string): string {
  if (customPath && fs.existsSync(customPath)) {
    return path.resolve(customPath);
  }
  const distDir = path.resolve(__dirname, '..');
  if (fs.existsSync(distDir)) {
    return distDir;
  }
  return path.resolve(__dirname, '..', '..', 'dist');
}

export function getAssetsPath(customPath?: string): string {
  if (customPath && fs.existsSync(customPath)) {
    return path.resolve(customPath);
  }

  const distWebPath = path.resolve(__dirname, '..', 'web');
  if (
    fs.existsSync(distWebPath) &&
    (fs.existsSync(path.join(distWebPath, 'main.dart.js')) ||
      fs.existsSync(path.join(distWebPath, 'index.html')))
  ) {
    return distWebPath;
  }

  const buildWebPath = path.resolve(__dirname, '..', '..', 'build', 'web');
  if (
    fs.existsSync(buildWebPath) &&
    (fs.existsSync(path.join(buildWebPath, 'main.dart.js')) ||
      fs.existsSync(path.join(buildWebPath, 'index.html')))
  ) {
    return buildWebPath;
  }

  const repoDistWebPath = path.resolve(__dirname, '..', '..', 'dist', 'web');
  if (
    fs.existsSync(repoDistWebPath) &&
    (fs.existsSync(path.join(repoDistWebPath, 'main.dart.js')) ||
      fs.existsSync(path.join(repoDistWebPath, 'index.html')))
  ) {
    return repoDistWebPath;
  }

  const webPath = path.resolve(__dirname, '..', '..', 'web');
  if (fs.existsSync(webPath) && fs.existsSync(path.join(webPath, 'index.html'))) {
    return webPath;
  }

  return distWebPath;
}

export function buildPlaygroundRedirectUrl(baseUrl: string, rawQuery: string): string {
  const params = new URLSearchParams(
    rawQuery.startsWith('?') ? rawQuery.substring(1) : rawQuery
  );

  let configObj: Record<string, unknown> = {};
  const rawConfig = params.get('config');
  if (rawConfig && rawConfig.trim().length > 0) {
    try {
      const parsed = JSON.parse(rawConfig);
      if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
        configObj = { ...parsed };
      }
    } catch (_) {}
  }

  if (configObj.playground === undefined) {
    configObj.playground = true;
  }

  const appParam = params.get('app');
  if (appParam && appParam.trim().length > 0 && configObj.app === undefined) {
    configObj.app = appParam.trim();
  }

  const normalizedBase = baseUrl ? `${baseUrl.replace(/\/+$/, '')}/` : '/';
  const nextParams = new URLSearchParams();
  nextParams.set('config', JSON.stringify(configObj));
  return `${normalizedBase}?${nextParams.toString()}`;
}

function setCorsHeaders(res: any): void {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Private-Network', 'true');
}

const LOADER_FILES: Record<string, { file: string; contentType: string }> = {
  '/gingaf.js': { file: 'gingaf.js', contentType: 'application/javascript; charset=utf-8' },
  '/gingaf.js.map': { file: 'gingaf.js.map', contentType: 'application/json; charset=utf-8' },
  '/gingaf.min.js': { file: 'gingaf.min.js', contentType: 'application/javascript; charset=utf-8' },
  '/gingaf.min.js.map': { file: 'gingaf.min.js.map', contentType: 'application/json; charset=utf-8' },
  '/gingaf.mjs': { file: 'gingaf.mjs', contentType: 'application/javascript; charset=utf-8' },
  '/gingaf.mjs.map': { file: 'gingaf.mjs.map', contentType: 'application/json; charset=utf-8' },
  '/gingaf.d.ts': { file: 'gingaf.d.ts', contentType: 'text/plain; charset=utf-8' }
};

export function gingafMiddleware(options: GingaMiddlewareOptions = {}): Handler {
  const express = require('express');
  try {
    express.static.mime?.define?.(
      {
        'application/wasm': ['wasm'],
        'application/xml': ['ncl'],
        'application/x-ncl360': ['ncl360'],
        'text/plain': ['lua']
      },
      true
    );
  } catch (_) {}

  const assetsPath = getAssetsPath(options.assetsPath);
  const distPath = getDistPath(options.distPath);
  const staticMiddleware = express.static(assetsPath, {
    setHeaders: (res: any, filePath: string) => {
      setCorsHeaders(res);
      if (filePath.endsWith('.wasm')) {
        res.setHeader('Content-Type', 'application/wasm');
      } else if (filePath.endsWith('.ncl360')) {
        res.setHeader('Content-Type', 'application/x-ncl360');
      } else if (filePath.endsWith('.ncl')) {
        res.setHeader('Content-Type', 'application/xml');
      } else if (filePath.endsWith('.lua')) {
        res.setHeader('Content-Type', 'text/plain; charset=utf-8');
      }
    }
  });

  return (req: any, res: any, next: any) => {
    const loaderSpec = LOADER_FILES[req.path];
    if (loaderSpec) {
      const loaderFile = path.join(distPath, loaderSpec.file);
      if (fs.existsSync(loaderFile)) {
        setCorsHeaders(res);
        res.setHeader('Content-Type', loaderSpec.contentType);
        return res.sendFile(loaderFile);
      }
    }

    if (req.path === '/playground' || req.path === '/playground/') {
      const rootIndex = path.join(assetsPath, 'index.html');
      if (fs.existsSync(rootIndex)) {
        const query = req.url.includes('?') ? req.url.substring(req.url.indexOf('?')) : '';
        return res.redirect(buildPlaygroundRedirectUrl(req.baseUrl || '', query));
      }
    }

    if (req.path.startsWith('/web/')) {
      const originalUrl = req.url;
      req.url = originalUrl.replace(/^\/web(?=\/|$)/, '') || '/';
      return staticMiddleware(req, res, (err: any) => {
        req.url = originalUrl;
        next(err);
      });
    }

    return staticMiddleware(req, res, next);
  };
}

export const gingaMiddleware = gingafMiddleware;

export function createApp(options: GingaMiddlewareOptions = {}): Express {
  const express = require('express');
  const app: Express = express();
  const assetsPath = getAssetsPath(options.assetsPath);

  app.use(gingafMiddleware({ assetsPath, distPath: options.distPath }));

  app.get('*', (_req: any, res: any) => {
    const indexPath = path.join(assetsPath, 'index.html');
    if (fs.existsSync(indexPath)) {
      setCorsHeaders(res);
      res.sendFile(indexPath);
    } else {
      res.status(404).send('Index HTML not found');
    }
  });

  return app;
}

export function startServer(
  port: number = 3000,
  options: GingaMiddlewareOptions = {}
): Promise<GingaServerApp> {
  return new Promise((resolve, reject) => {
    const app = createApp(options) as GingaServerApp;
    const server = app.listen(port, () => {
      const address = server.address();
      app.server = server;
      app.port = typeof address === 'object' && address !== null ? address.port : port;
      resolve(app);
    });
    server.on('error', reject);
  });
}
