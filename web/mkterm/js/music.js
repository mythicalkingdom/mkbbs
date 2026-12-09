// SPDX-License-Identifier: GPL-3.0-or-later
// ANSI music: the BASIC PLAY language of the ESC [ M ... ^N strings, played with Web Audio square waves.
// parseMusic() turns a string into notes (pure, no audio, tested under node); MusicPlayer schedules them.  The language follows MKMusic.pas:
//   A-G [#+ -] [length] [dots]   a note (C = middle C in octave 3, as the BBS: O3)       Ln  length of the notes after: 1 whole .. 64   (1..64, else 4)
//   On octave 0..7, < and >  octave down / up          Nn  note number 1..84 (0 = rest)     Pn  a rest of 1/n          Tn  beats per minute 32..255 (else 120)
//   MN MS ML  normal (7/8 of the time sounds), staccato (6/8), legato (8/8)     MF MB  foreground / background: ignored here (a page never waits)
// The settings last from one string to the next (as in the BBS) until reset().

const SEMITONE = { C: 0, D: 2, E: 4, F: 5, G: 7, A: 9, B: 11 };

export function newMusicState() {
  return { octave: 3, length: 4, tempo: 120, frac: 7 };
}

// midi note to Hz
const hz = midi => 440 * Math.pow(2, (midi - 69) / 12);

// Returns the notes in order: { freq, on, off } with freq 0 for a rest; on = seconds sounding, off = seconds of silence after.  st is changed.
export function parseMusic(text, st = newMusicState(), maxNotes = 400) {
  const s = text.toUpperCase();
  const out = [];
  let i = 0;
  const num = () => {                          // digits at i: the number, or -1 when there are none
    let j = i, v = 0;
    while (j < s.length && s[j] >= '0' && s[j] <= '9') { v = Math.min(v * 10 + (s.charCodeAt(j) - 48), 100000); j++; }
    const got = j > i;
    i = j;
    return got ? v : -1;
  };
  const dots = () => { let f = 1; while (s[i] === '.') { f *= 1.5; i++; } return f; };
  const note = (midi, type, dotf) => {
    const total = 240 / st.tempo / type * dotf;
    const on = total * st.frac / 8;
    out.push({ freq: midi === null ? 0 : hz(midi), on: midi === null ? 0 : on, off: midi === null ? total : total - on });
  };
  while (i < s.length && out.length < maxNotes) {
    const c = s[i++];
    if (c >= 'A' && c <= 'G') {
      let midi = 12 * (st.octave + 2) + SEMITONE[c];
      if (s[i] === '#' || s[i] === '+') { midi++; i++; } else if (s[i] === '-') { midi--; i++; }
      let type = num();
      if (type < 1 || type > 64) type = st.length;
      note(midi, type, dots());
    } else if (c === 'L') {
      const n = num();
      st.length = n >= 1 && n <= 64 ? n : 4;
    } else if (c === 'M') {
      if (i < s.length) {
        const m = s[i++];
        if (m === 'S') st.frac = 6; else if (m === 'N') st.frac = 7; else if (m === 'L') st.frac = 8;
      }
    } else if (c === 'O') {
      const n = num();
      if (n >= 0) st.octave = n > 7 ? 3 : n;
    } else if (c === '<') {
      if (st.octave > 0) st.octave--;
    } else if (c === '>') {
      if (st.octave < 7) st.octave++;
    } else if (c === 'N') {
      const n = num();
      if (n === 0) note(null, st.length, 1);
      else if (n >= 1 && n <= 84) note(23 + n, st.length, 1);
    } else if (c === 'P') {
      let type = num();
      if (type < 1 || type > 64) type = st.length;
      note(null, type, dots());
    } else if (c === 'T') {
      const n = num();
      st.tempo = n >= 32 && n <= 255 ? n : 120;
    }
    // anything else is ignored
  }
  return out;
}

