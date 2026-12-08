import { readFile } from 'node:fs/promises';
import { createServer } from 'node:http';

const types = {
  'index.html': 'text/html; charset=utf-8',
  'styles.css': 'text/css; charset=utf-8',
  'app.mjs': 'text/javascript; charset=utf-8',
  'catalog.mjs': 'text/javascript; charset=utf-8',
  'transcript.mjs': 'text/javascript; charset=utf-8',
};
const port = Number(process.env.PORT || 4173);
const server = createServer(async (request, response) => {
  const url = new URL(request.url, 'http://localhost');
  const name = url.pathname === '/' ? 'index.html' : url.pathname.slice(1);
  if (!['GET', 'HEAD'].includes(request.method) || !Object.hasOwn(types, name)) {
    response.writeHead(404).end('Not found');
    return;
  }
  try {
    const bytes = await readFile(new URL('../dist/' + name, import.meta.url));
    response.writeHead(200, { 'Content-Type': types[name], 'Cache-Control': 'no-store' });
    response.end(request.method === 'HEAD' ? undefined : bytes);
  } catch {
    response.writeHead(404).end('Run npm run build first.');
  }
});
server.listen(port, '127.0.0.1', () => console.log('http://127.0.0.1:' + port));
