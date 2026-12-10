{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKU8Chars;   {mkdraw8: the character picker (MKDRAW8-PLAN.md, phase 4)}

{$MODE OBJFPC}
{$H+}

{
     A window with groups of characters (a list of the ones used last, then box drawing, blocks, shades, sextants, octants, Braille, arrows, shapes, symbols, Latin, Greek, Cyrillic ...), 16 to a row.
     Arrows move, PgUp / PgDn scroll, [ and ] (or Tab) change the group, U asks for a code point (U+2580 or 2580), Enter picks, a click picks, Esc leaves.  A search by name needs the Unicode names,
     which the program does not carry; a code point is what it asks for.
}

Interface

Uses MKU8Cell, MKU8Key, MKU8Ui;

Const
  MaxRecent = 48;

Var
  Recent: Array[0..MaxRecent - 1] Of LongWord;
  RecentN: Integer = 0;

Function PickChar(Ui: TU8Ui; Var U: LongWord): Boolean;      {U: where the picker starts; on True the character picked}
Procedure RememberChar(U: LongWord);                         {to the front of the recent list}
Function ParseCodePoint(Const T: String; Var U: LongWord): Boolean;   {'U+2580', 'u+2580', '2580', '0x2580'}


Implementation

Uses SysUtils, MKU8Scr;

Type
  TGroup = Record
    Name: String;
    First, Last: LongWord;
    End;

Const
  NGroups = 17;
  Groups: Array[0..NGroups - 1] Of TGroup = (
    (Name: 'Recent'; First: 0; Last: 0),
    (Name: 'Box drawing'; First: $2500; Last: $257F),
    (Name: 'Blocks and shades'; First: $2580; Last: $259F),
    (Name: 'Sextants'; First: $1FB00; Last: $1FB3B),
    (Name: 'Octants'; First: $1CD00; Last: $1CDE5),
    (Name: 'Legacy computing'; First: $1FB3C; Last: $1FBEF),
    (Name: 'Braille'; First: $2800; Last: $28FF),
    (Name: 'Geometric shapes'; First: $25A0; Last: $25FF),
    (Name: 'Arrows'; First: $2190; Last: $21FF),
    (Name: 'Symbols'; First: $2600; Last: $26FF),
    (Name: 'Dingbats'; First: $2700; Last: $27BF),
    (Name: 'Mathematics'; First: $2200; Last: $22FF),
    (Name: 'Punctuation'; First: $2010; Last: $206F),
    (Name: 'Latin'; First: $A0; Last: $17F),
    (Name: 'Greek'; First: $370; Last: $3FF),
    (Name: 'Cyrillic'; First: $400; Last: $4FF),
    (Name: 'Combining marks'; First: $300; Last: $36F));
  Cols = 16;
  VisRows = 12;
  Wd = 54;
  Ht = 19;


Procedure RememberChar(U: LongWord);
  Var
    I, J: Integer;
  Begin
  For I := 0 To RecentN - 1 Do
    If Recent[I] = U Then
      Begin
      For J := I Downto 1 Do
        Recent[J] := Recent[J - 1];
      Recent[0] := U;
      Exit;
      End;
  If RecentN < MaxRecent Then
    Inc(RecentN);
  For J := RecentN - 1 Downto 1 Do
    Recent[J] := Recent[J - 1];
  Recent[0] := U;
  End;


Function ParseCodePoint(Const T: String; Var U: LongWord): Boolean;
  Var
    S: String;
    I, V: Integer;
    N: Int64;
  Begin
  ParseCodePoint := False;
  S := UpperCase(Trim(T));
  If Copy(S, 1, 2) = 'U+' Then Delete(S, 1, 2)
  Else If Copy(S, 1, 2) = '0X' Then Delete(S, 1, 2);
  If (S = '') Or (Length(S) > 6) Then
    Exit;
  N := 0;
  For I := 1 To Length(S) Do
    Begin
    Case S[I] Of
      '0'..'9': V := Ord(S[I]) - 48;
      'A'..'F': V := Ord(S[I]) - 55;
    Else
      Exit;
    End;
    N := N * 16 + V;
    End;
  If (N < 32) Or (N > $10FFFF) Or ((N >= $D800) And (N <= $DFFF)) Then
    Exit;
  U := N;
  ParseCodePoint := True;
  End;


Function GroupSize(G: Integer): Integer;
  Begin
  If G = 0 Then
    GroupSize := RecentN
  Else
    GroupSize := Groups[G].Last - Groups[G].First + 1;
  End;


Function GroupChar(G, I: Integer): LongWord;
  Begin
  If G = 0 Then
    GroupChar := Recent[I]
  Else
    GroupChar := Groups[G].First + LongWord(I);
  End;


Function PickChar(Ui: TU8Ui; Var U: LongWord): Boolean;
  Var
    K: TU8Key;
    G, Sel, Top, N, I, R, C, X, Y, W: Integer;
    Fg, Bg: TU8Colour;
    Cp: LongWord;
    T, Cell: String;
    Found: Boolean;
  Begin
  PickChar := False;
  G := 1;
  Sel := 0;
  If RecentN > 0 Then
    G := 0;
  If RecentN = 0 Then
    For I := 1 To NGroups - 1 Do                    {no recent list yet: start in the group of the character given, when it is in one}
      If (U >= Groups[I].First) And (U <= Groups[I].Last) Then
        Begin
        G := I;
        Sel := U - Groups[I].First;
        End;
  Top := 0;
  While True Do
    Begin
    N := GroupSize(G);
    If Sel >= N Then Sel := N - 1;
    If Sel < 0 Then Sel := 0;
    If Sel Div Cols < Top Then Top := Sel Div Cols;
    If Sel Div Cols >= Top + VisRows Then Top := Sel Div Cols - VisRows + 1;
    Ui.Draw;
    X := (Ui.S.Cols - Wd) Div 2;
    Y := (Ui.S.Rows - Ht) Div 2;
    If Y < 0 Then Y := 0;
    Ui.Box(X, Y, Wd, Ht, 'Character');
    T := '[ ' + Groups[G].Name + ' ]';
    If N > 0 Then
      T := T + '   U+' + IntToHex(GroupChar(G, Sel), 4);
    Ui.S.PutText(X + 3, Y + 2, T, U8Index(0), U8Index(7), 0);
    For R := 0 To VisRows - 1 Do
      For C := 0 To Cols - 1 Do
        Begin
        I := (Top + R) * Cols + C;
        If I >= N Then
          Break;
        Cp := GroupChar(G, I);
        If I = Sel Then
          Begin Fg := U8Index(15); Bg := U8Index(0); End
        Else
          Begin Fg := U8Index(0); Bg := U8Index(7); End;
        W := CharWidth(Cp);
        Case W Of
          0: Cell := ' ' + U8Encode($25CC) + U8Encode(Cp);
          2: Cell := ' ' + U8Encode(Cp);
        Else
          Cell := ' ' + U8Encode(Cp) + ' ';
        End;
        Ui.S.PutText(X + 3 + C * 3, Y + 4 + R, Cell, Fg, Bg, 0);
        End;
    If N = 0 Then
      Ui.S.PutText(X + 3, Y + 4, 'nothing here yet: pick characters and they are kept', U8Index(0), U8Index(7), 0);
    Ui.S.PutText(X + 3, Y + Ht - 3, 'Enter pick   [ ] group   U code point   Esc', U8Index(0), U8Index(7), 0);
    Ui.S.SetCursor(0, 0, False);
    Ui.S.Flush;
    If Not Ui.GetKey(K) Then
      Exit;
    Case K.Kind Of
      kkKey:
        Case K.Code Of
          kEsc: Exit;
          kEnter:
            If N > 0 Then
              Begin
              U := GroupChar(G, Sel);
              RememberChar(U);
              PickChar := True;
              Exit;
              End;
          kLeft: Dec(Sel);
          kRight: Inc(Sel);
          kUp: Dec(Sel, Cols);
          kDown: Inc(Sel, Cols);
          kHome: Sel := 0;
          kEnd: Sel := N - 1;
          kPgUp: Dec(Sel, Cols * VisRows);
          kPgDn: Inc(Sel, Cols * VisRows);
          kTab: Begin G := (G + 1) Mod NGroups; Sel := 0; Top := 0; End;
        End;
      kkChar:
        If K.Mods = 0 Then
          Case K.Ch Of
            Ord('['): Begin G := (G + NGroups - 1) Mod NGroups; Sel := 0; Top := 0; End;
            Ord(']'): Begin G := (G + 1) Mod NGroups; Sel := 0; Top := 0; End;
            Ord('u'), Ord('U'), Ord('/'):
              Begin
              T := 'U+';
              If Ui.Input('Code point (hex)', T, 8) Then
                Begin
                Found := ParseCodePoint(T, Cp);
                If Found Then
                  Begin
                  U := Cp;
                  RememberChar(U);
                  PickChar := True;
                  Exit;
                  End;
                End;
              End;
          End;
      kkMouse:
        If (K.Act = maDown) And (K.MX >= X + 3) And (K.MX < X + 3 + Cols * 3) And (K.MY >= Y + 4) And (K.MY < Y + 4 + VisRows) Then
          Begin
          I := (Top + K.MY - Y - 4) * Cols + (K.MX - X - 3) Div 3;
          If I < N Then
            Begin
            U := GroupChar(G, I);
            RememberChar(U);
            PickChar := True;
            Exit;
            End;
          End;
    End;
    If Sel < 0 Then Sel := 0;
    If (N > 0) And (Sel >= N) Then Sel := N - 1;
    End;
  End;


End.
