import { decodeText, getText, httpsUrl, loadFeed, picks, searchCatalog } from './catalog.mjs';
import { activeCue, parseTranscript } from './transcript.mjs';

const $ = selector => document.querySelector(selector);
const main = $('#main');
const audio = $('#audio');
const player = $('#player');
const cuesPanel = $('#cues');
const seekInput = $('#seek');
const storeKey = 'shiyin-podcast-v1';
const sizeLimit = 3 * 1024 * 1024;
const rates = [0.75, 1, 1.25, 1.5, 1.75, 2];

function savedState() {
  try {
    const data = JSON.parse(localStorage.getItem(storeKey) || '{}');
    return {
      favorites: Array.isArray(data.favorites) ? data.favorites.filter(validEpisode) : [],
      last: validEpisode(data.last) ? data.last : null,
      positions: data.positions && typeof data.positions === 'object' ? data.positions : {},
      rate: rates.includes(data.rate) ? data.rate : 1,
      theme: ['system', 'light', 'dark'].includes(data.theme) ? data.theme : 'system',
    };
  } catch {
    return { favorites: [], last: null, positions: {}, rate: 1, theme: 'system' };
  }
}
function validEpisode(item) {
  return !!(item && typeof item.id === 'string' && typeof item.title === 'string' &&
    typeof item.show === 'string' && httpsUrl(item.audio));
}
const saved = savedState();
let tab = 'discover';
let category = '全部';
let searchTerm = '';
let searchResults = null;
let detail = null;
let catalogAction;
let episode = null;
let sourceRevision = 0;
let captionRevision = 0;
let captionRequest;
let audioTimer;
let noticeTimer;
let lastWrite = 0;
let restorePosition = null;
let scrub = false;
let cues = [];
let active = -1;
let following = true;
let ignoreScrollUntil = 0;
let cueButtons = [];

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text != null) node.textContent = text;
  return node;
}
function button(className, text, handler) {
  const node = element('button', className, text);
  node.type = 'button';
  node.addEventListener('click', handler);
  return node;
}
function notify(text) {
  const node = $('#notice');
  node.textContent = text;
  node.hidden = false;
  clearTimeout(noticeTimer);
  noticeTimer = setTimeout(() => { node.hidden = true; }, 3500);
}
function persist() {
  try {
    localStorage.setItem(storeKey, JSON.stringify(saved));
  } catch {
    if (!$('#notice').textContent.includes('本地存储')) notify('本地存储不可用，改动仅保留在当前页面。');
  }
}
function format(time) {
  if (!Number.isFinite(time)) return '—';
  const minutes = Math.floor(time / 60);
  const second = String(Math.floor(time % 60)).padStart(2, '0');
  return minutes >= 60 ? Math.floor(minutes / 60) + ':' +
    String(minutes % 60).padStart(2, '0') + ':' + second : minutes + ':' + second;
}
function timeFor(item) {
  const value = saved.positions[item?.id]?.time;
  return Number.isFinite(value) && value > 0 ? value : 0;
}
function applyTheme() {
  document.documentElement.dataset.theme = saved.theme;
  $('#theme').textContent = { system: '◐', light: '☀', dark: '☾' }[saved.theme];
  $('#theme').title = { system: '跟随系统', light: '浅色', dark: '深色' }[saved.theme];
  $('meta[name="theme-color"]').content = getComputedStyle(document.documentElement)
    .getPropertyValue('--bg').trim();
}
$('#theme').addEventListener('click', () => {
  saved.theme = { system: 'light', light: 'dark', dark: 'system' }[saved.theme];
  applyTheme();
  persist();
});
matchMedia('(prefers-color-scheme: dark)').addEventListener('change', applyTheme);

