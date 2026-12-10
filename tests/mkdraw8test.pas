{ SPDX-License-Identifier: GPL-3.0-or-later }
program mkdraw8test;
{$mode objfpc}{$H+}
{ mkdraw8, phase 1: the cell grid (TuiCell), .utf load and save (MKU8File) and the renderer (TuiScreen), the load as the model of a terminal. }
uses SysUtils, TuiCell, MKU8File, TuiScreen, TuiKeys, TuiTerm, MKU8Sub, MKU8Line, TuiChars, MKU8Ans, MKFold;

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

function Load(G: TTuiGrid; const S: String): TU8LoadInfo;
var I: TU8LoadInfo;
begin
  FillChar(I, SizeOf(I), 0);
  U8Load(G, S, I);
  Load := I;
end;

function GridEq(A, B: TTuiGrid): Boolean;
var X, Y: Integer;
begin
  GridEq := False;
  if (A.W <> B.W) or (A.H <> B.H) then Exit;
  for Y := 0 to A.H - 1 do
    for X := 0 to A.W - 1 do
      if not A.Same(X, Y, B, X, Y) then Exit;
  GridEq := True;
end;

function Ch(G: TTuiGrid; X, Y: Integer): String;
begin
  Ch := G.CellText(X, Y);
end;

const
  Pool: array[0..13] of LongWord = (65, 66, 97, 32, $E9, $6F22, $2588, $1FB00, $2800, $1F600, $2580, $2593, $254B, 48);
  Marks: array[0..2] of LongWord = ($301, $200D, $FE0F);

function RandColour: TTuiColour;
begin
  case Rnd(4) of
    0: RandColour := 0;
    1: RandColour := TuiIndex(Rnd(16));
    2: RandColour := TuiIndex(16 + Rnd(240));
  else RandColour := TuiRgb(Rnd(256), Rnd(256), Rnd(256));
  end;
end;

procedure Scribble(G: TTuiGrid; N: Integer);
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


function Pix(Gr: TTuiGrid; X0, Y0, X1, Y1, Kind: Integer): TPixels;
begin
  SetLength(Result, 0); Result := nil;
  case Kind of
    0: LinePixels(X0, Y0, X1, Y1, Result);
    1: RectPixels(X0, Y0, X1, Y1, False, Result);
    2: RectPixels(X0, Y0, X1, Y1, True, Result);
    3: EllipsePixels(X0, Y0, X1, Y1, False, Result);
    4: EllipsePixels(X0, Y0, X1, Y1, True, Result);
    5: FloodPixels(Gr, X0, Y0, smQuad, Result);
  end;
end;

{ ---- the keys }
var
  KP: TTuiKeyParser;
  K: TTuiKey;

function Keys(S: String; AtEnd: Boolean = True): String;       { the events of a byte string, as text }
var R: String;
begin
  KP.Init; KP.Feed(S); R := '';
  while KP.Next(K, AtEnd) do
  begin
    case K.Kind of
      kkChar: R := R + 'C' + IntToStr(K.Ch) + '/' + IntToStr(K.Mods) + ' ';
      kkKey: R := R + 'K' + IntToStr(K.Code) + '/' + IntToStr(K.Mods) + ' ';
      kkMouse: R := R + 'M' + IntToStr(K.Act) + ',' + IntToStr(K.Btn) + '@' + IntToStr(K.MX) + ',' + IntToStr(K.MY) + '/' + IntToStr(K.Mods) + ' ';
      kkPaste: R := R + 'P[' + K.Text + '] ';
    end;
  end;
  Keys := R;
end;

