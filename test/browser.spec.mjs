import { readFile } from 'node:fs/promises';
import { chromium, expect, test } from '@playwright/test';

const fixture = name => readFile(new URL('fixtures/' + name, import.meta.url));
const origin = 'http://127.0.0.1:4173';
const feed = 'https://feed.example.org/episodes.xml';
const track = 'https://media.example.org/sample.wav';

function wav() {
  const samples = 8000 * 18;
  const bytes = Buffer.alloc(44 + samples);
  bytes.write('RIFF');
  bytes.writeUInt32LE(bytes.length - 8, 4);
  bytes.write('WAVEfmt ', 8);
  bytes.writeUInt32LE(16, 16);
  bytes.writeUInt16LE(1, 20);
  bytes.writeUInt16LE(1, 22);
  bytes.writeUInt32LE(8000, 24);
  bytes.writeUInt32LE(8000, 28);
  bytes.writeUInt16LE(1, 32);
  bytes.writeUInt16LE(8, 34);
  bytes.write('data', 36);
  bytes.writeUInt32LE(samples, 40);
  bytes.fill(128, 44);
  return bytes;
}

async function openSearch(page) {
  await page.getByRole('navigation').getByRole('button', { name: '搜索' }).click();
}
async function importFeed(page, address) {
  await openSearch(page);
  await page.getByLabel('导入 RSS').fill(address);
  await page.getByRole('button', { name: '导入', exact: true }).click();
}
async function assertPlaying(page) {
  await expect.poll(() => page.locator('audio').evaluate(audio =>
    !audio.paused && audio.currentTime > 0.5), { timeout: 30000 }).toBe(true);
}
async function pauseAndSeek(page, cue) {
  await page.locator('#play').click();
  await expect(page.locator('#play')).toHaveAccessibleName('播放');
  await cue.click();
  await expect.poll(() => page.locator('audio').evaluate(audio => audio.seeking)).toBe(false);
  const position = await page.locator('audio').evaluate(audio => audio.currentTime);
  await expect(cue, 'Audio position after clicking subtitle: ' + position).toHaveAttribute('aria-current', 'true');
  return position;
}

