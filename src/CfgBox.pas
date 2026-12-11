{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit CfgBox;   {Small message boxes (replaces the CfgYN unit of the Object Professional programs)}

{$I Tui.Def}

{
     The small boxes over mktui (TuiUi): see CfgBoxF.Inc for the Free Vision ones.  The screen is CfgTui.CfgUi.
}

Interface

Function DoYesNo(Hdr: ShortString; DefChoice: Boolean): Word;  {0 = Escape, 1 = yes, 2 = no}

Var
  MsgBoxTitle: ShortString = 'MKRead';        {the title of MsgBox: the program that shows it}

Procedure MsgBox(Msg: ShortString);
Procedure ProcessBox(Msg: ShortString; Hdr: ShortString);
  {A "please wait" box; drawn at once, no event loop}
Procedure EndProcessBox;
Function InputLine(Title, Prompt: ShortString; MaxLen: Byte; Var S: ShortString): Boolean;
  {One line of text; False when cancelled}

Implementation

Uses SysUtils, CfgTui;

Var
  Waiting: Boolean;


Function Plain(Hdr: ShortString): ShortString;
  Begin
  While (Hdr <> '') And (Hdr[1] In ['[', ' ']) Do
    Delete(Hdr, 1, 1);
  While (Hdr <> '') And (Hdr[Length(Hdr)] In [']', ' ']) Do
    Delete(Hdr, Length(Hdr), 1);
  Plain := Hdr;
  End;


Function DoYesNo(Hdr: ShortString; DefChoice: Boolean): Word;
  Var
    D: Char;
  Begin
  If DefChoice Then D := 'Y' Else D := 'N';
  Case CfgUi.Ask(CfgToUi(Plain(Hdr)), 'YN', D) Of
    'Y': DoYesNo := 1;
    'N': DoYesNo := 2;
  Else
    DoYesNo := 0;
  End;
  End;


Function Wrapped(Const T: String; W: Integer): String;
  {the text with a line feed at the last space before column W of each line (a word longer than W is left as it is)}
  Var
    I, Start, LastSp: Integer;
    R: String;
  Begin
  R := T;
  Start := 1;
  LastSp := 0;
  I := 1;
  While I <= Length(R) Do
    Begin
    If R[I] = #10 Then
      Begin
      Start := I + 1;
      LastSp := 0;
      End
    Else If R[I] = ' ' Then
      LastSp := I;
    If (I - Start + 1 > W) And (LastSp >= Start) Then
      Begin
      R[LastSp] := #10;
      Start := LastSp + 1;
      LastSp := 0;
      End;
    Inc(I);
    End;
  Wrapped := R;
  End;


Procedure MsgBox(Msg: ShortString);
  Var
    W: Integer;
  Begin
  W := CfgScreen.Cols - 10;
  If W > 64 Then W := 64;
  CfgUi.Message(CfgToUi(MsgBoxTitle), Wrapped(CfgToUi(Msg), W));
  End;


Procedure ProcessBox(Msg: ShortString; Hdr: ShortString);
  Begin
  CfgUi.Wait(CfgToUi(Msg));
  Waiting := True;
  End;


Procedure EndProcessBox;
  Begin
  If Waiting Then
    Begin
    Waiting := False;
    CfgUi.Draw;                          {the base layer without the box}
    CfgScreen.Flush;
    End;
  End;


Function InputLine(Title, Prompt: ShortString; MaxLen: Byte; Var S: ShortString): Boolean;
  Var
    T, Cap: String;
  Begin
  T := CfgToUi(S);
  Cap := CfgToUi(Plain(Title));
  If Prompt <> '' Then
    Begin
    If Cap <> '' Then Cap := Cap + ': ';
    Cap := Cap + CfgToUi(Prompt);
    End;
  InputLine := False;
  If CfgUi.Input(Cap, T, MaxLen) Then
    Begin
    S := CfgFromUi(T);
    InputLine := True;
    End;
  End;


Begin
  Waiting := False;
End.
