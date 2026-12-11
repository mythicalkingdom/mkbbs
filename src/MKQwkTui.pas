{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKQwkTui;   {MKQwkCfg on mktui: the menu bar and the quit question (step 6 of the mktui plan, see MKTUI-STEP6.md; MKQwkCfg.pas has the Free Vision one)}

{$I Tui.Def}

Interface

Function RunQwkTui: Word;               {1 = save the changes, 2 = leave them, 0 = no terminal}

Implementation

Uses SysUtils, TuiCell, TuiKeys, TuiScreen, TuiTheme, TuiUi, TuiMenuBar, CfgTui, MKQwkG, CfgQwk;

Const
  cmMain = 1000;
  cmConfs = 1001;
  cmDefaults = 1002;
  cmUsers = 1003;
  cmProts = 1004;
  cmPackers = 1005;
  cmScreens = 1006;
  cmQuitCfg = 1007;

Type
  TQApp = Class
    Bar: TTuiMenuBar;
    Chosen: Word;
    Done: Boolean;
    Constructor Create;
    Destructor Destroy; Override;
    Procedure Add(Const Caption: String; Cmd: Integer);
    Procedure DrawBase;
    Procedure AskQuit;
    Procedure Run;
    End;


Constructor TQApp.Create;
  Begin
  Inherited Create;
  Chosen := 0;
  Done := False;
  Bar := TTuiMenuBar.Create;
  Bar.AddMenu('~M~KQwkCfg');
  Add('~M~ain Configuration', cmMain);
  Add('~C~onference Settings', cmConfs);
  Add('~D~efault User Settings', cmDefaults);
  Add('~U~ser Editor', cmUsers);
  Add('~P~rotocols', cmProts);
  Add('Archive Pac~k~ers', cmPackers);
  Add('~S~creens', cmScreens);
  Add('~Q~uit', cmQuitCfg);
  End;


Destructor TQApp.Destroy;
  Begin
  Bar.Free;
  Inherited Destroy;
  End;


Procedure TQApp.Add(Const Caption: String; Cmd: Integer);
  Begin
  Bar.AddItem(0, Caption, '', Cmd);
  End;


Procedure TQApp.DrawBase;
  Var
    S: TTuiScreen;
  Begin
  S := CfgScreen;
  S.Clear;
  S.PutText(0, 0, StringOfChar(' ', S.Cols), Theme.Normal.Fg, Theme.Normal.Bg, 0);
  S.PutText(2, 2, 'MKQwkCfg: the offline mail door (config.mko)', Theme.Normal.Fg, Theme.Normal.Bg, cfBold);
  S.PutText(0, S.Rows - 1, TuiTextPad(' F10 Menu   Alt-M Menu   Alt-X Quit', S.Cols), Theme.Hint.Fg, Theme.Hint.Bg, 0);
  Bar.Draw(S);
  End;


Procedure TQApp.AskQuit;
  Begin
  Case CfgUi.Ask('Save the changes to config.mko? (Y/N, Esc = go on)', 'YN') Of
    'Y': Begin Chosen := 1; Done := True; End;
    'N': Begin Chosen := 2; Done := True; End;
  End;
  End;


Procedure TQApp.Run;
  Var
    K: TTuiKey;
    M, Cmd: Integer;
  Begin
  While Not Done Do
    Begin
    CfgUi.Draw;
    CfgScreen.Flush;
    If Not CfgUi.GetKey(K) Then
      Break;
    If K.Kind = kkResize Then
      Continue;
    If (K.Kind = kkChar) And (K.Mods And kmAlt <> 0) And ((K.Ch = Ord('x')) Or (K.Ch = Ord('X'))) Then
      Begin
      AskQuit;
      Continue;
      End;
    M := Bar.Opens(K);
    If M < 0 Then
      Continue;
    Cmd := Bar.Run(CfgUi, M);
    Case Cmd Of
      cmQuitCfg: AskQuit;
      cmMain: EditQMain;
      cmConfs: PickBBSArea;
      cmDefaults: EditQDef;
      cmUsers: EditQUser;
      cmProts: PickProt;
      cmPackers: PickPackers;
      cmScreens: EditQScrns;
    End;
    End;
  End;


Function RunQwkTui: Word;
  Var
    A: TQApp;
  Begin
  RunQwkTui := 0;
  A := TQApp.Create;
  If Not CfgTuiOpen(@A.DrawBase) Then
    Begin
    WriteLn('mkqwkcfg needs a terminal');
    A.Free;
    Exit;
    End;
  Try
    A.Run;
    RunQwkTui := A.Chosen;
  Finally
    CfgTuiClose;
    A.Free;
  End;
  End;


End.