test('phone layout, filters, RSS, player, captions, favorites and restored time with fixtures', async ({ page }) => {
  const pageErrors = [];
  page.on('pageerror', error => pageErrors.push(error.message));
  const headers = { 'access-control-allow-origin': origin };
  await page.route(feed, async route => route.fulfill({
    status: 200, contentType: 'application/rss+xml', headers, body: await fixture('sample.xml'),
  }));
  await page.route('https://feed.example.org/sample.vtt', async route => route.fulfill({
    status: 200, contentType: 'text/vtt', headers, body: await fixture('sample.vtt'),
  }));
  const wave = wav();
  await page.route(track, route => {
    const match = /^bytes=(\d+)-(\d*)$/.exec(route.request().headers().range || '');
    if (!match) return route.fulfill({
      contentType: 'audio/wav', headers: { 'accept-ranges': 'bytes' }, body: wave,
    });
    const start = Number(match[1]);
    const end = match[2] ? Math.min(Number(match[2]), wave.length - 1) : wave.length - 1;
    if (start > end) return route.fulfill({ status: 416, headers: { 'content-range': 'bytes */' + wave.length } });
    const body = wave.subarray(start, end + 1);
    return route.fulfill({
      status: 206, contentType: 'audio/wav',
      headers: { 'accept-ranges': 'bytes', 'content-range': 'bytes ' + start + '-' + end + '/' + wave.length },
      body,
    });
  });
  await page.goto('/');
  await expect(page.getByRole('heading', { name: '发现播客' })).toBeVisible();
  await page.getByRole('button', { name: '科技', exact: true }).click();
  await expect(page.getByRole('heading', { name: 'Syntax' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Acquired' })).toHaveCount(0);
  await page.getByRole('button', { name: '切换浅深色' }).click();
  await page.getByRole('button', { name: '切换浅深色' }).click();
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark');
  await importFeed(page, feed);
  await expect(page.getByRole('heading', { name: 'Sample independent show' })).toBeVisible();
  await expect(page.getByText('Ignore video')).toHaveCount(0);
  await page.getByRole('button', { name: '播放 Sample test episode' }).click();
  await assertPlaying(page);
  await expect(page.getByText('来源：节目 RSS · VTT')).toBeVisible();
  const automatic = page.getByRole('button', { name: /日本語の字幕/ });
  expect(await pauseAndSeek(page, automatic)).toBeCloseTo(8.1, 1);
  await page.locator('#cues').dispatchEvent('wheel', { deltaY: 100 });
  await expect(page.getByRole('button', { name: '回到当前句' })).toBeVisible();
  await page.getByRole('button', { name: '回到当前句' }).click();
  await expect(page.getByRole('button', { name: '回到当前句' })).toBeHidden();
  await page.locator('#transcript-file').setInputFiles(new URL('fixtures/sample.srt', import.meta.url).pathname);
  await expect(page.getByText('来源：本地文件 · sample.srt')).toBeVisible();
  await page.getByRole('button', { name: /Second cue/ }).click();
  await expect(page.getByRole('button', { name: /Second cue/ })).toHaveAttribute('aria-current', 'true');
  await page.locator('#transcript-file').setInputFiles(new URL('fixtures/sample.vtt', import.meta.url).pathname);
  await expect(page.getByText('来源：本地文件 · sample.vtt')).toBeVisible();
  await page.getByRole('button', { name: '恢复 RSS 字幕' }).click();
  await expect(automatic).toBeVisible();
  await automatic.click();
  await expect.poll(() => page.locator('audio').evaluate(audio => audio.seeking)).toBe(false);
  await page.locator('#speed').selectOption('1.5');
  await expect.poll(() => page.locator('audio').evaluate(audio => audio.playbackRate)).toBe(1.5);
  await page.locator('#player-favorite').click();
  await page.getByRole('button', { name: '收起播放器' }).click();
  await expect(page.getByRole('region', { name: '迷你播放器' })).toBeVisible();
  await page.reload();
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark');
  await page.getByRole('button', { name: '我的', exact: true }).click();
  await expect(page.getByRole('heading', { name: '收藏的单集' })).toBeVisible();
  await expect(page.getByRole('button', { name: '取消收藏 Sample test episode' })).toBeVisible();
  await expect.poll(() => page.locator('audio').evaluate(audio => audio.currentTime)).toBeCloseTo(8.1, 1);
  expect(await page.locator('audio').evaluate(audio => audio.paused)).toBe(true);
  expect(pageErrors).toEqual([]);
});

test('live Podnews RSS, published VTT, audio, seek and browser restart', async ({}, testInfo) => {
  test.skip(process.env.LIVE_PODCAST !== '1', 'Set LIVE_PODCAST=1 for the public service.');
  const { launchOptions, proxy, baseURL, viewport, isMobile, hasTouch, userAgent, deviceScaleFactor } = testInfo.project.use;
  const profile = testInfo.outputPath('test-profile');
  const launch = () => chromium.launchPersistentContext(profile, {
    ...launchOptions, proxy, baseURL, viewport, isMobile, hasTouch, userAgent, deviceScaleFactor,
  });
  const responses = [];
  let label;
  let position;
  let browser = await launch();
  try {
    const page = browser.pages()[0];
    page.on('requestfailed', request => {
      const error = request.failure()?.errorText;
      if (error !== 'net::ERR_ABORTED' && /https:\/\/(podnews\.net|op3\.dev)\//.test(request.url())) {
        console.log('Public request failed:', request.url(), error);
      }
    });
    page.on('response', response => {
      if (/podnews\.net\/(rss|audio\/)|op3\.dev\/e/.test(response.url())) {
        responses.push([response.status(), response.url()]);
      }
    });
    await page.goto('/');
    await importFeed(page, 'https://podnews.net/rss');
    await expect(page.getByRole('heading', { name: /Podnews Daily/i })).toBeVisible({ timeout: 25000 });
    const pinned = page.getByRole('button', { name: '播放 New Zealand Podcast Awards announce winners', exact: true });
    const target = await pinned.count() ? pinned : page.locator('.episode-row').first().getByRole('button', { name: /^播放 / });
    label = await target.getAttribute('aria-label');
    await target.click();
    try {
      await assertPlaying(page);
    } catch (error) {
      console.log('Live media diagnostic:', await page.locator('audio').evaluate(audio => ({
        src: audio.currentSrc, readyState: audio.readyState, networkState: audio.networkState,
        error: audio.error?.message, capability: audio.canPlayType('audio/mpeg'),
      })), 'HTTP:', JSON.stringify(responses));
      throw error;
    }
    await expect(page.getByText('来源：节目 RSS · VTT')).toBeVisible({ timeout: 22000 });
    position = await pauseAndSeek(page, page.locator('#cues button').nth(4));
    expect(position).toBeGreaterThan(1);
    await page.locator('#player-favorite').click();
  } finally {
    await browser.close();
  }

  browser = await launch();
  try {
    const page = browser.pages()[0];
    await page.goto('/');
    await page.getByRole('button', { name: '我的', exact: true }).click();
    await expect(page.getByRole('button', { name: label.replace(/^播放 /, '取消收藏 ') })).toBeVisible();
    await expect.poll(() => page.locator('audio').evaluate(audio => audio.currentTime), { timeout: 20000 }).toBeCloseTo(position, 0);
    expect(await page.locator('audio').evaluate(audio => audio.paused)).toBe(true);
    await page.locator('#mini-play').click();
    await expect.poll(() => page.locator('audio').evaluate((audio, previous) =>
      !audio.paused && audio.currentTime > 0.5 + previous, position), { timeout: 20000 }).toBe(true);
    console.log('Verified public episode:', label, 'seek and restart seconds:', position, 'HTTP:', JSON.stringify(responses));
  } finally {
    await browser.close();
  }
});

test('live public Apple search returns English shows with RSS', async ({ page }) => {
  test.skip(process.env.LIVE_PODCAST !== '1', 'Set LIVE_PODCAST=1 for the public service.');
  page.on('requestfailed', request => {
    if (request.url().startsWith('https://itunes.apple.com/')) {
      console.log('Apple request failed:', request.failure()?.errorText);
    }
  });
  await page.goto('/');
  await openSearch(page);
  await page.getByLabel('节目名称').fill('Acquired');
  await page.locator('#main').getByRole('button', { name: '搜索', exact: true }).click();
  await expect(page.getByRole('heading', { name: '搜索结果' })).toBeVisible({ timeout: 20000 });
  await expect(page.locator('#search-results').getByRole('button', { name: /^Acquired\b/i }).first()).toBeVisible();
});
