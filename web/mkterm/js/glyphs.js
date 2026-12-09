// SPDX-License-Identifier: GPL-3.0-or-later
// Characters that are drawn as filled rectangles instead of with a font, so that they tile exactly with their neighbours at any cell size:
// the block elements (U+2580..259F except the shades), the block sextants (U+1FB00..1FB3B), the block octants (U+1CD00..1CDE5) and the Braille patterns (U+2800..28FF).
// glyphRects(cp, w, h) gives the rectangles [x, y, width, height] in whole pixels of a w x h cell, or null when the character is left to the font.
// Neighbouring rectangles share their edges (all edges come from the same rounding), so there are no seams.

import { SEXTANT_MASKS, OCTANT_MASKS } from './glyph-tables.js';

const edge = (i, n, size) => Math.round((i * size) / n);

// the rectangle from (x0, y0) to (x1, y1) in units of 1/nx and 1/ny of the cell
function frac(w, h, nx, ny, x0, y0, x1, y1) {
  const left = edge(x0, nx, w), top = edge(y0, ny, h);
  return [left, top, edge(x1, nx, w) - left, edge(y1, ny, h) - top];
}

// the cells of a grid (cols x rows) set in mask: bit n is cell n, left to right, top to bottom
function gridRects(mask, cols, rows, w, h) {
  const out = [];
  for (let n = 0; n < cols * rows; n++) {
    if (mask & (1 << n)) out.push(frac(w, h, cols, rows, n % cols, Math.floor(n / cols), (n % cols) + 1, Math.floor(n / cols) + 1));
  }
  return out;
}

// quadrants: bit 0 upper left, 1 upper right, 2 lower left, 3 lower right
const QUADRANTS = { 0x2596: 4, 0x2597: 8, 0x2598: 1, 0x2599: 13, 0x259A: 9, 0x259B: 7, 0x259C: 11, 0x259D: 2, 0x259E: 6, 0x259F: 14 };

export function isProcedural(cp) {
  return glyphRects(cp, 8, 16) !== null;
}

export function glyphRects(cp, w, h) {
  if (cp >= 0x2580 && cp <= 0x259F) {
    if (cp === 0x2580) return [frac(w, h, 1, 8, 0, 0, 1, 4)];
    if (cp >= 0x2581 && cp <= 0x2588) return [frac(w, h, 1, 8, 0, 8 - (cp - 0x2580), 1, 8)];     // lower 1/8 .. 8/8
    if (cp >= 0x2589 && cp <= 0x258F) return [frac(w, h, 8, 1, 0, 0, 7 - (cp - 0x2589), 1)];     // left 7/8 .. 1/8
    if (cp === 0x2590) return [frac(w, h, 2, 1, 1, 0, 2, 1)];
    if (cp >= 0x2591 && cp <= 0x2593) return null;                                                // shades: the font has the dot patterns
    if (cp === 0x2594) return [frac(w, h, 1, 8, 0, 0, 1, 1)];
    if (cp === 0x2595) return [frac(w, h, 8, 1, 7, 0, 8, 1)];
    return gridRects(QUADRANTS[cp], 2, 2, w, h);
  }
  if (cp >= 0x1FB00 && cp <= 0x1FB3B) return gridRects(SEXTANT_MASKS[cp - 0x1FB00], 2, 3, w, h);
  if (cp >= 0x1CD00 && cp <= 0x1CDE5) return gridRects(OCTANT_MASKS[cp - 0x1CD00], 2, 4, w, h);
  if (cp >= 0x2800 && cp <= 0x28FF) return brailleRects(cp - 0x2800, w, h);
  return null;
}

// Braille: 2 x 4 dots, each a small square centred in its part of the cell.  Dots 1 2 3 are the left column top to bottom, 4 5 6 the right one, 7 and 8 the bottom row.
const BRAILLE_CELL = [0, 2, 4, 1, 3, 5, 6, 7];   // dot n -> cell index (row * 2 + column) in the 2 x 4 grid: dot1 (0,0) dot2 (0,1) dot3 (0,2) dot4 (1,0) dot5 (1,1) dot6 (1,2) dot7 (0,3) dot8 (1,3)

function brailleRects(mask, w, h) {
  const out = [];
  const dw = Math.max(1, Math.round(w / 4)), dh = Math.max(1, Math.round(h / 8));
  for (let dot = 0; dot < 8; dot++) {
    if (!(mask & (1 << dot))) continue;
    const cell = BRAILLE_CELL[dot];
    const col = cell % 2, row = Math.floor(cell / 2);
    const cx0 = edge(col, 2, w), cx1 = edge(col + 1, 2, w), cy0 = edge(row, 4, h), cy1 = edge(row + 1, 4, h);
    out.push([cx0 + Math.floor((cx1 - cx0 - dw) / 2), cy0 + Math.floor((cy1 - cy0 - dh) / 2), dw, dh]);
  }
  return out;
}
