const podcastNamespaces = new Set([
  'https://podcastindex.org/namespace/1.0',
  'https://podcastindex.org/namespace/1.0/',
  'https://github.com/Podcastindex-org/podcast-namespace/blob/main/docs/1.0.md',
]);
const itunes = 'http://www.itunes.com/dtds/podcast-1.0.dtd';

export function httpsUrl(value, base) {
  if (typeof value !== 'string' || !value.trim()) return null;
  try {
    const url = new URL(value.trim(), base);
    if (url.protocol !== 'https:' || url.username || url.password || url.port ||
        !/^[a-z\d-]+(?:\.[a-z\d-]+)+$/i.test(url.hostname) ||
        !/[a-z]/i.test(url.hostname.split('.').at(-1)) ||
        /\.(?:localhost|local|internal|lan|test|invalid|onion)$/i.test(url.hostname)) {
      return null;
    }
    url.hash = '';
    return url.href;
  } catch {
    return null;
  }
}

export async function getText(url, {
  signal, max = 12 * 1024 * 1024, timeout = 15000, fetcher = fetch,
} = {}) {
  if (!httpsUrl(url)) throw new Error('请输入公开的 HTTPS 地址。');
  const controller = new AbortController();
  const abort = () => controller.abort(signal.reason);
  if (signal?.aborted) abort();
  else signal?.addEventListener('abort', abort, { once: true });
  const timer = setTimeout(() => controller.abort(new DOMException('连接超时，请重试。', 'TimeoutError')), timeout);
  try {
    const response = await fetcher(url, {
      signal: controller.signal, credentials: 'omit', referrerPolicy: 'no-referrer',
    });
    if (!httpsUrl(response.url || url)) throw new Error('服务器跳转到不支持的地址。');
    if (!response.ok) throw new Error('服务器返回 HTTP ' + response.status + '。');
    if (Number(response.headers.get('content-length')) > max) {
      await response.body?.cancel();
      throw new Error('文件过大，无法读取。');
    }
    const reader = response.body.getReader();
    const chunks = [];
    let size = 0;
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.length;
      if (size > max) {
        await reader.cancel();
        throw new Error('文件过大，无法读取。');
      }
      chunks.push(value);
    }
    const bytes = new Uint8Array(size);
    let offset = 0;
    for (const chunk of chunks) {
      bytes.set(chunk, offset);
      offset += chunk.length;
    }
    return { text: decodeText(bytes), url: response.url || url };
  } catch (error) {
    if (controller.signal.aborted) throw controller.signal.reason;
    if (error instanceof TypeError) {
      throw new Error('浏览器无法读取这个地址。请检查网络，或换用允许跨域访问的公开源。');
    }
    throw error;
  } finally {
    clearTimeout(timer);
    signal?.removeEventListener('abort', abort);
  }
}

export function decodeText(bytes) {
  const label = bytes[0] === 0xff && bytes[1] === 0xfe ? 'utf-16le' :
    bytes[0] === 0xfe && bytes[1] === 0xff ? 'utf-16be' : 'utf-8';
  return new TextDecoder(label).decode(bytes);
}

function child(element, name, namespace = null) {
  return [...element.children].find(node => node.localName === name && node.namespaceURI === namespace);
}

function value(element, name, namespace = null) {
  return child(element, name, namespace)?.textContent.trim() ?? '';
}