function cover(url, title, kind = '') {
  const node = element('div', 'cover ' + kind);
  const fallback = element('span', 'cover-fallback', title?.trim().at(0)?.toUpperCase() || '♪');
  fallback.setAttribute('aria-hidden', 'true');
  node.append(fallback);
  if (httpsUrl(url)) {
    const image = element('img');
    image.alt = '';
    image.loading = 'lazy';
    image.referrerPolicy = 'no-referrer';
    image.addEventListener('load', () => { fallback.hidden = true; }, { once: true });
    image.addEventListener('error', () => image.remove(), { once: true });
    image.src = url;
    node.append(image);
  }
  return node;
}
function enterTab(next) {
  catalogAction?.abort();
  if (searchResults === '正在搜索节目…') searchResults = null;
  tab = next;
  detail = null;
  for (const node of document.querySelectorAll('[data-tab]')) {
    if (node.dataset.tab === next) node.setAttribute('aria-current', 'page');
    else node.removeAttribute('aria-current');
  }
  render();
  main.focus();
  window.scrollTo(0, 0);
}
for (const node of document.querySelectorAll('[data-tab]')) {
  node.addEventListener('click', () => enterTab(node.dataset.tab));
}
function heading(title, description) {
  const header = element('section', 'page-heading');
  header.append(element('h1', '', title), element('p', '', description));
  return header;
}
function render() {
  main.replaceChildren();
  if (detail) renderDetail();
  else if (tab === 'discover') renderDiscover();
  else if (tab === 'search') renderSearch();
  else renderLibrary();
}
function renderDiscover() {
  main.append(heading('发现播客', '按主题找节目，也可以导入你常听的 RSS。'));
  const choices = element('div', 'categories');
  for (const label of ['全部', ...picks.map(pick => pick.category)]) {
    const chip = button('pill', label, () => {
      category = label;
      render();
      [...document.querySelectorAll('.categories button')].find(node => node.textContent === label)?.focus();
    });
    chip.setAttribute('aria-pressed', String(label === category));
    choices.append(chip);
  }
  main.append(choices);
  const list = element('section', 'pick-list');
  for (const pick of picks.filter(item => category === '全部' || item.category === category)) {
    const card = button('pick ' + pick.tone, '', () => openFeed(pick.feed));
    const content = element('div', 'pick-copy');
    content.append(element('small', '', pick.category), element('h2', '', pick.title),
      element('p', '', pick.description), element('span', 'pick-action', '浏览单集  ↗'));
    const graphic = element('span', 'graphic ' + pick.symbol);
    graphic.setAttribute('aria-hidden', 'true');
    for (let i = 0; i < 5; i++) graphic.append(element('i'));
    card.append(content, graphic);
    list.append(card);
  }
  main.append(list);
}
function makeForm(label, placeholder, actionLabel, submit, type = 'search') {
  const form = element('form', 'form');
  const caption = element('label', 'form-label', label);
  const line = element('div', 'form-line');
  const field = element('input');
  field.type = type;
  field.id = type === 'url' ? 'feed-input' : 'search-input';
  field.placeholder = placeholder;
  field.required = true;
  field.maxLength = type === 'url' ? 2000 : 150;
  if (type === 'url') field.inputMode = 'url';
  caption.htmlFor = field.id;
  const action = element('button', 'pill accent', actionLabel);
  action.type = 'submit';
  line.append(field, action);
  form.append(caption, line);
  form.addEventListener('submit', event => {
    event.preventDefault();
    if (field.value.trim()) submit(field.value.trim());
  });
  return { form, field };
}
function renderSearch() {
  main.append(heading('搜索', '输入英文节目名，或粘贴节目提供的 RSS 链接。'));
  const search = makeForm('节目名称', '例如 Podnews Daily', '搜索', runSearch);
  search.field.value = searchTerm;
  const rss = makeForm('导入 RSS', 'https://…', '导入', openFeed, 'url');
  const results = element('section', 'search-results');
  results.id = 'search-results';
  results.setAttribute('aria-live', 'polite');
  main.append(search.form, rss.form, results);
  renderSearchResults();
}
function renderSearchResults() {
  const results = $('#search-results');
  if (!results) return;
  results.replaceChildren();
  if (searchResults == null) return;
  if (typeof searchResults === 'string') {
    results.append(element('p', 'message', searchResults));
  } else if (!searchResults.length) {
    results.append(element('p', 'message', '没有找到可导入的节目，试试更短的关键词。'));
  } else {
    results.append(element('h2', '', '搜索结果'));
    for (const item of searchResults) {
      results.append(textRow(item.title, item.author, () => openFeed(item.feed), '›'));
    }
  }
}
async function runSearch(term) {
  catalogAction?.abort();
  const action = catalogAction = new AbortController();
  searchTerm = term;
  searchResults = '正在搜索节目…';
  renderSearchResults();
  try {
    const result = await searchCatalog(term, action.signal);
    if (!action.signal.aborted) searchResults = result;
  } catch (error) {
    if (!action.signal.aborted) searchResults = error.message || '搜索暂时不可用。';
  }
  if (!action.signal.aborted) renderSearchResults();
}
async function openFeed(url) {
  if (!httpsUrl(url)) {
    notify('请输入公开的 HTTPS RSS 地址。');
    return;
  }
  catalogAction?.abort();
  if (searchResults === '正在搜索节目…') searchResults = null;
  const action = catalogAction = new AbortController();
  detail = { url, loading: true };
  render();
  main.focus();
  window.scrollTo(0, 0);
  try {
    const show = await loadFeed(url, action.signal);
    if (action.signal.aborted) return;
    detail = { show, url, limit: 20 };
  } catch (error) {
    if (action.signal.aborted) return;
    detail = { url, error: error.message || '导入失败。' };
  }
  render();
}
function renderDetail() {
  main.append(button('pill detail-back', '‹ 返回', () => enterTab(tab)));
  if (!detail.show) {
    const status = element('p', 'message', detail.loading ? '正在读取节目 RSS…' : detail.error);
    status.setAttribute('role', 'status');
    main.append(status);
    if (!detail.loading) main.append(button('pill accent', '重试', () => openFeed(detail.url)));
    return;
  }
  const { show, limit } = detail;
  const info = element('header', 'show-info');
  const copy = element('div');
  copy.append(element('h1', '', show.title));
  if (show.author) copy.append(element('p', '', show.author));
  const feed = element('a', 'feed-link', '节目 RSS ↗');
  feed.href = show.feed;
  feed.target = '_blank';
  feed.rel = 'noopener noreferrer';
  copy.append(feed);
  info.append(cover(show.art, show.title), copy);
  main.append(info);
  if (show.description) main.append(element('p', 'description', show.description.slice(0, 680)));
  main.append(element('h2', 'list-title', '单集'));
  const list = element('section', 'episode-list');
  for (const item of show.episodes.slice(0, limit)) list.append(episodeRow(item));
  main.append(list);
  if (show.episodes.length > limit) {
    const more = button('pill more', '加载更多单集', () => {
      const start = detail.limit;
      detail.limit += 20;
      const rows = show.episodes.slice(start, detail.limit).map(episodeRow);
      list.append(...rows);
      rows[0]?.querySelector('button').focus();
      if (show.episodes.length <= detail.limit) more.remove();
    });
    main.append(more);
  }
}
function textRow(title, meta, handler, action = '▶') {
  const row = button('row-main', '', handler);
  const copy = element('span', 'row-copy');
  copy.append(element('strong', '', title));
  if (meta) copy.append(element('small', '', meta));
  const arrow = element('span', 'row-arrow', action);
  arrow.setAttribute('aria-hidden', 'true');
  row.append(copy, arrow);
  return row;
}
function episodeRow(item, library = false) {
  const row = element('article', 'episode-row');
  const date = item.date ? new Date(item.date) : null;
  const meta = library ? item.show : [
    date && Number.isFinite(date.getTime()) ? new Intl.DateTimeFormat('zh-CN').format(date) : '',
    item.transcripts?.length ? '时间字幕' : '',
  ].filter(Boolean).join(' · ');
  const play = textRow(item.title, meta, () => {
    selectEpisode(item, true);
    openPlayer();
  });
  play.setAttribute('aria-label', '播放 ' + item.title);
  const favorite = button('round row-favorite', '♡', () => toggleFavorite(item));
  favorite.dataset.favorite = item.id;
  syncFavorite(favorite, item);
  row.append(play, favorite);
  return row;
}
function renderLibrary() {
  main.append(heading('我的', '在这台浏览器继续收听和查看收藏。'));
  if (saved.last) {
    main.append(element('h2', 'list-title', '继续收听'));
    const time = timeFor(saved.last);
    const row = textRow(saved.last.title, saved.last.show + ' · ' + format(time), () => {
      selectEpisode(saved.last, true);
      openPlayer();
    });
    main.append(row);
  }
  main.append(element('h2', 'list-title', '收藏的单集'));
  if (saved.favorites.length) {
    const list = element('div', 'episode-list');
    for (const item of saved.favorites) list.append(episodeRow(item, true));
    main.append(list);
  } else {
    main.append(element('p', 'message', '还没有收藏。在单集旁点一下爱心即可收藏。'));
  }
}
function syncFavorite(node, item) {
  if (!item) return;
  const found = saved.favorites.some(entry => entry.id === item.id);
  node.textContent = found ? '♥' : '♡';
  node.setAttribute('aria-pressed', String(found));
  node.setAttribute('aria-label', (found ? '取消收藏 ' : '收藏 ') + item.title);
}
function toggleFavorite(item) {
  if (!item) return;
  const found = saved.favorites.some(entry => entry.id === item.id);
  saved.favorites = found ? saved.favorites.filter(entry => entry.id !== item.id) :
    [item, ...saved.favorites];
  persist();
  syncFavorite($('#player-favorite'), episode);
  for (const node of document.querySelectorAll('[data-favorite]')) {
    if (node.dataset.favorite === item.id) syncFavorite(node, item);
  }
  if (tab === 'library' && !detail) render();
}
$('#player-favorite').addEventListener('click', () => toggleFavorite(episode));

