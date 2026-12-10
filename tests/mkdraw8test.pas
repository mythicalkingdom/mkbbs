{ SPDX-License-Identifier: GPL-3.0-or-later }
program mkdraw8test;
{$mode objfpc}{$H+}
{ mkdraw8, phase 1: the cell grid (MKU8Cell), .utf load and save (MKU8File) and the renderer (MKU8Scr), the load as the model of a terminal. }
uses SysUtils, MKU8Cell, MKU8File, MKU8Scr;

const
  Esc = #27;

var
  Fails: Integer;
  Seed: LongWord = 12345;

procedure Check(Name: String; Ok: Boolean);
begin
  if Ok then writeln('ok   ', Name) else begin writeln('FAIL ', Name); Inc(Fails); end;
end;

function Rnd(N: Integer): Integer;
begin
  Seed := Seed * 1103515245 + 12345;
  Rnd := (Seed shr 8) mod LongWord(N);
end;

function Load(G: TU8Grid; const S: String): TU8LoadInfo;
var I: TU8LoadInfo;
begin
  FillChar(I, SizeOf(I), 0);
  U8Load(G, S, I);
  Load := I;
end;

function GridEq(A, B: TU8Grid): Boolean;
var X, Y: Integer;
begin
  GridEq := False;
  if (A.W <> B.W) or (A.H <> B.H) then Exit;
  for Y := 0 to A.H - 1 do
    for X := 0 to A.W - 1 do
      if not A.Same(X, Y, B, X, Y) then Exit;
  GridEq := True;
end;

function Ch(G: TU8Grid; X, Y: Integer): String;
begin
  Ch := G.CellText(X, Y);
end;

const
  Pool: array[0..13] of LongWord = (65, 66, 97, 32, $E9, $6F22, $2588, $1FB00, $2800, $1F600, $2580, $2593, $254B, 48);
  Marks: array[0..2] of LongWord = ($301, $200D, $FE0F);

function RandColour: TU8Colour;
begin
  case Rnd(4) of
    0: RandColour := 0;
    1: RandColour := U8Index(Rnd(16));
    2: RandColour := U8Index(16 + Rnd(240));
  else RandColour := U8Rgb(Rnd(256), Rnd(256), Rnd(256));
  end;
end;

procedure Scribble(G: TU8Grid; N: Integer);
var I, X, Y: Integer;
begin
  for I := 1 to N do
  begin
    X := Rnd(G.W); Y := Rnd(G.H);
    G.Put(X, Y, Pool[Rnd(14)], RandColour, RandColour, Rnd(64));
    if Rnd(8) = 0 then G.AddMark(X, Y, Marks[Rnd(3)]);
    if Rnd(10) = 0 then G.EraseCell(Rnd(G.W), Rnd(G.H), RandColour);
  end;
end;

var
  G, M, G2: TU8Grid;
  S: String;
  Info: TU8LoadInfo;
  I, Y, N: Integer;
  Scr: TU8Screen;
  R: String;
  Ok: Boolean;

