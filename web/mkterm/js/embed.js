// SPDX-License-Identifier: GPL-3.0-or-later
// The entry of the single-script build (dist/mkterm.js): a page needs only
//
//   <div data-mkterm="wss://bbs.example.org:2325"></div>
//   <script src="mkterm/mkterm.js"></script>
//
// The script finds every element with a data-mkterm attribute (its value is the web socket address) and makes a terminal of it.  The fonts are loaded from
// the fonts folder next to the script.  Other attributes (all optional):
//   data-charset="utf8|cp437"   data-avatar   data-ice   data-cols / data-rows   data-scrollback="2000"   data-copy-on-select
//   data-music-waveform="square|triangle|sine|soft"   data-controls (a small bar: Connect / Disconnect and the music switch; ANSI music is off until it is switched on)
//   data-autoconnect="false"    do not connect at once (call element.mkterm.connect(url))
// The terminal is element.mkterm; the class is window.MKTerm.

import { MKTerm } from './mkterm.js';

const script = typeof document !== 'undefined' && document.currentScript ? document.currentScript.src : '';

function installFonts() {
  if (typeof document === 'undefined' || !script || document.getElementById('mkterm-fonts')) return;
  const base = script.replace(/[^/]*$/, '');
  const style = document.createElement('style');
  style.id = 'mkterm-fonts';
  style.textContent =
    `@font-face { font-family: "Px437 IBM VGA9"; src: url("${base}fonts/Px437IBMVGA9.woff") format("woff"); font-display: block; }\n` +
    `@font-face { font-family: "UNSCII"; src: url("${base}fonts/unscii-16.woff") format("woff"); font-display: block; }\n` +
    '.mkterm-wrap { position: relative; width: fit-content; margin: 0 auto; }\n' +
    '.mkterm-canvas { display: block; background: #000; outline: none; image-rendering: pixelated; }\n' +
    '.mkterm-canvas:focus { box-shadow: 0 0 0 1px #555; }\n' +
    '.mkterm-bar { display: none; position: absolute; top: 0; right: 0; bottom: 0; width: 12px; background: rgba(255,255,255,0.08); cursor: default; user-select: none; }\n' +
    '.mkterm-thumb { position: absolute; left: 2px; right: 2px; background: rgba(255,255,255,0.35); border-radius: 3px; }\n' +
    '.mkterm-bar:hover .mkterm-thumb { background: rgba(255,255,255,0.55); }\n' +
    '.mkterm-controls { display: flex; gap: 8px; justify-content: center; padding: 4px; font: 13px sans-serif; }\n';
  document.head.appendChild(style);
}

const has = (el, name) => el.hasAttribute('data-' + name) && el.getAttribute('data-' + name) !== 'false';
const num = (el, name) => (el.hasAttribute('data-' + name) ? parseInt(el.getAttribute('data-' + name), 10) : undefined);

export function optionsOf(el) {
  const o = {};
  const set = (k, v) => { if (v !== undefined && !Number.isNaN(v)) o[k] = v; };
  set('cols', num(el, 'cols'));
  set('rows', num(el, 'rows'));
  set('scrollback', num(el, 'scrollback'));
  if (el.getAttribute('data-charset')) o.charset = el.getAttribute('data-charset') === 'cp437' ? 'cp437' : 'utf8';
  if (el.getAttribute('data-music-waveform')) o.musicWaveform = el.getAttribute('data-music-waveform');
  o.avatar = has(el, 'avatar');
  o.ice = has(el, 'ice');
  o.copyOnSelect = has(el, 'copy-on-select');
  return o;
}

export function start(el) {
  if (el.mkterm) return el.mkterm;
  const url = el.getAttribute('data-mkterm') || el.getAttribute('data-url') || '';
  let open = false;
  const opts = optionsOf(el);
  opts.onOpen = () => { open = true; refresh(); };
  opts.onClose = () => {
    open = false;
    refresh();
    term.write(new TextEncoder().encode('\r\n\x1b[0;33m[connection closed - press Enter to connect again]\x1b[0m'));
  };
  const term = new MKTerm(el, opts);
  el.mkterm = term;
  let connect = null, music = null;
  const refresh = () => { if (connect) connect.textContent = open ? 'Disconnect' : 'Connect'; };
  if (has(el, 'controls')) {
    const bar = document.createElement('div');
    bar.className = 'mkterm-controls';
    connect = document.createElement('button');
    connect.textContent = 'Connect';
    connect.onclick = () => { if (open) term.disconnect(); else term.connect(url); open = !open; refresh(); };
    const label = document.createElement('label');
    music = document.createElement('input');
    music.type = 'checkbox';
    music.onchange = () => { music.checked = term.setMusic(music.checked); };
    label.append(music, ' ANSI music');
    bar.append(connect, label);
    el.appendChild(bar);
  }
  term.canvas.addEventListener('keydown', ev => {                 // Enter after the connection closed connects again
    if (ev.key === 'Enter' && url && !open && !(term.socket && term.socket.readyState === 0)) { ev.preventDefault(); ev.stopPropagation(); term.screen.clear(); term.connect(url); }
  }, true);
  if (url && el.getAttribute('data-autoconnect') !== 'false') term.ready.then(() => term.connect(url));
  return term;
}

function startAll() {
  installFonts();
  for (const el of document.querySelectorAll('[data-mkterm]')) start(el);
}

if (typeof document !== 'undefined') {
  globalThis.MKTerm = MKTerm;
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', startAll);
  else startAll();
}
