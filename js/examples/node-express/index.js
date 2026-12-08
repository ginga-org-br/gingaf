const express = require('express');
const path = require('path');
const { gingafMiddleware } = require('@ginga-org-br/gingaf');

const app = express();
const PORT = parseInt(process.env.PORT || '3000', 10);

try {
  express.static.mime.define({
    'application/wasm': ['wasm'],
    'application/xml': ['ncl'],
    'text/plain': ['lua']
  });
} catch (_) {}

app.use(
  '/app',
  express.static(path.join(__dirname, 'app'), {
    setHeaders: (res) => {
      res.setHeader('Access-Control-Allow-Origin', '*');
    }
  })
);
app.use('/gingaf', gingafMiddleware());

app.get(['/', '/node-embed-player', '/node-embed-player/'], (_req, res) => {
  res.send(`<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <link rel="icon" type="image/png" href="/gingaf/favicon.png?v=2" />
  <title>GingaF Express Example</title>
  <style>
    * { box-sizing: border-box; margin: 0; padding: 0; }
    body { font-family: system-ui, -apple-system, sans-serif; background: #ffffff; color: #000000; height: 100vh; display: flex; flex-direction: column; }
    header { padding: 1rem 1.5rem; background: #ffffff; border-bottom: 1px solid #e2e8f0; display: flex; align-items: center; justify-content: space-between; }
    h1 { font-size: 1.25rem; font-weight: 600; color: #000000; }
    main { flex: 1; position: relative; width: 100%; height: 100%; }
    iframe { width: 100%; height: 100%; border: none; }
  </style>
</head>
<body>
  <header>
    <h1>@ginga-org-br/gingaf Express player (/app/video.ncl)</h1>
  </header>
  <main>
    <iframe src="/gingaf/index.html?app=/app/video.ncl"></iframe>
  </main>
</body>
</html>`);
});

app.get(['/playground', '/playground/', '/node-embed-playground', '/node-embed-playground/'], (_req, res) => {
  res.send(`<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <link rel="icon" type="image/png" href="/gingaf/favicon.png?v=2" />
  <title>GingaF Playground Express Example</title>
  <style>
    * { box-sizing: border-box; margin: 0; padding: 0; }
    body { font-family: system-ui, -apple-system, sans-serif; background: #ffffff; color: #000000; height: 100vh; display: flex; flex-direction: column; }
    header { padding: 1rem 1.5rem; background: #ffffff; border-bottom: 1px solid #e2e8f0; display: flex; align-items: center; justify-content: space-between; }
    h1 { font-size: 1.25rem; font-weight: 600; color: #000000; }
    main { flex: 1; position: relative; width: 100%; height: 100%; }
    iframe { width: 100%; height: 100%; border: none; }
  </style>
</head>
<body>
  <header>
    <h1>@ginga-org-br/gingaf Express playground (/app/video.ncl)</h1>
  </header>
  <main>
    <iframe src="/gingaf/playground/?app=/app/video.ncl"></iframe>
  </main>
</body>
</html>`);
});

if (require.main === module) {
  app.listen(PORT, () => {
    const baseUrl = `http://localhost:${PORT}`;
    console.log(`   nodejs embed player:     ${baseUrl}/node-embed-player`);
    console.log(`   nodejs embed playground: ${baseUrl}/node-embed-playground\n`);
  });
}

module.exports = { app };
