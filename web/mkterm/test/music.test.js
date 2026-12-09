// SPDX-License-Identifier: GPL-3.0-or-later
import test from 'node:test';
import assert from 'node:assert/strict';
import { Screen } from '../js/screen.js';
import { Parser } from '../js/parser.js';
import { parseMusic, newMusicState, MusicPlayer, WAVEFORMS } from '../js/music.js';

const near = (a, b, e = 0.01) => assert.ok(Math.abs(a - b) <= e, `${a} is not near ${b}`);

test('music: notes, octaves and the pitch of the BBS (O3 C is middle C, A is 440 Hz)', () => {
  const [c, a, a4] = parseMusic('O3CAO4A');
  near(c.freq, 261.63);
  near(a.freq, 440);
  near(a4.freq, 880);
  near(parseMusic('O3C#')[0].freq, 277.18);
  near(parseMusic('O3D-')[0].freq, 277.18);
  near(parseMusic('O3C+')[0].freq, 277.18);
  near(parseMusic('O0C')[0].freq, 32.7, 0.1);
  near(parseMusic('O3>C<<C')[0].freq, 523.25);
});

test('music: durations (tempo 120, quarter note = 0.5 s; normal plays 7/8), lengths, dots, rests, tempo', () => {
  const q = parseMusic('C')[0];
  near(q.on + q.off, 0.5, 1e-9);
  near(q.on, 0.4375, 1e-9);
  near(parseMusic('C8')[0].on + parseMusic('C8')[0].off, 0.25, 1e-9);
  near(parseMusic('C4.')[0].on + parseMusic('C4.')[0].off, 0.75, 1e-9);
  near(parseMusic('C4..')[0].on + parseMusic('C4..')[0].off, 1.125, 1e-9);
  const l = parseMusic('L8CD');
  near(l[1].on + l[1].off, 0.25, 1e-9);
  const t = parseMusic('T240C')[0];
  near(t.on + t.off, 0.25, 1e-9);
  const p = parseMusic('P2')[0];
  assert.equal(p.freq, 0);
  near(p.off, 1, 1e-9);
  const m = parseMusic('MSC')[0], ml = parseMusic('MLC')[0];
  near(m.on, 0.5 * 6 / 8, 1e-9);
  near(ml.on, 0.5, 1e-9);
  assert.equal(ml.off, 0);
  near(parseMusic('T10C')[0].on + parseMusic('T10C')[0].off, 0.5, 1e-9);   // bad tempo: 120
  near(parseMusic('L99C')[0].on + parseMusic('L99C')[0].off, 0.5, 1e-9);   // bad length: 4
});

test('music: note numbers, spurious characters, bad input, and the settings last between strings', () => {
  near(parseMusic('N0')[0].freq, 0);
  near(parseMusic('N37')[0].freq, 261.63);                        // N37 = O3 C
  assert.equal(parseMusic('N99').length, 0);
  assert.equal(parseMusic('XYZ ,;').length, 0);
  assert.equal(parseMusic('').length, 0);
  assert.equal(parseMusic('C0').length, 1);                        // length 0 is no division by zero
  assert.ok(parseMusic('C'.repeat(5000)).length <= 400);
  const st = newMusicState();
  parseMusic('T240O4L8', st);
  const n = parseMusic('C', st)[0];
  near(n.on + n.off, 0.125, 1e-9);
  near(n.freq, 523.25);
  for (let i = 0; i < 200; i++) parseMusic(String.fromCharCode(...Array.from({ length: 30 }, () => 32 + Math.floor(Math.random() * 95))));   // random text never throws
});

test('parser: music strings are handed over, split before a command and never inside one, and print nothing', () => {
  const s = new Screen(20, 2), p = new Parser(s);
  const got = [];
  p.onMusic = (t, bg) => got.push([t, bg]);
  p.write('A\x1b[MFT120O3L8CDE\x0eB\x1b[MBCD\x0e');
  assert.deepEqual(got, [['T120O3L8CDE', false], ['CD', true]]);
  assert.equal(s.rowText(0).trimEnd(), 'AB');
  const long = 'L8' + 'C#4.'.repeat(60);
  got.length = 0;
  p.write('\x1b[M' + long + '\x0e');
  assert.ok(got.length > 1);
  assert.equal(got.map(g => g[0]).join(''), long);
  for (const [t] of got.slice(1)) assert.ok(/^[A-GLMNOPT<>]/.test(t), t);
});

