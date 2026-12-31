// obs-state.cjs — печатает текущую сцену, mute/volume ключевых источников и уровень музыки
const crypto = require('crypto');
const PASSWORD = 'ArEil8Cgt2oOfaER';
const ws = new WebSocket('ws://127.0.0.1:4455');
let reqId = 0; const pending = new Map(); let ready = false; let musicMax = 0;
const send = (t, d) => new Promise(res => { const id = String(++reqId); pending.set(id, res); ws.send(JSON.stringify({ op: 6, d: { requestType: t, requestId: id, requestData: d } })); });
ws.onmessage = (ev) => {
  const m = JSON.parse(ev.data);
  if (m.op === 0) {
    const a = m.d.authentication;
    const secret = crypto.createHash('sha256').update(PASSWORD + a.salt).digest('base64');
    const auth = crypto.createHash('sha256').update(secret + a.challenge).digest('base64');
    ws.send(JSON.stringify({ op: 1, d: { rpcVersion: 1, authentication: auth, eventSubscriptions: 65536 } }));
  } else if (m.op === 2) { ready = true; main(); }
  else if (m.op === 5 && m.d.eventType === 'InputVolumeMeters') {
    for (const i of m.d.eventData.inputs || []) if (i.inputName === 'Браузер') {
      const v = i.inputLevelsMul || []; const f = (v[0] && Array.isArray(v[0])) ? v[0] : v;
      musicMax = Math.max(musicMax, ...f.map(Number));
    }
  } else if (m.op === 7) { const p = pending.get(m.d.requestId); if (p) { pending.delete(m.d.requestId); p(m.d); } }
};
async function main() {
  const sl = await send('GetSceneList');
  const names = ['Микрофон', 'Звук раб. стола', 'Звук (Динамики)', 'Браузер'];
  const out = { scene: sl.responseData.currentProgramSceneName };
  for (const n of names) {
    try { out[n] = { muted: (await send('GetInputMute', { inputName: n })).responseData.inputMuted, volDb: Math.round((await send('GetInputVolume', { inputName: n })).responseData.inputVolumeDb * 10) / 10 }; } catch (e) {}
  }
  await new Promise(r => setTimeout(r, 2500));
  out.musicLevel = Math.round(musicMax * 10000) / 10000;
  console.log(JSON.stringify(out));
  ws.close(); process.exit(0);
}
setTimeout(() => { if (!ready) { console.log('timeout'); process.exit(1); } }, 10000);