function saveProgress(force = false, completed = false) {
  if (!episode || restorePosition !== null || audio.readyState < 1) return;
  const now = Date.now();
  if (!force && now - lastWrite < 2000) return;
  lastWrite = now;
  saved.positions[episode.id] = { time: completed || audio.ended ? 0 : audio.currentTime, at: now };
  const records = Object.entries(saved.positions).sort((a, b) => b[1].at - a[1].at);
  saved.positions = Object.fromEntries(records.slice(0, 200));
  persist();
}
function selectEpisode(item, autoplay = false) {
  if (!validEpisode(item)) return;
  if (episode?.id === item.id) {
    if (autoplay) playAudio();
    return;
  }
  saveProgress(true);
  clearTimeout(audioTimer);
  sourceRevision++;
  audio.pause();
  episode = item;
  saved.last = item;
  persist();
  restorePosition = timeFor(item);
  lastWrite = 0;
  scrub = false;
  setAudioMessage('');
  audio.src = item.audio;
  audio.playbackRate = saved.rate;
  $('#speed').value = String(saved.rate);
  $('#mini').hidden = false;
  $('#mini-art').replaceChildren(cover(item.art, item.show));
  $('#player-art').replaceChildren(cover(item.art, item.show));
  $('#mini-title').textContent = $('#player-title').textContent = item.title;
  $('#mini-show').textContent = $('#player-show').textContent = item.show;
  syncFavorite($('#player-favorite'), item);
  refreshProgress();
  bindMediaSession();
  loadCaptions();
  if (autoplay) playAudio();
}
function setAudioMessage(message) {
  const status = $('#audio-status');
  status.textContent = message;
  status.hidden = !message;
}
function waitForAudio() {
  clearTimeout(audioTimer);
  if (audio.paused || audio.ended) return;
  audioTimer = setTimeout(() => setAudioMessage('音频加载较久。可暂停后重试，或换一个单集。'), 15000);
}
function playAudio() {
  if (!episode) return;
  if (audio.error) {
    restorePosition = timeFor(episode);
    audio.load();
  }
  if (audio.ended) audio.currentTime = 0;
  const revision = sourceRevision;
  setAudioMessage('');
  audio.play().catch(error => {
    if (revision === sourceRevision && error.name !== 'AbortError') {
      setAudioMessage('音频无法播放。请检查网络后重试，或换一个单集。');
      if (!player.open) notify('音频无法播放。');
    }
  });
  waitForAudio();
}
function togglePlay() {
  if (audio.paused || audio.ended) playAudio();
  else audio.pause();
}
function seek(time) {
  if (!Number.isFinite(time) || audio.readyState < 1) return;
  const end = Number.isFinite(audio.duration) ? audio.duration : Infinity;
  audio.currentTime = Math.max(0, Math.min(time, end));
  refreshProgress();
}
function refreshProgress() {
  const duration = audio.duration;
  const known = Number.isFinite(duration) && duration > 0;
  const time = restorePosition ?? audio.currentTime;
  seekInput.disabled = !known;
  seekInput.max = known ? String(duration) : '0';
  if (!scrub) seekInput.value = known ? String(time) : '0';
  $('#elapsed').textContent = format(scrub ? Number(seekInput.value) : time);
  $('#duration').textContent = format(duration);
  $('#mini-progress').value = known ? Math.max(0, Math.min(time / duration, 1)) : 0;
  syncCue(time);
}
function syncPlayState() {
  const playing = !audio.paused && !audio.ended;
  for (const node of [$('#play'), $('#mini-play')]) {
    node.textContent = playing ? 'Ⅱ' : '▶';
    node.setAttribute('aria-label', playing ? '暂停' : '播放');
  }
  if ('mediaSession' in navigator) navigator.mediaSession.playbackState = playing ? 'playing' : 'paused';
}
function updateMediaPosition() {
  if (!('mediaSession' in navigator) || !Number.isFinite(audio.duration) || audio.duration <= 0) return;
  navigator.mediaSession.setPositionState?.({
    duration: audio.duration, playbackRate: audio.playbackRate,
    position: Math.max(0, Math.min(audio.currentTime, audio.duration)),
  });
}
function bindMediaSession() {
  if (!('mediaSession' in navigator)) return;
  const session = navigator.mediaSession;
  if ('MediaMetadata' in window) {
    session.metadata = new MediaMetadata({
      title: episode.title, artist: episode.show,
      artwork: httpsUrl(episode.art) ? [{ src: episode.art }] : [],
    });
  }
  for (const [action, handler] of Object.entries({
    play: playAudio, pause: () => audio.pause(), stop: () => { audio.pause(); seek(0); },
    seekbackward: event => seek(audio.currentTime - (event.seekOffset ?? 15)),
    seekforward: event => seek(audio.currentTime + (event.seekOffset ?? 30)),
    seekto: event => seek(event.seekTime),
  })) {
    try { session.setActionHandler(action, handler); } catch { /* 浏览器支持的操作不同。 */ }
  }
}
function openPlayer() {
  if (!episode || player.open) return;
  player.showModal();
  if (following) scrollToCue();
}
$('#open-player').addEventListener('click', openPlayer);
$('#close-player').addEventListener('click', () => player.close());
$('#play').addEventListener('click', togglePlay);
$('#mini-play').addEventListener('click', togglePlay);
$('#back15').addEventListener('click', () => seek(audio.currentTime - 15));
$('#forward30').addEventListener('click', () => seek(audio.currentTime + 30));
seekInput.addEventListener('input', () => { scrub = true; $('#elapsed').textContent = format(Number(seekInput.value)); });
seekInput.addEventListener('change', () => { scrub = false; seek(Number(seekInput.value)); });
$('#speed').addEventListener('change', event => {
  saved.rate = Number(event.target.value);
  audio.playbackRate = saved.rate;
  persist();
});
audio.addEventListener('loadedmetadata', () => {
  if (!episode) return;
  if (restorePosition !== null && restorePosition > 0) {
    const duration = audio.duration;
    audio.currentTime = Number.isFinite(duration) ? Math.min(restorePosition, Math.max(0, duration - 0.25)) : restorePosition;
  }
  restorePosition = null;
  refreshProgress();
  updateMediaPosition();
});
for (const event of ['timeupdate', 'durationchange', 'seeked', 'ratechange']) {
  audio.addEventListener(event, () => {
    refreshProgress();
    if (event === 'seeked' || event === 'timeupdate') saveProgress(event === 'seeked');
    updateMediaPosition();
  });
}
audio.addEventListener('play', syncPlayState);
audio.addEventListener('pause', () => { clearTimeout(audioTimer); syncPlayState(); saveProgress(true); });
audio.addEventListener('playing', () => { clearTimeout(audioTimer); setAudioMessage(''); });
audio.addEventListener('waiting', waitForAudio);
audio.addEventListener('stalled', waitForAudio);
audio.addEventListener('ended', () => { syncPlayState(); saveProgress(true, true); });
audio.addEventListener('error', () => {
  if (audio.error) {
    clearTimeout(audioTimer);
    setAudioMessage('无法载入此单集的音频。可点击播放重试。');
    if (!player.open) notify('无法载入此单集的音频。');
  }
});
window.addEventListener('pagehide', () => saveProgress(true));
document.addEventListener('visibilitychange', () => {
  if (document.hidden) saveProgress(true);
});