begin
  { ---- width }
  Check('width: ASCII 1, e acute 1, a CJK character 2, an emoji 2, block 1, sextant 1, Braille 1',
    (CharWidth(65) = 1) and (CharWidth($E9) = 1) and (CharWidth($6F22) = 2) and (CharWidth($1F600) = 2) and (CharWidth($2588) = 1) and (CharWidth($1FB00) = 1) and (CharWidth($2800) = 1));
  Check('width: combining accent, zero width joiner, variation selector, Hangul medial vowel 0; Hangul lead 2; a control 0',
    (CharWidth($301) = 0) and (CharWidth($200D) = 0) and (CharWidth($FE0F) = 0) and (CharWidth($1160) = 0) and (CharWidth($1100) = 2) and (CharWidth(7) = 0));
  Check('width: soft hyphen 1, fullwidth A 2, U+3000 2', (CharWidth($AD) = 1) and (CharWidth($FF21) = 2) and (CharWidth($3000) = 2));

  { ---- UTF-8 }
  S := U8Encode($1F600) + U8Encode($E9) + U8Encode(65) + U8Encode($20AC);
  I := 1;
  Check('U8Encode / U8Decode round trip', (U8Decode(S, I) = $1F600) and (U8Decode(S, I) = $E9) and (U8Decode(S, I) = 65) and (U8Decode(S, I) = $20AC) and (I = Length(S) + 1));
  S := #$C0#$80 + #$E2#$82;
  I := 1;
  Check('U8Decode: an overlong form and a cut sequence give U+FFFD', (U8Decode(S, I) = $FFFD) and (U8Decode(S, I) = $FFFD));

  { ---- the grid }
  G := TU8Grid.Create(10, 3);
  Check('a new grid is 10 x 3 and empty', (G.W = 10) and (G.H = 3) and G.IsBlank(G.At(0, 0)^) and (Ch(G, 0, 0) = ' '));
  G.Put(0, 0, $6F22, U8Index(1), U8Index(2), 0);
  Check('a wide character takes two cells: the left holds it, the right is a filler', (G.At(0, 0)^.Width = 2) and (G.At(1, 0)^.Width = 0) and (Ch(G, 0, 0) = U8Encode($6F22)) and (Ch(G, 1, 0) = ''));
  G.Put(1, 0, 65, 0, 0, 0);
  Check('writing over the right half of a wide character makes its left half a space', (Ch(G, 0, 0) = ' ') and (Ch(G, 1, 0) = 'A'));
  G.Put(0, 1, $6F22, 0, 0, 0);
  G.Put(0, 1, 66, 0, 0, 0);
  Check('writing over the left half makes the right half a space', (Ch(G, 0, 1) = 'B') and (Ch(G, 1, 1) = ' ') and (G.At(1, 1)^.Width = 1));
  Check('a wide character in the last column is refused', not G.Put(9, 0, $6F22, 0, 0, 0) and (Ch(G, 9, 0) = ' '));
  G.Put(3, 2, 65, 0, 0, 0);
  G.Put(4, 2, $301, 0, 0, 0);
  Check('a combining character put after A is kept with it', Ch(G, 3, 2) = 'A' + U8Encode($301));
  G.AddMark(3, 2, $200D);
  Check('a second mark is added to the first', Ch(G, 3, 2) = 'A' + U8Encode($301) + U8Encode($200D));
  G.Put(3, 2, 66, 0, 0, 0);
  Check('writing the character again drops its marks', Ch(G, 3, 2) = 'B');
  G.AddMark(6, 2, $301);
  Check('a mark on an empty cell is drawn on a space', Ch(G, 6, 2) = ' ' + U8Encode($301));
  G.Put(5, 2, 7, 0, 0, 0);
  Check('a control character is a space', Ch(G, 5, 2) = ' ');
  Check('outside the grid: At is nil, Put is refused', (G.At(10, 0) = nil) and (G.At(0, -1) = nil) and not G.Put(10, 0, 65, 0, 0, 0));
  Check('colour kinds', (U8Kind(0) = ckDefault) and (U8Kind(U8Index(5)) = ckIndex) and (U8Kind(U8Rgb(1, 2, 3)) = ckRgb) and (U8Value(U8Rgb(1, 2, 3)) = $010203));
  G.Free;

  { ---- load }
  G := TU8Grid.Create(20, 5);
  Info := Load(G, 'ab' + Esc + '[31mc' + Esc + '[0m' + #13#10 + 'de');
  Check('load: text, CR LF, a red c (index 1)', (Ch(G, 0, 0) = 'a') and (Ch(G, 2, 0) = 'c') and (G.At(2, 0)^.Fg = U8Index(1)) and (G.At(0, 0)^.Fg = 0) and (Ch(G, 0, 1) = 'd') and (Info.RowsUsed = 2) and (Info.Ignored = 0));
  G.Clear;
  Load(G, Esc + '[38;2;10;20;30;48;5;200mx' + Esc + '[1;4;5;7mm' + Esc + '[22;24;25;27mn' + Esc + '[39;49mo');
  Check('load: 38;2 and 48;5', (G.At(0, 0)^.Fg = U8Rgb(10, 20, 30)) and (G.At(0, 0)^.Bg = U8Index(200)));
  Check('load: bold underline blink reverse, and off again; 39 49 give the defaults', (G.At(1, 0)^.Flags = (cfBold or cfUnderline or cfBlink or cfReverse)) and (G.At(2, 0)^.Flags = 0) and (G.At(3, 0)^.Fg = 0) and (G.At(3, 0)^.Bg = 0));
  G.Clear;
  Load(G, Esc + '[38:2:1:2:3mx' + Esc + '[38:2::4:5:6my' + Esc + '[48:5:99mz' + Esc + '[91;102mw' + Esc + '[1;38:5:77;3m!');
  Check('load: colon forms (38:2:r:g:b, with an empty colour space id, 48:5:n)', (G.At(0, 0)^.Fg = U8Rgb(1, 2, 3)) and (G.At(1, 0)^.Fg = U8Rgb(4, 5, 6)) and (G.At(2, 0)^.Bg = U8Index(99)));
  Check('load: 91 is the bright red index 9, 102 the bright green background 10; a colon colour next to other codes', (G.At(3, 0)^.Fg = U8Index(9)) and (G.At(3, 0)^.Bg = U8Index(10)) and (G.At(4, 0)^.Fg = U8Index(77)) and (G.At(4, 0)^.Flags = (cfBold or cfItalic)));
  G.Clear;
  Info := Load(G, Esc + '[3;5H*' + Esc + '[2A' + Esc + '[3C+' + Esc + '[10G-' + Esc + '[1;3H' + 'x' + Esc + '[2;1H' + Esc + '[2K#');
  Check('load: cursor position, up, forward, column, erase line', (Ch(G, 4, 2) = '*') and (Ch(G, 8, 0) = '+') and (Ch(G, 9, 0) = '-') and (Ch(G, 2, 0) = 'x') and (Ch(G, 0, 1) = '#') and (Info.Ignored = 0));
  G.Clear;
  Info := Load(G, 'abc' + Esc + '[2J' + Esc + '[?25l' + Esc + ']0;title' + #7 + Esc + '[5n' + 'z');
  Check('load: ED 2 clears; unknown sequences are counted (private mode, OSC, DSR) and do not draw', (Ch(G, 0, 0) = ' ') and (Info.Ignored = 3) and (Ch(G, 3, 0) = 'z'));
  G.Clear;
  Load(G, Esc + '[?33h' + 'a');
  Check('load: ESC[?33h sets the iCE flag', G.Ice);
  G.Clear; G.Ice := False;
  Load(G, StringOfChar('x', 20) + 'y');
  Check('load: text past the width wraps to the next row', (Ch(G, 19, 0) = 'x') and (Ch(G, 0, 1) = 'y'));
  G.Clear;
  Load(G, StringOfChar('x', 19) + U8Encode($6F22) + 'y');
  Check('load: a wide character that does not fit wraps whole', (Ch(G, 19, 0) = ' ') and (Ch(G, 0, 1) = U8Encode($6F22)) and (Ch(G, 2, 1) = 'y'));
  G.Clear;
  Info := Load(G, #13#10#13#10#13#10#13#10#13#10 + 'ab');
  Check('load: text below the last row is cut and counted', (Info.Cut = 2));
  G.Clear;
  Info := Load(G, #$EF#$BB#$BF + 'a' + #$E9 + 'b' + #$C3 + 'c' + #$80 + 'd' + #$F8);
  Check('load: a BOM is skipped; invalid UTF-8 is counted and shown as U+FFFD', (Ch(G, 0, 0) = 'a') and (Ch(G, 1, 0) = U8Encode($FFFD)) and (Ch(G, 2, 0) = 'b') and (Info.BadUtf8 = 4));
  G.Clear;
  Load(G, 'e' + U8Encode($301) + 'x' + U8Encode($1F600) + U8Encode($200D));
  Check('load: a combining mark joins the cell before it; a mark after a wide character joins that', (Ch(G, 0, 0) = 'e' + U8Encode($301)) and (Ch(G, 2, 0) = U8Encode($1F600) + U8Encode($200D)) and (Ch(G, 3, 0) = ''));
  G.Clear;
  Load(G, 'a' + Esc + '[1;1H' + Esc + '[44m' + Esc + '[K');
  Check('load: erase to end of line uses the background of the pen', (G.At(0, 0)^.Bg = U8Index(4)) and (Ch(G, 0, 0) = ' '));
  G.Free;

  { ---- save }
  G := TU8Grid.Create(20, 5);
  S := U8Save(G);
  Check('save: an empty grid is an empty file', S = '');
  G.Put(0, 0, 65, U8Index(1), 0, 0);
  G.Put(1, 0, 66, U8Index(1), 0, 0);
  G.Put(2, 0, 67, U8Rgb(1, 2, 3), U8Index(200), cfBold);
  G.Put(0, 2, 68, 0, 0, 0);
  S := U8Save(G);
  Check('save: one SGR where the look changes, ESC[0m before the line end, CR LF, empty rows kept, no trailing rows',
    S = Esc + '[0;31mAB' + Esc + '[0;1;38;2;1;2;3;48;5;200mC' + Esc + '[0m'#13#10#13#10'D'#13#10);
  G.Free;

  { ---- round trips }
  Ok := True;
  for N := 1 to 40 do
  begin
    G := TU8Grid.Create(30, 8);
    G.Ice := Rnd(2) = 0;
    Scribble(G, 60 + Rnd(200));
    S := U8Save(G);
    G2 := TU8Grid.Create(30, 8);
    Info := Load(G2, S);
    if not (GridEq(G, G2) and (G2.Ice = G.Ice) and (U8Save(G2) = S) and (Info.Ignored = 0) and (Info.BadUtf8 = 0) and (Info.Cut = 0)) then
    begin
      Ok := False;
      writeln('  round trip failed for grid ', N);
    end;
    G.Free; G2.Free;
  end;
  Check('40 random grids (wide characters, marks, 16 / 256 / 24 bit colours, flags): save, load gives the same grid and the same file again', Ok);

  { ---- the renderer, with the load as the model of a terminal }
  Scr := TU8Screen.Create(30, 8, 2);
  M := TU8Grid.Create(30, 8);
  G := TU8Grid.Create(30, 8);
  Scribble(G, 120);
  Scr.ShowGrid(G, 0, 0, 0, 0, 30, 8);
  R := Scr.Render;
  Check('render: the first frame begins by clearing the screen', Copy(R, 1, 30) <> '');
  Load(M, R);
  Check('render: a terminal that follows the sequences shows the frame', GridEq(M, Scr.Next));
  Check('render: nothing changed, nothing written', Scr.Render = '');
  Ok := True;
  for N := 1 to 60 do
  begin
    Scribble(Scr.Next, 1 + Rnd(30));
    R := Scr.Render;
    Load(M, R);
    if not GridEq(M, Scr.Next) then
    begin
      Ok := False;
      writeln('  frame ', N, ' differs');
    end;
  end;
  Check('render: 60 random changes in a row, each followed by the model terminal, always show the frame', Ok);
  Scr.Next.Put(5, 5, Ord('Q'), 0, 0, 0);
  Scr.Next.Put(6, 5, Ord('R'), 0, 0, 0);
  R := Scr.Render;
  Y := 0;
  for I := 1 to Length(R) do
    if R[I] = 'H' then Inc(Y);                       {the only capital H is the final of a cursor position}
  Check('render: changing two cells next to each other is one cursor move', (Y = 1) and (Pos('Q', R) > 0) and (Pos('R', R) > 0) and (Length(R) < 80));
  Scr.SetCursor(3, 2, True);
  R := Scr.Render;
  Check('render: a cursor move alone writes a cursor position and the cursor on', (Pos(Esc + '[3;4H', R) > 0) and (Pos('?25h', R) > 0));
  Scr.Invalidate;
  R := Scr.Render;
  M.Clear;
  Load(M, 'garbage' + R);
  Check('render: after Invalidate the frame is drawn again over whatever the terminal shows', GridEq(M, Scr.Next));
  Scr.Free; M.Free; G.Free;

  { ---- colour depth }
  Scr := TU8Screen.Create(10, 2, 0);
  Scr.Next.Put(0, 0, 65, U8Rgb(255, 0, 0), U8Index(200), 0);
  R := Scr.Render;
  Check('render, 16 colours: pure red becomes the bright red (91), index 200 a colour from the 16', (Pos('91', R) > 0) and (Pos('38;2', R) = 0) and (Pos('48;5', R) = 0));
  Scr.Free;
  Scr := TU8Screen.Create(10, 2, 1);
  Scr.Next.Put(0, 0, 65, U8Rgb(255, 0, 0), U8Index(200), 0);
  R := Scr.Render;
  Check('render, 256 colours: RGB becomes a 38;5 index, the index stays', (Pos('38;5;196', R) > 0) and (Pos('48;5;200', R) > 0) and (Pos('38;2', R) = 0));
  Scr.Free;
  Scr := TU8Screen.Create(10, 2, 2);
  Scr.Next.Put(0, 0, 65, U8Rgb(255, 0, 0), U8Index(200), 0);
  R := Scr.Render;
  Check('render, 24 bit: RGB stays', (Pos('38;2;255;0;0', R) > 0) and (Pos('48;5;200', R) > 0));
  Scr.Free;

  { ---- wide characters in the renderer }
  Scr := TU8Screen.Create(10, 2, 2);
  Scr.Next.Put(0, 0, $6F22, 0, 0, 0);
  Scr.Next.Put(2, 0, 65, 0, 0, 0);
  R := Scr.Render;
  Check('render: after a wide character the cursor is positioned again (a terminal that measures it differently cannot shift the row)', Pos(Esc + '[1;3H', R) > 0);
  Scr.Free;
  Scr := TU8Screen.Create(10, 2, 2);
  Scr.Next.Put(0, 0, $6F22, 0, 0, 0);
  Scr.Render;
  M := TU8Grid.Create(10, 2);
  Load(M, Scr.Render);
  Scr.Next.Put(0, 0, 65, 0, 0, 0);
  Load(M, Scr.Render);
  Check('render: a wide character replaced by a narrow one leaves a space beside it', GridEq(M, Scr.Next) and (Ch(M, 0, 0) = 'A') and (Ch(M, 1, 0) = ' '));
  Scr.Free; M.Free;

  if Fails = 0 then writeln('failures: 0') else writeln('failures: ', Fails);
  if Fails <> 0 then Halt(1);
end.
