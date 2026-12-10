{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKU8Ans;   {mkdraw8: the CP437 side: what a caller without UTF-8 sees, the .ans export, the .ans import, chafa (MKDRAW8-PLAN.md, phase 5)}

{$MODE OBJFPC}
{$H+}

Interface

Uses TuiCell;

Procedure U8Preview(Src, Dst: TTuiGrid; Fold: Boolean; Depth: Byte);
{ Dst (the size of Src) shows what a terminal of this Depth (0: 16 colours, 1: 256, 2: as it is) shows of Src; Fold: the characters are those of CP437 (MKFold), a wide one takes two cells,
  one without an equivalent is a space, the combining marks go. }
Function U8ToAns(G: TTuiGrid): String;                         {the bytes of a CP437 .ans: folded, 16 colours, CR LF}
Function AnsToUtf(Const Data: String): String;               {the text of a CP437 .ans as UTF-8 (the bytes above 127 are the CP437 characters; the SAUCE record after Ctrl-Z is dropped)}
Function ChafaPicture(Const Pic, Symbols: String; Cols, Rows: Integer; Var Utf: String): Boolean;   {a picture as a .utf text through chafa; False: chafa is not there or failed}

Implementation

Uses SysUtils, Process, MKU8File, MKFold, MKCp437, MKExtColor;

Function Quantise(C: TTuiColour; Depth: Byte): TTuiColour;
  Var
    R, G, B, N: Byte;
  Begin
  Quantise := C;
  If (Depth >= 2) Or (TuiKind(C) = ckDefault) Then
    Exit;
  If TuiKind(C) = ckRgb Then
    Begin
    R := (C Shr 16) And $FF;
    G := (C Shr 8) And $FF;
    B := C And $FF;
    End
  Else
    Begin
    N := C And $FF;
    If (Depth = 1) Or (N < 16) Then
      Exit;
    Index256Rgb(N, R, G, B);
    End;
  If Depth = 0 Then
    Quantise := TuiIndex(Nearest16(R, G, B))
  Else
    Quantise := TuiIndex(RgbTo256(R, G, B));
  End;


Procedure U8Preview(Src, Dst: TTuiGrid; Fold: Boolean; Depth: Byte);
  Var
    X, Y, K, I: Integer;
    C: PTuiCell;
    F, B: String;
    Fg, Bg: TTuiColour;
  Begin
  Dst.Clear;
  SetGridIce(Dst, GridIce(Src));
  For Y := 0 To Src.H - 1 Do
    Begin
    For X := 0 To Src.W - 1 Do
      Begin
      C := Src.At(X, Y);
      If C^.Width = 0 Then
        Continue;
      Fg := Quantise(C^.Fg, Depth);
      Bg := Quantise(C^.Bg, Depth);
      If Not Fold Then
        Begin
        Dst.Blank(X, Y, Fg, Bg, C^.Flags);
        If C^.Ch <> 0 Then
          Begin
          Dst.Put(X, Y, C^.Ch, Fg, Bg, C^.Flags);
          If C^.Mark <> 0 Then
            Begin
            B := Src.MarkText(C^);
            I := 1;
            While I <= Length(B) Do
              Dst.AddMark(X, Y, TuiDecode(B, I));
            End;
          End;
        Continue;
        End;
      If C^.Ch = 0 Then
        F := ' '
      Else
        F := FoldChar(C^.Ch);
      If F = '' Then
        F := ' ';
      F := Copy(F + '  ', 1, C^.Width);              {a wide character: two columns, a one column one: its own}
      For K := 1 To Length(F) Do
        If C^.Ch = 0 Then
          Dst.Blank(X + K - 1, Y, Fg, Bg, C^.Flags)
        Else
          Begin
          I := 1;
          B := Cp437ToUtf8(Ord(F[K]));
          Dst.Put(X + K - 1, Y, TuiDecode(B, I), Fg, Bg, C^.Flags);
          End;
      End;
    End;
  End;


Function U8ToAns(G: TTuiGrid): String;
  Var
    T: TTuiGrid;
    U, R: String;
    I: Integer;
    Cp: LongWord;
    B: Byte;
  Begin
  T := TTuiGrid.Create(G.W, G.H);
  U8Preview(G, T, True, 0);
  U := U8SaveAs(T, 0);
  T.Free;
  R := '';
  I := 1;
  While I <= Length(U) Do
    Begin
    If U[I] < #$80 Then
      Begin
      R := R + U[I];
      Inc(I);
      End
    Else
      Begin
      Cp := TuiDecode(U, I);
      B := Utf8ToCp437(Cp);
      If B = 0 Then
        B := 32;
      R := R + Chr(B);
      End;
    End;
  U8ToAns := R;
  End;


Function AnsToUtf(Const Data: String): String;
  Var
    I, N: Integer;
    R: String;
  Begin
  N := Pos(#26, Data);
  If N = 0 Then
    N := Length(Data) + 1;
  R := '';
  For I := 1 To N - 1 Do
    If Data[I] < #$80 Then
      R := R + Data[I]
    Else
      R := R + Cp437ToUtf8(Ord(Data[I]));
  AnsToUtf := R;
  End;


Function ChafaPicture(Const Pic, Symbols: String; Cols, Rows: Integer; Var Utf: String): Boolean;
  Var
    O, Line, R: String;
    P, Q: Integer;
  Begin
  ChafaPicture := False;
  Utf := '';
  Try
    If Not RunCommand('chafa', ['-f', 'symbols', '--animate', 'off', '-s', IntToStr(Cols) + 'x' + IntToStr(Rows), '-c', 'full', '--symbols', Symbols, Pic], O) Then
      Exit;
  Except
    Exit;
  End;
  R := '';
  P := 1;
  While P <= Length(O) Do
    Begin
    Q := P;
    While (Q <= Length(O)) And (O[Q] <> #10) Do
      Inc(Q);
    Line := Copy(O, P, Q - P);
    P := Q + 1;
    While (Line <> '') And (Line[Length(Line)] = #13) Do
      Delete(Line, Length(Line), 1);
    While Pos(#27'[?25l', Line) > 0 Do Delete(Line, Pos(#27'[?25l', Line), 6);
    While Pos(#27'[?25h', Line) > 0 Do Delete(Line, Pos(#27'[?25h', Line), 6);
    If (Line = '') And (P > Length(O)) Then
      Break;
    R := R + Line + #27'[0m'#13#10;
    End;
  Utf := R;
  ChafaPicture := R <> '';
  End;


End.