// ---- the player with a recording audio context

function fakeAudio() {
  const log = [];
  const ctx = {
    currentTime: 10, state: 'suspended', destination: {},
    resume() { this.state = 'running'; log.push('resume'); },
    createOscillator() { const o = { frequency: {}, connect() {}, start: t => log.push(['start', t, o.frequency.value, o.type]), stop: t => log.push(['stop', t]) }; return o; },
    createBiquadFilter() { const f = { frequency: {}, connect() { log.push(['filter', f.type, f.frequency.value]); } }; return f; },
    createGain() { return { gain: { setValueAtTime() {}, linearRampToValueAtTime() {} }, connect() {} }; },
  };
  return { ctx, log };
}

test('player: off by default: no sound, no audio context; on: a square wave per note, queued one after another', () => {
  const { ctx, log } = fakeAudio();
  let made = 0;
  const pl = new MusicPlayer({ createContext: () => { made++; return ctx; } });
  assert.equal(pl.enabled, false);
  assert.equal(pl.play('CDE'), 0);
  assert.equal(made, 0);
  pl.enable(true);
  assert.equal(made, 1);
  assert.ok(log.includes('resume'));
  assert.equal(pl.play('CDE'), 3);
  const starts = log.filter(l => l[0] === 'start');
  assert.equal(starts.length, 3);
  assert.equal(starts[0][3], 'square');
  near(starts[1][1] - starts[0][1], 0.5, 1e-9);                    // the second note starts when the first is over
  const first = pl.endTime;
  pl.play('G');
  near(log.filter(l => l[0] === 'start')[3][1], first, 1e-9);       // a second string waits for the first
  pl.enable(false);
  assert.equal(pl.play('C'), 0);
});

test('player: a BBS cannot queue more than the limit; reset restores the settings; no AudioContext = stays off', () => {
  const { ctx } = fakeAudio();
  const pl = new MusicPlayer({ createContext: () => ctx, maxQueue: 5 });
  pl.enable(true);
  let n = 0;
  for (let i = 0; i < 50; i++) n += pl.play('L1CCCC');
  assert.ok(pl.endTime - ctx.currentTime < 5 + 8 + 1, 'queue ' + (pl.endTime - ctx.currentTime));
  assert.ok(n < 50 * 4);
  pl.state.tempo = 200;
  pl.reset();
  assert.equal(pl.state.tempo, 120);
  const bad = new MusicPlayer({ createContext: () => { throw new Error('no audio'); } });
  bad.enable(true);
  assert.equal(bad.enabled, false);
});

test('player: the waveform: square is the default; triangle and sine change the oscillator; soft is a square through a low-pass filter', () => {
  const run = opts => {
    const { ctx, log } = fakeAudio();
    const pl = new MusicPlayer({ createContext: () => ctx, ...opts });
    pl.enable(true);
    pl.play('CD');
    return { pl, log };
  };
  const types = log => [...new Set(log.filter(l => l[0] === 'start').map(l => l[3]))];
  const d = run({});
  assert.equal(d.pl.waveform, 'square');
  assert.deepEqual(types(d.log), ['square']);
  assert.equal(d.log.some(l => l[0] === 'filter'), false);
  assert.deepEqual(types(run({ waveform: 'triangle' }).log), ['triangle']);
  assert.deepEqual(types(run({ waveform: 'sine' }).log), ['sine']);
  const soft = run({ waveform: 'soft' });
  assert.deepEqual(types(soft.log), ['square']);
  const f = soft.log.filter(l => l[0] === 'filter');
  assert.equal(f.length, 1);                                  // one filter for the string
  assert.deepEqual(f[0].slice(1), ['lowpass', 2200]);
  assert.equal(run({ waveform: 'bogus' }).pl.waveform, 'square');
  const pl = run({}).pl;
  assert.equal(pl.setWaveform('sine'), 'sine');
  assert.equal(pl.setWaveform('nope'), 'sine');
  assert.deepEqual(WAVEFORMS, ['square', 'triangle', 'sine', 'soft']);
});
