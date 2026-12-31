// tts-service.cjs — озвучка чата VK через Silero TTS (Proxmox)
// Голос выбирается по «полу» автора: женские/мужские голоса, с ручной картой voice-map.json
const http = require('http');
const fs = require('fs');
const path = require('path');

const TTS_URL = 'http://192.168.1.75:8088/synthesize';
// Токен не хранится в репозитории: задайте его в окружении TTS_TOKEN.
const TTS_TOKEN = process.env.TTS_TOKEN || '';
const CHAT_API = 'https://api.live.vkvideo.ru/v8/channel/kriss-i-fafnir/slot/default/chat/messages?limit=20&order=desc';
const CHANNEL_ID = '39694264';
const OWNER_ID = '33728035';

const PORT = 8902;
const DIR = 'F:\\stream\\Scripts\\tts';
const QUEUE_DIR = path.join(DIR, 'queue');
const MAP_FILE = path.join(DIR, 'voice-map.json');
const ASSIGN_FILE = path.join(DIR, 'voice-assign.json');
const LOG = path.join(DIR, 'tts-service.log');

const FEMALE_VOICES = ['baya', 'kseniya', 'xenia', 'ikaros', 'nymph', 'astraea', 'chaos'];
const MALE_VOICES = ['aidar', 'eugene'];
const SAMPLE_RATE = 24000;
const MAX_TEXT = 300;
const SPEAK_OWNER = true;
const PAUSE_BETWEEN_SPEAKERS_MS = 900;  // пауза между разными людьми
const PAUSE_SAME_SPEAKER_MS = 150;      // пауза между сообщениями одного человека
let lastPlayedNick = '';

if (!fs.existsSync(QUEUE_DIR)) fs.mkdirSync(QUEUE_DIR, { recursive: true });

function log(msg) {
  const line = new Date().toISOString().slice(11, 19) + ' ' + msg;
  console.log(line);
  try { fs.appendFileSync(LOG, line + '\r\n'); } catch (e) {}
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// ---------- gender map ----------
function loadMap() {
  try { return JSON.parse(fs.readFileSync(MAP_FILE, 'utf8')); } catch (e) { return {}; }
}
let voiceMap = loadMap();
setInterval(() => { voiceMap = loadMap(); }, 10000);

// ---------- voice assignment: один ник = один голос, стараемся не повторяться ----------
function loadAssign() {
  try { return JSON.parse(fs.readFileSync(ASSIGN_FILE, 'utf8')); } catch (e) { return {}; }
}
let assignMap = loadAssign();

function hash(s) {
  let h = 0;
  for (let i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) | 0;
  return Math.abs(h);
}

function guessGender(nick) {
  const key = String(nick || '').toLowerCase().trim();
  if (voiceMap[key] === 'f' || voiceMap[key] === 'm') return voiceMap[key];
  const n = key.replace(/[_.\-|].*$/, '');
  if (/[ая]$/.test(n)) return 'f';
  if (/(ая|ия|ья)$/.test(n)) return 'f';
  if (/[a]$/.test(n) && n.length >= 4) return 'f';
  return 'm';
}

function assignVoice(nick, gender) {
  const key = String(nick || '').toLowerCase().trim();
  if (assignMap[key]) return assignMap[key];
  const list = gender === 'f' ? FEMALE_VOICES : MALE_VOICES;
  if (!list.length) return null;
  // считаем, сколько ников уже закреплено за каждым голосом
  const counts = {};
  for (const v of list) counts[v] = 0;
  for (const [n, v] of Object.entries(assignMap)) {
    if (v in counts) counts[v]++;
  }
  const min = Math.min(...list.map((v) => counts[v]));
  let candidates = list.filter((v) => counts[v] === min);
  // сначала раздаём «чистые» базовые тембры, кастомные смеси — когда базовые заняты
  const BASE = new Set(['aidar', 'baya', 'kseniya', 'xenia', 'eugene']);
  const baseCandidates = candidates.filter((v) => BASE.has(v));
  if (baseCandidates.length) candidates = baseCandidates;
  const voice = candidates[hash(key + gender) % candidates.length];
  assignMap[key] = voice;
  try { fs.writeFileSync(ASSIGN_FILE, JSON.stringify(assignMap, null, 2)); } catch (e) {}
  return voice;
}

// ---------- chat polling ----------
const seen = new Set();
let started = false;
const synthQueue = [];
const playQueue = [];
let synthBusy = false;

function cleanText(t) {
  return String(t || '')
    .replace(/https?:\/\/\S+/gi, 'ссылка')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, MAX_TEXT);
}

