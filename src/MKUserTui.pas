{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKUserTui;   {MKUserEd on mktui: the screen of the user editor (step 6 of the mktui plan, see MKTUI-STEP6.md; MKUserEd.pas has the Free Vision one)}

{$I Tui.Def}

{
     The same commands and keys as the Free Vision program: Edit / Next / Prior / First / Last / Search / Add / Delete / GoTo / Validate / Templates / Quit.
     The record's lines (BuildLines) are the ones of MKUserEdC.Inc, which both programs include.
}

Interface

Procedure RunUserTui;

Implementation

Uses SysUtils, TuiCell, TuiKeys, TuiScreen, TuiTheme, TuiUi, TuiMenuBar, CfgTui, CfgBox, MKString, MKName, MKUserFm;

{$I MKUserEdC.Inc}

Const
  cmEdit = 3200;
  cmNext = 3201;
  cmPrior = 3202;
  cmFirst = 3203;
  cmLast = 3204;
  cmSearch = 3205;
  cmAdd = 3206;
  cmDelete = 3207;
  cmGoTo = 3208;
  cmValidate = 3209;
  cmTemplates = 3210;
  cmSearchAgain = 3211;
  cmQuitEd = 3212;

Type
  TUserApp = Class
    Bar: TTuiMenuBar;
    Done: Boolean;
    Answers: Boolean;                    {the validation window is open: the box shows the questionnaire}
    Constructor Create;
    Destructor Destroy; Override;
    Procedure Add(Const Caption: String; Cmd: Integer);
    Procedure DrawBase;
    Procedure Refresh;
    Procedure Search(First: Boolean);
    Procedure Validate;
    Procedure DoCommand(Cmd: Integer);
    Function  KeyCommand(Const K: TTuiKey): Integer;
    Procedure Run;
    End;


Constructor TUserApp.Create;
  Begin
  Inherited Create;
  Done := False;
  Answers := False;
  Bar := TTuiMenuBar.Create;
  Add('~E~dit', cmEdit);
  Add('~N~ext', cmNext);
  Add('~P~rior', cmPrior);
  Add('~F~irst', cmFirst);
  Add('~L~ast', cmLast);
  Add('~S~earch', cmSearch);
  Add('~A~dd', cmAdd);
  Add('~D~elete', cmDelete);
  Add('~G~oTo', cmGoTo);
  Add('~V~alidate', cmValidate);
  Add('~T~emplates', cmTemplates);
  Add('~Q~uit', cmQuitEd);
  End;


Destructor TUserApp.Destroy;
  Begin
  Bar.Free;
  Inherited Destroy;
  End;


Procedure TUserApp.Add(Const Caption: String; Cmd: Integer);
  Var
    M: Integer;
  Begin
  M := Bar.AddMenu(Caption);
  Bar.AddItem(M, Caption, '', Cmd);
  End;


Procedure TUserApp.Refresh;
  Begin
  BuildLines;
  End;


Procedure TUserApp.DrawBase;
  Var
    S: TTuiScreen;
    I, W, H, N: Integer;
    T: String;
  Begin
  S := CfgScreen;
  S.Clear;
  S.PutText(0, 0, StringOfChar(' ', S.Cols), Theme.Normal.Fg, Theme.Normal.Bg, 0);
  W := S.Cols;
  H := S.Rows - 2;
  T := '[ User ' + IntToStr(NameSearch.GetPos) + ' of ' + IntToStr(NameSearch.GetNumUsers) + ' ]';
  If UR.Deleted Then
    T := T + ' (DELETED)';
  If H >= 4 Then
    Begin
    CfgUi.Box(0, 1, W, H, T);
    If Answers Then
      N := AnswerCount
    Else
      N := NLines;
    For I := 1 To N Do
      If I <= H - 2 Then
        If Answers Then
          S.PutText(2, I + 1, TuiTextPad(CfgToUi(AnswerLines[I]), W - 4), Theme.Normal.Fg, Theme.Normal.Bg, 0)
        Else
          S.PutText(1, I + 1, TuiTextPad(CfgToUi(Lines[I]), W - 2), Theme.Normal.Fg, Theme.Normal.Bg, 0);
    End;
  S.PutText(0, S.Rows - 1, TuiTextPad(' Enter Edit  Up/Dn Prior/Next  Home/End First/Last  Alt-L Again  Alt-C Templates', S.Cols),
    Theme.Hint.Fg, Theme.Hint.Bg, 0);
  Bar.Draw(S);
  End;


Procedure TUserApp.Search(First: Boolean);
  Var
    TmpStr: ShortString;
    Old: Word;
    Found: Boolean;
  Begin
  If First Then
    Begin
    TmpStr := '';
    If Not InputLine('Search for User', 'Name:', 35, TmpStr) Then
      Exit;
    If TmpStr = '' Then
      Exit;
    End;
  Old := NameSearch.GetPos;
  ProcessBox('* Searching *', '[ Please Wait ]');
  If First Then
    Found := NameSearch.SearchFirst(TmpStr)
  Else
    Found := NameSearch.SearchNext;
  EndProcessBox;
  If Not Found Then
    Begin
    NameSearch.GoToPosition(Old);
    MsgBox('Search name not found!');
    End;
  LoadUser;
  Refresh;
  End;


Procedure TUserApp.Validate;
  Var
    K: TTuiKey;
    N: Word;
    Fin: Boolean;
  Begin
  LoadAnswers;
  Answers := True;
  Fin := False;
  While Not Fin Do
    Begin
    DrawBase;
    CfgUi.Box(2, CfgScreen.Rows - 5, CfgScreen.Cols - 4, 4, 'User Validation - ' + CfgToUi(UR.Name));
    CfgScreen.PutText(4, CfgScreen.Rows - 4, '1-9 validate with that template (Alt-C edits them), Esc or Q closes', Theme.Normal.Fg, Theme.Normal.Bg, 0);
    CfgScreen.Flush;
    If Not CfgUi.GetKey(K) Then
      Break;
    If K.Kind = kkResize Then
      Continue;
    If (K.Kind = kkChar) And (K.Mods = 0) And (K.Ch >= Ord('1')) And (K.Ch <= Ord('9')) Then
      Begin
      N := K.Ch - Ord('0');
      ApplyTemplate(N);
      MsgBox('The user was validated with template ' + IntToStr(N) + '.');
      End
    Else If (K.Kind = kkChar) And (K.Mods And kmAlt <> 0) And ((K.Ch = Ord('c')) Or (K.Ch = Ord('C'))) Then
      EditTemplates
    Else If (K.Kind = kkKey) And (K.Code = kEsc) Then
      Fin := True
    Else If (K.Kind = kkChar) And (K.Mods = 0) And (K.Ch < 128) And (UpCase(Chr(K.Ch)) In ['Q', 'N']) Then
      Fin := True;
    End;
  Answers := False;
  End;


Procedure TUserApp.DoCommand(Cmd: Integer);
  Var
    Old: Word;
    TmpStr: ShortString;
    N: LongInt;
  Begin
  Case Cmd Of
    cmEdit:
      Begin
      If EditUser Then
        Begin
        SaveUser;
        LoadUser;
        End;
      Refresh;
      End;
    cmNext:
      Begin
      If NameSearch.GetPos < NameSearch.GetNumUsers - 1 Then
        If NameSearch.Next Then;
      LoadUser;
      Refresh;
      End;
    cmPrior:
      Begin
      If NameSearch.GetPos > 0 Then
        If NameSearch.Prior Then;
      LoadUser;
      Refresh;
      End;
    cmFirst:
      Begin
      NameSearch.GoToPosition(0);
      LoadUser;
      Refresh;
      End;
    cmLast:
      Begin
      NameSearch.GoToPosition(NameSearch.GetNumUsers - 1);
      LoadUser;
      Refresh;
      End;
    cmSearch: Search(True);
    cmSearchAgain: Search(False);
    cmAdd:
      Begin
      Old := NameSearch.GetPos;
      NameSearch.GoToPosition(NameSearch.GetNumUsers);
      DefaultUser;
      If EditUser Then
        Begin
        If UR.Name = '' Then
          Begin
          MsgBox('A user needs a name: nothing was added.');
          NameSearch.GoToPosition(Old);
          End
        Else
          SaveUser;
        End
      Else
        NameSearch.GoToPosition(Old);
      LoadUser;
      Refresh;
      End;
    cmDelete:
      Begin
      NameSearch.SetDelete(Not NameSearch.IsDeleted);
      NameSearch.SaveChanges;
      LoadUser;
      Refresh;
      End;
    cmGoTo:
      Begin
      TmpStr := IntToStr(NameSearch.GetPos);
      If InputLine('Go To User Number', 'User Number:', 5, TmpStr) Then
        Begin
        N := Str2Long(TmpStr);
        If (N >= 0) And (N < NameSearch.GetNumUsers) Then
          Begin
          NameSearch.GoToPosition(N);
          LoadUser;
          Refresh;
          End
        Else
          MsgBox('There are users 0 to ' + IntToStr(NameSearch.GetNumUsers - 1));
        End;
      End;
    cmValidate:
      Begin
      Validate;
      LoadUser;
      Refresh;
      End;
    cmTemplates: EditTemplates;
    cmQuitEd:
      If DoYesNo('[ Exit Program ]', True) = 1 Then
        Done := True;
    End;
  End;


Function TUserApp.KeyCommand(Const K: TTuiKey): Integer;
  Begin
  KeyCommand := 0;
  If K.Kind = kkKey Then
    Case K.Code Of
      kEnter: KeyCommand := cmEdit;
      kUp, kPgUp: KeyCommand := cmPrior;
      kDown, kPgDn: KeyCommand := cmNext;
      kHome: KeyCommand := cmFirst;
      kEnd: KeyCommand := cmLast;
      kEsc: KeyCommand := cmQuitEd;
    End
  Else If K.Kind = kkChar Then
    Begin
    If K.Mods And kmAlt <> 0 Then
      Begin
      Case K.Ch Of
        Ord('c'), Ord('C'): KeyCommand := cmTemplates;
        Ord('l'), Ord('L'): KeyCommand := cmSearchAgain;
      End;
      Exit;
      End;
    If (K.Mods = 0) And (K.Ch < 128) Then
      Case UpCase(Chr(K.Ch)) Of
        'E': KeyCommand := cmEdit;
        'N': KeyCommand := cmNext;
        'P': KeyCommand := cmPrior;
        'F': KeyCommand := cmFirst;
        'L': KeyCommand := cmLast;
        'S': KeyCommand := cmSearch;
        'A': KeyCommand := cmAdd;
        'D': KeyCommand := cmDelete;
        'G': KeyCommand := cmGoTo;
        'V': KeyCommand := cmValidate;
        'T': KeyCommand := cmTemplates;
        'Q': KeyCommand := cmQuitEd;
      End;
    End;
  End;


Procedure TUserApp.Run;
  Var
    K: TTuiKey;
    M, Cmd: Integer;
  Begin
  Refresh;
  While Not Done Do
    Begin
    CfgUi.Draw;
    CfgScreen.Flush;
    If Not CfgUi.GetKey(K) Then
      Break;
    If K.Kind = kkResize Then
      Continue;
    Cmd := KeyCommand(K);
    If Cmd = 0 Then
      Begin
      M := Bar.Opens(K);                                 {F10 and Alt + the letter of a title}
      If M >= 0 Then
        Cmd := Bar.Menus[M].Items[0].Id;
      End;
    If Cmd <> 0 Then
      DoCommand(Cmd);
    End;
  End;


Procedure RunUserTui;
  Var
    A: TUserApp;
  Begin
  A := TUserApp.Create;
  If Not CfgTuiOpen(@A.DrawBase) Then
    Begin
    WriteLn('mkusered needs a terminal');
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
