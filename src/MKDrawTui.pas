{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKDrawTui;   {MKDraw on mktui: the screen of the editor and its keys (step 6 of the mktui plan, see MKTUI-STEP6.md; MKDraw.pas has the Free Vision one)}

{$I Tui.Def}

{
     The screen is the 80 x 23 grid of MKVCrt (one CP437 character and one attribute per cell): it is drawn under two status lines, each cell as the Unicode of its CP437
     character with its DOS colours (blink bit = blinking).  The keys come from the terminal as UTF-8: what is typed is turned back into a CP437 code (Utf8ToCp437),
     Ctrl-A..Ctrl-Z give that control code.  The commands are the ones of the Free Vision program (MKDrawSt, MKDrawCf).
}

Interface

Function  DrawTuiOpen: Boolean;          {False: no terminal}
Procedure DrawTuiClose;
Function  DrawTuiCols: Integer;
Function  DrawTuiRows: Integer;
Procedure Refresh;                       {the screen, the position and the colour; the cursor where the cursor of the screen is}
Procedure SetMsg(S: String);
Function  ReadCmd(Var Ch: Char; Var MX, MY: SmallInt): Word;   {the next key or mouse click: the command (ccChar with Ch for a character or a control code)}

Implementation

Uses SysUtils, TuiCell, TuiKeys, TuiScreen, TuiTheme, TuiAttr, TuiUi, CfgTui, MKCp437, MKVCrt, MKDrawSt, MKDrawCf;

Const
  LowGlyphs: Array[0..31] Of Word = (
    $0020, $263A, $263B, $2665, $2666, $2663, $2660, $2022, $25D8, $25CB, $25D9, $2642, $2640, $266A, $266B, $263C,
    $25BA, $25C4, $2195, $203C, $00B6, $00A7, $25AC, $21A8, $2191, $2193, $2192, $2190, $221F, $2194, $25B2, $25BC);

Type
  TDrawBase = Class
    Procedure Draw;
    End;

Var
  Base: TDrawBase;


Function CellText(Ch: Byte): String;
  Begin
  If Ch < 32 Then
    CellText := TuiEncode(LowGlyphs[Ch])
  Else If Ch = 127 Then
    CellText := TuiEncode($2302)
  Else
    CellText := Cp437ToUtf8(Ch);
  End;


Procedure PutAttr(S: TTuiScreen; X, Y: Integer; Const T: String; Attr: Byte);
  Var
    F: Byte;
  Begin
  F := 0;
  If Attr And $80 <> 0 Then F := cfBlink;
  S.PutText(X, Y, T, TuiDosColour(Attr And 15), TuiDosColour((Attr Shr 4) And 7), F);
  End;


Procedure TDrawBase.Draw;
  Var
    S: TTuiScreen;
    I, X, Y: Integer;
    T, N: String;
    W: Byte;
  Begin
  S := CfgScreen;
  S.Clear;
  W := $1F;                                  {white on blue: the status lines}
  PutAttr(S, 0, 0, StringOfChar(' ', ScrW), W);
  If StatusMsg = '' Then
    T := BannerName
  Else
    T := CfgToUi(StatusMsg);
  PutAttr(S, 0, 0, TuiTextCut(T, ScrW), W);
  If (StatusMsg = '') And (DrawSet >= 1) And (DrawSet <= 4) Then
    For I := 1 To 6 Do
      PutAttr(S, 46 + I, 0, CellText(Ord(ExtChars[DrawSet][I])), W);
  PutAttr(S, 0, 1, StringOfChar(' ', ScrW), W);
  Str(WhereX: 3, N);
  T := '(' + N + ',';
  Str(WhereY: 3, N);
  PutAttr(S, 2, 1, T + N + ')', W);
  PutAttr(S, 13, 1, 'Color', TextAttr);
  If InsertMode Then
    PutAttr(S, 20, 1, 'Ins', W)
  Else
    PutAttr(S, 20, 1, 'Ovr', W);
  PutAttr(S, 25, 1, 'Set', W);
  Str(CurrSet: 2, N);
  PutAttr(S, 29, 1, N, W);
  For I := 1 To 10 Do
    Begin
    Str(I, N);
    PutAttr(S, 35 + (I - 1) * 4, 1, N + '=', W);
    If I = 10 Then
      PutAttr(S, 74, 1, CellText(Ord(ExtChars[CurrSet][I])), W)
    Else
      PutAttr(S, 33 + I * 4, 1, CellText(Ord(ExtChars[CurrSet][I])), W);
    End;
  For Y := 0 To ScrH - 1 Do
    For X := 0 To ScrW - 1 Do
      Begin
      I := VScreen^[Y * VCols + X];
      PutAttr(S, X, Y + 2, CellText(I And $FF), I Shr 8);
      End;
  S.SetCursor(WhereX - 1, WhereY + 1, True);
  End;


Function DrawTuiOpen: Boolean;
  Begin
  Base := TDrawBase.Create;
  DrawTuiOpen := CfgTuiOpen(@Base.Draw);
  If Not Assigned(CfgUi) Then
    Begin
    Base.Free;
    Base := Nil;
    End;
  End;


Procedure DrawTuiClose;
  Begin
  CfgTuiClose;
  Base.Free;
  Base := Nil;
  End;


Function DrawTuiCols: Integer;
  Begin
  DrawTuiCols := CfgScreen.Cols;
  End;


Function DrawTuiRows: Integer;
  Begin
  DrawTuiRows := CfgScreen.Rows;
  End;


Procedure Refresh;
  Begin
  CfgUi.Draw;
  CfgScreen.Flush;
  End;


Procedure SetMsg(S: String);
  Begin
  StatusMsg := S;
  Refresh;
  End;


Function FKey(Code: Word): Integer;      {1..10 for F1..F10, 0 for the others}
  Begin
  If (Code >= kF1) And (Code <= kF10) Then FKey := Code - kF1 + 1 Else FKey := 0;
  End;


Function KeyToCmd(Const K: TTuiKey; Var Ch: Char): Word;
  Var
    N: Integer;
    C: Byte;
  Begin
  KeyToCmd := 0;
  Ch := #0;
  If K.Kind = kkKey Then
    Begin
    N := FKey(K.Code);
    If N > 0 Then
      Begin
      If K.Mods And kmAlt <> 0 Then
        KeyToCmd := ccSet + N
      Else If (K.Mods And kmCtrl <> 0) Then
        Begin
        If N <= 5 Then KeyToCmd := ccSet + 10 + N;
        End
      Else
        KeyToCmd := ccSlot + N;
      Exit;
      End;
    Case K.Code Of
      kEsc: KeyToCmd := ccQuit;
      kUp: KeyToCmd := ccUp;
      kDown: KeyToCmd := ccDown;
      kLeft: KeyToCmd := ccLeft;
      kRight: KeyToCmd := ccRight;
      kHome: KeyToCmd := ccHome;
      kEnd: KeyToCmd := ccEnd;
      kPgUp: KeyToCmd := ccPgUp;
      kPgDn: KeyToCmd := ccPgDn;
      kTab: If K.Mods And kmShift <> 0 Then KeyToCmd := ccBackTab Else KeyToCmd := ccTab;
      kEnter: KeyToCmd := ccSelect;
      kBack: KeyToCmd := ccBack;
      kDel: KeyToCmd := ccDel;
      kIns: KeyToCmd := ccIns;
    End;
    Exit;
    End;
  If K.Kind <> kkChar Then
    Exit;
  If K.Mods And kmAlt <> 0 Then
    Begin
    If (K.Ch >= Ord('1')) And (K.Ch <= Ord('9')) Then
      Begin
      KeyToCmd := ccSet + Integer(K.Ch) - Ord('0');
      Exit;
      End;
    If K.Ch < 128 Then
      Case UpCase(Chr(K.Ch)) Of
        'A': KeyToCmd := cmAttrPick;
        'B': KeyToCmd := cmBlink;
        'C': KeyToCmd := cmCopy;
        'D': KeyToCmd := cmDrawMode;
        'E': KeyToCmd := cmEnclose;
        'F': KeyToCmd := cmFill;
        'G': KeyToCmd := cmGetSet;
        'H': KeyToCmd := cmHelp;
        'I': KeyToCmd := cmIntens;
        'L': KeyToCmd := cmLoad;
        'M': KeyToCmd := cmMove;
        'P': KeyToCmd := cmBbsCode;
        'R': KeyToCmd := cmReverse;
        'S': KeyToCmd := cmSave;
        'T': KeyToCmd := cmSaveAll;
        'U': KeyToCmd := cmUnder;
        'V': KeyToCmd := cmInsLine;
        'W': KeyToCmd := cmDouble;
        'X': KeyToCmd := cmExitDraw;
        'Y': KeyToCmd := cmDelLine;
        'Z': KeyToCmd := cmClear;
      End;
    Exit;
    End;
  If K.Mods And kmCtrl <> 0 Then
    Begin
    If (K.Ch < 128) And (UpCase(Chr(K.Ch)) In ['A'..'Z']) Then
      Begin
      C := Ord(UpCase(Chr(K.Ch))) - 64;
      If Not (C In [8, 9, 13, 27]) Then
        Begin
        Ch := Chr(C);
        KeyToCmd := ccChar;
        End;
      End;
    Exit;
    End;
  If K.Ch < 32 Then
    Exit;
  If K.Ch < 128 Then
    C := K.Ch
  Else If K.Ch < 65536 Then
    C := Utf8ToCp437(K.Ch)
  Else
    C := 0;
  If C <> 0 Then
    Begin
    Ch := Chr(C);
    KeyToCmd := ccChar;
    End;
  End;


Function ReadCmd(Var Ch: Char; Var MX, MY: SmallInt): Word;
  Var
    K: TTuiKey;
    C: Word;
  Begin
  ReadCmd := 0;
  Ch := #0;
  Repeat
    If Not CfgUi.GetKey(K) Then
      Begin
      Finished := True;                         {the keyboard is gone: leave}
      ReadCmd := ccQuit;
      Exit;
      End;
    If K.Kind = kkResize Then
      Begin
      Refresh;
      Continue;
      End;
    If (K.Kind = kkMouse) And (K.Act = maDown) Then
      Begin
      If K.Btn = 3 Then
        Begin
        ReadCmd := ccQuit;
        Exit;
        End;
      If (K.MX >= 0) And (K.MX < ScrW) And (K.MY >= 2) And (K.MY < 2 + ScrH) Then
        Begin
        MX := K.MX + 1;
        MY := K.MY - 1;
        ReadCmd := ccMouseSel;
        Exit;
        End;
      Continue;
      End;
    C := KeyToCmd(K, Ch);
    If C <> 0 Then
      Begin
      ReadCmd := C;
      Exit;
      End;
  Until False;
  End;


End.
