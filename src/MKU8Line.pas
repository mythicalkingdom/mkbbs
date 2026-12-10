{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKU8Line;   {mkdraw8: line drawing with box characters whose joins follow the neighbours (MKDRAW8-PLAN.md, phase 4)}

{$MODE OBJFPC}
{$H+}

{
     A box character is four arms (up, down, left, right), each none, light, heavy or double.  Drawing a line from a cell to the next adds an arm to both cells; the character of a cell is looked up
     from its arms, so crossings, tees and corners join by themselves.  Styles: light, heavy, double and rounded (light with arcs for the corners).  The table is made by tools/gen-u8-line.py.
     Not every mix exists in Unicode: when the arms asked for have no character, the other arms of the cell are brought to the new style, and a double line with a single arm gets its opposite arm too.
}

Interface

Const
  dirUp = 0;
  dirDown = 1;
  dirLeft = 2;
  dirRight = 3;
  lsLight = 1;
  lsHeavy = 2;
  lsDouble = 3;
  lsRound = 4;

Type
  TArms = Array[0..3] Of Byte;                             {up, down, left, right: 0 none, 1 light, 2 heavy, 3 double}

Function LineArms(U: LongWord; Var A: TArms): Boolean;     {the arms of a box character (also the arcs); False: not a line character of the table}
Function LineChar(Const A: TArms; Rounded: Boolean): LongWord;   {exact character for the arms; 0: none}
Function LineAdd(Old: LongWord; Dir, Style: Integer): LongWord;  {the character that Old becomes when a line of Style leaves the cell in direction Dir (Old: any character; one that is no line counts as empty)}
Function LineMerge(Old: LongWord; Const Add: TArms; Style: Integer): LongWord;   {Old (a line character or not) with every arm of Add (non-zero) in Style added}
Function LineJoin(Up, Down, Left, Right: LongWord; Going, Style: Integer): LongWord;
{ The character for a cell that a line leaves in direction Going (-1: none): its arms are Going and every neighbour arm that points at the cell (Up is the character above, and so on),
  in the style of that neighbour's arm (the going one in Style).  One arm alone is the straight line.  0: nothing to draw. }
Function Opposite(Dir: Integer): Integer;
Function LineCount: Integer;                               {the characters of the table}
Function LineCp(I: Integer): LongWord;


Implementation

{$I MKU8Line.Inc}

Function LineCount: Integer;
  Begin
  LineCount := U8LineCount;
  End;


Function LineCp(I: Integer): LongWord;
  Begin
  LineCp := U8LineCp[I];
  End;


Function Opposite(Dir: Integer): Integer;
  Begin
  Case Dir Of
    dirUp: Opposite := dirDown;
    dirDown: Opposite := dirUp;
    dirLeft: Opposite := dirRight;
  Else
    Opposite := dirLeft;
  End;
  End;


Function Pack(Const A: TArms): Byte;
  Begin
  Pack := A[0] Or (A[1] Shl 2) Or (A[2] Shl 4) Or (A[3] Shl 6);
  End;


Function LineArms(U: LongWord; Var A: TArms): Boolean;
  Var
    I: Integer;
    V: Byte;
  Begin
  LineArms := False;
  FillChar(A, SizeOf(A), 0);
  For I := 0 To 3 Do
    If U = LongWord(U8LineArcs[I]) Then
      Begin
      A[1 - (I Div 2)] := 1;                               {down and right, down and left, up and left, up and right}
      If (I = 0) Or (I = 3) Then A[3] := 1 Else A[2] := 1;
      LineArms := True;
      Exit;
      End;
  For I := 0 To U8LineCount - 1 Do
    If LongWord(U8LineCp[I]) = U Then
      Begin
      V := U8LineArms[I];
      A[0] := V And 3;
      A[1] := (V Shr 2) And 3;
      A[2] := (V Shr 4) And 3;
      A[3] := (V Shr 6) And 3;
      LineArms := True;
      Exit;
      End;
  End;


Function LineChar(Const A: TArms; Rounded: Boolean): LongWord;
  Var
    I: Integer;
    V: Byte;
  Begin
  LineChar := 0;
  If Rounded Then
    Begin
    If (A[0] = 1) And (A[1] = 0) And (A[2] = 0) And (A[3] = 1) Then Begin LineChar := U8LineArcs[3]; Exit; End;
    If (A[0] = 1) And (A[1] = 0) And (A[2] = 1) And (A[3] = 0) Then Begin LineChar := U8LineArcs[2]; Exit; End;
    If (A[0] = 0) And (A[1] = 1) And (A[2] = 0) And (A[3] = 1) Then Begin LineChar := U8LineArcs[0]; Exit; End;
    If (A[0] = 0) And (A[1] = 1) And (A[2] = 1) And (A[3] = 0) Then Begin LineChar := U8LineArcs[1]; Exit; End;
    End;
  V := Pack(A);
  If V = 0 Then
    Exit;
  For I := 0 To U8LineCount - 1 Do
    If U8LineArms[I] = V Then
      Begin
      LineChar := U8LineCp[I];
      Exit;
      End;
  End;


Function Straighten(Var A: TArms): Boolean;                 {one arm alone is the straight line: the opposite arm too; False: no arm at all}
  Var
    I, N, Only: Integer;
  Begin
  N := 0;
  Only := 0;
  For I := 0 To 3 Do
    If A[I] <> 0 Then
      Begin
      Inc(N);
      Only := I;
      End;
  Straighten := N > 0;
  If N = 1 Then
    A[Opposite(Only)] := A[Only];
  End;


Function Resolve(Var A: TArms; St: Integer; Round: Boolean): LongWord;
  Var
    I: Integer;
  Begin
  Resolve := LineChar(A, Round);
  If Resolve = 0 Then
    Begin
    For I := 0 To 3 Do                                      {no such mix of styles: the whole cell takes the style}
      If A[I] <> 0 Then A[I] := St;
    Resolve := LineChar(A, Round);
    End;
  End;


Function LineMerge(Old: LongWord; Const Add: TArms; Style: Integer): LongWord;
  Var
    A: TArms;
    St, I: Integer;
    Round: Boolean;
  Begin
  If Not LineArms(Old, A) Then
    FillChar(A, SizeOf(A), 0);
  Round := Style = lsRound;
  If Round Then St := 1 Else St := Style;
  For I := 0 To 3 Do
    If Add[I] <> 0 Then A[I] := St;
  LineMerge := 0;
  If Not Straighten(A) Then
    Exit;
  LineMerge := Resolve(A, St, Round);
  End;


Function LineAdd(Old: LongWord; Dir, Style: Integer): LongWord;
  Var
    A: TArms;
  Begin
  FillChar(A, SizeOf(A), 0);
  A[Dir] := 1;
  LineAdd := LineMerge(Old, A, Style);
  End;


Function LineJoin(Up, Down, Left, Right: LongWord; Going, Style: Integer): LongWord;
  Var
    A, N: TArms;
    St, D: Integer;
    Round: Boolean;
    Nb: Array[0..3] Of LongWord;
  Begin
  Nb[dirUp] := Up;
  Nb[dirDown] := Down;
  Nb[dirLeft] := Left;
  Nb[dirRight] := Right;
  FillChar(A, SizeOf(A), 0);
  For D := 0 To 3 Do
    If LineArms(Nb[D], N) Then
      A[D] := N[Opposite(D)];                               {the arm of the neighbour that points at the cell}
  Round := Style = lsRound;
  If Round Then St := 1 Else St := Style;
  If Going >= 0 Then
    A[Going] := St;
  LineJoin := 0;
  If Not Straighten(A) Then
    Exit;
  LineJoin := Resolve(A, St, Round);
  End;


End.