export function parseRss(source, feed, Parser = DOMParser) {
  if (/<!DOCTYPE\b/i.test(source)) throw new Error('这个 RSS 使用了不支持的文档声明。');
  const doc = new Parser().parseFromString(source, 'application/xml');
  const channel = child(doc.documentElement, 'channel');
  if (doc.documentElement.localName !== 'rss' || !channel) {
    throw new Error('这个地址没有返回有效的播客 RSS。');
  }
  const title = value(channel, 'title');
  if (!title) throw new Error('RSS 里缺少节目名称。');
  const image = child(channel, 'image');
  const art = httpsUrl(child(channel, 'image', itunes)?.getAttribute('href'), feed) ||
    (image ? httpsUrl(value(image, 'url'), feed) : null);
  const episodes = [];
  const seen = new Set();
  for (const item of channel.children) {
    if (item.localName !== 'item' || item.namespaceURI) continue;
    const enclosure = [...item.children].find(node => {
      if (node.localName !== 'enclosure' || node.namespaceURI) return false;
      const mime = node.getAttribute('type')?.split(';')[0].trim().toLowerCase();
      return (!mime || mime.startsWith('audio/') || mime === 'application/octet-stream') &&
        httpsUrl(node.getAttribute('url'), feed);
    });
    const episodeTitle = value(item, 'title');
    if (!enclosure || !episodeTitle) continue;
    const audio = httpsUrl(enclosure.getAttribute('url'), feed);
    const id = JSON.stringify([feed, value(item, 'guid') || audio]);
    if (seen.has(id)) continue;
    seen.add(id);
    const transcripts = [];
    for (const node of item.children) {
      if (node.localName !== 'transcript' || !podcastNamespaces.has(node.namespaceURI)) continue;
      const url = httpsUrl(node.getAttribute('url'), feed);
      const mime = node.getAttribute('type')?.split(';')[0].trim().toLowerCase();
      if (!url) continue;
      const path = new URL(url).pathname;
      const format = mime === 'text/vtt' || /\.vtt$/i.test(path) ? 'vtt' :
        ['application/srt', 'application/x-subrip', 'text/srt'].includes(mime) ||
        /\.srt$/i.test(path) ? 'srt' : null;
      if (format) transcripts.push({ url, format });
    }
    transcripts.sort((a, b) => Number(b.format === 'vtt') - Number(a.format === 'vtt'));
    episodes.push({
      id, title: episodeTitle, show: title, feed, audio,
      art: httpsUrl(child(item, 'image', itunes)?.getAttribute('href'), feed) || art,
      date: value(item, 'pubDate'), transcripts,
    });
  }
  if (!episodes.length) throw new Error('这个 RSS 没有包含可播放的 HTTPS 音频单集。');
  return {
    title, art, feed, episodes,
    author: value(channel, 'author', itunes),
    description: value(channel, 'description').replace(/<[^>]*>/g, ' ').replace(/\s+/g, ' ').trim(),
  };
}

export async function loadFeed(url, signal) {
  const result = await getText(url, { signal });
  return parseRss(result.text, result.url);
}

export async function searchCatalog(term, signal) {
  const query = new URLSearchParams({
    term, media: 'podcast', entity: 'podcast', country: 'US', limit: '20',
  });
  const result = await getText('https://itunes.apple.com/search?' + query, {
    signal, max: 1024 * 1024,
  });
  const data = JSON.parse(result.text);
  if (!Array.isArray(data.results)) throw new Error('节目目录暂时不可用。');
  const seen = new Set();
  return data.results.flatMap(row => {
    const feed = httpsUrl(row?.feedUrl);
    const title = row?.trackName || row?.collectionName;
    if (row?.kind !== 'podcast' || !feed || typeof title !== 'string' || seen.has(feed)) return [];
    seen.add(feed);
    return [{ title, author: typeof row.artistName === 'string' ? row.artistName : '', feed }];
  });
}

export const picks = [
  {
    title: 'Podnews Daily',
    description: '每天几分钟，了解播客行业的新闻和变化。最新单集通常有时间字幕。',
    category: '播客行业', feed: 'https://podnews.net/rss', tone: 'mint', symbol: 'wave',
  },
  {
    title: 'Acquired',
    description: '沿着一家公司多年的决策，听懂一门生意是怎么长成的。',
    category: '商业', feed: 'https://feeds.transistor.fm/acquired', tone: 'sand', symbol: 'grid',
  },
  {
    title: 'Syntax',
    description: '从浏览器到开发工具，听开发者聊构建网站的日常。',
    category: '科技', feed: 'https://feeds.megaphone.fm/FSI1483080183', tone: 'lilac', symbol: 'code',
  },
];
