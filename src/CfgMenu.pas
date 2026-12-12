{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit CfgMenu;   {Main menu of the configuration editor (mktui)}

{$I Tui.Def}

{
     The main menu of the configuration editor over mktui (TuiMenuBar).  The menu tree, the hints and the screens are the same (CfgMenuC.Inc).
     The submenus of Free Vision (Security under General, Fast Options under Messages) are menus of the bar of their own; Events, Chat and Quit have one item and open that at once.
     DoMenu returns what the sysop chose when leaving: 1 = save the changes, 2 = leave them unsaved.
}

Interface

Function DoMenu: Word;

Implementation

Uses SysUtils, TuiCell, TuiKeys, TuiScreen, TuiTheme, TuiUi, TuiMenuBar, CfgTui, MKString, MKGlobT, MKCfgAbs,
  CfgPath, CfgGen, CfgNuser, CfgSec, CfgSec2, CfgPage, CfgResp, CfgEl,
  CfgXfer, CfgProt, CfgEopt, CfgPLan, CfgPAddr, CfgPPack, CfgFArea, CfgOff, CfgFast, CfgOrig, CfgPSys, CfgDoor, CfgOffp, CfgEvent, CfgMArea, CfgMail, CfgFEcho, CfgChat;

{$I CfgMenuC.Inc}

Type
  TCfgApp = Class
    Bar: TTuiMenuBar;
    Chosen: Word;
    Done: Boolean;
    Constructor Create;
    Destructor Destroy; Override;
    Procedure Add(M: Integer; Const Caption: String; Cmd: Word);
    Procedure DrawBase;
    Procedure AskQuit;
    Procedure Run;
    End;


Constructor TCfgApp.Create;
  Var
    M: Integer;
  Begin
  Inherited Create;
  Chosen := 0;
  Done := False;
  Bar := TTuiMenuBar.Create;
  Bar.StatusRight := Config^.GetBbsPath;
  M := Bar.AddMenu('~G~eneral');
  Add(M, '~G~eneral', cmGeneral);
  Add(M, '~B~bs Paths', cmPaths);
  Add(M, '~L~anguage', cmLanguage);
  Add(M, '~N~ew Users', cmNewUsers);
  Add(M, '~A~ddresses', cmAddresses);
  Add(M, '~P~aging', cmPaging);
  Add(M, '~M~odem Resp', cmModemResp);
  Add(M, '~E~rrorLevels', cmErrorLevels);
  Add(M, '~D~oors', cmDoors);
  Add(M, 'Pa~c~kers', cmPackers);
  Add(M, '~T~ransfer Protocols', cmProtocols);
  Add(M, '~O~ffline Type', cmOfflineType);
  M := Bar.AddMenu('~S~ecurity');
  Add(M, '~O~ptions', cmSecOptions);
  Add(M, '~N~ew User', cmSecNewUser);
  Add(M, '~A~ttach', cmSecAttach);
  Add(M, '~R~equest', cmSecRequest);
  Add(M, '~C~rash NM', cmSecCrash);
  Add(M, '~F~orce Crash NM', cmSecForceCrash);
  Add(M, '~D~elete', cmSecDelete);
  Add(M, '~U~nReceive', cmSecUnReceive);
  M := Bar.AddMenu('~M~essages');
  Add(M, '~A~reas', cmMsgAreas);
  Add(M, '~M~sg Options', cmMsgOptions);
  Add(M, '~O~rigin Lines', cmOrigin);
  Add(M, 'Off~l~ine', cmOffCfg);
  M := Bar.AddMenu('Fast O~p~tions');
  Add(M, '~C~ombined', cmFastCombined);
  Add(M, '~A~nsi', cmFastAnsi);
  Add(M, '~H~i-Bit Chars', cmFastHiBit);
  Add(M, '~T~aglines', cmFastTaglines);
  Add(M, '~F~ido Info', cmFastFido);
  Add(M, '~R~eader Tearlines', cmFastTear);
  Add(M, '~O~ffline', cmFastOffline);
  Add(M, 'Forc~e~ Offline', cmFastForceOff);
  Add(M, '~D~efault Combined', cmFastDefComb);
  Add(M, 'Reader Or~i~gin', cmFastReadOrig);
  Add(M, 'I~m~port Path', cmFastImpPath);
  Add(M, 'Hide ~P~ath', cmFastHidePath);
  Add(M, 'Import ~S~een-By', cmFastImpSeen);
  Add(M, 'Hide See~n~-By', cmFastHideSeen);
  M := Bar.AddMenu('~F~iles');
  Add(M, '~A~reas', cmFileAreas);
  Add(M, '~O~ptions', cmFileOptions);
  M := Bar.AddMenu('~E~vents');
  Add(M, '~E~vents', cmEvents);
  M := Bar.AddMenu('C~h~at');
  Add(M, 'C~h~at', cmChat);
  M := Bar.AddMenu('E~c~hoMail');
  Add(M, '~S~ystems', cmEchoSys);
  Add(M, '~O~ptions', cmEchoOpt);
  Add(M, '~M~ailer', cmMailer);
  Add(M, 'Mailer ~L~inks', cmMailLinks);
  Add(M, '~R~outing', cmRoutes);
  Add(M, '~F~ile Requests', cmFreq);
  Add(M, 'File ~E~choes', cmFileEchoes);
  Add(M, 'File Echo O~p~tions', cmFileEchoOpts);
  Add(M, 'File Echo S~y~stems', cmFileEchoSys);
  M := Bar.AddMenu('~Q~uit');
  Add(M, '~Q~uit', cmQuitCfg);
  End;


Destructor TCfgApp.Destroy;
  Begin
  Bar.Free;
  Inherited Destroy;
  End;


Procedure TCfgApp.Add(M: Integer; Const Caption: String; Cmd: Word);
  Var
    I: Integer;
  Begin
  I := Bar.AddItem(M, Caption, '', Cmd);
  Bar.Menus[M].Items[I].Hint := CmdHint(Cmd);
  End;


Procedure TCfgApp.DrawBase;
  Var
    S: TTuiScreen;
  Begin
  S := CfgScreen;
  S.Clear;
  S.PutText(0, 0, StringOfChar(' ', S.Cols), Theme.Normal.Fg, Theme.Normal.Bg, 0);
  S.PutText(2, 2, 'mkconfig: the configuration of the BBS', Theme.Normal.Fg, Theme.Normal.Bg, cfBold);
  S.PutText(2, 4, 'F10 or Alt + the underlined letter opens a menu; Alt-X leaves.', Theme.Normal.Fg, Theme.Normal.Bg, 0);
  S.PutText(0, S.Rows - 1, TuiTextPad(' F10 Menu   Alt-X Quit', S.Cols), Theme.Hint.Fg, Theme.Hint.Bg, 0);
  If (Bar.StatusRight <> '') And (S.Cols > 40) Then                  {the folder of the configuration being edited}
    S.PutText(S.Cols - 1 - TuiTextWidth(TuiTextCut(Bar.StatusRight, S.Cols div 2)), S.Rows - 1, TuiTextCut(Bar.StatusRight, S.Cols div 2), Theme.Hint.Fg, Theme.Hint.Bg, 0);
  Bar.Draw(S);
  End;


Procedure TCfgApp.AskQuit;
  Begin
  Case CfgUi.Ask('Save the changes to the configuration? (Y/N, Esc = go on)', 'YN') Of
    'Y': Begin Chosen := 1; Done := True; End;
    'N': Begin Chosen := 2; Done := True; End;
  End;
  End;


Procedure TCfgApp.Run;
  Var
    K: TTuiKey;
    M, Cmd, Item: Integer;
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
    If Length(Bar.Menus[M].Items) = 1 Then
      Begin
      Cmd := Bar.Menus[M].Items[0].Id;              {Events, Chat, Quit: the one item at once}
      If (Cmd = cmQuitDlg) Or (Cmd = cmQuitCfg) Then AskQuit Else RunCommand(Cmd);
      End
    Else
      Begin
      Item := -1;
      Repeat                                        {the menu stays open on the item that was chosen when its form is done: Up / Down / Left / Right go on from there, Esc closes it}
        Cmd := Bar.Run(CfgUi, M, Item);
        Case Cmd Of
          cmQuitDlg, cmQuitCfg: AskQuit;
          -1: ;
        Else
          RunCommand(Cmd);
        End;
        M := Bar.Last;
        Item := Bar.LastItem;
      Until (Cmd = -1) Or Done;
      End;
    End;
  End;


Function DoMenu: Word;
  Var
    A: TCfgApp;
  Begin
  DoMenu := 2;
  A := TCfgApp.Create;
  If Not CfgTuiOpen(@A.DrawBase) Then
    Begin
    WriteLn('mkconfig needs a terminal');
    A.Free;
    Exit;
    End;
  Try
    A.Run;
    DoMenu := A.Chosen;
  Finally
    CfgTuiClose;
    A.Free;
  End;
  End;


End.
