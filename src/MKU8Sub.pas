{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKU8Sub;   {mkdraw8: drawing in the pixels of a cell: half blocks, quadrants, sextants, octants and Braille (MKDRAW8-PLAN.md, phase 3)}

{$MODE OBJFPC}
{$H+}

{
     A mode splits a cell into pixels: half blocks 1 x 2, quadrants 2 x 2, sextants 2 x 3, octants 2 x 4 (one character is one cell: the pixels that are set are the foreground, the others the
     background); Braille 2 x 4 dots (one colour: the dots are the foreground).  The pixels of the whole canvas are numbered (x, y) in the grid of pixels of the mode.  The tables are made by
     tools/gen-u8-sub.py (MKU8Sub.Inc).

     What a pixel looks like is read from the cell: the character gives the mask of the pixels that are set, whatever mode drew it (a character of another mode is read through a bitmap of 2 columns
     x 12 rows; a pixel counts as set when more than half of its area is), a cell with another character (a letter) counts as empty.  A cell has two colours only: drawing a pixel in a third colour
     keeps the foreground, makes the new colour the background and clears the pixel ("clash": the other empty pixels of the cell take the new colour); in Braille mode the new colour is the one of all dots.
     A cell keeps its roles: the pixels that are set are the foreground, the others the background (a mask and its complement with the colours swapped look alike, but storing the one with fewer pixels would mix up what "erase" means: the background).
}

Interface

Uses TuiCell;

Const
  smHalf = 1;
  smQuad = 2;
  smSext = 3;
  smOct = 4;
  smBraille = 5;

Type
  TPix = Record
    X, Y: Integer;
    End;
  TPixels = Array Of TPix;

Function SubCols(Mode: Integer): Integer;
Function SubRows(Mode: Integer): Integer;
Function SubChar(Mode, Mask: Integer): LongWord;                     {the character for the mask (0: none, an empty cell)}
Function CellMask(G: TTuiGrid; CX, CY, Mode: Integer): Integer;       {the pixels that are set in the cell, as read in this mode}
Function PixelColour(G: TTuiGrid; PX, PY, Mode: Integer): TTuiColour;  {the colour a pixel shows}
Function PaintPixel(G: TTuiGrid; PX, PY, Mode: Integer; Colour: TTuiColour): Boolean;   {True: the cell had a third colour (see above)}
Function ErasePixel(G: TTuiGrid; PX, PY, Mode: Integer): Boolean;     {the pixel shows the background of its cell}
Procedure PaintCell(G: TTuiGrid; CX, CY, Mode: Integer; Colour: TTuiColour; Erase: Boolean);   {all the pixels of a cell}
Procedure LinePixels(X0, Y0, X1, Y1: Integer; Var P: TPixels);
Procedure RectPixels(X0, Y0, X1, Y1: Integer; Filled: Boolean; Var P: TPixels);
Procedure EllipsePixels(X0, Y0, X1, Y1: Integer; Filled: Boolean; Var P: TPixels);
Procedure FloodPixels(G: TTuiGrid; PX, PY, Mode: Integer; Var P: TPixels);   {the connected pixels that show the colour of PX, PY}


Implementation

{$I MKU8Sub.Inc}

Function SubCols(Mode: Integer): Integer;
  Begin
  If Mode = smHalf Then SubCols := 1 Else SubCols := 2;
  End;


Function SubRows(Mode: Integer): Integer;
  Begin
  Case Mode Of
    smHalf, smQuad: SubRows := 2;
    smSext: SubRows := 3;
  Else
    SubRows := 4;
  End;
  End;


Function SubChar(Mode, Mask: Integer): LongWord;
  Begin
  SubChar := 0;
  If Mask <= 0 Then
    Exit;
  Case Mode Of
    smHalf: If Mask < 4 Then SubChar := U8SubHalf[Mask];
    smQuad: If Mask < 16 Then SubChar := U8SubQuad[Mask];
    smSext: If Mask < 64 Then SubChar := U8SubSext[Mask];
    smOct: If Mask < 256 Then SubChar := U8SubOct[Mask];
    smBraille: If Mask < 256 Then SubChar := U8SubBraille[Mask];
  End;
  End;


Function BitmapOf(U: LongWord; Var Bm: LongWord): Boolean;           {the 2 x 12 bitmap of a block character}
  Var
    Lo, Hi, Mid: Integer;
  Begin
  BitmapOf := False;
  Lo := 0;
  Hi := U8SubCount - 1;
  While Lo <= Hi Do
    Begin
    Mid := (Lo + Hi) Div 2;
    If U < U8SubCp[Mid] Then
      Hi := Mid - 1
    Else If U > U8SubCp[Mid] Then
      Lo := Mid + 1
    Else
      Begin
      Bm := U8SubBm[Mid];
      BitmapOf := True;
      Exit;
      End;
    End;
  End;


Function MaskOfBitmap(Mode: Integer; Bm: LongWord): Integer;
  Var
    Cols, Rows, PC, PR, R, C, Cnt, Tot, M: Integer;
  Begin
  Cols := SubCols(Mode);
  Rows := SubRows(Mode);
  M := 0;
  For PR := 0 To Rows - 1 Do
    For PC := 0 To Cols - 1 Do
      Begin
      Cnt := 0;
      Tot := 0;
      For R := PR * 12 Div Rows To (PR + 1) * 12 Div Rows - 1 Do
        For C := PC * 2 Div Cols To (PC + 1) * 2 Div Cols - 1 Do
          Begin
          Inc(Tot);
          If (Bm Shr (R * 2 + C)) And 1 <> 0 Then
            Inc(Cnt);
          End;
      If Cnt * 2 > Tot Then
        M := M Or (1 Shl (PR * Cols + PC));
      End;
  MaskOfBitmap := M;
  End;


Function CellMask(G: TTuiGrid; CX, CY, Mode: Integer): Integer;
  Var
    C: PTuiCell;
    Bm: LongWord;
    I: Integer;
  Begin
  CellMask := 0;
  C := G.At(CX, CY);
  If (C = Nil) Or (C^.Width <> 1) Or (C^.Ch = 0) Or (C^.Ch = 32) Or (C^.Mark <> 0) Then
    Exit;
  If Mode = smBraille Then
    Begin
    For I := 1 To 255 Do
      If U8SubBraille[I] = C^.Ch Then
        Begin
        CellMask := I;
        Exit;
        End;
    Exit;
    End;
  If BitmapOf(C^.Ch, Bm) Then
    CellMask := MaskOfBitmap(Mode, Bm);
  End;


Function PixelColour(G: TTuiGrid; PX, PY, Mode: Integer): TTuiColour;
  Var
    Cols, Rows, CX, CY: Integer;
    C: PTuiCell;
  Begin
  Cols := SubCols(Mode);
  Rows := SubRows(Mode);
  CX := PX Div Cols;
  CY := PY Div Rows;
  C := G.At(CX, CY);
  If C = Nil Then
    Begin
    PixelColour := 0;
    Exit;
    End;
  If CellMask(G, CX, CY, Mode) And (1 Shl ((PY Mod Rows) * Cols + PX Mod Cols)) <> 0 Then
    PixelColour := C^.Fg
  Else
    PixelColour := C^.Bg;
  End;


Procedure Store(G: TTuiGrid; CX, CY, Mode, M: Integer; Fg, Bg: TTuiColour);   {the cell shows the mask in these colours}
  Var
    C: PTuiCell;
    U: LongWord;
  Begin
  C := G.At(CX, CY);
  If C^.Width = 2 Then
    G.EraseCell(CX, CY, Bg);
  U := SubChar(Mode, M);
  C^.Ch := U;
  C^.Fg := Fg;
  C^.Bg := Bg;
  C^.Flags := 0;
  C^.Width := 1;
  C^.Mark := 0;
  End;


Function PaintPixel(G: TTuiGrid; PX, PY, Mode: Integer; Colour: TTuiColour): Boolean;
  Var
    Cols, Rows, CX, CY, M, Bit: Integer;
    C: PTuiCell;
    Cf, Cb: TTuiColour;
    Clash: Boolean;
  Begin
  PaintPixel := False;
  Cols := SubCols(Mode);
  Rows := SubRows(Mode);
  If (PX < 0) Or (PY < 0) Then
    Exit;
  CX := PX Div Cols;
  CY := PY Div Rows;
  C := G.At(CX, CY);
  If C = Nil Then
    Exit;
  Bit := 1 Shl ((PY Mod Rows) * Cols + PX Mod Cols);
  M := CellMask(G, CX, CY, Mode);
  Cf := C^.Fg;
  Cb := C^.Bg;
  Clash := False;
  If M = 0 Then
    Begin
    If Colour = Cb Then
      Exit;                                        {it already shows that}
    Cf := Colour;
    M := Bit;
    End
  Else If Colour = Cf Then
    M := M Or Bit
  Else If Colour = Cb Then
    M := M And Not Bit
  Else If Mode = smBraille Then
    Begin
    Cf := Colour;                                  {all the dots take the new colour}
    M := M Or Bit;
    Clash := True;
    End
  Else
    Begin
    Cb := Colour;                                  {the foreground stays, the background (and every empty pixel) takes the colour}
    M := M And Not Bit;
    Clash := True;
    End;
  Store(G, CX, CY, Mode, M, Cf, Cb);
  PaintPixel := Clash;
  End;


Function ErasePixel(G: TTuiGrid; PX, PY, Mode: Integer): Boolean;
  Var
    C: PTuiCell;
  Begin
  ErasePixel := False;
  C := G.At(PX Div SubCols(Mode), PY Div SubRows(Mode));
  If (C <> Nil) And (PX >= 0) And (PY >= 0) Then
    ErasePixel := PaintPixel(G, PX, PY, Mode, C^.Bg);
  End;


Procedure PaintCell(G: TTuiGrid; CX, CY, Mode: Integer; Colour: TTuiColour; Erase: Boolean);
  Var
    C: PTuiCell;
    N: Integer;
  Begin
  C := G.At(CX, CY);
  If C = Nil Then
    Exit;
  N := (1 Shl (SubCols(Mode) * SubRows(Mode))) - 1;
  If Erase Then
    Store(G, CX, CY, Mode, 0, C^.Fg, C^.Bg)
  Else
    Store(G, CX, CY, Mode, N, Colour, C^.Bg);
  End;


{ ------------------------------------------------------------------ shapes }

Procedure Add(Var P: TPixels; X, Y: Integer);
  Begin
  SetLength(P, Length(P) + 1);
  P[High(P)].X := X;
  P[High(P)].Y := Y;
  End;


Procedure LinePixels(X0, Y0, X1, Y1: Integer; Var P: TPixels);
  Var
    DX, DY, SX, SY, Err, E2: Integer;
  Begin
  DX := Abs(X1 - X0);
  DY := -Abs(Y1 - Y0);
  If X0 < X1 Then SX := 1 Else SX := -1;
  If Y0 < Y1 Then SY := 1 Else SY := -1;
  Err := DX + DY;
  While True Do
    Begin
    Add(P, X0, Y0);
    If (X0 = X1) And (Y0 = Y1) Then
      Break;
    E2 := 2 * Err;
    If E2 >= DY Then
      Begin
      Err := Err + DY;
      X0 := X0 + SX;
      End;
    If E2 <= DX Then
      Begin
      Err := Err + DX;
      Y0 := Y0 + SY;
      End;
    End;
  End;


Procedure Order(Var A, B: Integer);
  Var
    T: Integer;
  Begin
  If A > B Then
    Begin
    T := A;
    A := B;
    B := T;
    End;
  End;


Procedure RectPixels(X0, Y0, X1, Y1: Integer; Filled: Boolean; Var P: TPixels);
  Var
    X, Y: Integer;
  Begin
  Order(X0, X1);
  Order(Y0, Y1);
  For Y := Y0 To Y1 Do
    For X := X0 To X1 Do
      If Filled Or (X = X0) Or (X = X1) Or (Y = Y0) Or (Y = Y1) Then
        Add(P, X, Y);
  End;


Procedure EllipsePixels(X0, Y0, X1, Y1: Integer; Filled: Boolean; Var P: TPixels);
  Var
    X, Y: Integer;
    CxD, CyD, A, B: Double;


  Function Inside(PX, PY: Integer): Boolean;
    Var
      DX, DY: Double;
    Begin
    DX := (PX - CxD) / A;
    DY := (PY - CyD) / B;
    Inside := DX * DX + DY * DY <= 1.0;
    End;


  Begin
  Order(X0, X1);
  Order(Y0, Y1);
  CxD := (X0 + X1) / 2;
  CyD := (Y0 + Y1) / 2;
  A := (X1 - X0 + 1) / 2;
  B := (Y1 - Y0 + 1) / 2;
  For Y := Y0 To Y1 Do
    For X := X0 To X1 Do
      If Inside(X, Y) Then
        If Filled Or Not (Inside(X - 1, Y) And Inside(X + 1, Y) And Inside(X, Y - 1) And Inside(X, Y + 1)) Then
          Add(P, X, Y);
  End;


Procedure FloodPixels(G: TTuiGrid; PX, PY, Mode: Integer; Var P: TPixels);
  Var
    W, H, I, N, X, Y: Integer;
    Seen: Array Of Boolean;
    Stack: Array Of Integer;
    Sp: Integer;
    Target: TTuiColour;

  Procedure Push(AX, AY: Integer);
    Begin
    If (AX < 0) Or (AY < 0) Or (AX >= W) Or (AY >= H) Then
      Exit;
    If Seen[AY * W + AX] Then
      Exit;
    If PixelColour(G, AX, AY, Mode) <> Target Then
      Exit;
    Seen[AY * W + AX] := True;
    If Sp >= Length(Stack) Then
      SetLength(Stack, Length(Stack) * 2 + 16);
    Stack[Sp] := AY * W + AX;
    Inc(Sp);
    End;

  Begin
  W := G.W * SubCols(Mode);
  H := G.H * SubRows(Mode);
  N := W * H;
  SetLength(Seen, N);
  For I := 0 To N - 1 Do
    Seen[I] := False;
  SetLength(Stack, 64);
  Sp := 0;
  If (PX < 0) Or (PY < 0) Or (PX >= W) Or (PY >= H) Then
    Exit;
  Target := PixelColour(G, PX, PY, Mode);
  Push(PX, PY);
  While Sp > 0 Do
    Begin
    Dec(Sp);
    X := Stack[Sp] Mod W;
    Y := Stack[Sp] Div W;
    Add(P, X, Y);
    Push(X - 1, Y);
    Push(X + 1, Y);
    Push(X, Y - 1);
    Push(X, Y + 1);
    End;
  End;


End.
