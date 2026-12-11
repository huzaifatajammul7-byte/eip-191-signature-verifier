'use strict';

/*
 * Tiny static file server for the MyNFT console.
 * - Serves ./web over HTTP on 0.0.0.0:$PORT (required by container hosting).
 * - No dependencies, no build step, no directory traversal.
 */

const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');

const PORT = Number(process.env.PORT) || 3000;
const HOST = '0.0.0.0';
const ROOT = path.join(__dirname, 'web');
const INDEX = path.join(ROOT, 'index.html');

const TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.ico': 'image/x-icon',
  '.txt': 'text/plain; charset=utf-8',
  '.webmanifest': 'application/manifest+json'
};

// connect-src must stay open: the page talks to whatever RPC endpoint the user types in.
const SECURITY_HEADERS = {
  'X-Content-Type-Options': 'nosniff',
  'Referrer-Policy': 'no-referrer',
  'X-Frame-Options': 'DENY',
  'Content-Security-Policy':
    "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; " +
    "img-src 'self' data:; connect-src *; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
};

function send(res, status, body, headers) {
  res.writeHead(status, Object.assign({}, SECURITY_HEADERS, headers));
  res.end(body);
}

const server = http.createServer((req, res) => {
  if (req.method !== 'GET' && req.method !== 'HEAD') {
    return send(res, 405, 'Method Not Allowed', { Allow: 'GET, HEAD', 'Content-Type': 'text/plain; charset=utf-8' });
  }

  let pathname;
  try {
    pathname = decodeURIComponent(new URL(req.url, 'http://localhost').pathname);
  } catch {
    return send(res, 400, 'Bad Request', { 'Content-Type': 'text/plain; charset=utf-8' });
  }

  if (pathname === '/healthz') {
    return send(res, 200, JSON.stringify({ status: 'ok' }), { 'Content-Type': 'application/json; charset=utf-8' });
  }

  const relative = pathname.endsWith('/') ? pathname + 'index.html' : pathname;
  const file = path.normalize(path.join(ROOT, relative));

  // Reject anything that escapes web/ (e.g. /../server.js).
  if (file !== ROOT && !file.startsWith(ROOT + path.sep)) {
    return send(res, 403, 'Forbidden', { 'Content-Type': 'text/plain; charset=utf-8' });
  }

  fs.readFile(file, (error, data) => {
    if (error) {
      // Single page: unknown extension-less paths fall back to the console.
      if (!path.extname(pathname)) {
        return fs.readFile(INDEX, (indexError, index) => {
          if (indexError) return send(res, 500, 'Console unavailable', { 'Content-Type': 'text/plain; charset=utf-8' });
          send(res, 200, index, { 'Content-Type': TYPES['.html'], 'Cache-Control': 'no-cache' });
        });
      }
      return send(res, 404, 'Not Found', { 'Content-Type': 'text/plain; charset=utf-8' });
    }

    const type = TYPES[path.extname(file).toLowerCase()] || 'application/octet-stream';
    const cache = type.startsWith('text/html') ? 'no-cache' : 'public, max-age=300';
    send(res, 200, data, { 'Content-Type': type, 'Cache-Control': cache });
  });
});

server.listen(PORT, HOST, () => {
  console.log(`MyNFT console listening on http://${HOST}:${PORT} (serving ${ROOT})`);
});

for (const signal of ['SIGTERM', 'SIGINT']) {
  process.on(signal, () => server.close(() => process.exit(0)));
}
