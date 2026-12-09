// SPDX-License-Identifier: GPL-3.0-or-later
// The single-script build (tools/bundle.js): it is up to date, it is a plain script, and it starts terminals from data- attributes.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { build, EXAMPLE } from '../tools/bundle.js';
import { optionsOf } from '../js/embed.js';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

test('bundle: dist/mkterm.js and dist/example.html are what tools/bundle.js makes now (run: node tools/bundle.js)', () => {
  assert.equal(fs.readFileSync(path.join(root, 'dist', 'mkterm.js'), 'utf8'), build());
  assert.equal(fs.readFileSync(path.join(root, 'dist', 'example.html'), 'utf8'), EXAMPLE);
  for (const f of fs.readdirSync(path.join(root, 'fonts'))) assert.ok(fs.existsSync(path.join(root, 'dist', 'fonts', f)), 'dist/fonts/' + f);
});

test('bundle: a classic script without import or export, with every module and no leftovers', () => {
  const src = build();
  assert.ok(!/^\s*(import|export)\s/m.test(src));
  for (const m of ['screen', 'parser', 'renderer', 'keys', 'music', 'scrollback', 'selection', 'cp437', 'palette', 'glyphs', 'glyph-tables', 'mkterm', 'embed']) assert.ok(src.includes(`M["${m}"]`), m);
  assert.ok(!src.includes('demo.js'));
  new vm.Script(src);                                         // it parses as a script
});

test('bundle: run on a page it makes window.MKTerm and starts a terminal for each data-mkterm element', () => {
  const made = [];
  const el = (attrs) => ({
    attrs, mkterm: null, children: [],
    hasAttribute: k => k in attrs, getAttribute: k => (k in attrs ? attrs[k] : null),
    appendChild(c) { this.children.push(c); return c; }, append() {},
  });
  const e1 = el({ 'data-mkterm': 'wss://x.example:1', 'data-charset': 'cp437', 'data-autoconnect': 'false' });
  const style = [];
  const noop = () => {};
  const fakeCanvas = () => ({ style: {}, addEventListener: noop, getContext: () => new Proxy({}, { get: () => noop, set: () => true }), focus: noop });
  const document = {
    currentScript: { src: 'https://site.example/bbs/mkterm.js' }, readyState: 'complete', fonts: null, head: { appendChild: s => style.push(s) },
    getElementById: () => null, querySelectorAll: () => [e1],
    createElement: tag => (tag === 'canvas' ? fakeCanvas() : { style: {}, appendChild: noop, append: noop, addEventListener: noop, className: '', tabIndex: 0 }),
  };
  const ctx = { document, console, TextEncoder, TextDecoder, requestAnimationFrame: f => made.push(f), setInterval: () => 1, clearInterval: noop, setTimeout, Promise, Uint8Array, Uint32Array, Uint16Array, Math, Object, Array, Set, Map, JSON, Number, String, Symbol, Error, parseInt, isNaN: Number.isNaN };
  ctx.globalThis = ctx;
  vm.createContext(ctx);
  vm.runInContext(build(), ctx);
  assert.equal(typeof ctx.MKTerm, 'function');
  assert.ok(e1.mkterm, 'a terminal was made');
  assert.equal(e1.mkterm.parser.charset, 'cp437');
  assert.equal(style.length, 1);
  assert.ok(style[0].textContent.includes('https://site.example/bbs/fonts/Px437IBMVGA9.woff'), 'fonts come from the folder of the script');
});

test('embed: data attributes become options', () => {
  const el = attrs => ({ hasAttribute: k => k in attrs, getAttribute: k => (k in attrs ? attrs[k] : null) });
  assert.deepEqual(optionsOf(el({})), { avatar: false, ice: false, copyOnSelect: false });
  const o = optionsOf(el({ 'data-avatar': '', 'data-ice': 'true', 'data-cols': '132', 'data-rows': '50', 'data-scrollback': '500', 'data-charset': 'cp437', 'data-music-waveform': 'soft', 'data-copy-on-select': '' }));
  assert.deepEqual(o, { cols: 132, rows: 50, scrollback: 500, charset: 'cp437', musicWaveform: 'soft', avatar: true, ice: true, copyOnSelect: true });
  assert.equal(optionsOf(el({ 'data-avatar': 'false' })).avatar, false);
  assert.equal(optionsOf(el({ 'data-charset': 'latin1' })).charset, 'utf8');
});
