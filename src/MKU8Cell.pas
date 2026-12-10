{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKU8Cell;   {mkdraw8: the cell and the grid of a UTF-8 screen (MKDRAW8-PLAN.md, phase 0 and 1)}

{$MODE OBJFPC}
{$H+}

{
     A cell is one column of the terminal: a Unicode character (0 = empty, shown as a space), a foreground and a background colour, flags (bold, dim, italic,
     underline, blink, reverse), the width of the character (1; 2 for a wide one, whose right half is a cell of width 0, a filler) and the combining marks
     that follow the character (an index into the marks of the grid).  A colour is a default, an index of the 256 colour palette (0..15 are the colours of
     the terminal's own theme) or a 24 bit RGB value: a file with SGR 31 must come back as SGR 31, not as a guessed RGB.

     The size of the grid is data (W, H), 80 x 23 by default; nothing else in mkdraw8 assumes it.  This unit has no screen and no file in it.
}

Interface

Const
  U8DefW = 80;
  U8DefH = 23;

  ckDefault = 0;                        {kinds of colour: the bits 24 and 25 of a TU8Colour}
  ckIndex = 1;
  ckRgb = 2;

  cfBold = 1;                           {flags of a cell}
  cfDim = 2;
  cfItalic = 4;
  cfUnderline = 8;
  cfBlink = 16;
  cfReverse = 32;

  U8MaxMarks = 8;                       {combining characters kept after one character}

Type
  TU8Colour = LongWord;                 {kind in the bits 24..25, the value in the low 24 bits: an index in the low 8, or $RRGGBB}

  TU8Cell = Record
    Ch: LongWord;                       {the Unicode character; 0 = empty (a space); 0 with Width 0 is the right half of a wide character}
    Fg, Bg: TU8Colour;
    Flags: Byte;
    Width: Byte;                        {1, 2, or 0 for the right half of a wide character}
    Mark: Word;                         {0, or 1 + the index of the combining marks in the grid's Marks}
    End;
  PU8Cell = ^TU8Cell;

  TU8Grid = Class
    W, H: Integer;
    Ice: Boolean;                       {the file switches iCE colours on (ESC[?33h): kept as loaded; the editor does not offer it yet}
    Cells: Array Of TU8Cell;
    Marks: Array Of String;             {UTF-8 of the combining characters of a cell (the same text is stored once)}
    Constructor Create(AW, AH: Integer);
    Procedure Clear;                                                       {every cell empty, default colours; the marks are dropped}
    Function  At(X, Y: Integer): PU8Cell;                                  {nil outside the grid}
    Function  Put(X, Y: Integer; U: LongWord; Fg, Bg: TU8Colour; Flags: Byte): Boolean;  {a character of width 0 is added to the cell before X; False: not drawn (outside, a wide one that does not fit)}
    Function  AddMark(X, Y: Integer; U: LongWord): Boolean;                {a combining character onto the character at X, Y (a filler: onto its left half)}
    Procedure Blank(X, Y: Integer; Fg, Bg: TU8Colour; Flags: Byte);        {an empty cell with these colours}
    Procedure EraseCell(X, Y: Integer; Bg: TU8Colour);                         {an empty cell with this background; the other half of a wide character becomes a space}
    Function  CellText(X, Y: Integer): String;                             {UTF-8: the character and its marks; '' for a filler; ' ' for an empty cell}
    Function  MarkText(Const C: TU8Cell): String;
    Function  IsBlank(Const C: TU8Cell): Boolean;                          {nothing to see: no character, default background, no underline / reverse, no marks}
    Function  Same(X, Y: Integer; Other: TU8Grid; OX, OY: Integer): Boolean;   {the two cells look alike (the marks compared as text)}
    Procedure TakeFrom(Src: TU8Grid);                                        {the same size, flags, cells and marks as Src}
    Procedure Repair(Y: Integer);                                          {a half of a wide character without its other half becomes a space}
    Procedure ShiftRow(Y, X, N: Integer);                                  {N > 0: the cells from X move N to the right (the end drops off, N empty cells appear at X); N < 0: the cells from X - N move left onto X}
    Procedure InsertRow(Y: Integer);                                       {an empty row at Y; the rows below move down, the last drops off}
    Procedure DeleteRow(Y: Integer);                                       {row Y goes; the rows below move up, an empty row appears at the end}
    Procedure CopyFrom(Src: TU8Grid; SX, SY, CW, CH, DX, DY: Integer);     {a rectangle; a wide character cut by the edge becomes a space}
    Private
    Function  MarkIndex(Const S: String): Word;
    Procedure Break(X, Y: Integer);                                        {before the cell is overwritten: the other half of a wide character becomes a space}
    End;

Function U8Index(N: Byte): TU8Colour;
Function U8Rgb(R, G, B: Byte): TU8Colour;
Function U8Kind(C: TU8Colour): Byte;                                       {ckDefault, ckIndex, ckRgb}
Function U8Value(C: TU8Colour): LongWord;
Procedure U8ToRgb(C: TU8Colour; DefR, DefG, DefB: Byte; Var R, G, B: Byte);  {an index through the xterm palette, a default as DefR..DefB}
Function U8Encode(U: LongWord): String;                                    {UTF-8}
Function U8Decode(Const S: String; Var I: Integer): LongWord;              {the character at S[I], I moved past it; U+FFFD for an invalid sequence}
Function CharWidth(U: LongWord): Integer;                                  {columns on a terminal: 0 (combining, zero width), 1 or 2; 0 also for a control}


Implementation

Uses MKExtColor;

{$I MKU8Width.Inc}


Function U8Index(N: Byte): TU8Colour;
  Begin
  U8Index := (ckIndex Shl 24) Or N;
  End;


Function U8Rgb(R, G, B: Byte): TU8Colour;
  Begin
  U8Rgb := (ckRgb Shl 24) Or (LongWord(R) Shl 16) Or (LongWord(G) Shl 8) Or B;
  End;


Function U8Kind(C: TU8Colour): Byte;
  Begin
  U8Kind := (C Shr 24) And 3;
  End;


Function U8Value(C: TU8Colour): LongWord;
  Begin
  U8Value := C And $FFFFFF;
  End;


Procedure U8ToRgb(C: TU8Colour; DefR, DefG, DefB: Byte; Var R, G, B: Byte);
  Begin
  Case U8Kind(C) Of
    ckIndex: Index256Rgb(C And $FF, R, G, B);
    ckRgb:
      Begin
      R := (C Shr 16) And $FF;
      G := (C Shr 8) And $FF;
      B := C And $FF;
      End;
  Else
    R := DefR;
    G := DefG;
    B := DefB;
  End;
  End;


Function U8Encode(U: LongWord): String;
  Begin
  If U < $80 Then
    U8Encode := Chr(U)
  Else If U < $800 Then
    U8Encode := Chr($C0 Or (U Shr 6)) + Chr($80 Or (U And $3F))
  Else If U < $10000 Then
    U8Encode := Chr($E0 Or (U Shr 12)) + Chr($80 Or ((U Shr 6) And $3F)) + Chr($80 Or (U And $3F))
  Else
    U8Encode := Chr($F0 Or ((U Shr 18) And 7)) + Chr($80 Or ((U Shr 12) And $3F)) + Chr($80 Or ((U Shr 6) And $3F)) + Chr($80 Or (U And $3F));
  End;


Function U8Decode(Const S: String; Var I: Integer): LongWord;
  Var
    B: Byte;
    N, K: Integer;
    Cp, Min: LongWord;
  Begin
  B := Ord(S[I]);
  Inc(I);
  If B < $80 Then
    Begin
    U8Decode := B;
    Exit;
    End;
  If (B >= $C2) And (B <= $DF) Then
    Begin N := 1; Cp := B And $1F; Min := $80; End
  Else If (B >= $E0) And (B <= $EF) Then
    Begin N := 2; Cp := B And $0F; Min := $800; End
  Else If (B >= $F0) And (B <= $F4) Then
    Begin N := 3; Cp := B And $07; Min := $10000; End
  Else
    Begin
    U8Decode := $FFFD;
    Exit;
    End;
  For K := 1 To N Do
    Begin
    If (I > Length(S)) Or ((Ord(S[I]) And $C0) <> $80) Then
      Begin
      U8Decode := $FFFD;
      Exit;
      End;
    Cp := (Cp Shl 6) Or (Ord(S[I]) And $3F);
    Inc(I);
    End;
  If (Cp < Min) Or (Cp > $10FFFF) Or ((Cp >= $D800) And (Cp <= $DFFF)) Then
    Cp := $FFFD;
  U8Decode := Cp;
  End;


Function InPairs(Const T: Array Of LongWord; N: Integer; U: LongWord): Boolean;   {binary search in (first, last) pairs}
  Var
    Lo, Hi, Mid: Integer;
  Begin
  InPairs := False;
  Lo := 0;
  Hi := N - 1;
  While Lo <= Hi Do
    Begin
    Mid := (Lo + Hi) Div 2;
    If U < T[Mid * 2] Then
      Hi := Mid - 1
    Else If U > T[Mid * 2 + 1] Then
      Lo := Mid + 1
    Else
      Begin
      InPairs := True;
      Exit;
      End;
    End;
  End;


Function CharWidth(U: LongWord): Integer;
  Begin
  If (U < 32) Or ((U >= $7F) And (U < $A0)) Then
    CharWidth := 0
  Else If U < $300 Then
    CharWidth := 1
  Else If InPairs(U8Zero, U8ZeroCount, U) Then
    CharWidth := 0
  Else If InPairs(U8Two, U8TwoCount, U) Then
    CharWidth := 2
  Else
    CharWidth := 1;
  End;


Constructor TU8Grid.Create(AW, AH: Integer);
  Begin
  Inherited Create;
  W := AW;
  H := AH;
  Ice := False;
  SetLength(Cells, W * H);
  Clear;
  End;


Procedure TU8Grid.Clear;
  Var
    I: Integer;
  Begin
  For I := 0 To W * H - 1 Do
    Begin
    Cells[I].Ch := 0;
    Cells[I].Fg := 0;
    Cells[I].Bg := 0;
    Cells[I].Flags := 0;
    Cells[I].Width := 1;
    Cells[I].Mark := 0;
    End;
  SetLength(Marks, 0);
  End;


Function TU8Grid.At(X, Y: Integer): PU8Cell;
  Begin
  If (X < 0) Or (Y < 0) Or (X >= W) Or (Y >= H) Then
    At := Nil
  Else
    At := @Cells[Y * W + X];
  End;


Function TU8Grid.MarkIndex(Const S: String): Word;   {1 + the index of S in Marks (added when it is new)}
  Var
    I: Integer;
  Begin
  For I := 0 To High(Marks) Do
    If Marks[I] = S Then
      Begin
      MarkIndex := I + 1;
      Exit;
      End;
  I := Length(Marks);
  SetLength(Marks, I + 1);
  Marks[I] := S;
  MarkIndex := I + 1;
  End;


Procedure TU8Grid.Break(X, Y: Integer);
  Var
    C, D: PU8Cell;
  Begin
  C := At(X, Y);
  If C = Nil Then
    Exit;
  If C^.Width = 2 Then
    Begin
    D := At(X + 1, Y);
    If (D <> Nil) And (D^.Width = 0) Then
      Blank(X + 1, Y, D^.Fg, D^.Bg, D^.Flags);
    End
  Else If C^.Width = 0 Then
    Begin
    D := At(X - 1, Y);
    If (D <> Nil) And (D^.Width = 2) Then
      Blank(X - 1, Y, D^.Fg, D^.Bg, D^.Flags);
    End;
  End;


Procedure TU8Grid.Blank(X, Y: Integer; Fg, Bg: TU8Colour; Flags: Byte);
  Var
    C: PU8Cell;
  Begin
  C := At(X, Y);
  If C = Nil Then
    Exit;
  C^.Ch := 0;
  C^.Fg := Fg;
  C^.Bg := Bg;
  C^.Flags := Flags;
  C^.Width := 1;
  C^.Mark := 0;
  End;


Procedure TU8Grid.EraseCell(X, Y: Integer; Bg: TU8Colour);
  Begin
  Break(X, Y);
  Blank(X, Y, 0, Bg, 0);
  End;


Function TU8Grid.Put(X, Y: Integer; U: LongWord; Fg, Bg: TU8Colour; Flags: Byte): Boolean;
  Var
    Wd: Integer;
    C: PU8Cell;
  Begin
  Put := False;
  If At(X, Y) = Nil Then
    Exit;
  If (U < 32) Or ((U >= $7F) And (U < $A0)) Then
    U := 32;
  Wd := CharWidth(U);
  If Wd = 0 Then
    Begin
    Put := AddMark(X - 1, Y, U);
    Exit;
    End;
  If (Wd = 2) And (X + 1 >= W) Then
    Exit;
  Break(X, Y);
  If Wd = 2 Then
    Break(X + 1, Y);
  C := At(X, Y);
  If U = 32 Then
    C^.Ch := 0
  Else
    C^.Ch := U;
  C^.Fg := Fg;
  C^.Bg := Bg;
  C^.Flags := Flags;
  C^.Width := Wd;
  C^.Mark := 0;
  If Wd = 2 Then
    Begin
    C := At(X + 1, Y);
    C^.Ch := 0;
    C^.Fg := Fg;
    C^.Bg := Bg;
    C^.Flags := Flags;
    C^.Width := 0;
    C^.Mark := 0;
    End;
  Put := True;
  End;


Function TU8Grid.AddMark(X, Y: Integer; U: LongWord): Boolean;
  Var
    C: PU8Cell;
    S: String;
  Begin
  AddMark := False;
  C := At(X, Y);
  If C = Nil Then
    Exit;
  If (C^.Width = 0) And (X > 0) Then
    Begin
    Dec(X);
    C := At(X, Y);
    End;
  S := MarkText(C^);
  If Length(S) > U8MaxMarks * 4 Then
    Exit;
  If (C^.Ch = 0) And (C^.Width = 1) Then
    C^.Ch := 32;                              {a mark onto an empty cell: the mark is drawn on a space}
  C^.Mark := MarkIndex(S + U8Encode(U));
  AddMark := True;
  End;


Function TU8Grid.MarkText(Const C: TU8Cell): String;
  Begin
  If C.Mark = 0 Then
    MarkText := ''
  Else
    MarkText := Marks[C.Mark - 1];
  End;


Function TU8Grid.CellText(X, Y: Integer): String;
  Var
    C: PU8Cell;
  Begin
  C := At(X, Y);
  CellText := '';
  If (C = Nil) Or (C^.Width = 0) Then
    Exit;
  If C^.Ch = 0 Then
    CellText := ' ' + MarkText(C^)
  Else
    CellText := U8Encode(C^.Ch) + MarkText(C^);
  End;


Function TU8Grid.IsBlank(Const C: TU8Cell): Boolean;
  Begin
  IsBlank := ((C.Ch = 0) Or (C.Ch = 32)) And (C.Width = 1) And (U8Kind(C.Bg) = ckDefault) And (C.Flags And (cfUnderline Or cfReverse) = 0) And (C.Mark = 0);
  End;


Function TU8Grid.Same(X, Y: Integer; Other: TU8Grid; OX, OY: Integer): Boolean;
  Var
    A, B: PU8Cell;
  Begin
  A := At(X, Y);
  B := Other.At(OX, OY);
  If (A = Nil) Or (B = Nil) Then
    Begin
    Same := (A = Nil) And (B = Nil);
    Exit;
    End;
  If IsBlank(A^) And IsBlank(B^) Then
    Begin
    Same := True;                              {a space shows nothing of its foreground, bold or italic}
    Exit;
    End;
  Same := (A^.Width = B^.Width) And (A^.Fg = B^.Fg) And (A^.Bg = B^.Bg) And (A^.Flags = B^.Flags) And
          ((A^.Ch = B^.Ch) Or ((A^.Ch <= 32) And (B^.Ch <= 32) And (A^.Width = 1))) And (MarkText(A^) = Other.MarkText(B^));
  End;


Procedure TU8Grid.TakeFrom(Src: TU8Grid);
  Begin
  W := Src.W;
  H := Src.H;
  Ice := Src.Ice;
  SetLength(Cells, Length(Src.Cells));
  If Length(Src.Cells) > 0 Then
    Move(Src.Cells[0], Cells[0], Length(Src.Cells) * SizeOf(TU8Cell));
  Marks := Copy(Src.Marks, 0, Length(Src.Marks));
  End;


Procedure TU8Grid.Repair(Y: Integer);
  Var
    X: Integer;
    C: PU8Cell;
  Begin
  For X := 0 To W - 1 Do
    Begin
    C := At(X, Y);
    If C = Nil Then
      Exit;
    If (C^.Width = 0) And ((X = 0) Or (At(X - 1, Y)^.Width <> 2)) Then
      Blank(X, Y, C^.Fg, C^.Bg, C^.Flags)
    Else If (C^.Width = 2) And ((X = W - 1) Or (At(X + 1, Y)^.Width <> 0)) Then
      Blank(X, Y, C^.Fg, C^.Bg, C^.Flags);
    End;
  End;


Procedure TU8Grid.ShiftRow(Y, X, N: Integer);
  Var
    I, M: Integer;
  Begin
  If (Y < 0) Or (Y >= H) Or (X < 0) Or (X >= W) Then
    Exit;
  If N > 0 Then
    Begin
    If N > W - X Then N := W - X;
    For I := W - 1 DownTo X + N Do
      Cells[Y * W + I] := Cells[Y * W + I - N];
    For I := X To X + N - 1 Do
      Blank(I, Y, 0, 0, 0);
    End
  Else If N < 0 Then
    Begin
    M := -N;
    If M > W - X Then M := W - X;
    For I := X To W - 1 - M Do
      Cells[Y * W + I] := Cells[Y * W + I + M];
    For I := W - M To W - 1 Do
      Blank(I, Y, 0, 0, 0);
    End;
  Repair(Y);
  End;


Procedure TU8Grid.InsertRow(Y: Integer);
  Var
    I: Integer;
  Begin
  If (Y < 0) Or (Y >= H) Then
    Exit;
  For I := W * H - 1 DownTo (Y + 1) * W Do
    Cells[I] := Cells[I - W];
  For I := 0 To W - 1 Do
    Blank(I, Y, 0, 0, 0);
  End;


Procedure TU8Grid.DeleteRow(Y: Integer);
  Var
    I: Integer;
  Begin
  If (Y < 0) Or (Y >= H) Then
    Exit;
  For I := Y * W To (H - 1) * W - 1 Do
    Cells[I] := Cells[I + W];
  For I := 0 To W - 1 Do
    Blank(I, H - 1, 0, 0, 0);
  End;


Procedure TU8Grid.CopyFrom(Src: TU8Grid; SX, SY, CW, CH, DX, DY: Integer);
  Var
    X, Y: Integer;
    S, D: PU8Cell;
    M: String;
  Begin
  For Y := 0 To CH - 1 Do
    For X := 0 To CW - 1 Do
      Begin
      S := Src.At(SX + X, SY + Y);
      D := At(DX + X, DY + Y);
      If (S = Nil) Or (D = Nil) Then
        Continue;
      M := Src.MarkText(S^);
      D^ := S^;
      If M <> '' Then
        D^.Mark := MarkIndex(M)
      Else
        D^.Mark := 0;
      If (S^.Width = 2) And (X = CW - 1) Then            {the left half is at the edge: its right half is not copied}
        Blank(DX + X, DY + Y, S^.Fg, S^.Bg, S^.Flags);
      If (S^.Width = 0) And (X = 0) Then
        Blank(DX + X, DY + Y, S^.Fg, S^.Bg, S^.Flags);
      End;
  End;


End.