async function pollChat() {
  try {
    const r = await fetch(CHAT_API, {
      headers: {
        'Origin': 'https://widgets.live.vkvideo.ru',
        'Referer': 'https://widgets.live.vkvideo.ru/'
      }
    });
    if (!r.ok) throw new Error('chat API ' + r.status);
    const j = await r.json();
    const users = (j.refs && j.refs.users) || {};
    const msgs = ((j.data && j.data.chatMessages) || []).slice().sort((a, b) => a.createdAt - b.createdAt);

    if (!started) {
      const nowSec = Math.floor(Date.now() / 1000);
      for (const m of msgs) if (m.createdAt < nowSec - 8) seen.add(m.id);
      started = true;
      log('initialized, seen=' + seen.size + ' (recent 8s will be spoken)');
    }

    for (const m of msgs) {
      if (seen.has(m.id)) continue;
      seen.add(m.id);
      const text = cleanText(m.text);
      const authorId = String(m.authorId);
      if (!text) continue;
      if (text.startsWith('!')) {
        handleCommand(text, authorId);
        continue;
      }
      if (!SPEAK_OWNER && (authorId === CHANNEL_ID || authorId === OWNER_ID)) continue;

      const u = users[m.authorId] || {};
      const nick = u.nick || ('user' + m.authorId);
      const gender = guessGender(nick);
      const voice = assignVoice(nick, gender);
      log('new message ' + nick + ' (' + gender + '/' + voice + '): ' + text.slice(0, 60));
      synthQueue.push({ id: m.id, nick, gender, voice, text, ts: m.createdAt });
    }
  } catch (e) {
    log('chat poll error: ' + e.message);
  }
}

function handleCommand(text, authorId) {
  // !voice <nick> m|f  — от владельца канала
  if (authorId !== CHANNEL_ID && authorId !== OWNER_ID) return;
  const m = text.match(/^!(?:voice|голос)\s+(\S+)\s+(m|f|м|ж)$/i);
  if (!m) return;
  const nick = m[1].toLowerCase();
  const g = /^(m|м)$/i.test(m[2]) ? 'm' : 'f';
  voiceMap[nick] = g;
  delete assignMap[nick];  // пол сменился — голос назначим заново
  try { fs.writeFileSync(MAP_FILE, JSON.stringify(voiceMap, null, 2)); } catch (e) {}
  try { fs.writeFileSync(ASSIGN_FILE, JSON.stringify(assignMap, null, 2)); } catch (e) {}
  log('voice map: ' + nick + ' -> ' + g);
}

async function synthesize(item) {
  const body = JSON.stringify({ text: item.text, voice: item.voice, sample_rate: SAMPLE_RATE });
  const r = await fetch(TTS_URL, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-TTS-Token': TTS_TOKEN },
    body
  });
  if (!r.ok) throw new Error('tts status ' + r.status + ' ' + (await r.text()).slice(0, 100));
  const buf = Buffer.from(await r.arrayBuffer());
  const file = path.join(QUEUE_DIR, item.id + '.wav');
  fs.writeFileSync(file, buf);
  playQueue.push({ ...item, file, url: '/tts/audio/' + item.id + '.wav', readyAt: Date.now() });
  log('synthesized ' + item.id + ' voice=' + item.voice + ' bytes=' + buf.length);
}

async function synthWorker() {
  if (synthBusy) return;
  synthBusy = true;
  try {
    while (synthQueue.length) {
      const item = synthQueue.shift();
      try { await synthesize(item); } catch (e) { log('synth error: ' + e.message); }
    }
  } finally {
    synthBusy = false;
  }
}

