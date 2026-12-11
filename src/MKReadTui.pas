{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKReadTui;   {MKRead on mktui: the screen of the reader, its menu bar and keys, and the message editor (step 6 of the mktui plan, see MKTUI-STEP6.md; MKRead.pas has the Free Vision one)}

{$I Tui.Def}

{
     The reader draws its screen into the virtual screen of MKVCrt (one CP437 character and one attribute per cell); here that screen is shown under a menu bar, with a key line at the
     bottom, as the Free Vision desktop showed it.  Dialogs are the ones of the facade units (CfgBox, CfgList, CfgForm).  The message editor is MKMemo (the text) with the screen and the
     keys of the Free Vision editor of the Editors unit as far as the help of the editor lists them.
}

Interface

Type
  TTagProc = Procedure(Mode: Word);
  TPlainProc = Procedure;
  TTextFn = Function: ShortString;

Function  ReadTuiOpen: Boolean;          {False: no terminal}
Procedure ReadTuiClose;
Function  ReadTuiGone: Boolean;          {the keyboard has ended}
Procedure Refresh;                       {show what has been drawn on the virtual screen}
Function  AnsiOpen: Boolean;
Procedure InitAnsiWindow;                {the virtual screen on the whole terminal (the Ansi view, the splash screen)}
Procedure FinishAnsiWindow;
Procedure WaitAnsiKey;
Function  ReadMainCmd: Word;             {waits for a key or a click: the command (0 = none)}
Procedure MemoEditFile(Const FN: String; TagPick: TTagProc; Help: TPlainProc; QuoteFn, HintFn: TTextFn);

Implementation

Uses SysUtils, TuiCell, TuiKeys, TuiScreen, TuiTheme, TuiAttr, TuiUi, TuiMenuBar, CfgTui, CfgBox, MKCp437, MKVCrt, MKMemo;

{$I MKReadCm.Inc}

Type
  TReadBase = Class
    Procedure Draw;
    End;

Var
  Base: TReadBase;
  Bar: TTuiMenuBar;
  AnsiShown: Boolean;
  Edit: TMemo;                          {not Nil while the editor is open}
  EditFile: String;
  EditHint: TTextFn;
  TopRow, LeftCol: Integer;


Procedure PutAttr(S: TTuiScreen; X, Y: Integer; Const T: String; Attr: Byte);
  Var
    F: Byte;
  Begin
  F := 0;
  If Attr And $80 <> 0 Then F := cfBlink;
  S.PutText(X, Y, T, TuiDosColour(Attr And 15), TuiDosColour((Attr Shr 4) And 7), F);
  End;


Procedure DrawVirtual(S: TTuiScreen; FirstRow, Y0, Rows: Integer);
  {the rows FirstRow.. of the virtual screen on the screen rows Y0 ..}
  Var
    X, Y, W: Integer;
    C: Word;
  Begin
  For Y := 0 To Rows - 1 Do
    Begin
    If FirstRow + Y >= VRows Then
      Break;
    W := VCols;
    If W > S.Cols Then W := S.Cols;
    For X := 0 To W - 1 Do
      Begin
      C := VScreen^[(FirstRow + Y) * VCols + X];
      PutAttr(S, X, Y0 + Y, CfgCellText(C And $FF), C Shr 8);
      End;
    End;
  End;


Function ColOf(Const L: AnsiString; N: Integer): Integer;
  Begin
  ColOf := N;
  End;


Procedure DrawEditor(S: TTuiScreen);
  Var
    W, H, VisW, VisH, I, J, R, C: Integer;
    T, Ind: String;
    L: AnsiString;
    Look: TTuiLook;
    X: Integer;
  Begin
  W := S.Cols;
  H := S.Rows - 2;
  If (W < 20) Or (H < 5) Then
    Exit;
  CfgUi.Box(0, 1, W, H, CfgToUi(EditFile));
  VisW := W - 2;
  VisH := H - 2;
  If Edit.Row < TopRow Then TopRow := Edit.Row;
  If Edit.Row >= TopRow + VisH Then TopRow := Edit.Row - VisH + 1;
  If Edit.Col < LeftCol Then LeftCol := Edit.Col;
  If Edit.Col >= LeftCol + VisW Then LeftCol := Edit.Col - VisW + 1;
  For I := 0 To VisH - 1 Do
    Begin
    R := TopRow + I;
    If R > High(Edit.Lines) Then
      Break;
    L := Edit.Lines[R];
    X := 1;
    For J := 0 To VisW - 1 Do
      Begin
      C := LeftCol + J;
      If C < Length(L) Then
        T := CfgCellText(Ord(L[C + 1]))
      Else
        T := ' ';
      If Edit.InSelection(R, C) Then Look := Theme.Selected Else Look := Theme.Normal;
      S.PutText(X + J, 2 + I, T, Look.Fg, Look.Bg, Look.Fl);
      End;
    End;
  Ind := ' ' + IntToStr(Edit.Row + 1) + ':' + IntToStr(Edit.Col + 1) + ' ';
  If Edit.Modified Then Ind := Ind + '* ';
  If Edit.Overwrite Then Ind := Ind + 'Ovr ';
  S.PutText(2, H, Ind, Theme.Frame.Fg, Theme.Frame.Bg, Theme.Frame.Fl);
  S.SetCursor(1 + Edit.Col - LeftCol, 2 + Edit.Row - TopRow, True);
  End;


Procedure TReadBase.Draw;
  Var
    S: TTuiScreen;
    T: String;
  Begin
  S := CfgScreen;
  S.Clear;
  S.SetCursor(0, 0, False);
  If AnsiShown Then
    Begin
    DrawVirtual(S, 0, 0, S.Rows);
    Exit;
    End;
  S.PutText(0, 0, StringOfChar(' ', S.Cols), Theme.Normal.Fg, Theme.Normal.Bg, 0);
  If Edit <> Nil Then
    Begin
    DrawEditor(S);
    T := ' Esc End  F1 Help  Alt-S Tag  Alt-Q Quote   ' + CfgToUi(EditHint());
    End
  Else
    Begin
    DrawVirtual(S, 0, 1, S.Rows - 2);
    T := ' F1 Help  Enter Next  Alt-X Quit';
    End;
  S.PutText(0, S.Rows - 1, TuiTextPad(T, S.Cols), Theme.Hint.Fg, Theme.Hint.Bg, 0);
  If Edit = Nil Then
    Bar.Draw(S);
  End;


Procedure AddCmd(Const Caption: String; Cmd: Integer);
  Var
    M: Integer;
  Begin
  M := Bar.AddMenu(Caption);
  Bar.AddItem(M, Caption, '', Cmd);
  End;


Function ReadTuiOpen: Boolean;
  Begin
  AnsiShown := False;
  Edit := Nil;
  Bar := TTuiMenuBar.Create;
  AddCmd('~A~rea', cmArea);
  AddCmd('~P~rev', cmPrior);
  AddCmd('~N~ext', cmNext);
  AddCmd('E~x~port', cmExport);
  AddCmd('~R~eply', cmReply);
  AddCmd('~E~nter', cmEnterMsg);
  AddCmd('+P~g~', cmPgDn);
  AddCmd('-Pg', cmPgUp);
  AddCmd('~C~fg', cmConfig);
  AddCmd('~J~ump', cmJump);
  AddCmd('~D~el', cmDelete);
  AddCmd('~V~iew', cmView);
  AddCmd('~Y~our', cmYours);
  AddCmd('~Q~uit', cmQuitMk);
  Base := TReadBase.Create;
  ReadTuiOpen := CfgTuiOpen(@Base.Draw);
  If CfgUi = Nil Then
    Begin
    Base.Free;
    Base := Nil;
    Bar.Free;
    Bar := Nil;
    End;
  End;


Procedure ReadTuiClose;
  Begin
  CfgTuiClose;
  Base.Free;
  Base := Nil;
  Bar.Free;
  Bar := Nil;
  End;


Function ReadTuiGone: Boolean;
  Begin
  ReadTuiGone := (CfgUi = Nil) Or CfgUi.Gone;
  End;


Procedure Refresh;
  Begin
  CfgUi.Draw;
  CfgScreen.Flush;
  End;


Function AnsiOpen: Boolean;
  Begin
  AnsiOpen := AnsiShown;
  End;


Procedure InitAnsiWindow;
  Begin
  AnsiShown := True;
  TextAttr := Cyan;
  ClrScr;
  Refresh;
  End;


Procedure FinishAnsiWindow;
  Begin
  AnsiShown := False;
  End;


Procedure WaitAnsiKey;
  Var
    K: TTuiKey;
  Begin
  Repeat
    Refresh;
    If Not CfgUi.GetKey(K) Then
      Exit;
  Until (K.Kind = kkKey) Or (K.Kind = kkChar) Or ((K.Kind = kkMouse) And (K.Act = maDown));
  End;


Function KeyCmd(Const K: TTuiKey): Word;
  Begin
  KeyCmd := 0;
  If K.Kind = kkKey Then
    Case K.Code Of
      kUp: KeyCmd := cmLineUp;
      kDown: KeyCmd := cmLineDn;
      kPgUp: KeyCmd := cmPgUp;
      kPgDn: KeyCmd := cmPgDn;
      kHome: KeyCmd := cmFirstMsg;
      kEnd: KeyCmd := cmLastMsg;
      kIns: KeyCmd := cmEnterMsg;
      kDel: KeyCmd := cmDelete;
      kEnter: KeyCmd := cmNext;
      kBack: KeyCmd := cmPrior;
      kLeft: KeyCmd := cmPrior;
      kRight: KeyCmd := cmNext;
      kF1: KeyCmd := cmMkHelp;
    End
  Else If (K.Kind = kkChar) And (K.Ch < 128) Then
    Begin
    If K.Mods And kmAlt <> 0 Then
      Case UpCase(Chr(K.Ch)) Of
        'T': KeyCmd := cmEditTags;
        'S': KeyCmd := cmSelectTag;
        'R': KeyCmd := cmResortMsgs;
        'G': KeyCmd := cmGrabTagline;
        'F': KeyCmd := cmForwardMsg;
        'K': KeyCmd := cmKludge;
        'C': KeyCmd := cmConfig;
        'P': KeyCmd := cmPrintMsg;
        'E': KeyCmd := cmReEdit;
        'X': KeyCmd := cmQuitMk;
      End
    Else If K.Mods And kmCtrl = 0 Then
      Case UpCase(Chr(K.Ch)) Of
        '=': KeyCmd := cmRcvdToggle;
        '<': KeyCmd := cmOrigMsg;
        '>': KeyCmd := cmReplyMsg;
        '+': KeyCmd := cmPgDn;
        '-': KeyCmd := cmPgUp;
        'A': KeyCmd := cmArea;
        'P': KeyCmd := cmPrior;
        'N': KeyCmd := cmNext;
        'X': KeyCmd := cmExport;
        'R': KeyCmd := cmReply;
        'E': KeyCmd := cmEnterMsg;
        'C': KeyCmd := cmConfig;
        'J': KeyCmd := cmJump;
        'D': KeyCmd := cmDelete;
        'V': KeyCmd := cmView;
        'Y': KeyCmd := cmYours;
        'Q': KeyCmd := cmQuitMk;
      End;
    End;
  End;


Function ReadMainCmd: Word;
  Var
    K: TTuiKey;
    M, Cmd: Integer;
  Begin
  ReadMainCmd := 0;
  Refresh;
  If Not CfgUi.GetKey(K) Then
    Exit;
  If K.Kind = kkResize Then
    Exit;
  Cmd := KeyCmd(K);
  If Cmd = 0 Then
    Begin
    M := Bar.Opens(K);                                  {F10 and Alt + the letter of a title}
    If M >= 0 Then
      Cmd := Bar.Menus[M].Items[0].Id;
    End;
  If Cmd > 0 Then
    ReadMainCmd := Cmd;
  End;


{------------------------------------------------ the message editor}

Function Bytes(Const S: String): AnsiString;
  {UTF-8 text as CP437 bytes (the characters the code page has not are dropped), line breaks stay}
  Var
    I: Integer;
    U: LongWord;
    B: Byte;
  Begin
  Bytes := '';
  I := 1;
  While I <= Length(S) Do
    Begin
    U := TuiDecode(S, I);
    If (U = 10) Or (U = 13) Then
      Bytes := Bytes + Chr(U)
    Else If (U >= 32) And (U < 127) Then
      Bytes := Bytes + Chr(U)
    Else If (U >= 128) And (U < 65536) Then
      Begin
      B := Utf8ToCp437(U);
      If B <> 0 Then Bytes := Bytes + Chr(B);
      End;
    End;
  End;


Procedure AskFind(M: TMemo; Replace: Boolean);
  Var
    A, B: ShortString;
    N: Integer;
  Begin
  A := ShortString(M.LastFind);
  If Not InputLine('Find', 'Text to find:', 60, A) Then
    Exit;
  If A = '' Then
    Exit;
  If Replace Then
    Begin
    B := '';
    If Not InputLine('Replace', 'Replace with:', 60, B) Then
      Exit;
    N := M.ReplaceAll(A, B);
    MsgBox(ShortString(IntToStr(N) + ' replaced'));
    End
  Else If Not M.Find(A) Then
    MsgBox('Search text not found');
  End;


Procedure FindAgain(M: TMemo);
  Begin
  If M.LastFind = '' Then
    AskFind(M, False)
  Else If Not M.Find(M.LastFind) Then
    MsgBox('Search text not found');
  End;


Procedure MemoEditFile(Const FN: String; TagPick: TTagProc; Help: TPlainProc; QuoteFn, HintFn: TTextFn);
  Var
    K: TTuiKey;
    Fin, Shift, CtrlQ: Boolean;
    VisH, I: Integer;
    T: AnsiString;
    Ch: Byte;

  Function Leave: Boolean;
    {Esc: a changed text is asked about}
    Begin
    Leave := True;
    If Not Edit.Modified Then
      Exit;
    Case CfgUi.Ask('Save the changed text? (Y/N, Esc = go on)', 'YN') Of
      'Y': If Not Edit.Save(FN) Then
             Begin
             MsgBox('Error writing ' + ShortString(FN));
             Leave := False;
             End;
      'N': ;
      Else Leave := False;
    End;
    End;

  Begin
  Edit := TMemo.Create;
  If Not Edit.Load(FN) Then
    Edit.Clear;
  EditFile := FN;
  EditHint := HintFn;
  TopRow := 0;
  LeftCol := 0;
  Fin := False;
  CtrlQ := False;
  Try
    While Not Fin Do
      Begin
      Refresh;
      If Not CfgUi.GetKey(K) Then
        Break;
      VisH := CfgScreen.Rows - 6;
      If VisH < 1 Then VisH := 1;
      Shift := K.Mods And kmShift <> 0;
      Case K.Kind Of
        kkResize: ;
        kkPaste:
          Begin
          T := Bytes(K.Text);
          Edit.Mark;
          If Edit.HasSel Then Edit.DeleteSelection;
          Edit.InsertText(T);
          End;
        kkMouse:
          If (K.Act = maDown) And (K.Btn = 1) And (K.MY >= 2) And (K.MY < CfgScreen.Rows - 2) And (K.MX >= 1) Then
            Edit.MoveTo(TopRow + K.MY - 2, LeftCol + K.MX - 1, False)
          Else If K.Act = maWheelUp Then
            Edit.Up(False)
          Else If K.Act = maWheelDown Then
            Edit.Down(False);
        kkKey:
          Begin
          CtrlQ := False;
          If K.Mods And kmCtrl <> 0 Then
            Case K.Code Of
              kLeft: Edit.WordLeft(Shift);
              kRight: Edit.WordRight(Shift);
              kPgUp, kHome: Edit.DocStart(Shift);
              kPgDn, kEnd: Edit.DocEnd(Shift);
              kIns: Edit.CopySel;
            End
          Else
            Case K.Code Of
              kUp: Edit.Up(Shift);
              kDown: Edit.Down(Shift);
              kLeft: Edit.Left(Shift);
              kRight: Edit.Right(Shift);
              kHome: Edit.LineStart(Shift);
              kEnd: Edit.LineEnd(Shift);
              kPgUp: Edit.MoveTo(Edit.Row - VisH, Edit.Col, Shift);
              kPgDn: Edit.MoveTo(Edit.Row + VisH, Edit.Col, Shift);
              kIns: If Shift Then Edit.Paste Else Edit.Overwrite := Not Edit.Overwrite;
              kDel: If Shift Then Edit.Cut Else Edit.DeleteChar;
              kBack: Edit.Backspace;
              kEnter: Edit.NewLine;
              kTab: Edit.Tab;
              kF1: Help();
              kEsc, kF10: Fin := Leave;
            End;
          End;
        kkChar:
          Begin
          If K.Mods And kmAlt <> 0 Then
            Begin
            CtrlQ := False;
            If K.Ch < 128 Then
              Case UpCase(Chr(K.Ch)) Of
                'S': TagPick(2);
                'T': TagPick(1);
                'Q': Edit.QuoteLines(QuoteFn() + ' ');
                'U': Edit.UnquoteLines;
              End;
            End
          Else If K.Mods And kmCtrl <> 0 Then
            Begin
            If K.Ch < 128 Then
              Case UpCase(Chr(K.Ch)) Of
                'Y': Edit.DeleteLine;
                'T': Edit.DeleteWord;
                'U': Edit.Undo;
                'L': FindAgain(Edit);
                'Q': Begin CtrlQ := True; Continue; End;
                'F': If CtrlQ Then AskFind(Edit, False);
                'A': If CtrlQ Then AskFind(Edit, True);
              End;
            CtrlQ := False;
            End
          Else
            Begin
            If CtrlQ And (K.Ch < 128) Then
              Begin
              Case UpCase(Chr(K.Ch)) Of
                'F': AskFind(Edit, False);
                'A': AskFind(Edit, True);
              End;
              CtrlQ := False;
              Continue;
              End;
            CtrlQ := False;
            If K.Ch >= 32 Then
              Begin
              If K.Ch < 127 Then
                Ch := K.Ch
              Else If (K.Ch >= 128) And (K.Ch < 65536) Then
                Ch := Utf8ToCp437(K.Ch)
              Else
                Ch := 0;
              If Ch <> 0 Then
                Begin
                Edit.InsertChar(Chr(Ch));
                While Edit.Wrap Do;
                End;
              End;
            End;
          End;
      End;
      End;
  Finally
    Edit.Free;
    Edit := Nil;
  End;
  End;


End.
