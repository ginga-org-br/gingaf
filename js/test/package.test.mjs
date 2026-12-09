import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const rootDir = path.resolve(__dirname, '..', '..');

test('package.json version matches pubspec.yaml version', () => {
  const pkg = JSON.parse(fs.readFileSync(path.join(rootDir, 'package.json'), 'utf8'));
  const pubspec = fs.readFileSync(path.join(rootDir, 'pubspec.yaml'), 'utf8');
  const match = pubspec.match(/^version:\s*([^\s+#]+)/m);
  assert.ok(match);
  assert.equal(pkg.name, '@ginga-org-br/gingaf');
  assert.equal(pkg.version, match[1].trim());
});

test('npm pack dry-run includes dist bundles and excludes canvaskit and repo sources under 15 MB', () => {
  const npmCmd = process.platform === 'win32' ? 'npm.cmd' : 'npm';
  const raw = execFileSync(npmCmd, ['pack', '--dry-run', '--json'], {
    cwd: rootDir,
    encoding: 'utf8'
  });
  const parsed = JSON.parse(raw);
  if (Array.isArray(parsed)) {
    assert.equal(parsed.length, 1);
  }
  const packInfo = Array.isArray(parsed) ? parsed[0] : parsed;
  assert.ok(packInfo && typeof packInfo === 'object');
  const filePaths = new Set(packInfo.files.map((f) => f.path));

  const requiredFiles = [
    'package.json',
    'README.md',
    'LICENSE',
    'dist/gingaf.js',
    'dist/gingaf.min.js',
    'dist/gingaf.mjs',
    'dist/gingaf.d.ts',
    'dist/node/index.js',
    'dist/node/index.d.ts',
    'dist/web/index.html',
    'dist/web/flutter.js',
    'dist/web/main.dart.js'
  ];

  for (const required of requiredFiles) {
    assert.equal(filePaths.has(required), true, `Missing required file in npm pack: ${required}`);
  }

  const forbiddenPrefixes = [
    'dist/web/canvaskit/',
    'lib/',
    'examples/',
    'android/',
    'windows/',
    'macos/',
    'linux/',
    'ios/',
    'packages/',
    'js/',
    'scripts/',
    'test/',
    'web/'
  ];

  for (const filePath of filePaths) {
    assert.equal(filePath.endsWith('.last_build_id'), false, `Unexpected .last_build_id: ${filePath}`);
    for (const prefix of forbiddenPrefixes) {
      assert.equal(
        filePath.startsWith(prefix),
        false,
        `Unexpected source/excluded path in npm pack: ${filePath}`
      );
    }
  }

  const maxUnpackedBytes = 15 * 1024 * 1024;
  assert.ok(
    packInfo.unpackedSize < maxUnpackedBytes,
    `Unpacked size ${packInfo.unpackedSize} exceeds 15 MB limit`
  );
});
