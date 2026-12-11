{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKMenuTui;   {MKMenu on mktui: the list of the items and the menu bar (step 6 of the mktui plan, see MKTUI-STEP6.md; MKMenu.pas has the Free Vision one)}

{$I Tui.Def}

{
     The same keys as the Free Vision program: Enter edits, Ins / Alt-V inserts a line, Del / Alt-Y deletes it, Alt-P the prompt and colours, Alt-L loads, Alt-S saves,
     Alt-Z clears, F1 / Alt-H help, Esc / Alt-X leaves (asks to save).  Saving and loading are MKMenuEdC.Inc, which both programs include.
}

Interface

Procedure RunMenuTui;

Implementation

Uses SysUtils, Dos, TuiCell, TuiKeys, TuiScreen, TuiTheme, TuiUi, TuiMenuBar, CfgTui, CfgBox, MKString, MKFile, MKGlobT, MKMenuCf, CfgList;

{$I MKMenuEdC.Inc}

Const
  cmEditItem = 3100;
  cmInsertLine = 3101;
  cmDeleteLine = 3102;
  cmLoadMenu = 3103;
  cmSaveMenu = 3104;
  cmClearMenu = 3105;
  cmHeaderEd = 3106;
  cmKeysHelp = 3107;
  cmExitEd = 3108;

Type
  TMenuApp = Class
    Bar: TTuiMenuBar;
    Sel, Top: Integer;
    Done: Boolean;
    Constructor Create;
    Destructor Destroy; Override;
    Procedure Add(M: Integer; Const Caption, Short: String; Cmd: Integer);
    Procedure DrawBase;
    Procedure DoCommand(Cmd: Integer);
    Function  KeyCommand(Const K: TTuiKey): Integer;
    Procedure Run;
    End;


Constructor TMenuApp.Create;
  Var
    M: Integer;
  Begin
  Inherited Create;
  Sel := 0;
  Top := 0;
  Done := False;
  Bar := TTuiMenuBar.Create;
  M := Bar.AddMenu('~F~ile');
  Add(M, '~L~oad menu', 'Alt-L', cmLoadMenu);
  Add(M, '~S~ave menu', 'Alt-S', cmSaveMenu);
  Add(M, '~C~lear (new menu)', 'Alt-Z', cmClearMenu);
  Bar.AddSeparator(M);
  Add(M, 'E~x~it', 'Alt-X', cmExitEd);
  M := Bar.AddMenu('~E~dit');
  Add(M, '~E~dit item', 'Enter', cmEditItem);
  Add(M, '~I~nsert line', 'Ins', cmInsertLine);
  Add(M, '~D~elete line', 'Del', cmDeleteLine);
  Bar.AddSeparator(M);
  Add(M, 'Menu ~p~rompt and colors', 'Alt-P', cmHeaderEd);
  M := Bar.AddMenu('~H~elp');
  Add(M, '~K~eys', 'F1', cmKeysHelp);
  End;


Destructor TMenuApp.Destroy;
  Begin
  Bar.Free;
  Inherited Destroy;
  End;


Procedure TMenuApp.Add(M: Integer; Const Caption, Short: String; Cmd: Integer);
  Begin
  Bar.AddItem(M, Caption, Short, Cmd);
  End;


Procedure TMenuApp.DrawBase;
  Var
    S: TTuiScreen;
    I, W, H, Vis: Integer;
    Look: TTuiLook;
  Begin
  S := CfgScreen;
  S.Clear;
  S.PutText(0, 0, StringOfChar(' ', S.Cols), Theme.Normal.Fg, Theme.Normal.Bg, 0);
  W := S.Cols - 6;
  H := S.Rows - 2;
  If (W >= 20) And (H >= 5) Then
    Begin
    CfgUi.Box(3, 1, W, H, '[ ' + CfgToUi(CurrFile) + ' ]');
    Vis := H - 2;
    If Sel < Top Then Top := Sel;
    If Sel >= Top + Vis Then Top := Sel - Vis + 1;
    For I := 0 To Vis - 1 Do
      If Top + I < MaxMenuItems Then
        Begin
        If Top + I = Sel Then Look := Theme.Selected Else Look := Theme.Normal;
        S.PutText(4, 2 + I, TuiTextPad(' ' + CfgToUi(ItemStr(Top + I + 1)), W - 2), Look.Fg, Look.Bg, Look.Fl);
        End;
    End;
  S.PutText(0, S.Rows - 1, TuiTextPad(' F1 Help  Enter Edit  Ins Insert  Del Delete  Alt-S Save  Alt-X Exit', S.Cols), Theme.Hint.Fg, Theme.Hint.Bg, 0);
  Bar.Draw(S);
  End;


Procedure TMenuApp.DoCommand(Cmd: Integer);
  Var
    I, Cur: Integer;
  Begin
  Cur := Sel + 1;
  Case Cmd Of
    cmEditItem: EditMenuItem(Cur);
    cmInsertLine:
      Begin
      I := MaxMenuItems;
      While I > Cur Do
        Begin
        MA[I] := MA[I - 1];
        Dec(I);
        End;
      FillChar(MA[Cur], SizeOf(MA[Cur]), 0);
      Modified := True;
      End;
    cmDeleteLine:
      Begin
      For I := Cur To MaxMenuItems - 1 Do
        MA[I] := MA[I + 1];
      FillChar(MA[MaxMenuItems], SizeOf(MA[MaxMenuItems]), 0);
      Modified := True;
      End;
    cmLoadMenu: LoadFile;
    cmSaveMenu: If SaveMenuFile Then;
    cmClearMenu:
      If SaveChanges Then
        Begin
        FillChar(MA, SizeOf(MA), 0);
        CurrFile := MenuPath + '*.mnu';
        Modified := False;
        End;
    cmHeaderEd: EditMenuHeader;
    cmKeysHelp:
      ShowText('Command Keys for MKMenu',
        'Enter         Edit the item' + #13 +
        'Ins / Alt-V   Insert a line' + #13 +
        'Del / Alt-Y   Delete the line' + #13 +
        'Alt-P         Edit the menu prompt and its colors' + #13 +
        'Alt-L         Load a menu file' + #13 +
        'Alt-S         Save the menu file' + #13 +
        'Alt-Z         Clear the menu (a new one)' + #13 +
        'Alt-X / Esc   Leave' + #13 +
        'F1 / Alt-H    This help' + #13 +
        'In the item:  F2 or Space chooses the command and the color');
    cmExitEd:
      If SaveChanges Then
        Done := True;
    End;
  End;


Function TMenuApp.KeyCommand(Const K: TTuiKey): Integer;
  Begin
  KeyCommand := 0;
  If K.Kind = kkKey Then
    Case K.Code Of
      kEnter: KeyCommand := cmEditItem;
      kIns: KeyCommand := cmInsertLine;
      kDel: KeyCommand := cmDeleteLine;
      kF1: KeyCommand := cmKeysHelp;
      kEsc: KeyCommand := cmExitEd;
    End
  Else If (K.Kind = kkChar) And (K.Mods And kmAlt <> 0) Then
    Case K.Ch Of
      Ord('v'), Ord('V'): KeyCommand := cmInsertLine;
      Ord('y'), Ord('Y'): KeyCommand := cmDeleteLine;
      Ord('l'), Ord('L'): KeyCommand := cmLoadMenu;
      Ord('s'), Ord('S'): KeyCommand := cmSaveMenu;
      Ord('z'), Ord('Z'): KeyCommand := cmClearMenu;
      Ord('p'), Ord('P'): KeyCommand := cmHeaderEd;
      Ord('h'), Ord('H'): KeyCommand := cmKeysHelp;
      Ord('x'), Ord('X'): KeyCommand := cmExitEd;
    End;
  End;


Procedure TMenuApp.Run;
  Var
    K: TTuiKey;
    M, Cmd, Vis: Integer;
  Begin
  StartFile;
  While Not Done Do
    Begin
    CfgUi.Draw;
    CfgScreen.Flush;
    If Not CfgUi.GetKey(K) Then
      Break;
    If K.Kind = kkResize Then
      Continue;
    Vis := CfgScreen.Rows - 4;
    If Vis < 1 Then Vis := 1;
    Cmd := KeyCommand(K);
    If Cmd = 0 Then
      Begin
      If K.Kind = kkKey Then
        Case K.Code Of
          kUp: If Sel > 0 Then Dec(Sel);
          kDown: If Sel < MaxMenuItems - 1 Then Inc(Sel);
          kHome: Sel := 0;
          kEnd: Sel := MaxMenuItems - 1;
          kPgUp: If Sel - Vis > 0 Then Dec(Sel, Vis) Else Sel := 0;
          kPgDn: If Sel + Vis < MaxMenuItems - 1 Then Inc(Sel, Vis) Else Sel := MaxMenuItems - 1;
        End;
      If (Cmd = 0) And ((K.Kind = kkKey) Or (K.Kind = kkChar)) Then
        Begin
        M := Bar.Opens(K);                               {F10 and Alt + the letter of a title}
        If M >= 0 Then
          Cmd := Bar.Run(CfgUi, M);
        If Cmd < 0 Then Cmd := 0;
        End;
      End;
    If Cmd <> 0 Then
      DoCommand(Cmd);
    End;
  End;


Procedure RunMenuTui;
  Var
    A: TMenuApp;
  Begin
  A := TMenuApp.Create;
  If Not CfgTuiOpen(@A.DrawBase) Then
    Begin
    WriteLn('mkmenu needs a terminal');
    A.Free;
    Exit;
    End;
  Try
    A.Run;
  Finally
    CfgTuiClose;
    A.Free;
  End;
  End;


End.
