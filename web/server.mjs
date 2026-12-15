import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const WEB_ROOT = __dirname;
const PORT = Number(process.env.PORT) || 4173;
const HOST = process.env.HOST || '127.0.0.1';

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.mjs': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.ico': 'image/x-icon',
};

/** Headers every response carries: no caching, no content sniffing, no referrer leaks. */
const BASE_HEADERS = {
  'Cache-Control': 'no-cache',
  'X-Content-Type-Options': 'nosniff',
  'Referrer-Policy': 'no-referrer',
};

/** Resolved once so a symlinked web/ root keeps working; the containment check uses it. */
function realWebRoot() {
  try {
    return fs.realpathSync(WEB_ROOT);
  } catch {
    return WEB_ROOT;
  }
}

/**
 * A relative path is only served when it stays inside the web root and names no dot-entry.
 * `..` anywhere, absolute results and dotfiles/dot-directories are rejected.
 * @param {string} relPath path relative to the web root, as produced by path.relative
 */
function isContainedRelativePath(relPath) {
  if (relPath === '') return true;
  if (path.isAbsolute(relPath)) return false;
  return !relPath
    .split(/[\\/]+/)
    .some((segment) => segment === '..' || segment.startsWith('.'));
}

/**
 * Maps a request URL onto a file inside the web root.
 * Returns null when the request is malformed or tries to leave the root (sibling directories
 * such as `web-tests/`, `..` traversals in either separator style, encoded traversal, dotfiles).
 * @param {string} rawUrl
 * @returns {string|null} absolute path inside the web root
 */
export function resolveRequestPath(rawUrl) {
  const rawPath = (rawUrl || '/').split('?')[0].split('#')[0];
  let decodedPath;
  try {
    decodedPath = decodeURIComponent(rawPath);
  } catch {
    return null; // malformed percent-encoding
  }
  if (decodedPath.includes('\0')) return null;

  const relRequest = decodedPath === '/' ? 'index.html' : decodedPath.replace(/^[/\\]+/, '');
  const resolvedPath = path.resolve(WEB_ROOT, relRequest);
  if (!isContainedRelativePath(path.relative(WEB_ROOT, resolvedPath))) return null;
  return resolvedPath;
}

export function createStaticServer() {
  const root = realWebRoot();

  return http.createServer((req, res) => {
    const resolvedPath = resolveRequestPath(req.url);
    if (!resolvedPath) {
      res.writeHead(403, { ...BASE_HEADERS, 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Forbidden');
      return;
    }

    // Second containment check after resolving symlinks: a link inside web/ must not point outside it.
    let realPath;
    try {
      realPath = fs.realpathSync(resolvedPath);
    } catch {
      res.writeHead(404, { ...BASE_HEADERS, 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Not Found');
      return;
    }
    if (!isContainedRelativePath(path.relative(root, realPath))) {
      res.writeHead(403, { ...BASE_HEADERS, 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Forbidden');
      return;
    }

    fs.readFile(realPath, (err, content) => {
      if (err) {
        res.writeHead(404, { ...BASE_HEADERS, 'Content-Type': 'text/plain; charset=utf-8' });
        res.end('Not Found');
        return;
      }

      const ext = path.extname(realPath).toLowerCase();
      res.writeHead(200, {
        ...BASE_HEADERS,
        'Content-Type': MIME_TYPES[ext] || 'application/octet-stream',
      });
      res.end(content);
    });
  });
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const server = createStaticServer();
  server.listen(PORT, HOST, () => {
    console.log(`WoW: Forever AH Profit Cockpit running at http://${HOST}:${PORT}`);
  });
}
