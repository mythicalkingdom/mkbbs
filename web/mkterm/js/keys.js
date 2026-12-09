// SPDX-License-Identifier: GPL-3.0-or-later
// Keyboard: a DOM keydown event to the bytes a BBS expects.  Printable keys go as UTF-8 (the web socket port of mklisten takes UTF-8 and converts); the others as ANSI-BBS sequences.
// Pure function of { key, ctrlKey, altKey, metaKey }, so it runs under node.

const SPECIAL = {
  Enter: '\r',
  Backspace: '\x08',
  Tab: '\t',
  Escape: '\x1b',
  ArrowUp: '\x1b[A',
  ArrowDown: '\x1b[B',
  ArrowRight: '\x1b[C',
  ArrowLeft: '\x1b[D',
  Home: '\x1b[H',
  End: '\x1b[K',
  PageUp: '\x1b[V',
  PageDown: '\x1b[U',
  Insert: '\x1b[@',
  Delete: '\x7f',
  F1: '\x1bOP', F2: '\x1bOQ', F3: '\x1bOR', F4: '\x1bOS', F5: '\x1bOt', F6: '\x1bOu', F7: '\x1bOv', F8: '\x1bOw', F9: '\x1bOx', F10: '\x1bOy',
};

import { unicodeToCp437 } from './cp437.js';

const encoder = typeof TextEncoder !== 'undefined' ? new TextEncoder() : null;

function utf8(s) {
  if (encoder) return encoder.encode(s);
  return Uint8Array.from(Buffer.from(s, 'utf8'));
}

// Text to the bytes the BBS expects: UTF-8 as it is (mklisten turns the letters of a UTF-8 caller back into CP437), or for a CP437 connection the CP437 byte
// of each character (what has none becomes '?').
export function textToBytes(text, charset = 'utf8') {
  if (charset !== 'cp437') return utf8(text);
  const out = [];
  for (const ch of text) {
    const cp = ch.codePointAt(0);
    if (cp < 0x80) { out.push(cp); continue; }
    const b = unicodeToCp437(cp);
    out.push(b !== undefined && b >= 0x80 ? b : 63);
  }
  return Uint8Array.from(out);
}

// Pasted text: line ends become CR, tab stays, the other control characters are dropped (a paste must not be able to type Ctrl-C or ESC for the caller)
export function pasteToBytes(text, charset = 'utf8') {
  const clean = text.replace(/\r\n|\n/g, '\r').replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f-\u009f]/g, '');
  return textToBytes(clean, charset);
}

// Returns a Uint8Array, or null when the key is not for the BBS (a modifier alone, a browser shortcut, an unknown key)
export function keyToBytes(ev, charset = 'utf8') {
  const key = ev.key;
  if (ev.metaKey) return null;
  if (ev.ctrlKey && ev.shiftKey && key.length === 1) return null;       // Ctrl-Shift-C / V / ...: copy, paste and the browser's own
  if (ev.ctrlKey && !ev.altKey && (key === 'v' || key === 'V')) return null;   // paste (the paste event does it)
  if (SPECIAL[key] !== undefined && !ev.ctrlKey) return utf8(SPECIAL[key]);
  if (key.length === 1 || [...key].length === 1) {
    if (ev.ctrlKey && !ev.altKey) {
      const c = key.toUpperCase().charCodeAt(0);
      if (c >= 64 && c <= 95) return Uint8Array.of(c - 64);       // Ctrl-A .. Ctrl-Z, [ \ ] ^ _
      if (key === ' ') return Uint8Array.of(0);
      return null;
    }
    if (ev.ctrlKey) return null;                                   // Ctrl-Alt (AltGr on some keyboards) is left to the browser
    if (ev.altKey) return textToBytes('\x1b' + key, charset);      // Alt-key as ESC key
    return textToBytes(key, charset);
  }
  return null;
}
