import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { activeCue, parseTranscript } from '../src/transcript.mjs';
import { getText, httpsUrl } from '../src/catalog.mjs';

const fixture = name => readFile(new URL('fixtures/' + name, import.meta.url), 'utf8');

test('parses SRT and finds active subtitle at boundaries and gaps', async () => {
  const cues = parseTranscript(await fixture('sample.srt'));
  assert.equal(cues.length, 3);
  assert.deepEqual(cues[1], { start: 5.5, end: 7, text: 'Second cue & its text.' });
  assert.equal(activeCue(cues, 2), -1);
  assert.equal(activeCue(cues, 5.5), 1);
  assert.equal(activeCue(cues, 7), -1);
});

test('parses WebVTT cue ids, alignment, voice tags and original languages', async () => {
  const cues = parseTranscript(await fixture('sample.vtt'));
  assert.equal(cues.length, 2);
  assert.deepEqual(cues[0], { start: 0.25, end: 2, text: 'Speaker: Original & clear' });
  assert.equal(cues[1].text, '日本語の字幕');
  assert.throws(() => parseTranscript('hi'), /有效/);
});

test('uses latest overlapping active cue, falling back to earlier one', () => {
  const cues = [{ start: 0, end: 8 }, { start: 1, end: 2 }, { start: 3, end: 4 }];
  assert.equal(activeCue(cues, 1), 1);
  assert.equal(activeCue(cues, 4), 0);
  assert.equal(activeCue(cues, 8), -1);
});

test('only accepts supported public HTTPS URL syntax', () => {
  for (const url of ['', 'http://example.org/a', 'https://localhost/a', 'https://127.0.0.1/a',
    'https://[::1]/a', 'https://a.local/a', 'https://user@example.org/a', 'https://example.org:999/a']) {
    assert.equal(httpsUrl(url), null, url);
  }
  assert.equal(httpsUrl('/media#fragment', 'https://example.org/feed'), 'https://example.org/media');
});

test('bounds catalog response body and times out a stalled request', async () => {
  await assert.rejects(getText('https://example.org/a', {
    max: 2, fetcher: async () => new Response('abc'),
  }), /过大/);
  await assert.rejects(getText('https://example.org/a', {
    timeout: 5, fetcher: async (_url, { signal }) => new Promise((_, reject) => {
      signal.addEventListener('abort', () => reject(signal.reason), { once: true });
    }),
  }), /超时/);
});

test('honors caller cancellation and surfaces status errors', async () => {
  const cancel = new AbortController();
  cancel.abort();
  await assert.rejects(getText('https://example.org/a', {
    signal: cancel.signal,
    fetcher: async (_url, { signal }) => signal.throwIfAborted(),
  }), { name: 'AbortError' });
  await assert.rejects(getText('https://example.org/a', {
    fetcher: async () => new Response('bad', { status: 503 }),
  }), /503/);
});
