// scene-service.cjs — переключение сцен OBS + автоматика звука
// Хоткеи посылают GET http://127.0.0.1:8901/action?k=e
const http = require('http');
const crypto = require('crypto');
const fs = require('fs');

const OBS_HOST = '127.0.0.1';
const OBS_PORT = 4455;
const OBS_PASSWORD = 'ArEil8Cgt2oOfaER';
const HTTP_PORT = 8901;
const LOG = 'F:\\stream\\Scripts\\scene-service.log';

const ORDER = ['Скоро начнём', 'Геймплей', 'Отошёл'];
const FINAL = 'Завершение';
const MUSIC = 'Музыка';
const MIC = 'Микрофон';
const GAME = ['Звук раб. стола', 'Звук (Динамики)'];

const MUSIC_DB = -10;
const FADE_MS = 3000;
const SILENT_DB = -60;

function log(msg) {
  const line = new Date().toISOString().slice(11, 19) + ' ' + msg;
  console.log(line);
  try { fs.appendFileSync(LOG, line + '\r\n'); } catch (e) {}
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// ---------------- OBS websocket ----------------
let ws = null;
let reqId = 0;
const pending = new Map();
let ready = false;
let currentScene = null;
let lastMusicLevel = 0;
let lastMusicLevelAt = 0;

function send(requestType, requestData = {}, timeoutMs = 4000) {
  return new Promise((resolve, reject) => {
    if (!ws || ws.readyState !== 1 || !ready) return reject(new Error('OBS not connected'));
    const id = String(++reqId);
    const timer = setTimeout(() => { pending.delete(id); reject(new Error('timeout ' + requestType)); }, timeoutMs);
    pending.set(id, { resolve, reject, timer });
    ws.send(JSON.stringify({ op: 6, d: { requestType, requestId: id, requestData } }));
  });
}

function connectObs() {
  ws = new WebSocket(`ws://${OBS_HOST}:${OBS_PORT}`);
  ws.onmessage = (ev) => {
    let m;
    try { m = JSON.parse(ev.data); } catch (e) { return; }
    if (m.op === 0) {
      const a = m.d.authentication;
      const secret = crypto.createHash('sha256').update(OBS_PASSWORD + a.salt).digest('base64');
      const auth = crypto.createHash('sha256').update(secret + a.challenge).digest('base64');
      ws.send(JSON.stringify({ op: 1, d: { rpcVersion: 1, authentication: auth, eventSubscriptions: 4 | 65536 } }));
      return;
    }
    if (m.op === 2) {
      ready = true;
      log('connected to OBS');
      syncInitialState().catch((e) => log('init error: ' + e.message));
      return;
    }
    if (m.op === 5) {
      if (m.d.eventType === 'CurrentProgramSceneChanged') currentScene = m.d.eventData.sceneName;
      if (m.d.eventType === 'InputVolumeMeters') {
        for (const i of m.d.eventData.inputs || []) {
          if (i.inputName === MUSIC) {
            const v = i.inputLevelsMul || [];
            const flat = (v[0] && Array.isArray(v[0])) ? v[0] : v;
            const mx = Math.max(...flat.map(Number));
            lastMusicLevel = mx;
            if (mx > 0.001) lastMusicLevelAt = Date.now();
          }
        }
      }
      return;
    }
    if (m.op === 7) {
      const p = pending.get(m.d.requestId);
      if (!p) return;
      pending.delete(m.d.requestId);
      clearTimeout(p.timer);
      if (m.d.requestStatus && m.d.requestStatus.result) p.resolve(m.d);
      else p.reject(new Error('obs error ' + JSON.stringify(m.d.requestStatus)));
    }
  };
  ws.onclose = () => {
    ready = false;
    log('OBS disconnected, retrying...');
    setTimeout(connectObs, 3000);
  };
  ws.onerror = () => { try { ws.close(); } catch (e) {} };
}

async function getVolumeDb(name) {
  const r = await send('GetInputVolume', { inputName: name });
  return r.responseData.inputVolumeDb;
}

async function setVolumeDb(name, db) {
  await send('SetInputVolume', { inputName: name, inputVolumeDb: db });
}

async function fadeVolume(name, fromDb, toDb, ms) {
  const steps = Math.max(1, Math.round(ms / 100));
  for (let i = 1; i <= steps; i++) {
    const db = fromDb + (toDb - fromDb) * (i / steps);
    try { await setVolumeDb(name, db); } catch (e) { return; }
    await sleep(ms / steps);
  }
}

async function muteSource(name, muted) {
  try { await send('SetInputMute', { inputName: name, inputMuted: muted }); } catch (e) { log('mute ' + name + ' error: ' + e.message); }
}

async function musicOn() {
  await muteSource(MUSIC, false);
  await setVolumeDb(MUSIC, MUSIC_DB);
  lastMusicLevel = 0;
  await sleep(1200);
  // если страница на паузе (уровень 0) — перезапускаем её, чтобы музыка заиграла
  for (let attempt = 1; attempt <= 2; attempt++) {
    if (lastMusicLevel >= 0.0015) break;
    log('music silent, refreshing browser source (attempt ' + attempt + ')');
    try { await send('PressInputPropertiesButton', { inputName: MUSIC, propertyName: 'refreshnocache' }); } catch (e) { log('refresh error: ' + e.message); }
    lastMusicLevel = 0;
    await sleep(3000);
  }
  log('music on, level=' + lastMusicLevel.toFixed(4));
}

async function musicOff() {
  const cur = await getVolumeDb(MUSIC).catch(() => MUSIC_DB);
  const from = Math.max(cur, SILENT_DB);
  await fadeVolume(MUSIC, from, SILENT_DB, FADE_MS);
  await muteSource(MUSIC, true);
  log('music off');
}

async function applyAudioForScene(scene) {
  if (scene === 'Геймплей') {
    await Promise.all([muteSource(MIC, false), ...GAME.map((n) => muteSource(n, false))]);
    await musicOff();
  } else if (scene === 'Скоро начнём' || scene === 'Отошёл') {
    await Promise.all([muteSource(MIC, true), ...GAME.map((n) => muteSource(n, true))]);
    await musicOn();
  } else if (scene === FINAL) {
    await Promise.all([muteSource(MIC, true), ...GAME.map((n) => muteSource(n, true))]);
    await musicOff();
  }
}

async function syncInitialState() {
  const sl = await send('GetSceneList');
  currentScene = sl.responseData.currentProgramSceneName;
  log('current scene: ' + currentScene);
  // привести звук в соответствие текущей сцене (без фейдов)
  if (ORDER.includes(currentScene) || currentScene === FINAL) {
    if (currentScene === 'Геймплей') {
      await muteSource(MIC, false);
      for (const n of GAME) await muteSource(n, false);
      await muteSource(MUSIC, true);
    } else {
      await muteSource(MIC, true);
      for (const n of GAME) await muteSource(n, true);
      await muteSource(MUSIC, currentScene === FINAL);
    }
  }
}

async function switchScene(target) {
  if (!ORDER.includes(target) && target !== FINAL) return;
  if (currentScene === target) return;
  await send('SetCurrentProgramScene', { sceneName: target });
  currentScene = target;
  log('scene -> ' + target);
}

async function nextScene() {
  if (!currentScene) await syncInitialState();
  if (currentScene === 'Скоро начнём') return 'Геймплей';
  if (currentScene === 'Геймплей') return 'Отошёл';
  if (currentScene === 'Отошёл') return 'Геймплей';
  return 'Скоро начнём'; // из Завершения
}

async function prevScene() {
  if (!currentScene) await syncInitialState();
  if (currentScene === 'Геймплей') return 'Скоро начнём';
  if (currentScene === 'Отошёл') return 'Геймплей';
  if (currentScene === FINAL) return 'Геймплей';
  return 'Скоро начнём';
}

async function handleKey(k) {
  await waitReady(2500).catch(() => { throw new Error('OBS not ready'); });
  if (!currentScene) await syncInitialState();
  let target;
  if (k === 'r') target = FINAL;
  else if (k === 'e') target = await nextScene();
  else if (k === 'q') target = await prevScene();
  else throw new Error('unknown key ' + k);

  log('key ' + k + ': ' + currentScene + ' -> ' + target);
  await switchScene(target);
  await applyAudioForScene(target);
  return target;
}

function waitReady(ms) {
  return new Promise((resolve, reject) => {
    const t0 = Date.now();
    (function check() {
      if (ready) return resolve();
      if (Date.now() - t0 > ms) return reject(new Error('not ready'));
      setTimeout(check, 100);
    })();
  });
}

// ---------------- HTTP ----------------
const server = http.createServer(async (req, res) => {
  try {
    const url = new URL(req.url, 'http://127.0.0.1');
    if (url.pathname === '/action') {
      const k = (url.searchParams.get('k') || '').toLowerCase();
      if (!['q', 'e', 'r'].includes(k)) { res.writeHead(400); res.end('bad key'); return; }
      const target = await handleKey(k);
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ ok: true, scene: target }));
      return;
    }
    if (url.pathname === '/status') {
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ ready, currentScene }));
      return;
    }
    if (url.pathname === '/refresh-music') {
      await send('PressInputPropertiesButton', { inputName: MUSIC, propertyName: 'refreshnocache' });
      res.writeHead(200); res.end('refreshed');
      return;
    }
    res.writeHead(404); res.end('not found');
  } catch (e) {
    log('http error: ' + e.message);
    res.writeHead(500, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ ok: false, error: e.message }));
  }
});

log('scene service starting on http://127.0.0.1:' + HTTP_PORT);
connectObs();
server.listen(HTTP_PORT, '127.0.0.1');
