// Vimeo is the clock. Only the local player is corrected for drift.
const official = document.querySelector('#official');
const local = document.querySelector('#local');
const start = document.querySelector('#start');
const restart = document.querySelector('#restart');
const statusLine = document.querySelector('#status');
const origin = new URL(official.src).origin;
const zh = document.documentElement.lang === 'zh-Hans';
const label = (en, cn) => zh ? cn : en;
let ready = false, requested = false, following = false, finished = false;
let timeout, resumeAt = 0;

function send(method, value) {
  official.contentWindow.postMessage(JSON.stringify({method, value}), origin);
}

function state(active, message) {
  requested = active;
  start.textContent = active ? label('Pause', '暂停') : label('Play both', '一起播放');
  statusLine.textContent = message;
}

function align(seconds) {
  if (Number.isFinite(seconds) && Math.abs(local.currentTime - seconds) > 0.25) {
    local.currentTime = Math.min(seconds, local.duration || 62);
  }
}

function playLocal() {
  local.play().catch(error => {
    if (error.name !== 'AbortError') {
      local.controls = true;
      statusLine.textContent = label('Press play on the local replay.', '请点击本机回放的播放键。');
    }
  });
}

function playBoth(reset) {
  clearTimeout(timeout);
  if (reset && following) {
    send('setCurrentTime', 0);
    local.currentTime = 0;
    return;
  }
  state(true, label('Waiting for the OpenAI video…', '等待 OpenAI 原片加载…'));
  local.pause();
  if (reset || finished) local.currentTime = 0;
  resumeAt = local.currentTime;
  finished = false;
  following = false;
  if (ready) {
    send('setCurrentTime', local.currentTime);
    send('play');
  }
  timeout = setTimeout(() => {
    timeout = null;
    if (!requested || following) return;
    statusLine.textContent = label('Local replay only. Start the OpenAI video to sync.', '正在单独播放本机回放。启动 OpenAI 原片即可同步。');
    local.controls = true;
    playLocal();
  }, 5500);
}

function pauseBoth(message) {
  clearTimeout(timeout);
  timeout = null;
  following = false;
  local.controls = true;
  state(false, message);
  local.pause();
}

const paused = label('Paused', '已暂停');
const ended = label('Replay complete', '回放结束');
start.addEventListener('click', () => {
  if (!requested) return playBoth(false);
  pauseBoth(paused);
  send('pause');
});
restart.addEventListener('click', () => playBoth(true));
local.addEventListener('ended', () => {
  finished = true;
  pauseBoth(ended);
  send('pause');
});
local.addEventListener('play', () => {
  if (!following && !requested) state(true, label('Local replay only', '仅播放本机回放'));
});
local.addEventListener('pause', () => {
  if (!following && local.controls && !local.ended && requested && !timeout) state(false, paused);
});
window.addEventListener('message', event => {
  if (event.origin !== origin || event.source !== official.contentWindow) return;
  let msg = event.data;
  if (typeof msg === 'string') {
    try { msg = JSON.parse(msg); } catch { return; }
  }
  if (!msg) return;
  if (msg.event === 'ready' || msg.method === 'ping') {
    if (ready) return;
    ready = true;
    for (const key of ['play', 'pause', 'ended', 'timeupdate', 'seeked', 'bufferstart', 'bufferend']) {
      send('addEventListener', key);
    }
    if (requested) {
      send('setCurrentTime', resumeAt);
      send('play');
    }
    return;
  }
  const t = msg.data?.seconds;
  if (msg.event === 'play') {
    clearTimeout(timeout);
    following = true;
    finished = false;
    local.controls = false;
    state(true, label('Synced to the OpenAI video', '跟随 OpenAI 原片进度'));
    align(t);
    playLocal();
  } else if (msg.event === 'seeked' || msg.event === 'seek') {
    align(t);
  } else if (following && (msg.event === 'timeupdate' || msg.event === 'playProgress')) {
    align(t);
    if (local.paused && !local.ended) playLocal();
  } else if (following && msg.event === 'bufferstart') {
    local.pause();
  } else if (following && msg.event === 'bufferend') {
    playLocal();
  } else if (msg.event === 'ended' || msg.event === 'finish' || (following && msg.event === 'pause')) {
    finished = msg.event !== 'pause' || t >= 61.95;
    pauseBoth(finished ? ended : paused);
    align(t);
  }
});
official.addEventListener('load', () => send('ping'));
send('ping');