// Sounds (options.waveform): 'square' (the default: the PC speaker), 'triangle' (soft, flute-like), 'sine' (pure), 'soft' (a square wave through a low-pass
// filter with a gentler envelope: the retro character without the harshness).
export const WAVEFORMS = ['square', 'triangle', 'sine', 'soft'];

// the oscillator type, the filter cut-off (Hz, 0 = none) and the attack / release in seconds of each
const VOICES = {
  square: { type: 'square', cutoff: 0, attack: 0.004, release: 0.004 },
  triangle: { type: 'triangle', cutoff: 0, attack: 0.006, release: 0.01 },
  sine: { type: 'sine', cutoff: 0, attack: 0.006, release: 0.01 },
  soft: { type: 'square', cutoff: 2200, attack: 0.012, release: 0.025 },
};

// Plays music strings.  Off by default (enable(true) from a click: browsers only allow sound after a user action).
export class MusicPlayer {
  constructor(options = {}) {
    this.enabled = false;
    this.volume = options.volume === undefined ? 0.07 : options.volume;
    this.waveform = WAVEFORMS.includes(options.waveform) ? options.waveform : 'square';
    this.maxQueue = options.maxQueue === undefined ? 30 : options.maxQueue;    // seconds of music that may be waiting: a BBS cannot queue more
    this.createContext = options.createContext || (() => new (globalThis.AudioContext || globalThis.webkitAudioContext)());
    this.ctx = null;
    this.state = newMusicState();
    this.endTime = 0;
    this.nodes = new Set();
  }

  // On or off.  Switching on creates the audio context: call it from a click or key press.
  enable(on) {
    this.enabled = !!on;
    if (!this.enabled) { this.stop(); return; }
    this.unlock();
  }

  unlock() {
    if (!this.enabled) return;
    if (!this.ctx) {
      try { this.ctx = this.createContext(); } catch (e) { this.ctx = null; this.enabled = false; return; }
    }
    if (this.ctx.state === 'suspended' && this.ctx.resume) this.ctx.resume();
  }

  // change the sound: from the next string on
  setWaveform(name) {
    if (WAVEFORMS.includes(name)) this.waveform = name;
    return this.waveform;
  }

  reset() {
    this.state = newMusicState();
    this.stop();
  }

  stop() {
    for (const n of this.nodes) { try { n.stop(); } catch (e) { /* already stopped */ } }
    this.nodes.clear();
    this.endTime = 0;
  }

  // a music string from the parser; returns the number of notes scheduled
  play(text) {
    if (!this.enabled || !this.ctx) return 0;
    const notes = parseMusic(text, this.state);
    const ctx = this.ctx;
    let t = Math.max(this.endTime, ctx.currentTime + 0.03);
    if (t - ctx.currentTime > this.maxQueue) return 0;
    const v = VOICES[this.waveform];
    let filter = null;                                   // one filter for the whole string
    if (v.cutoff > 0 && ctx.createBiquadFilter) {
      filter = ctx.createBiquadFilter();
      filter.type = 'lowpass';
      filter.frequency.value = v.cutoff;
      filter.connect(ctx.destination);
    }
    let n = 0;
    for (const nt of notes) {
      if (nt.freq > 0 && nt.on > 0) {
        const osc = ctx.createOscillator(), gain = ctx.createGain();
        osc.type = v.type;
        osc.frequency.value = nt.freq;
        const att = Math.min(v.attack, nt.on / 2), rel = Math.min(v.release, nt.on / 2);
        gain.gain.setValueAtTime(0, t);
        gain.gain.linearRampToValueAtTime(this.volume, t + att);                    // a short ramp: no clicks
        gain.gain.setValueAtTime(this.volume, Math.max(t + att, t + nt.on - rel));
        gain.gain.linearRampToValueAtTime(0, t + nt.on);
        osc.connect(gain);
        gain.connect(filter || ctx.destination);
        osc.start(t);
        osc.stop(t + nt.on + 0.01);
        this.nodes.add(osc);
        osc.onended = () => this.nodes.delete(osc);
        n++;
      }
      t += nt.on + nt.off;
    }
    this.endTime = t;
    return n;
  }
}
