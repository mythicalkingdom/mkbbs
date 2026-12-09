// SPDX-License-Identifier: GPL-3.0-or-later
// A built-in test screen for index.html?demo: the 16 colours, CP437 box drawing and blocks, shades, sextants, octants, Braille, blinking text.
// It also shows what a sysop gets without a BBS to connect to.

const E = '\x1b[';
export function demoScreen() {
  const out = [];
  out.push(E + '2J' + E + '1;1H');
  out.push(E + '1;37m MKTerm ' + E + '0m demo screen  -  16 colours, blocks, sextants, octants, Braille\r\n');
  for (let bg = 0; bg < 8; bg++) {
    let line = ' ';
    for (let fg = 0; fg < 16; fg++) line += E + (fg >= 8 ? '1;' : '0;') + (30 + [0, 4, 2, 6, 1, 5, 3, 7][fg % 8]) + ';' + (40 + [0, 4, 2, 6, 1, 5, 3, 7][bg]) + 'm' + ' Xy ';
    out.push(line + E + '0m\r\n');
  }
  out.push('\r\n' + E + '0;36m \xc9' + '\xcd'.repeat(30) + '\xbb  \xda' + '\xc4'.repeat(30) + '\xbf\r\n');
  out.push(' \xba' + E + '1;33m  CP437 box drawing & blocks  ' + E + '0;36m\xba  \xb3' + E + '1;32m \xb0\xb0\xb1\xb1\xb2\xb2\xdb\xdb \xdf\xdc\xdd\xde \xfe\xfa\xf9\xfb       ' + E + '0;36m\xb3\r\n');
  out.push(' \xc8' + '\xcd'.repeat(30) + '\xbc  \xc0' + '\xc4'.repeat(30) + '\xd9' + E + '0m\r\n\r\n');
  let ramp = ' 256: ';
  for (let i = 16; i < 232; i += 3) ramp += E + '48;5;' + i + 'm ';
  ramp += E + '0m ';
  for (let i = 232; i < 256; i++) ramp += E + '48;5;' + i + 'm ';
  out.push(ramp + E + '0m\r\n');
  let tc = ' RGB: ';
  for (let i = 0; i < 64; i++) tc += E + '48;2;' + Math.round(255 - i * 4) + ';' + Math.round(i * 4) + ';' + Math.round(128 + 127 * Math.sin(i / 10)) + 'm ';
  out.push(tc + E + '0m\r\n');
  const u = cps => String.fromCodePoint(...cps);
  // UTF-8 only characters go through the unicode charset in a real page; here they are written as code points by the page (see index.html)
  out.push(E + '0;37m CP437 half blocks: ' + E + '1;31m\xdf\xdf\xdf\xdc\xdc\xdc\xdb\xdb\xdb' + E + '0m   blinking: ' + E + '5;1;33mBLINK' + E + '0m   ' + E + '0;37mbright bg (iCE off):' + E + '5;37;44m iCE? ' + E + '0m\r\n');
  return { cp437: out.join(''), unicodeLines: [
    ['\r\n ' + E + '0;37mblocks   ', u([0x2581, 0x2582, 0x2583, 0x2584, 0x2585, 0x2586, 0x2587, 0x2588, 0x2589, 0x258A, 0x258B, 0x258C, 0x258D, 0x258E, 0x258F, 0x2596, 0x2597, 0x2598, 0x2599, 0x259A, 0x259B, 0x259C, 0x259D, 0x259E, 0x259F])],
    ['\r\n ' + E + '1;36msextants ', u(Array.from({ length: 60 }, (_, i) => 0x1FB00 + i))],
    ['\r\n ' + E + '1;35moctants  ', u(Array.from({ length: 60 }, (_, i) => 0x1CD00 + i))],
    ['\r\n ' + E + '1;32mBraille  ', u(Array.from({ length: 64 }, (_, i) => 0x2800 + i * 4 + (i % 4)))],
    ['\r\n ' + E + '1;33mUNSCII   ', u([0x2190, 0x2191, 0x2192, 0x2193, 0x25E2, 0x25E3, 0x25E4, 0x25E5, 0x2B1B, 0x25CF, 0x2605, 0x266A, 0x00E9, 0x00FC, 0x00DF, 0x20AC])],
  ] };
}
