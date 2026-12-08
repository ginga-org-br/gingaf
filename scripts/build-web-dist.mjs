import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import * as esbuild from 'esbuild';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const rootDir = path.resolve(__dirname, '..');

function readPubspecVersion(pubspecPath) {
  const raw = fs.readFileSync(pubspecPath, 'utf8');
  const match = raw.match(/^version:\s*([^\s+#]+)/m);
  if (!match) {
    throw new Error(`Could not parse version from ${pubspecPath}`);
  }
  return match[1].trim();
}

function extractEngineRevision(bootstrapPath) {
  const raw = fs.readFileSync(bootstrapPath, 'utf8');
  const match = raw.match(/"engineRevision"\s*:\s*"([^"]+)"/);
  if (!match) {
    throw new Error(`Could not extract engineRevision from ${bootstrapPath}`);
  }
  return match[1];
}

function stageFlutterWeb(buildWebDir, distWebDir) {
  fs.rmSync(distWebDir, { recursive: true, force: true });
  fs.mkdirSync(distWebDir, { recursive: true });

  fs.cpSync(buildWebDir, distWebDir, {
    recursive: true,
    filter: (src) => {
      const rel = path.relative(buildWebDir, src);
      if (!rel) return true;
      const parts = rel.split(path.sep);
      if (parts[0] === 'canvaskit') return false;
      if (parts[parts.length - 1] === '.last_build_id') return false;
      return true;
    }
  });
}

async function bundleBrowser(engineRevision, distDir) {
  const entry = path.join(rootDir, 'js', 'browser', 'gingaf.ts');
  const shared = {
    entryPoints: [entry],
    bundle: true,
    platform: 'browser',
    target: ['es2020'],
    sourcemap: true
  };

  await esbuild.build({
    ...shared,
    format: 'iife',
    globalName: 'GingaF',
    minify: false,
    outfile: path.join(distDir, 'gingaf.js'),
    define: {
      __FLUTTER_ENGINE_REVISION__: JSON.stringify(engineRevision),
      'import.meta.url': '""'
    }
  });

  await esbuild.build({
    ...shared,
    format: 'iife',
    globalName: 'GingaF',
    minify: true,
    outfile: path.join(distDir, 'gingaf.min.js'),
    define: {
      __FLUTTER_ENGINE_REVISION__: JSON.stringify(engineRevision),
      'import.meta.url': '""'
    }
  });

  await esbuild.build({
    ...shared,
    format: 'esm',
    minify: false,
    outfile: path.join(distDir, 'gingaf.mjs'),
    define: {
      __FLUTTER_ENGINE_REVISION__: JSON.stringify(engineRevision)
    }
  });
}

function compileTypeScript() {
  const tscBin = path.join(rootDir, 'node_modules', 'typescript', 'bin', 'tsc');
  if (!fs.existsSync(tscBin)) {
    throw new Error('TypeScript compiler not found in node_modules. Run npm install first.');
  }
  execFileSync(process.execPath, [tscBin, '-p', path.join(rootDir, 'tsconfig.json')], {
    cwd: rootDir,
    stdio: 'inherit'
  });
  execFileSync(
    process.execPath,
    [tscBin, '-p', path.join(rootDir, 'js', 'browser', 'tsconfig.json')],
    {
      cwd: rootDir,
      stdio: 'inherit'
    }
  );
}

async function main() {
  const pkgPath = path.join(rootDir, 'package.json');
  const pubspecPath = path.join(rootDir, 'pubspec.yaml');
  const pkg = JSON.parse(fs.readFileSync(pkgPath, 'utf8'));
  const pubspecVersion = readPubspecVersion(pubspecPath);

  if (pkg.version !== pubspecVersion) {
    throw new Error(
      `Version mismatch: package.json (${pkg.version}) != pubspec.yaml (${pubspecVersion})`
    );
  }

  const buildWebDir = path.join(rootDir, 'build', 'web');
  const mainDartJs = path.join(buildWebDir, 'main.dart.js');
  const bootstrapJs = path.join(buildWebDir, 'flutter_bootstrap.js');

  if (!fs.existsSync(mainDartJs) || !fs.existsSync(bootstrapJs)) {
    throw new Error(
      'Missing Flutter Web build artifacts (build/web/main.dart.js and build/web/flutter_bootstrap.js). Run "make build-web" first.'
    );
  }

  const engineRevision = extractEngineRevision(bootstrapJs);
  const distDir = path.join(rootDir, 'dist');
  const distWebDir = path.join(distDir, 'web');

  fs.rmSync(distDir, { recursive: true, force: true });
  fs.mkdirSync(distDir, { recursive: true });

  stageFlutterWeb(buildWebDir, distWebDir);
  await bundleBrowser(engineRevision, distDir);
  compileTypeScript();

  console.log(
    `Built @ginga-org-br/gingaf@${pkg.version} (engineRevision=${engineRevision}) into dist/`
  );
}

main().catch((err) => {
  console.error(err instanceof Error ? err.message : err);
  process.exit(1);
});
