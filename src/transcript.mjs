const timing = /^((?:\d{2,}:)?\d{2}:\d{2}[.,]\d{3})\s+-->\s+((?:\d{2,}:)?\d{2}:\d{2}[.,]\d{3})(?:\s+.*)?$/;
const entities = { amp: '&', lt: '<', gt: '>', nbsp: ' ', lrm: '\u200e', rlm: '\u200f', quot: '"', apos: "'" };

function seconds(value) {
  const parts = value.replace(',', '.').split(':').map(Number);
  if (parts.at(-1) >= 60 || parts.at(-2) >= 60) return NaN;
  return parts.reduce((accumulator, part) => accumulator * 60 + part, 0);
}

function cueText(value) {
  return value
    .replace(/<v(?:\.[^\s>]+)?\s+([^>]+)>/gi, '$1: ')
    .replace(/<[^>]*>/g, '')
    .replace(/&(#x[\da-f]+|#\d+|[a-z]+);/gi, (match, entity) => {
      if (!entity.startsWith('#')) return entities[entity] ?? match;
      const code = entity.startsWith('#x') ?
        Number.parseInt(entity.slice(2), 16) : Number(entity.slice(1));
      return Number.isInteger(code) && code > 0 && code <= 0x10ffff ?
        String.fromCodePoint(code) : match;
    })
    .trim();
}

export function parseTranscript(source) {
  const lines = source.replace(/^\ufeff/, '').replace(/\r\n?/g, '\n').split('\n');
  const cues = [];
  const isVtt = /^WEBVTT(?:\s|$)/.test(lines[0]);
  let index = 0;
  if (isVtt) {
    while (index < lines.length && lines[index].trim()) index++;
  }
  for (; index < lines.length; index++) {
    if (isVtt && /^(NOTE(?:\s|$)|STYLE\s*$|REGION\s*$)/.test(lines[index])) {
      while (index + 1 < lines.length && lines[index + 1].trim()) index++;
      continue;
    }
    const match = timing.exec(lines[index].trim());
    if (!match) continue;
    const start = seconds(match[1]);
    const end = seconds(match[2]);
    const payload = [];
    while (index + 1 < lines.length && lines[index + 1].trim() &&
        !timing.test(lines[index + 1].trim())) {
      payload.push(lines[++index]);
    }
    const text = cueText(payload.join('\n'));
    if (Number.isFinite(start) && end > start && text) cues.push({ start, end, text });
  }
  if (!cues.length) throw new Error('没有读到有效的 SRT 或 WebVTT 时间字幕。');
  if (cues.length > 10000) throw new Error('字幕行数过多。');
  return cues.sort((a, b) => a.start - b.start);
}

export function activeCue(cues, time) {
  let lo = 0;
  let hi = cues.length;
  while (lo < hi) {
    const middle = (lo + hi) >>> 1;
    if (cues[middle].start <= time) lo = middle + 1;
    else hi = middle;
  }
  for (let i = lo - 1; i >= 0; i--) {
    if (time < cues[i].end) return i;
  }
  return -1;
}
