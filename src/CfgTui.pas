{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit CfgTui;   {The screen of the forms programs on mktui (step 6 of the mktui plan: replaces Free Vision, see MKTUI-STEP6.md)}

{$I Tui.Def}

{
     A program that is built with -dMKTUI opens the screen once (CfgTuiOpen) and the facade units CfgForm, CfgList, CfgBox and CfgColor draw their windows on it
     with the widgets of mktui.  Base is what is behind every window (the menu bar and the key line of the program).
}

Interface

Uses TuiScreen, TuiUi;

Var
  CfgScreen: TTuiScreen;
  CfgUi: TTuiUi;

Function  CfgTuiOpen(ABase: TTuiBaseProc): Boolean;      {False: no terminal}
Procedure CfgTuiClose;

{ the text of the BBS files is CP437 (or plain ASCII), the screen is UTF-8 }
Function  CfgToUi(Const S: ShortString): String;
Function  CfgFromUi(Const S: String): ShortString;
Function  CfgCellText(Ch: Byte): String;      {the UTF-8 of one CP437 character as the screen shows it (the control codes 0..31 and 127 have the symbols of the IBM PC)}

Implementation

Uses SysUtils, TuiCell, TuiTerm, MKCp437;

Function CfgTuiOpen(ABase: TTuiBaseProc): Boolean;
  Var
    Cols, Rows: Integer;
  Begin
  CfgTuiOpen := False;
  If Not TuiTermSize(Cols, Rows) Then
    Exit;
  CfgScreen := TTuiScreen.Create(Cols, Rows, TuiTermDepth);
  If Not CfgScreen.Open Then
    Begin
    CfgScreen.Free;
    CfgScreen := Nil;
    Exit;
    End;
  CfgUi := TTuiUi.Create(CfgScreen, ABase);
  CfgTuiOpen := True;
  End;


Procedure CfgTuiClose;
  Begin
  If CfgScreen <> Nil Then
    CfgScreen.Close;
  CfgUi.Free;
  CfgUi := Nil;
  CfgScreen.Free;
  CfgScreen := Nil;
  End;


Const
  LowGlyphs: Array[0..31] Of Word = (
    $0020, $263A, $263B, $2665, $2666, $2663, $2660, $2022, $25D8, $25CB, $25D9, $2642, $2640, $266A, $266B, $263C,
    $25BA, $25C4, $2195, $203C, $00B6, $00A7, $25AC, $21A8, $2191, $2193, $2192, $2190, $221F, $2194, $25B2, $25BC);


Function CfgCellText(Ch: Byte): String;
  Begin
  If Ch < 32 Then
    CfgCellText := TuiEncode(LowGlyphs[Ch])
  Else If Ch = 127 Then
    CfgCellText := TuiEncode($2302)
  Else
    CfgCellText := Cp437ToUtf8(Ch);
  End;


Function CfgToUi(Const S: ShortString): String;
  Var
    I: Integer;
  Begin
  CfgToUi := '';
  For I := 1 To Length(S) Do
    If Ord(S[I]) < 128 Then
      CfgToUi := CfgToUi + S[I]
    Else
      CfgToUi := CfgToUi + Cp437ToUtf8(Ord(S[I]));
  End;


Function CfgFromUi(Const S: String): ShortString;
  Var
    I: Integer;
    U: LongWord;
    B: Byte;
    R: ShortString;
  Begin
  R := '';
  I := 1;
  While (I <= Length(S)) And (Length(R) < 255) Do
    Begin
    U := TuiDecode(S, I);
    If U < 128 Then
      R := R + Chr(U)
    Else
      Begin
      B := 0;
      If U < 65536 Then
        B := Utf8ToCp437(U);
      If B = 0 Then R := R + '?' Else R := R + Chr(B);
      End;
    End;
  CfgFromUi := R;
  End;


End.
