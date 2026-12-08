import { cp, mkdir, readdir, rm } from 'node:fs/promises';

const source = new URL('../src/', import.meta.url);
const dist = new URL('../dist/', import.meta.url);
const names = ['index.html', 'styles.css', 'app.mjs', 'catalog.mjs', 'transcript.mjs'];

await mkdir(dist, { recursive: true });
for (const name of await readdir(dist)) {
  if (!names.includes(name)) {
    throw new Error('dist contains an unexpected entry: ' + name);
  }
}
for (const name of names) {
  const output = new URL(name, dist);
  await rm(output, { force: true });
  await cp(new URL(name, source), output);
}
console.log('Built dist/ (' + names.length + ' static files)');