// чистка старого
setInterval(() => {
  const now = Date.now();
  for (let i = playQueue.length - 1; i >= 0; i--) {
    if (now - (playQueue[i].readyAt || 0) > 120000 && !playQueue[i].playing) {
      try { fs.unlinkSync(playQueue[i].file); } catch (e) {}
      playQueue.splice(i, 1);
    }
  }
}, 20000);

// ---------- HTTP ----------
const PAGE = `<!DOCTYPE html>
<html><head><meta charset="utf-8">
<style>html,body{margin:0;padding:0;background:transparent;overflow:hidden}</style></head>
<body>
<script>
let busy = false;
async function tick() {
  if (busy) return;
  busy = true;
  try {
    const r = await fetch('/tts/next', { cache: 'no-store' });
    if (r.status === 200) {
      const item = await r.json();
      if (item.pauseMs && item.pauseMs > 0) {
        await new Promise((res) => setTimeout(res, item.pauseMs));
      }
      const a = new Audio(item.url);
      a.volume = 1.0;
      await new Promise((resolve) => {
        a.onended = resolve;
        a.onerror = resolve;
        const p = a.play();
        if (p && p.catch) p.catch(resolve);
      });
      await fetch('/tts/ack?id=' + encodeURIComponent(item.id), { method: 'POST' });
    }
  } catch (e) {}
  busy = false;
  setTimeout(tick, 500);
}
tick();
</script>
</body></html>`;

const server = http.createServer((req, res) => {
  const url = new URL(req.url, 'http://127.0.0.1');
  const p = url.pathname;
  try {
    if (p === '/tts.html') {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
      res.end(PAGE);
      return;
    }
    if (p === '/tts/next') {
      const item = playQueue.find((x) => !x.playing);
      if (!item) { res.writeHead(204); res.end(); return; }
      item.playing = true;
      // пауза перед этим сообщением: между разными людьми больше, между сообщениями одного — меньше
      let pauseMs = 0;
      if (lastPlayedNick) {
        pauseMs = lastPlayedNick === item.nick ? PAUSE_SAME_SPEAKER_MS : PAUSE_BETWEEN_SPEAKERS_MS;
      }
      lastPlayedNick = item.nick;
      log('play ' + item.nick + ' voice=' + item.voice + ' pause=' + pauseMs + 'ms');
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ id: item.id, nick: item.nick, text: item.text, voice: item.voice, url: item.url, pauseMs }));
      return;
    }
    if (p === '/tts/ack') {
      const id = url.searchParams.get('id');
      const i = playQueue.findIndex((x) => x.id === id);
      if (i >= 0) { const it = playQueue[i]; playQueue.splice(i, 1); try { fs.unlinkSync(it.file); } catch (e) {} }
      res.writeHead(200); res.end('ok');
      return;
    }
    if (p.startsWith('/tts/audio/')) {
      const name = path.basename(p);
      const file = path.join(QUEUE_DIR, name);
      if (fs.existsSync(file)) {
        const data = fs.readFileSync(file);
        res.writeHead(200, { 'Content-Type': 'audio/wav', 'Content-Length': data.length, 'Cache-Control': 'no-store' });
        res.end(data);
      } else { res.writeHead(404); res.end('no file'); }
      return;
    }
    if (p === '/tts/test') {
      const text = url.searchParams.get('text') || 'Тест озвучки чата';
      const nick = url.searchParams.get('nick') || 'test';
      const gender = url.searchParams.get('gender') || guessGender(nick);
      const voice = url.searchParams.get('voice') || assignVoice(nick, gender);
      synthQueue.push({ id: 'test' + Date.now(), nick, gender, voice, text, ts: Math.floor(Date.now() / 1000) });
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ queued: true, voice }));
      return;
    }
    if (p === '/health') {
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ ok: true, started, played: playQueue.length, pending: synthQueue.length }));
      return;
    }
    res.writeHead(404); res.end('not found');
  } catch (e) {
    res.writeHead(500); res.end(e.message);
  }
});

server.listen(PORT, '127.0.0.1', () => log('tts service on http://127.0.0.1:' + PORT));
pollChat().then(() => setInterval(pollChat, 2000));
setInterval(synthWorker, 300);