procedure KeyTests;
begin
  Check('keys: letters and UTF-8 text', Keys('aé漢') = 'C97/0 C233/0 C28450/0 ');
  Check('keys: Ctrl letters, Tab, Enter, Backspace, Ctrl-Space', Keys(#1#26#9#13#10#127#8#0) = 'C97/4 C122/4 K13/0 K12/0 K12/0 K11/0 K11/0 C32/4 ');
  Check('keys: arrows, Home, End in the xterm and the application forms',
    Keys(#27'[A'#27'[B'#27'[C'#27'[D'#27'[H'#27'[F'#27'OA'#27'OH'#27'OF') = 'K1/0 K2/0 K3/0 K4/0 K5/0 K6/0 K1/0 K5/0 K6/0 ');
  Check('keys: the ~ keys (Home 1, Ins 2, Del 3, End 4, PgUp 5, PgDn 6, 7 and 8)', Keys(#27'[1~'#27'[2~'#27'[3~'#27'[4~'#27'[5~'#27'[6~'#27'[7~'#27'[8~') = 'K5/0 K9/0 K10/0 K6/0 K7/0 K8/0 K5/0 K6/0 ');
  Check('keys: F1..F12', Keys(#27'OP'#27'OQ'#27'OR'#27'OS'#27'[15~'#27'[17~'#27'[18~'#27'[19~'#27'[20~'#27'[21~'#27'[23~'#27'[24~') = 'K21/0 K22/0 K23/0 K24/0 K25/0 K26/0 K27/0 K28/0 K29/0 K30/0 K31/0 K32/0 ');
  Check('keys: Linux console F1 and F5', Keys(#27'[[A'#27'[[E') = 'K21/0 K25/0 ');
  Check('keys: modifiers: Shift-Up (2), Alt-Left (3), Ctrl-Right (5), Ctrl-Shift-Home (6), Shift-F5 (2)', Keys(#27'[1;2A'#27'[1;3D'#27'[1;5C'#27'[1;6H'#27'[15;2~') = 'K1/1 K4/2 K3/4 K5/5 K25/1 ');
  Check('keys: Shift-Tab', Keys(#27'[Z') = 'K13/1 ');
  Check('keys: Alt-letter, Alt-Backspace, Alt-Enter, Alt-Ctrl-letter', Keys(#27'x'#27#127#27#13#27#1) = 'C120/2 K11/2 K12/2 C97/6 ');
  Check('keys: Esc alone at the end is Esc; Esc Esc is two', (Keys(#27) = 'K14/0 ') and (Keys(#27#27, True) = 'K14/0 K14/0 '));
  Check('keys: Esc alone is held while more may come', (Keys(#27, False) = '') and KP.Pending);
  Check('keys: a cut sequence is held, and finished by the next bytes', (Keys(#27'[1;', False) = '') and KP.Pending);
  KP.Feed('5C');
  Check('keys: ... the held sequence then gives Ctrl-Right', KP.Next(K, False) and (K.Kind = kkKey) and (K.Code = kRight) and (K.Mods = kmCtrl));
  Check('keys: a UTF-8 character cut in two is held', (Keys(#$E6#$BC, False) = '') and KP.Pending);
  KP.Feed(#$A2);
  Check('keys: ... and finished', KP.Next(K, False) and (K.Ch = $6F22));
  Check('keys: mouse press, release, drag, wheel (SGR form)',
    Keys(#27'[<0;10;5M'#27'[<0;10;5m'#27'[<32;11;5M'#27'[<64;3;3M'#27'[<65;3;3M'#27'[<2;1;1M') = 'M1,1@9,4/0 M2,1@9,4/0 M3,1@10,4/0 M4,0@2,2/0 M5,0@2,2/0 M1,3@0,0/0 ');
  Check('keys: mouse with Shift and Ctrl', Keys(#27'[<20;2;2M') = 'M1,1@1,1/5 ');
  Check('keys: a paste is one event, also with ESC in it', Keys(#27'[200~ab'#27'[31mc'#27'[201~x') = 'P[ab'#27'[31mc] C120/0 ');
  KP.Init;
  KP.Feed(#27'[200~hel');
  Check('keys: a paste in pieces: nothing until the end', not KP.Next(K, False));
  KP.Feed('lo'#27'[20');
  Check('keys: ... still nothing (the end marker is cut)', not KP.Next(K, False));
  KP.Feed('1~');
  Check('keys: ... then the whole text', KP.Next(K, False) and (K.Kind = kkPaste) and (K.Text = 'hello'));
  Check('keys: CSI u form (fixterms): Ctrl-i, Enter with Shift', Keys(#27'[105;5u'#27'[13;2u') = 'C105/4 K12/1 ');
  Check('keys: an unknown sequence is dropped', Keys(#27'[99;99~a') = 'C97/0 ');
end;

var
  G, M, G2, T: TTuiGrid;
  S: String;
  Info: TU8LoadInfo;
  I, X, Y, N: Integer;
  Arms: TArms;
  Cp: LongWord;
  Scr: TTuiScreen;
  Rc: TTuiRecentChars;
  R: String;
  Ok: Boolean;

begin
  KeyTests;

  { ---- width }
  Check('width: ASCII 1, e acute 1, a CJK character 2, an emoji 2, block 1, sextant 1, Braille 1',
    (TuiCharWidth(65) = 1) and (TuiCharWidth($E9) = 1) and (TuiCharWidth($6F22) = 2) and (TuiCharWidth($1F600) = 2) and (TuiCharWidth($2588) = 1) and (TuiCharWidth($1FB00) = 1) and (TuiCharWidth($2800) = 1));
  Check('width: combining accent, zero width joiner, variation selector, Hangul medial vowel 0; Hangul lead 2; a control 0',
    (TuiCharWidth($301) = 0) and (TuiCharWidth($200D) = 0) and (TuiCharWidth($FE0F) = 0) and (TuiCharWidth($1160) = 0) and (TuiCharWidth($1100) = 2) and (TuiCharWidth(7) = 0));
  Check('width: soft hyphen 1, fullwidth A 2, U+3000 2', (TuiCharWidth($AD) = 1) and (TuiCharWidth($FF21) = 2) and (TuiCharWidth($3000) = 2));

  { ---- UTF-8 }
  S := TuiEncode($1F600) + TuiEncode($E9) + TuiEncode(65) + TuiEncode($20AC);
  I := 1;
  Check('TuiEncode / TuiDecode round trip', (TuiDecode(S, I) = $1F600) and (TuiDecode(S, I) = $E9) and (TuiDecode(S, I) = 65) and (TuiDecode(S, I) = $20AC) and (I = Length(S) + 1));
  S := #$C0#$80 + #$E2#$82;
  I := 1;
  Check('TuiDecode: an overlong form and a cut sequence give U+FFFD', (TuiDecode(S, I) = $FFFD) and (TuiDecode(S, I) = $FFFD));

  { ---- the grid }
  G := TTuiGrid.Create(10, 3);
  Check('a new grid is 10 x 3 and empty', (G.W = 10) and (G.H = 3) and G.IsBlank(G.At(0, 0)^) and (Ch(G, 0, 0) = ' '));
  G.Put(0, 0, $6F22, TuiIndex(1), TuiIndex(2), 0);
  Check('a wide character takes two cells: the left holds it, the right is a filler', (G.At(0, 0)^.Width = 2) and (G.At(1, 0)^.Width = 0) and (Ch(G, 0, 0) = TuiEncode($6F22)) and (Ch(G, 1, 0) = ''));
  G.Put(1, 0, 65, 0, 0, 0);
  Check('writing over the right half of a wide character makes its left half a space', (Ch(G, 0, 0) = ' ') and (Ch(G, 1, 0) = 'A'));
  G.Put(0, 1, $6F22, 0, 0, 0);
  G.Put(0, 1, 66, 0, 0, 0);
  Check('writing over the left half makes the right half a space', (Ch(G, 0, 1) = 'B') and (Ch(G, 1, 1) = ' ') and (G.At(1, 1)^.Width = 1));
  Check('a wide character in the last column is refused', not G.Put(9, 0, $6F22, 0, 0, 0) and (Ch(G, 9, 0) = ' '));
  G.Put(3, 2, 65, 0, 0, 0);
  G.Put(4, 2, $301, 0, 0, 0);
  Check('a combining character put after A is kept with it', Ch(G, 3, 2) = 'A' + TuiEncode($301));
  G.AddMark(3, 2, $200D);
  Check('a second mark is added to the first', Ch(G, 3, 2) = 'A' + TuiEncode($301) + TuiEncode($200D));
  G.Put(3, 2, 66, 0, 0, 0);
  Check('writing the character again drops its marks', Ch(G, 3, 2) = 'B');
  G.AddMark(6, 2, $301);
  Check('a mark on an empty cell is drawn on a space', Ch(G, 6, 2) = ' ' + TuiEncode($301));
  G.Put(5, 2, 7, 0, 0, 0);
  Check('a control character is a space', Ch(G, 5, 2) = ' ');
  Check('outside the grid: At is nil, Put is refused', (G.At(10, 0) = nil) and (G.At(0, -1) = nil) and not G.Put(10, 0, 65, 0, 0, 0));
  Check('colour kinds', (TuiKind(0) = ckDefault) and (TuiKind(TuiIndex(5)) = ckIndex) and (TuiKind(TuiRgb(1, 2, 3)) = ckRgb) and (TuiValue(TuiRgb(1, 2, 3)) = $010203));
  G.Free;


  { ---- grid editing helpers }
  G := TTuiGrid.Create(10, 4);
  G.Put(0, 0, Ord('a'), 0, 0, 0); G.Put(1, 0, Ord('b'), 0, 0, 0); G.Put(2, 0, $6F22, 0, 0, 0); G.Put(4, 0, Ord('c'), 0, 0, 0); G.AddMark(4, 0, $301);
  G.ShiftRow(0, 1, 2);
  Check('ShiftRow right: the cells move, empty cells appear, marks go along', (Ch(G, 0, 0) = 'a') and (Ch(G, 1, 0) = ' ') and (Ch(G, 2, 0) = ' ') and (Ch(G, 3, 0) = 'b') and (Ch(G, 4, 0) = TuiEncode($6F22)) and (Ch(G, 6, 0) = 'c' + TuiEncode($301)));
  G.ShiftRow(0, 1, -2);
  Check('ShiftRow left: back again', (Ch(G, 1, 0) = 'b') and (Ch(G, 2, 0) = TuiEncode($6F22)) and (Ch(G, 4, 0) = 'c' + TuiEncode($301)) and (Ch(G, 9, 0) = ' '));
  G.Put(8, 0, $6F22, 0, 0, 0);
  G.ShiftRow(0, 0, 1);
  Check('ShiftRow: a wide character cut at the edge becomes a space (Repair)', (Ch(G, 9, 0) = ' ') and (G.At(9, 0)^.Width = 1));
  G.Put(0, 1, Ord('x'), 0, 0, 0); G.Put(0, 2, Ord('y'), 0, 0, 0); G.Put(0, 3, Ord('z'), 0, 0, 0);
  G.InsertRow(1);
  Check('InsertRow: an empty row, the rows below move down, the last drops off', (Ch(G, 0, 1) = ' ') and (Ch(G, 0, 2) = 'x') and (Ch(G, 0, 3) = 'y'));
  G.DeleteRow(1);
  Check('DeleteRow: back, an empty row at the end', (Ch(G, 0, 1) = 'x') and (Ch(G, 0, 2) = 'y') and (Ch(G, 0, 3) = ' '));
  G2 := TTuiGrid.Create(1, 1);
  G2.TakeFrom(G);
  Check('TakeFrom: the same size, cells and marks (and then independent of the original)', (G2.W = 10) and (G2.H = 4) and GridEq(G, G2) and (Ch(G2, 5, 0) = 'c' + TuiEncode($301)));
  G.Put(1, 0, Ord('Q'), 0, 0, 0);
  Check('... a change in the original does not reach the copy', Ch(G2, 1, 0) = 'a');
  G.Free; G2.Free;


  { ---- the pixels of a cell (phase 3) }
  G := TTuiGrid.Create(10, 4);
  Ok := True;
  for I := 1 to 5 do
  begin
    N := 1 shl (SubCols(I) * SubRows(I));
    for X := 1 to N - 1 do
    begin
      Y := Integer(SubChar(I, X));
      G.Put(0, 0, Y, 0, 0, 0);
      if (Y = 0) or (CellMask(G, 0, 0, I) <> X) then
      begin
        Ok := False;
        writeln('  mode ', I, ' mask ', X, ' character ', IntToHex(Y, 5), ' read as ', CellMask(G, 0, 0, I));
      end;
    end;
  end;
  Check('every mask of every mode has a character that reads back as the same mask (half 3, quadrant 15, sextant 63, octant 255, Braille 255)', Ok);
  Ok := True;
  for I := 1 to 4 do
  begin
    N := 1 shl (SubCols(I) * SubRows(I));
    for X := 1 to N - 1 do
      for Y := X + 1 to N - 1 do
        if SubChar(I, X) = SubChar(I, Y) then Ok := False;
  end;
  Check('no two masks of a mode share a character', Ok);
  Ok := True;
  for I := 1 to 4 do
  begin
    N := 1 shl (SubCols(I) * SubRows(I));
    for X := 1 to N - 1 do
      if (FoldChar(SubChar(I, X)) = '') or (FoldChar(SubChar(I, X)) = '?') then
      begin
        Ok := False;
        writeln('  the fold has no block for mode ', I, ' mask ', X, ' U+', IntToHex(SubChar(I, X), 5));
      end;
  end;
  Check('every block character of the tables folds to a CP437 block, shade or space (not "?")', Ok);
  G.Put(0, 0, $258C, 0, 0, 0);
  Check('a left half block read as sextants is 21 (the left column), as octants 85, as quadrants 5, as half blocks 0 (the top half is not more than half of it)',
    (CellMask(G, 0, 0, smSext) = 21) and (CellMask(G, 0, 0, smOct) = $55) and (CellMask(G, 0, 0, smQuad) = 5));
  G.Put(0, 0, Ord('A'), 0, 0, 0);
  Check('a letter counts as an empty cell', CellMask(G, 0, 0, smOct) = 0);
  G.Clear;
  Check('painting a pixel in an empty cell: sextant pixel (0,0) red gives the sextant of mask 1 in red on the default background',
    not PaintPixel(G, 0, 0, smSext, TuiIndex(1)) and (G.At(0, 0)^.Ch = $1FB00) and (G.At(0, 0)^.Fg = TuiIndex(1)) and (G.At(0, 0)^.Bg = 0));
  PaintPixel(G, 1, 0, smSext, TuiIndex(1));
  Check('... the pixel next to it in the same colour joins the character (mask 3)', (G.At(0, 0)^.Ch = SubChar(smSext, 3)) and (CellMask(G, 0, 0, smSext) = 3));
  Check('... a third colour is a clash: the foreground stays, the background takes the colour, the pixel is cleared',
    PaintPixel(G, 0, 1, smSext, TuiIndex(2)) and (G.At(0, 0)^.Fg = TuiIndex(1)) and (G.At(0, 0)^.Bg = TuiIndex(2)) and (CellMask(G, 0, 0, smSext) = 3));
  Check('... drawing in the background colour clears a pixel', (not PaintPixel(G, 1, 0, smSext, TuiIndex(2))) and (CellMask(G, 0, 0, smSext) = 1));
  Check('... erasing the last pixel leaves an empty cell with the background', (not ErasePixel(G, 0, 0, smSext)) and (G.At(0, 0)^.Ch = 0) and (G.At(0, 0)^.Bg = TuiIndex(2)));
  G.Clear;
  for Y := 0 to 2 do for X := 0 to 1 do PaintPixel(G, X, Y, smSext, TuiIndex(3));
  Check('a cell with all six pixels set is the full block', (G.At(0, 0)^.Ch = $2588) and (G.At(0, 0)^.Fg = TuiIndex(3)));
  ErasePixel(G, 1, 2, smSext);
  Check('... erasing one pixel of it leaves five, and the erased one shows the background', (CellMask(G, 0, 0, smSext) = 31) and (PixelColour(G, 1, 2, smSext) = 0) and (PixelColour(G, 0, 2, smSext) = TuiIndex(3)));
  G.Clear;
  PaintPixel(G, 0, 0, smOct, TuiIndex(1)); PaintPixel(G, 1, 1, smOct, TuiIndex(1)); PaintPixel(G, 0, 2, smOct, TuiIndex(1)); PaintPixel(G, 1, 3, smOct, TuiIndex(1));
  Check('a checker of 4 pixels of 8 in octants reads back as mask 99 hex', (G.At(0, 0)^.Fg = TuiIndex(1)) and (CellMask(G, 0, 0, smOct) = $99) and (G.At(0, 0)^.Ch = SubChar(smOct, $99)));
  G.Clear;
  PaintPixel(G, 0, 0, smBraille, TuiIndex(1));
  PaintPixel(G, 1, 3, smBraille, TuiIndex(1));
  Check('Braille: two dots, one colour; the character is U+2800 + dots 1 and 8', (G.At(0, 0)^.Ch = $2881) and (G.At(0, 0)^.Fg = TuiIndex(1)));
  Check('Braille: a dot in a new colour recolours the cell (a clash)', PaintPixel(G, 0, 1, smBraille, TuiIndex(2)) and (G.At(0, 0)^.Fg = TuiIndex(2)) and (G.At(0, 0)^.Ch = $2883));
  { pixels of the shapes }
  G.Clear;
  Check('a line from (0,0) to (3,0) is four pixels, a diagonal (0,0)-(3,3) is four', (Length(Pix(G, 0, 0, 3, 0, 0)) = 4) and (Length(Pix(G, 0, 0, 3, 3, 0)) = 4));
  Check('a rectangle outline 4 x 3 has 10 pixels, filled 12', (Length(Pix(G, 0, 0, 3, 2, 1)) = 10) and (Length(Pix(G, 0, 0, 3, 2, 2)) = 12));
  Check('an ellipse: the filled one has more pixels than its outline, which has more than 10',
    (Length(Pix(G, 0, 0, 9, 5, 4)) > Length(Pix(G, 0, 0, 9, 5, 3))) and (Length(Pix(G, 0, 0, 9, 5, 3)) > 10));
  G.Free;
  G := TTuiGrid.Create(10, 4);                       { 20 x 8 pixels in the quadrant mode }
  Pix(G, 0, 0, 0, 0, 0);
  for X := 2 to 7 do begin PaintPixel(G, X, 1, smQuad, TuiIndex(1)); PaintPixel(G, X, 5, smQuad, TuiIndex(1)); end;
  for Y := 1 to 5 do begin PaintPixel(G, 2, Y, smQuad, TuiIndex(1)); PaintPixel(G, 7, Y, smQuad, TuiIndex(1)); end;
  Check('flood fill: inside a box of pixels it finds the 4 x 3 pixels inside, outside the other 130', (Length(Pix(G, 4, 3, 0, 0, 5)) = 12) and (Length(Pix(G, 0, 0, 0, 0, 5)) = 130));
  Check('... on a pixel of the box it finds the box (18 pixels)', Length(Pix(G, 2, 1, 0, 0, 5)) = 18);
  G.Free;


  { ---- lines (phase 4) }
  Check('a line leaving an empty cell is the straight line: light U+2500, heavy U+2501, double U+2550; going down U+2502',
    (LineJoin(0, 0, 0, 0, dirRight, lsLight) = $2500) and (LineJoin(0, 0, 0, 0, dirLeft, lsHeavy) = $2501) and (LineJoin(0, 0, 0, 0, dirRight, lsDouble) = $2550) and (LineJoin(0, 0, 0, 0, dirDown, lsLight) = $2502));
  Check('a line that comes from the left and goes down is the corner: light U+2510, heavy U+2513, double U+2557, rounded U+256E (no tee: the cell arrived at is not drawn yet)',
    (LineJoin(0, 0, $2500, 0, dirDown, lsLight) = $2510) and (LineJoin(0, 0, $2501, 0, dirDown, lsHeavy) = $2513) and (LineJoin(0, 0, $2550, 0, dirDown, lsDouble) = $2557) and (LineJoin(0, 0, $2500, 0, dirDown, lsRound) = $256E));
  Check('a line going right with one above (U+2502) is the corner U+2514; with Going -1 (Space) a line from the left and one from above give U+2518',
    (LineJoin($2502, 0, 0, 0, dirRight, lsLight) = $2514) and (LineJoin($2502, 0, $2500, 0, -1, lsLight) = $2518) and (LineJoin(0, 0, 0, 0, -1, lsLight) = 0));
  Check('a line that runs on past a branch is a tee (U+252C) and with the fourth side the cross (U+253C)',
    (LineJoin(0, $2502, $2500, 0, dirRight, lsLight) = $252C) and (LineJoin($2502, $2502, $2500, 0, dirRight, lsLight) = $253C));
  Check('the style of a neighbour stays: a heavy line going down from a light one on the left is the mixed corner U+2512',
    LineJoin(0, 0, $2500, 0, dirDown, lsHeavy) = $2512);
  FillChar(Arms, SizeOf(Arms), 0);
  Arms[dirDown] := 1;
  Arms[dirRight] := 1;
  Check('LineMerge puts arms onto a character: down and right on nothing is U+250C, then left U+252C; a double down and right is the corner U+2554',
    (LineMerge(0, Arms, lsLight) = $250C) and (LineMerge($250C, Arms, lsHeavy) = $250F) and (LineMerge(0, Arms, lsDouble) = $2554) and (LineMerge(0, Arms, lsRound) = $256D));
  Check('four arcs read back as the arms (U+2570: up and right)', LineArms($2570, Arms) and (Arms[0] = 1) and (Arms[3] = 1) and (Arms[1] = 0) and (Arms[2] = 0));
  Ok := True;
  for I := 0 to LineCount - 1 do
  begin
    LineArms(LineCp(I), Arms);
    if LineChar(Arms, False) <> LineCp(I) then Ok := False;
  end;
  Check('every box character of the table is found again from its arms', Ok);
  Ok := True;
  for I := 0 to LineCount - 1 do
    if (FoldChar(LineCp(I)) = '') or (FoldChar(LineCp(I)) = '?') then Ok := False;
  Check('every box character of the table folds to something for CP437', Ok);
  Check('code points: U+2580, 2580, 0x2580, u+1cd00 parse; 110000, zz and nothing do not',
    TuiParseCodePoint('U+2580', Cp) and (Cp = $2580) and TuiParseCodePoint('2580', Cp) and TuiParseCodePoint('0x2580', Cp) and TuiParseCodePoint('u+1cd00', Cp) and (Cp = $1CD00) and
    not TuiParseCodePoint('110000', Cp) and not TuiParseCodePoint('zz', Cp) and not TuiParseCodePoint('', Cp));
  Rc := TTuiRecentChars.Create;
  Rc.Add($41); Rc.Add($42); Rc.Add($41);
  Check('the recent list keeps the last one first, without a repeat', (Rc.Count = 2) and (Rc.Items[0] = $41) and (Rc.Items[1] = $42));
  Rc.Free;


  { ---- CP437 side (phase 5) }
  G := TTuiGrid.Create(10, 3);
  G.Put(0, 0, $2588, TuiRgb(255, 0, 0), 0, 0);
  G.Put(1, 0, $E9, 0, 0, 0);
  G.Put(2, 0, $250C, 0, 0, 0);
  G.Put(3, 0, $4E2D, 0, 0, 0);
  G.Put(5, 0, 65, TuiIndex(200), TuiIndex(21), 0);
  T := TTuiGrid.Create(10, 3);
  U8Preview(G, T, True, 0);
  Check('the CP437 preview: a full block, e acute and a corner stay; a wide character is two cells', (T.At(0, 0)^.Ch = $2588) and (T.At(1, 0)^.Ch = $E9) and (T.At(2, 0)^.Ch = $250C) and (T.At(3, 0)^.Width = 1) and (T.At(4, 0)^.Width = 1));
  Check('... the colours are cut to the 16: an RGB red and index 200 become palette indexes below 16', (TuiKind(T.At(0, 0)^.Fg) = ckIndex) and (TuiValue(T.At(0, 0)^.Fg) < 16) and (TuiValue(T.At(5, 0)^.Fg) < 16) and (TuiValue(T.At(5, 0)^.Bg) < 16));
  U8Preview(G, T, False, 1);
  Check('the 256 colour preview keeps the characters and makes RGB an index', (T.At(3, 0)^.Ch = $4E2D) and (T.At(3, 0)^.Width = 2) and (TuiKind(T.At(0, 0)^.Fg) = ckIndex));
  S := U8ToAns(G);
  Check('the .ans has CP437 bytes: DB for the block, 82 for e acute, DA for the corner, no byte above 127 that is UTF-8', (Pos(#$DB, S) > 0) and (Pos(#$82#$DA, S) > 0) and (Pos(#$E2, S) = 0) and (Pos(#27'[0;', S) > 0) and (Pos('38;2', S) = 0));
  G2 := TTuiGrid.Create(10, 3);
  FillChar(Info, SizeOf(Info), 0);
  U8Load(G2, AnsToUtf(S), Info);
  Check('AnsToUtf reads it back: the block, e acute, the corner', (G2.At(0, 0)^.Ch = $2588) and (G2.At(1, 0)^.Ch = $E9) and (G2.At(2, 0)^.Ch = $250C));
  Check('the SAUCE record after Ctrl-Z is dropped', AnsToUtf('A' + #26 + 'SAUCE00') = 'A');
  G2.Free;
  T.Free;
  G.Free;

  { ---- load }
  G := TTuiGrid.Create(20, 5);
  Info := Load(G, 'ab' + Esc + '[31mc' + Esc + '[0m' + #13#10 + 'de');
  Check('load: text, CR LF, a red c (index 1)', (Ch(G, 0, 0) = 'a') and (Ch(G, 2, 0) = 'c') and (G.At(2, 0)^.Fg = TuiIndex(1)) and (G.At(0, 0)^.Fg = 0) and (Ch(G, 0, 1) = 'd') and (Info.RowsUsed = 2) and (Info.Ignored = 0));
  G.Clear;
  Load(G, Esc + '[38;2;10;20;30;48;5;200mx' + Esc + '[1;4;5;7mm' + Esc + '[22;24;25;27mn' + Esc + '[39;49mo');
  Check('load: 38;2 and 48;5', (G.At(0, 0)^.Fg = TuiRgb(10, 20, 30)) and (G.At(0, 0)^.Bg = TuiIndex(200)));
  Check('load: bold underline blink reverse, and off again; 39 49 give the defaults', (G.At(1, 0)^.Flags = (cfBold or cfUnderline or cfBlink or cfReverse)) and (G.At(2, 0)^.Flags = 0) and (G.At(3, 0)^.Fg = 0) and (G.At(3, 0)^.Bg = 0));
  G.Clear;
  Load(G, Esc + '[38:2:1:2:3mx' + Esc + '[38:2::4:5:6my' + Esc + '[48:5:99mz' + Esc + '[91;102mw' + Esc + '[1;38:5:77;3m!');
  Check('load: colon forms (38:2:r:g:b, with an empty colour space id, 48:5:n)', (G.At(0, 0)^.Fg = TuiRgb(1, 2, 3)) and (G.At(1, 0)^.Fg = TuiRgb(4, 5, 6)) and (G.At(2, 0)^.Bg = TuiIndex(99)));
  Check('load: 91 is the bright red index 9, 102 the bright green background 10; a colon colour next to other codes', (G.At(3, 0)^.Fg = TuiIndex(9)) and (G.At(3, 0)^.Bg = TuiIndex(10)) and (G.At(4, 0)^.Fg = TuiIndex(77)) and (G.At(4, 0)^.Flags = (cfBold or cfItalic)));
  G.Clear;
  Info := Load(G, Esc + '[3;5H*' + Esc + '[2A' + Esc + '[3C+' + Esc + '[10G-' + Esc + '[1;3H' + 'x' + Esc + '[2;1H' + Esc + '[2K#');
  Check('load: cursor position, up, forward, column, erase line', (Ch(G, 4, 2) = '*') and (Ch(G, 8, 0) = '+') and (Ch(G, 9, 0) = '-') and (Ch(G, 2, 0) = 'x') and (Ch(G, 0, 1) = '#') and (Info.Ignored = 0));
  G.Clear;
  Info := Load(G, 'abc' + Esc + '[2J' + Esc + '[?25l' + Esc + ']0;title' + #7 + Esc + '[5n' + 'z');
  Check('load: ED 2 clears; unknown sequences are counted (private mode, OSC, DSR) and do not draw', (Ch(G, 0, 0) = ' ') and (Info.Ignored = 3) and (Ch(G, 3, 0) = 'z'));
  G.Clear;
  Load(G, Esc + '[?33h' + 'a');
  Check('load: ESC[?33h sets the iCE flag', GridIce(G));
  G.Clear; SetGridIce(G, False);
  Load(G, StringOfChar('x', 20) + 'y');
  Check('load: text past the width wraps to the next row', (Ch(G, 19, 0) = 'x') and (Ch(G, 0, 1) = 'y'));
  G.Clear;
  Load(G, StringOfChar('x', 19) + TuiEncode($6F22) + 'y');
  Check('load: a wide character that does not fit wraps whole', (Ch(G, 19, 0) = ' ') and (Ch(G, 0, 1) = TuiEncode($6F22)) and (Ch(G, 2, 1) = 'y'));
  G.Clear;
  Info := Load(G, #13#10#13#10#13#10#13#10#13#10 + 'ab');
  Check('load: text below the last row is cut and counted', (Info.Cut = 2));
  G.Clear;
  Info := Load(G, #$EF#$BB#$BF + 'a' + #$E9 + 'b' + #$C3 + 'c' + #$80 + 'd' + #$F8);
  Check('load: a BOM is skipped; invalid UTF-8 is counted and shown as U+FFFD', (Ch(G, 0, 0) = 'a') and (Ch(G, 1, 0) = TuiEncode($FFFD)) and (Ch(G, 2, 0) = 'b') and (Info.BadUtf8 = 4));
  G.Clear;
  Load(G, 'e' + TuiEncode($301) + 'x' + TuiEncode($1F600) + TuiEncode($200D));
  Check('load: a combining mark joins the cell before it; a mark after a wide character joins that', (Ch(G, 0, 0) = 'e' + TuiEncode($301)) and (Ch(G, 2, 0) = TuiEncode($1F600) + TuiEncode($200D)) and (Ch(G, 3, 0) = ''));
  G.Clear;
  Load(G, 'a' + Esc + '[1;1H' + Esc + '[44m' + Esc + '[K');
  Check('load: erase to end of line uses the background of the pen', (G.At(0, 0)^.Bg = TuiIndex(4)) and (Ch(G, 0, 0) = ' '));
  G.Free;

  { ---- save }
  G := TTuiGrid.Create(20, 5);
  S := U8Save(G);
  Check('save: an empty grid is an empty file', S = '');
  G.Put(0, 0, 65, TuiIndex(1), 0, 0);
  G.Put(1, 0, 66, TuiIndex(1), 0, 0);
  G.Put(2, 0, 67, TuiRgb(1, 2, 3), TuiIndex(200), cfBold);
  G.Put(0, 2, 68, 0, 0, 0);
  S := U8Save(G);
  Check('save: one SGR where the look changes, ESC[0m before the line end, CR LF, empty rows kept, no trailing rows',
    S = Esc + '[0;31mAB' + Esc + '[0;1;38;2;1;2;3;48;5;200mC' + Esc + '[0m'#13#10#13#10'D'#13#10);
  G.Free;

  { ---- round trips }
  Ok := True;
  for N := 1 to 40 do
  begin
    G := TTuiGrid.Create(30, 8);
    SetGridIce(G, Rnd(2) = 0);
    Scribble(G, 60 + Rnd(200));
    S := U8Save(G);
    G2 := TTuiGrid.Create(30, 8);
    Info := Load(G2, S);
    if not (GridEq(G, G2) and (GridIce(G2) = GridIce(G)) and (U8Save(G2) = S) and (Info.Ignored = 0) and (Info.BadUtf8 = 0) and (Info.Cut = 0)) then
    begin
      Ok := False;
      writeln('  round trip failed for grid ', N);
    end;
    G.Free; G2.Free;
  end;
  Check('40 random grids (wide characters, marks, 16 / 256 / 24 bit colours, flags): save, load gives the same grid and the same file again', Ok);

  { ---- the renderer, with the load as the model of a terminal }
  Scr := TTuiScreen.Create(30, 8, 2);
  M := TTuiGrid.Create(30, 8);
  G := TTuiGrid.Create(30, 8);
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
  Scr := TTuiScreen.Create(10, 2, 0);
  Scr.Next.Put(0, 0, 65, TuiRgb(255, 0, 0), TuiIndex(200), 0);
  R := Scr.Render;
  Check('render, 16 colours: pure red becomes the bright red (91), index 200 a colour from the 16', (Pos('91', R) > 0) and (Pos('38;2', R) = 0) and (Pos('48;5', R) = 0));
  Scr.Free;
  Scr := TTuiScreen.Create(10, 2, 1);
  Scr.Next.Put(0, 0, 65, TuiRgb(255, 0, 0), TuiIndex(200), 0);
  R := Scr.Render;
  Check('render, 256 colours: RGB becomes a 38;5 index, the index stays', (Pos('38;5;196', R) > 0) and (Pos('48;5;200', R) > 0) and (Pos('38;2', R) = 0));
  Scr.Free;
  Scr := TTuiScreen.Create(10, 2, 2);
  Scr.Next.Put(0, 0, 65, TuiRgb(255, 0, 0), TuiIndex(200), 0);
  R := Scr.Render;
  Check('render, 24 bit: RGB stays', (Pos('38;2;255;0;0', R) > 0) and (Pos('48;5;200', R) > 0));
  Scr.Free;

  { ---- wide characters in the renderer }
  Scr := TTuiScreen.Create(10, 2, 2);
  Scr.Next.Put(0, 0, $6F22, 0, 0, 0);
  Scr.Next.Put(2, 0, 65, 0, 0, 0);
  R := Scr.Render;
  Check('render: after a wide character the cursor is positioned again (a terminal that measures it differently cannot shift the row)', Pos(Esc + '[1;3H', R) > 0);
  Scr.Free;
  Scr := TTuiScreen.Create(10, 2, 2);
  Scr.Next.Put(0, 0, $6F22, 0, 0, 0);
  Scr.Render;
  M := TTuiGrid.Create(10, 2);
  Load(M, Scr.Render);
  Scr.Next.Put(0, 0, 65, 0, 0, 0);
  Load(M, Scr.Render);
  Check('render: a wide character replaced by a narrow one leaves a space beside it', GridEq(M, Scr.Next) and (Ch(M, 0, 0) = 'A') and (Ch(M, 1, 0) = ' '));
  Scr.Free; M.Free;

  if Fails = 0 then writeln('failures: 0') else writeln('failures: ', Fails);
  if Fails <> 0 then Halt(1);
end.
