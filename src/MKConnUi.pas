{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKConnUi;   {the dialing directory of mkconnect: a list of systems, forms, small dialogs (MKCONNECT-PLAN.md phase 1)}

{$MODE OBJFPC}
{$H+}

{
  The screen, the keys and the dialogs are mktui (TuiScreen, TuiUi, TuiForm): the dialing directory draws its list as the base layer, the widgets of mktui are drawn over it.

     Enter dial        A add        E edit        D delete        F or /  find        S sort (name / last call)        P change the start password        F1 help        Esc menu        Q quit
}

Interface

Uses MKConnBook, MKConnCall;

Type
  TDialerState = Record
    Book: TConnBook;
    Password: String;                  {the start password the book is sealed with ('' = not sealed)}
    Sealed: Boolean;
    Opts: TCallOpts;
    Rounds: Integer;                   {multi-dial: how many times the list is gone through}
    PauseSecs: Integer;                {... and the wait between two tries}
  End;

Procedure RunDialer(Var St: TDialerState);

{ the start password, asked before the screen is up: a line with no echo (False: no terminal, or Ctrl-C) }
Function AskPasswordTty(Const Prompt: String; Out Pw: String): Boolean;

Implementation

Uses SysUtils, Classes, DateUtils, MKFdIO, TuiCell, TuiKeys, TuiTerm, TuiScreen, TuiTheme, TuiAttr, TuiEdit, TuiUi, TuiForm;

Const
  cBlack = 0; cBlue = 1; cCyan = 3; cLGray = 7; cDGray = 8; cLCyan = 11; cLRed = 12; cYellow = 14; cWhite = 15;
  NFields = 11;
  KindNames: Array[0..3] Of String = ('telnet', 'telnets', 'raw', 'ssh');


Function AskPasswordTty(Const Prompt: String; Out Pw: String): Boolean;
  Var
    Old: TFdTty;
    C: Char;
    N: LongInt;

  Begin
  Pw := '';
  Result := False;
  If Not fdTtyRaw(0, Old) Then
    Exit;
  fdWrite(1, @Prompt[1], Length(Prompt));
  Result := True;
  While True Do
    Begin
    N := -2;
    If fdWait(0, 500) Then
      N := fdRead(0, @C, 1);
    If N = -2 Then
      Continue;
    If N <= 0 Then
      Begin
      Result := False;
      Break;
      End;
    If (C = #10) Or (C = #13) Then
      Break;
    If C = #3 Then
      Begin
      Result := False;
      Break;
      End;
    If (C = #127) Or (C = #8) Then
      Begin
      If Pw <> '' Then
        Begin
        Pw := Copy(Pw, 1, Length(Pw) - 1);                   {a byte is enough for the password: a UTF-8 letter is removed by the next ones}
        While (Pw <> '') And ((Ord(Pw[Length(Pw)]) And $C0) = $80) Do
          Delete(Pw, Length(Pw), 1);
        End;
      End
    Else If C >= ' ' Then
      Pw := Pw + C;
    End;
  fdTtyRestore(0, Old);
  fdWrite(1, PChar(#13#10), 2);
  End;



{ ---------------------------------------------------------------- the dialer }

Type
  TDialer = Class
    St: ^TDialerState;
    S: TTuiScreen;
    Ui: TTuiUi;
    Top, Sel, Rows: Integer;
    Msg: String;                       {shown under the list until the next key}
    Sorted, Done: Boolean;
    Marks: TStringList;
    Why, Q: String;
    R: Integer;
    { the form of one system }
    FE: TConnEntry;
    FPort, FKind: Integer;
    FPrevKind: Integer;
    Constructor Create(PSt: Pointer; AScreen: TTuiScreen);
    Destructor Destroy; Override;
    Procedure Text(X, Y: Integer; Const T: String; W: Integer; Fg, Bg: Integer);
    Procedure Fill(Y: Integer; Fg, Bg: Integer);
    Procedure DrawBase;
    Function  IsMarked(K: Integer): Boolean;
    Procedure Save;
    Function  AskLine(Const Title, Prompt: String; Var Value: String; Hidden: Boolean; MaxLen: Integer): Boolean;
    Procedure Help;
    Function  CheckName(F: TTuiForm; I: Integer): String;
    Function  CheckHost(F: TTuiForm; I: Integer): String;
    Procedure KindLeft(F: TTuiForm; I: Integer);
    Function  EditEntry(Var E: TConnEntry; Const Title: String): Boolean;
    Procedure DialIdx(Ix: Integer);
    Procedure Dial;
    Procedure Mark;
    Procedure Multi;
    Procedure Add;
    Procedure Edit;
    Procedure Del;
    Procedure Find;
    Procedure SortIt;
    Procedure ChangePassword;
    Procedure MenuDo;
    Procedure Run;
    End;


Constructor TDialer.Create(PSt: Pointer; AScreen: TTuiScreen);
  Begin
  Inherited Create;
  St := PSt;
  S := AScreen;
  Ui := TTuiUi.Create(S, @DrawBase);
  Marks := TStringList.Create;
  Done := False;
  Sorted := True;
  End;


Destructor TDialer.Destroy;
  Begin
  Marks.Free;
  Ui.Free;
  Inherited Destroy;
  End;


Procedure TDialer.Text(X, Y: Integer; Const T: String; W: Integer; Fg, Bg: Integer);
  {the text cut to W columns}
  Begin
  S.PutText(X, Y, TuiTextCut(T, W), TuiDosColour(Fg), TuiDosColour(Bg), 0);
  End;


Procedure TDialer.Fill(Y: Integer; Fg, Bg: Integer);
  Begin
  S.PutText(0, Y, StringOfChar(' ', S.Cols), TuiDosColour(Fg), TuiDosColour(Bg), 0);
  End;


Function Pad(Const T: String; W: Integer): String;
  Begin
  Result := TuiTextPad(T, W);
  End;


Procedure TDialer.DrawBase;
  Var
    Y, K: Integer;
    Line, D: String;
    W: Integer;
  Begin
  S.Clear;
  W := S.Cols;
  Fill(0, cWhite, cBlue);
  Text(1, 0, 'mkconnect  -  dialing directory', W - 2, cWhite, cBlue);
  D := IntToStr(St^.Book.Count) + ' system(s)';
  Text(W - TuiTextWidth(D) - 1, 0, D, W, cLCyan, cBlue);
  Fill(1, cYellow, cBlack);
  Text(1, 1, Pad('Name', 22) + Pad('Host', W - 60) + Pad('Port', 6) + Pad('Kind', 8) + Pad('Set', 6) + Pad('Calls', 6) + 'Last call', W - 1, cYellow, cBlack);
  Rows := S.Rows - 5;
  If Rows < 1 Then Rows := 1;
  If Sel < Top Then Top := Sel;
  If Sel >= Top + Rows Then Top := Sel - Rows + 1;
  If Top < 0 Then Top := 0;
  For Y := 0 To Rows - 1 Do
    Begin
    K := Top + Y;
    If K >= St^.Book.Count Then
      Break;
    With St^.Book.Items[K] Do
      Begin
      If Last > 0 Then
        D := FormatDateTime('yyyy-mm-dd', UnixToDateTime(Last))
      Else
        D := '-';
      If Utf8 Then Line := 'UTF-8' Else Line := 'CP437';
      Line := Pad(Name, 22) + Pad(Host, W - 60) + Pad(IntToStr(Port), 6) + Pad(ConnKindName(Kind), 8) + Pad(Line, 6) + Pad(IntToStr(Calls), 6) + D;
      End;
    If K = Sel Then
      Text(1, 2 + Y, Pad(Line, W - 1), W - 1, cBlack, cCyan)
    Else
      Text(1, 2 + Y, Line, W - 1, cLGray, cBlack);
    If IsMarked(K) Then
      Text(0, 2 + Y, '*', 1, cLRed, cBlack);
    End;
  If St^.Book.Count = 0 Then
    Text(2, 3, 'No systems yet: press A to add one.', W - 3, cLGray, cBlack);
  Fill(S.Rows - 3, cDGray, cBlack);
  S.PutText(0, S.Rows - 3, StringOfChar('-', W), TuiDosColour(cDGray), TuiDosColour(cBlack), 0);
  If Msg <> '' Then
    Text(1, S.Rows - 2, Msg, W - 2, cLRed, cBlack)
  Else If (St^.Book.Count > 0) And (Sel < St^.Book.Count) Then
    Begin
    With St^.Book.Items[Sel] Do
      Begin
      D := Note;
      If Login <> '' Then
        Begin
        D := 'login: ' + Login;
        If Note <> '' Then D := D + '   ' + Note;
        End;
      If Script <> '' Then D := D + '   script: ' + Script;
      End;
    Text(1, S.Rows - 2, D, W - 2, cLCyan, cBlack);
    End;
  Fill(S.Rows - 1, cBlack, cLGray);
  Text(1, S.Rows - 1, 'Enter Dial  Space Mark  M Multi-dial  A Add  E Edit  D Delete  F Find  S Sort  F1 Help  Esc Menu  Q Quit', W - 2, cBlack, cLGray);
  S.SetCursor(0, 0, False);
  End;


Function TDialer.IsMarked(K: Integer): Boolean;
  Begin
  Result := Marks.IndexOf(LowerCase(St^.Book.Items[K].Name)) >= 0;
  End;


Procedure TDialer.Save;
  Begin
  If Not St^.Book.Save(St^.Password, St^.Sealed, Why) Then
    Msg := 'the phone book was not saved: ' + Why;
  End;


{ ---------------------------------------------------------------- small dialogs }

Function TDialer.AskLine(Const Title, Prompt: String; Var Value: String; Hidden: Boolean; MaxLen: Integer): Boolean;
  {a line in a box in the middle of the screen: Enter takes it, Esc gives up (Hidden: stars)}
  Var
    W, X, Y: Integer;
    K: TTuiKey;
    E: TTuiEdit;
  Begin
  Result := False;
  E := TTuiEdit.Create(MaxLen);
  Try
    E.Mask := Hidden;
    E.SetText(Value);
    While True Do
      Begin
      Ui.Draw;
      W := S.Cols - 10;
      If W > 70 Then W := 70;
      If W < 20 Then W := 20;
      X := (S.Cols - W) Div 2;
      Y := S.Rows Div 2 - 2;
      Ui.Box(X, Y, W, 5, Title);
      S.PutText(X + 2, Y + 1, TuiTextCut(Prompt, W - 4), Theme.Normal.Fg, Theme.Normal.Bg, 0);
      E.Draw(S, X + 2, Y + 2, W - 4, Theme.Field, True);
      S.PutText(X + 2, Y + 3, 'Enter accepts, Esc gives up', Theme.Hint.Fg, Theme.Normal.Bg, 0);
      S.Flush;
      If Not Ui.GetKey(K) Then
        Exit;
      If K.Kind = kkKey Then
        Begin
        If K.Code = kEnter Then Begin Value := E.Text; Result := True; Break; End;
        If K.Code = kEsc Then Break;
        End;
      E.Key(K);
      End;
  Finally
    E.Free;
  End;
  End;


Procedure TDialer.Help;
  Begin
  Ui.ShowText('mkconnect help', [
    'In the dialing directory:',
    '  Enter  dial the system          A add      E edit      D delete',
    '  F or /  find                    S sort by name / by last call',
    '  Space  mark (several)           M  multi-dial: the marked systems (or this one) in turn, a pause between,',
    '                                  round after round (-r rounds, -w seconds) until one answers; Esc stops',
    '  P  change the start password    Esc  the menu     Q or Alt-X  leave',
    '  Up Down PgUp PgDn Home End  move',
    '',
    'In a call:',
    '  Ctrl-]  the attention key: a menu on the bottom row',
    '  Alt-P  send the password of this system        Alt-N  send its login name',
    '  Alt-C  capture on / off                        Alt-T  the character set of the display',
    '  Alt-U  upload files to the system              Alt-L  download (Esc or Ctrl-X cancels a transfer)',
    '  Alt-H  hang up        Alt-D  hang up, dialer       Alt-X  hang up and leave',
    '  (an Alt key is the Esc key and a letter pressed together)',
    '',
    'The phone book is ~/.config/mkconnect/phonebook, sealed with the start password.']);
  End;


{ ---------------------------------------------------------------- the form of one system }

Function TDialer.CheckName(F: TTuiForm; I: Integer): String;
  Begin
  If Trim(F.Fields[I].Text) = '' Then Result := 'the system needs a name' Else Result := '';
  End;


Function TDialer.CheckHost(F: TTuiForm; I: Integer): String;
  Begin
  If Trim(F.Fields[I].Text) = '' Then Result := 'the system needs a host' Else Result := '';
  End;


Procedure TDialer.KindLeft(F: TTuiForm; I: Integer);
  {another kind of system: the port follows when it was the usual port of the old kind}
  Var
    N: Integer;
  Begin
  N := F.Fields[FKind].Value;
  If N = FPrevKind Then
    Exit;
  If F.Fields[FPort].Value = ConnDefaultPort(TConnKind(FPrevKind)) Then
    F.Fields[FPort].Value := ConnDefaultPort(TConnKind(N));
  FPrevKind := N;
  End;


Function TDialer.EditEntry(Var E: TConnEntry; Const Title: String): Boolean;
  Var
    F: TTuiForm;
    I, Fn, Fh, Fc, Fp, Fl, Fw, Fs, Fu, Fo: Integer;
    Kd: TConnKind;
    Protos: Array[0..4] Of String;
    P: Integer;
  Begin
  Result := False;
  For I := 0 To 4 Do
    Protos[I] := ConnProtoName(Copy('ZYGX1', I + 1, 1)[1]);
  F := TTuiForm.Create(Title);
  Try
    Fn := F.AddString('~N~ame', E.Name, 200, 'the name in the list');
    F.Fields[Fn].Check := @CheckName;
    Fh := F.AddString('~H~ost', E.Host, 200, 'a name or an address');
    F.Fields[Fh].Check := @CheckHost;
    FPort := F.AddNumber('~P~ort', E.Port, 1, 65535, 'from 1 to 65535');
    FKind := F.AddChoice('~K~ind', ['telnet', 'telnets', 'raw', 'ssh'], Ord(E.Kind), 0, 'Left / Right / Space changes it');
    FPrevKind := Ord(E.Kind);
    F.Fields[FKind].OnLeave := @KindLeft;
    Fc := F.AddChoice('~C~haracter set', ['CP437', 'UTF-8'], Ord(E.Utf8), 0, 'how the system sends its text');
    P := Pos(E.Proto, 'ZYGX1') - 1;
    If P < 0 Then P := 0;
    Fp := F.AddChoice('Pro~t~ocol', Protos, P, 0, 'the file transfer protocol');
    Fl := F.AddString('~L~ogin name', E.Login, 200, 'sent with Alt-N');
    Fw := F.AddString('Pass~w~ord', E.Password, 200, 'sent with Alt-P');
    F.Fields[Fw].Hidden := True;
    Fs := F.AddString('~S~cript', E.Script, 200, 'an MKHubScr script run after the connect');
    Fu := F.AddString('SSH ~u~ser', E.SshUser, 200, 'for the kind ssh');
    Fo := F.AddString('N~o~te', E.Note, 200, '');
    If Not F.Run(Ui) Then
      Exit;
    E.Name := Trim(F.Fields[Fn].Text);
    E.Host := Trim(F.Fields[Fh].Text);
    E.Port := F.Fields[FPort].Value;
    Kd := TConnKind(F.Fields[FKind].Value);
    E.Kind := Kd;
    E.Utf8 := F.Fields[Fc].Value = 1;
    If ConnProtoFrom(Protos[F.Fields[Fp].Value]) <> #0 Then
      E.Proto := ConnProtoFrom(Protos[F.Fields[Fp].Value]);
    E.Login := F.Fields[Fl].Text;
    E.Password := F.Fields[Fw].Text;
    E.Script := F.Fields[Fs].Text;
    E.SshUser := F.Fields[Fu].Text;
    E.Note := F.Fields[Fo].Text;
    Result := True;
  Finally
    F.Free;
  End;
  End;


{ ---------------------------------------------------------------- the actions }

Procedure TDialer.DialIdx(Ix: Integer);
  Var
    Ent: TConnEntry;
  Begin
  Ent := St^.Book.Items[Ix];
  S.Close;
  R := RunCall(Ent, St^.Opts, Q);
  S.Open;
  S.Invalidate;                        {the terminal was used by a call: every cell again}
  Msg := Q;
  If Ent.Calls <> St^.Book.Items[Ix].Calls Then
    Begin
    St^.Book.Items[Ix].Calls := Ent.Calls;
    St^.Book.Items[Ix].Last := Ent.Last;
    Save;
    End;
  If R = crQuit Then
    Done := True;
  End;


Procedure TDialer.Dial;
  Begin
  If St^.Book.Count = 0 Then
    Exit;
  DialIdx(Sel);
  End;


Procedure TDialer.Mark;
  Var
    P: Integer;
  Begin
  If St^.Book.Count = 0 Then
    Exit;
  P := Marks.IndexOf(LowerCase(St^.Book.Items[Sel].Name));
  If P >= 0 Then
    Marks.Delete(P)
  Else
    Marks.Add(LowerCase(St^.Book.Items[Sel].Name));
  If Sel < St^.Book.Count - 1 Then
    Inc(Sel);
  End;


Procedure TDialer.Multi;
  {the marked systems (the selected one when none is marked) are tried in turn, with a pause, round after round, until a call is made}
  Var
    L: TStringList;
    Rd, N, J, Ix, W: Integer;
    Stop: Boolean;
    Why2: String;
    Until_: Int64;
    K: TTuiKey;
  Begin
  L := TStringList.Create;
  Try
    For J := 0 To St^.Book.Count - 1 Do
      If IsMarked(J) Then
        L.Add(St^.Book.Items[J].Name);
    If (L.Count = 0) And (St^.Book.Count > 0) Then
      L.Add(St^.Book.Items[Sel].Name);
    If L.Count = 0 Then
      Exit;
    Stop := False;
    For Rd := 1 To St^.Rounds Do
      Begin
      For N := 0 To L.Count - 1 Do
        Begin
        Ix := St^.Book.Find(L[N]);
        If Ix < 0 Then
          Continue;
        Sel := Ix;
        DialIdx(Ix);
        If Done Or (R <> crFailed) Then
          Exit;
        Why2 := Q;
        { the pause: the reason is on the screen, Esc stops }
        Until_ := GetTickCount64 + Int64(St^.PauseSecs) * 1000;
        While (GetTickCount64 < Until_) And (Not Stop) Do
          Begin
          W := (Until_ - GetTickCount64 + 999) Div 1000;
          Msg := 'Multi-dial, try ' + IntToStr((Rd - 1) * L.Count + N + 1) + ' of ' + IntToStr(St^.Rounds * L.Count) + ', next in ' + IntToStr(W) + ' s, Esc stops: ' + Why2;
          Ui.Draw;
          S.Flush;
          Case Ui.GetKeyTimed(K, 100) Of
            0: If (K.Kind = kkKey) And (K.Code = kEsc) Then Stop := True;
            2: Stop := True;
          End;
          End;
        If Stop Then
          Begin
          Msg := 'multi-dial stopped';
          Exit;
          End;
        End;
      End;
    Msg := 'multi-dial: nobody answered (' + Why2 + ')';
  Finally
    L.Free;
  End;
  End;


Procedure TDialer.Add;
  Var
    E: TConnEntry;
  Begin
  ConnNewEntry(E);
  If EditEntry(E, 'Add a system') Then
    Begin
    If St^.Book.Find(E.Name) >= 0 Then
      Begin
      Msg := 'there is a system of that name already';
      Exit;
      End;
    Sel := St^.Book.Add(E);
    If Sorted Then
      Begin
      Q := E.Name;
      St^.Book.SortByName;
      Sel := St^.Book.Find(Q);
      End;
    Save;
    End;
  End;


Procedure TDialer.Edit;
  Var
    E: TConnEntry;
    Idx: Integer;
  Begin
  If St^.Book.Count = 0 Then
    Exit;
  E := St^.Book.Items[Sel];
  If EditEntry(E, 'Edit ' + E.Name) Then
    Begin
    Idx := St^.Book.Find(E.Name);
    If (Idx >= 0) And (Idx <> Sel) Then
      Begin
      Msg := 'there is a system of that name already';
      Exit;
      End;
    St^.Book.Items[Sel] := E;
    Save;
    End;
  End;


Procedure TDialer.Del;
  Begin
  If St^.Book.Count = 0 Then
    Exit;
  If Ui.YesNo('Delete ' + St^.Book.Items[Sel].Name + '?', False) Then
    Begin
    St^.Book.Delete(Sel);
    If Sel >= St^.Book.Count Then Sel := St^.Book.Count - 1;
    If Sel < 0 Then Sel := 0;
    Save;
    End;
  End;


Procedure TDialer.Find;
  Var
    T: String;
    N, I: Integer;
  Begin
  T := '';
  If Not AskLine('Find', 'A part of the name or the host:', T, False, 60) Then
    Exit;
  T := LowerCase(Trim(T));
  If T = '' Then
    Exit;
  For N := 1 To St^.Book.Count Do
    Begin
    I := (Sel + N) Mod St^.Book.Count;
    If (Pos(T, LowerCase(St^.Book.Items[I].Name)) > 0) Or (Pos(T, LowerCase(St^.Book.Items[I].Host)) > 0) Then
      Begin
      Sel := I;
      Exit;
      End;
    End;
  Msg := 'nothing found';
  End;


Procedure TDialer.SortIt;
  Begin
  If St^.Book.Count = 0 Then
    Exit;
  Q := St^.Book.Items[Sel].Name;
  If Sorted Then
    Begin
    St^.Book.SortByLast;
    Sorted := False;
    Msg := 'sorted by the last call';
    End
  Else
    Begin
    St^.Book.SortByName;
    Sorted := True;
    Msg := 'sorted by name';
    End;
  Sel := St^.Book.Find(Q);
  If Sel < 0 Then Sel := 0;
  End;


Procedure TDialer.ChangePassword;
  Var
    A, B: String;
  Begin
  A := '';
  B := '';
  If Not AskLine('Start password', 'New start password (empty: the phone book is not sealed):', A, True, 100) Then
    Exit;
  If Not AskLine('Start password', 'Once more:', B, True, 100) Then
    Exit;
  If A <> B Then
    Begin
    Msg := 'the two are not the same: the password is not changed';
    Exit;
    End;
  St^.Password := A;
  St^.Sealed := A <> '';
  Save;
  If Msg = '' Then
    If St^.Sealed Then Msg := 'the phone book is sealed with the new password' Else Msg := 'the phone book is not sealed';
  End;


Procedure TDialer.MenuDo;
  Begin
  Case Ui.Menu('mkconnect', ['~D~ial               Enter', '~A~dd                A', '~E~dit               E', 'De~l~ete             D', '~F~ind               F',
                             '~S~ort               S', 'Start ~p~assword     P', '~H~elp               F1', '~Q~uit               Q'], 0) Of
    0: Dial;
    1: Add;
    2: Edit;
    3: Del;
    4: Find;
    5: SortIt;
    6: ChangePassword;
    7: Help;
    8: Done := True;
  End;
  End;


Procedure TDialer.Run;
  Var
    K: TTuiKey;
    C: LongWord;
  Begin
  Top := 0;
  Sel := 0;
  Msg := '';
  If (S.Cols < 60) Or (S.Rows < 12) Then
    Msg := 'the terminal is small: at least 60 x 12 is needed';
  While Not Done Do
    Begin
    If St^.Book.Count > 0 Then
      Begin
      If Sel >= St^.Book.Count Then Sel := St^.Book.Count - 1;
      End
    Else
      Sel := 0;
    Ui.Draw;
    S.Flush;
    If Not Ui.GetKey(K) Then
      Break;
    If K.Kind = kkResize Then
      Continue;
    Msg := '';
    If K.Kind = kkKey Then
      Case K.Code Of
        kUp: If Sel > 0 Then Dec(Sel);
        kDown: If Sel < St^.Book.Count - 1 Then Inc(Sel);
        kPgUp: Sel := Sel - (S.Rows - 6);
        kPgDn: Sel := Sel + (S.Rows - 6);
        kHome: Sel := 0;
        kEnd: Sel := St^.Book.Count - 1;
        kEnter: Dial;
        kF1: Help;
        kF10: Done := True;
        kEsc: MenuDo;
      End
    Else If K.Kind = kkChar Then
      Begin
      C := K.Ch;
      If (C >= Ord('A')) And (C <= Ord('Z')) Then C := C + 32;
      If K.Mods And kmAlt <> 0 Then
        Begin
        If C = Ord('x') Then Done := True;
        End
      Else If K.Mods And kmCtrl = 0 Then
        Case C Of
          32: Mark;
          Ord('m'): Multi;
          Ord('a'): Add;
          Ord('e'): Edit;
          Ord('d'): Del;
          Ord('f'), Ord('/'): Find;
          Ord('s'): SortIt;
          Ord('p'): ChangePassword;
          Ord('q'): Done := True;
          Ord('?'): Help;
        End;
      End;
    If Sel >= St^.Book.Count Then Sel := St^.Book.Count - 1;
    If Sel < 0 Then Sel := 0;
    End;
  End;


Procedure RunDialer(Var St: TDialerState);
  Var
    S: TTuiScreen;
    D: TDialer;
    Cols, Rows: Integer;
  Begin
  If Not TuiTermSize(Cols, Rows) Then
    Begin
    WriteLn('mkconnect: the dialing directory needs a terminal');
    Exit;
    End;
  S := TTuiScreen.Create(Cols, Rows, TuiTermDepth);
  If Not S.Open Then
    Begin
    S.Free;
    Exit;
    End;
  D := TDialer.Create(@St, S);
  Try
    D.Run;
  Finally
    D.Free;
    S.Close;
    S.Free;
    fdWrite(1, PChar(#27'[0m'#27'[2J'#27'[H'), 11);          {leave a clean screen}
  End;
  End;


End.