function setCaptions(next, message, manual = false) {
  cues = next;
  active = -1;
  following = true;
  $('#follow').hidden = true;
  $('#restore-transcript').hidden = !manual;
  $('#transcript-status').textContent = message;
  cueButtons = cues.map(cue => {
    const row = button('cue', '', () => seek(cue.start));
    row.append(element('time', '', format(cue.start)), element('span', '', cue.text));
    return row;
  });
  cuesPanel.replaceChildren(...cueButtons);
  cuesPanel.hidden = !cues.length;
  ignoreScrollUntil = performance.now() + 150;
  cuesPanel.scrollTop = 0;
  syncCue(restorePosition ?? audio.currentTime);
}
async function loadCaptions() {
  captionRequest?.abort();
  const revision = ++captionRevision;
  const request = captionRequest = new AbortController();
  const sources = Array.isArray(episode?.transcripts) ? episode.transcripts : [];
  if (!sources.length) {
    setCaptions([], '这个单集没有 RSS 时间字幕，可以导入本地文件。');
    return;
  }
  setCaptions([], '正在读取发布者提供的时间字幕…');
  for (const source of sources) {
    try {
      const result = await getText(source.url, { signal: request.signal, max: sizeLimit });
      if (revision !== captionRevision) return;
      setCaptions(parseTranscript(result.text), '来源：节目 RSS · ' + source.format.toUpperCase());
      return;
    } catch {
      if (revision !== captionRevision) return;
    }
  }
  setCaptions([], '无法读取 RSS 时间字幕。可以导入本地 SRT 或 VTT。');
}
function scrollToCue() {
  if (!player.open || active < 0) return;
  const node = cueButtons[active];
  const panel = cuesPanel.getBoundingClientRect();
  const row = node.getBoundingClientRect();
  const top = cuesPanel.scrollTop + row.top - panel.top - (panel.height - row.height) / 2;
  ignoreScrollUntil = performance.now() + 150;
  cuesPanel.scrollTop = top;
}
function syncCue(time) {
  const next = activeCue(cues, Math.round(time * 1000) / 1000);
  if (active === next) return;
  if (active >= 0) cueButtons[active]?.removeAttribute('aria-current');
  active = next;
  if (active >= 0) {
    cueButtons[active].setAttribute('aria-current', 'true');
    if (following) scrollToCue();
  }
}
function stopFollowing() {
  if (!cues.length) return;
  following = false;
  $('#follow').hidden = false;
}
cuesPanel.addEventListener('wheel', stopFollowing, { passive: true });
cuesPanel.addEventListener('touchmove', stopFollowing, { passive: true });
cuesPanel.addEventListener('keydown', event => {
  if (['ArrowDown', 'ArrowUp', 'PageDown', 'PageUp', 'Home', 'End'].includes(event.key)) stopFollowing();
});
cuesPanel.addEventListener('scroll', () => {
  if (performance.now() > ignoreScrollUntil) stopFollowing();
}, { passive: true });
$('#follow').addEventListener('click', () => {
  following = true;
  $('#follow').hidden = true;
  scrollToCue();
});
$('#transcript-file').addEventListener('change', async event => {
  const file = event.target.files[0];
  event.target.value = '';
  if (!file) return;
  if (!/\.(srt|vtt)$/i.test(file.name) || file.size > sizeLimit) {
    $('#transcript-status').textContent = '请选择 3 MB 以内的 SRT 或 VTT 文件。';
    return;
  }
  const revision = ++captionRevision;
  captionRequest?.abort();
  try {
    const next = parseTranscript(decodeText(new Uint8Array(await file.arrayBuffer())));
    if (revision === captionRevision) setCaptions(next, '来源：本地文件 · ' + file.name, true);
  } catch (error) {
    if (revision !== captionRevision) return;
    $('#transcript-status').textContent = error.message || '无法读取此字幕文件。';
    $('#restore-transcript').hidden = !episode?.transcripts?.length;
  }
});
$('#restore-transcript').addEventListener('click', loadCaptions);

applyTheme();
render();
if (saved.last) selectEpisode(saved.last);
