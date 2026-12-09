// SPDX-License-Identifier: GPL-3.0-or-later
// Colours: the 16 PC (VGA) colours, the xterm 256-colour palette and 24-bit colours, as CSS strings.  See screen.js for how a colour is stored.

import { COLOR_RGB } from './screen.js';

// the VGA text mode palette (colour 6 is brown, #AA5500, not dark yellow)
export const VGA16 = Object.freeze([
  '#000000', '#0000AA', '#00AA00', '#00AAAA', '#AA0000', '#AA00AA', '#AA5500', '#AAAAAA',
  '#555555', '#5555FF', '#55FF55', '#55FFFF', '#FF5555', '#FF55FF', '#FFFF55', '#FFFFFF',
]);

const hex2 = n => n.toString(16).padStart(2, '0');

function buildPalette() {
  const p = VGA16.slice();
  const level = [0, 95, 135, 175, 215, 255];
  for (let i = 0; i < 216; i++) p.push('#' + hex2(level[Math.floor(i / 36)]) + hex2(level[Math.floor(i / 6) % 6]) + hex2(level[i % 6]));
  for (let i = 0; i < 24; i++) p.push('#' + hex2(8 + 10 * i).repeat(3));
  return Object.freeze(p);
}

export const PALETTE = buildPalette();

export function colorToCss(c) {
  if (c & COLOR_RGB) return '#' + (c & 0xFFFFFF).toString(16).padStart(6, '0');
  return PALETTE[c] || PALETTE[7];
}
