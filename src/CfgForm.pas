{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit CfgForm;   {Data driven entry forms for the configuration editor (mktui)}

{$I Tui.Def}

{
     The data driven forms over mktui (TuiForm).  Same interface and same use as CfgFormF.Inc (read the comment there); the fields are bound to variables, the facade
     copies them in before Run and out after OK (and around the procedures of F2 and of the buttons).  What differs from Free Vision: Enter in a field is OK, Up / Down move
     the focus (a choice is changed with Left / Right / Space / + / -), a number that is out of its range is refused when the focus leaves the field.
}

Interface

Const
  MaxCfgFields = 80;

Type
  CfgFieldKind = (fkString, fkDir, fkFile, fkNumber, fkHex, fkChar, fkYesNo,
    fkText, fkChoice, fkAction);

  CfgProc = Procedure(Data: Pointer; Title: ShortString);

  CfgFieldRec = Record
    Kind: CfgFieldKind;
    Lab: String[60];
    Hint: String[78];
    P: Pointer;                        {The variable}
    Size: Byte;                        {String: capacity; number: bytes}
    Min, Max: LongInt;
    Row, Col, FRow, FCol: Integer;     {0 = not placed}
    Vis: Byte;                         {Visible width, 0 = automatic}
    Filter: String[40];                {Allowed characters, '' = any}
    Zero: Byte;                        {Number shown with leading zeros to this width}
    ReadOnly: Boolean;                 {Typing is ignored; F2 or Space chooses}
    Hidden: Boolean;                   {Shown as stars unless the cursor is in it (passwords)}
    Proc: CfgProc;                     {F2}
    ProcData: Pointer;
    ProcTitle: String[40];
    LeaveProc: CfgProc;                {Called when the cursor leaves the field}
    LeaveData: Pointer;
    Names: String[100];                {fkChoice: the choices, separated by |}
    End;

  CfgFormObj = Object
    Title: String[80];
    Count: Word;
    WinW, WinH: Integer;
    NRow, NCol, NFRow, NFCol: Integer; {Pending placement for the next field}
    NVis: Byte;
    NFilter: String[40];
    NZero: Byte;
    NReadOnly: Boolean;
    NHidden: Boolean;
    F: Array[1..MaxCfgFields] Of CfgFieldRec;
    Constructor Init(ATitle: ShortString);
    Procedure Window(X1, Y1, X2, Y2: Integer);
    Procedure At(Row, Col, FRow, FCol: Integer);
    Procedure Show(Width: Byte);
    Procedure Filter(Chars: ShortString);
    Procedure ZeroPad(Width: Byte);
    Procedure ReadOnly;
    Procedure Hidden;
    Procedure OnF2(Proc: CfgProc; Data: Pointer; ProcTitle: ShortString);
    Procedure OnLeave(Proc: CfgProc; Data: Pointer);
    Procedure AddString(Lab: ShortString; Var V; MaxLen: Byte; Hint: ShortString);
    Procedure AddDir(Lab: ShortString; Var V; MaxLen: Byte; Hint: ShortString);
    Procedure AddFile(Lab: ShortString; Var V; MaxLen: Byte; Hint: ShortString);
    Procedure AddNumber(Lab: ShortString; Var V; Size: Byte; Min, Max: LongInt;
      Hint: ShortString);
    Procedure AddHex(Lab: ShortString; Var V; Size: Byte; Hint: ShortString);
    Procedure AddChar(Lab: ShortString; Var V; Hint: ShortString);
    Procedure AddYesNo(Lab: ShortString; Var V: Boolean; Hint: ShortString);
    Procedure AddText(Text: ShortString);
    Procedure AddChoice(Lab: ShortString; Var V; Size: Byte; First: LongInt;
      Names: ShortString; Hint: ShortString);
    Procedure AddAction(Caption: ShortString; Proc: CfgProc; Data: Pointer;
      ProcTitle: ShortString; Hint: ShortString);
    Function  Execute: Boolean;
    Procedure Add(K: CfgFieldKind; ALab: ShortString; Var V; ASize: Byte;
      AMin, AMax: LongInt; AHint: ShortString);     {Internal}
    End;

Function FixPath(S: ShortString; IsDir: Boolean): ShortString;
  {Backslashes to slashes, trailing slash for a directory}

Implementation

Uses SysUtils, MKString, TuiForm, CfgTui;

Type
  PShortStr = ^ShortString;

  TBridge = Class
    Form: ^CfgFormObj;
    TF: TTuiForm;
    Procedure Reload(I: Integer);
    Procedure Commit(I: Integer);
    Procedure ReloadAll;
    Procedure CommitAll;
    Procedure Pick(F: TTuiForm; Index: Integer);
    Procedure Left(F: TTuiForm; Index: Integer);
    End;


Function FixPath(S: ShortString; IsDir: Boolean): ShortString;
  Var
    I: Word;
  Begin
  For I := 1 To Length(S) Do
    If S[I] = '\' Then
      S[I] := '/';
  If IsDir And (S <> '') Then
    AddBackSlash(S);
  FixPath := S;
  End;


Function NameAt(Const Names: ShortString; Idx: LongInt): ShortString;
  Var
    S: ShortString;
    P: Integer;
  Begin
  S := Names;
  While Idx > 0 Do
    Begin
    P := Pos('|', S);
    If P = 0 Then
      Begin
      NameAt := '';
      Exit;
      End;
    S := Copy(S, P + 1, 255);
    Dec(Idx);
    End;
  P := Pos('|', S);
  If P > 0 Then
    S := Copy(S, 1, P - 1);
  NameAt := S;
  End;


Function NameCount(Const Names: ShortString): Integer;
  Var
    I, N: Integer;
  Begin
  N := 1;
  For I := 1 To Length(Names) Do
    If Names[I] = '|' Then
      Inc(N);
  NameCount := N;
  End;


Function ChoiceValue(Const R: CfgFieldRec): LongInt;
  Begin
  If R.Size = 1 Then
    ChoiceValue := Byte(R.P^)
  Else
    ChoiceValue := Word(R.P^);
  End;


Function NumberOf(Const R: CfgFieldRec): Int64;
  Var
    L: LongInt;
  Begin
  Case R.Size Of
    1: If R.Min < 0 Then L := ShortInt(R.P^) Else L := Byte(R.P^);
    2: If R.Min < 0 Then L := SmallInt(R.P^) Else L := Word(R.P^);
  Else L := LongInt(R.P^);
  End;
  If (R.Kind = fkHex) And (R.Size = 4) Then
    NumberOf := Cardinal(L)
  Else
    NumberOf := L;
  End;


Procedure TBridge.Reload(I: Integer);
  Var
    R: ^CfgFieldRec;
  Begin
  R := @Form^.F[I];
  Case R^.Kind Of
    fkYesNo: TF.Fields[I - 1].Value := Ord(Boolean(R^.P^));
    fkText, fkAction: ;
    fkChoice: TF.Fields[I - 1].Value := ChoiceValue(R^);
    fkNumber, fkHex: TF.Fields[I - 1].Value := NumberOf(R^);
    fkChar: TF.Fields[I - 1].Text := CfgToUi(Char(R^.P^));
  Else
    TF.Fields[I - 1].Text := CfgToUi(PShortStr(R^.P)^);
  End;
  End;


Procedure TBridge.Commit(I: Integer);
  Var
    R: ^CfgFieldRec;
    V: Int64;
    S: ShortString;
  Begin
  R := @Form^.F[I];
  V := TF.Fields[I - 1].Value;
  Case R^.Kind Of
    fkYesNo: Boolean(R^.P^) := V <> 0;
    fkText, fkAction: ;
    fkChoice: If R^.Size = 1 Then Byte(R^.P^) := V Else Word(R^.P^) := V;
    fkNumber, fkHex:
      Case R^.Size Of
        1: If R^.Min < 0 Then ShortInt(R^.P^) := V Else Byte(R^.P^) := V;
        2: If R^.Min < 0 Then SmallInt(R^.P^) := V Else Word(R^.P^) := V;
      Else LongInt(R^.P^) := LongInt(V);
      End;
    fkChar:
      Begin
      S := CfgFromUi(TF.Fields[I - 1].Text);
      If S = '' Then Char(R^.P^) := ' ' Else Char(R^.P^) := S[1];
      End;
  Else
    Begin
    S := Copy(CfgFromUi(TF.Fields[I - 1].Text), 1, R^.Size);
    If R^.Kind <> fkString Then
      S := FixPath(S, R^.Kind = fkDir);
    PShortStr(R^.P)^ := Copy(S, 1, R^.Size);
    End;
  End;
  End;


Procedure TBridge.ReloadAll;
  Var
    I: Integer;
  Begin
  For I := 1 To Form^.Count Do
    Reload(I);
  End;


Procedure TBridge.CommitAll;
  Var
    I: Integer;
  Begin
  For I := 1 To Form^.Count Do
    Commit(I);
  End;


Procedure TBridge.Pick(F: TTuiForm; Index: Integer);
  Var
    R: ^CfgFieldRec;
  Begin
  R := @Form^.F[Index + 1];
  If Not Assigned(R^.Proc) Then
    Exit;
  CommitAll;
  R^.Proc(R^.ProcData, R^.ProcTitle);
  ReloadAll;
  End;


Procedure TBridge.Left(F: TTuiForm; Index: Integer);
  Var
    R: ^CfgFieldRec;
  Begin
  R := @Form^.F[Index + 1];
  If Not Assigned(R^.LeaveProc) Then
    Exit;
  CommitAll;
  R^.LeaveProc(R^.LeaveData, '');
  ReloadAll;
  End;


Constructor CfgFormObj.Init(ATitle: ShortString);
  Begin
  If (Length(ATitle) > 2) And (ATitle[1] = '[') And (ATitle[Length(ATitle)] = ']') Then
    ATitle := Copy(ATitle, 2, Length(ATitle) - 2);     {old style "[ Title ]"}
  While (ATitle <> '') And (ATitle[1] = ' ') Do
    Delete(ATitle, 1, 1);
  While (ATitle <> '') And (ATitle[Length(ATitle)] = ' ') Do
    Delete(ATitle, Length(ATitle), 1);
  Title := ATitle;
  Count := 0;
  WinW := 0;
  WinH := 0;
  NRow := 0;
  NCol := 0;
  NFRow := 0;
  NFCol := 0;
  NVis := 0;
  NFilter := '';
  NZero := 0;
  NReadOnly := False;
  NHidden := False;
  End;


Procedure CfgFormObj.Window(X1, Y1, X2, Y2: Integer);
  Begin
  WinW := X2 - X1 + 1;
  WinH := Y2 - Y1 + 1;
  End;


Procedure CfgFormObj.At(Row, Col, FRow, FCol: Integer);
  Begin
  NRow := Row;
  NCol := Col;
  NFRow := FRow;
  NFCol := FCol;
  End;


Procedure CfgFormObj.Show(Width: Byte);
  Begin
  NVis := Width;
  End;


Procedure CfgFormObj.ReadOnly;
  Begin
  NReadOnly := True;
  End;


Procedure CfgFormObj.Hidden;
  Begin
  NHidden := True;
  End;


Procedure CfgFormObj.ZeroPad(Width: Byte);
  Begin
  NZero := Width;
  End;


Procedure CfgFormObj.Filter(Chars: ShortString);
  Begin
  NFilter := Chars;
  End;


Procedure CfgFormObj.OnLeave(Proc: CfgProc; Data: Pointer);
  Begin
  If Count = 0 Then
    Exit;
  F[Count].LeaveProc := Proc;
  F[Count].LeaveData := Data;
  End;


Procedure CfgFormObj.OnF2(Proc: CfgProc; Data: Pointer; ProcTitle: ShortString);
  Begin
  If Count = 0 Then
    Exit;
  F[Count].Proc := Proc;
  F[Count].ProcData := Data;
  F[Count].ProcTitle := ProcTitle;
  End;


Procedure CfgFormObj.Add(K: CfgFieldKind; ALab: ShortString; Var V; ASize: Byte;
  AMin, AMax: LongInt; AHint: ShortString);
  Begin
  If Count >= MaxCfgFields Then
    Exit;
  Inc(Count);
  F[Count].Kind := K;
  F[Count].Lab := ALab;
  F[Count].Hint := AHint;
  F[Count].P := @V;
  F[Count].Size := ASize;
  F[Count].Min := AMin;
  F[Count].Max := AMax;
  F[Count].Row := NRow;
  F[Count].Col := NCol;
  F[Count].FRow := NFRow;
  F[Count].FCol := NFCol;
  F[Count].Vis := NVis;
  F[Count].Filter := NFilter;
  F[Count].Zero := NZero;
  NZero := 0;
  F[Count].ReadOnly := NReadOnly;
  NReadOnly := False;
  F[Count].Hidden := NHidden;
  NHidden := False;
  F[Count].Proc := Nil;
  F[Count].ProcData := Nil;
  F[Count].LeaveProc := Nil;
  F[Count].LeaveData := Nil;
  NRow := 0;
  NVis := 0;
  NFilter := '';
  End;


Procedure CfgFormObj.AddString(Lab: ShortString; Var V; MaxLen: Byte; Hint: ShortString);
  Begin
  Add(fkString, Lab, V, MaxLen, 0, 0, Hint);
  End;


Procedure CfgFormObj.AddDir(Lab: ShortString; Var V; MaxLen: Byte; Hint: ShortString);
  Begin
  Add(fkDir, Lab, V, MaxLen, 0, 0, Hint);
  End;


Procedure CfgFormObj.AddFile(Lab: ShortString; Var V; MaxLen: Byte; Hint: ShortString);
  Begin
  Add(fkFile, Lab, V, MaxLen, 0, 0, Hint);
  End;


Procedure CfgFormObj.AddNumber(Lab: ShortString; Var V; Size: Byte; Min, Max: LongInt;
  Hint: ShortString);
  Begin
  Add(fkNumber, Lab, V, Size, Min, Max, Hint);
  End;


Procedure CfgFormObj.AddHex(Lab: ShortString; Var V; Size: Byte; Hint: ShortString);
  Begin
  Add(fkHex, Lab, V, Size, 0, 0, Hint);
  End;


Procedure CfgFormObj.AddChar(Lab: ShortString; Var V; Hint: ShortString);
  Begin
  Add(fkChar, Lab, V, 1, 0, 0, Hint);
  End;


Procedure CfgFormObj.AddYesNo(Lab: ShortString; Var V: Boolean; Hint: ShortString);
  Begin
  Add(fkYesNo, Lab, V, 1, 0, 1, Hint);
  End;


Procedure CfgFormObj.AddText(Text: ShortString);
  Var
    Dummy: Byte;
  Begin
  Add(fkText, Text, Dummy, 0, 0, 0, '');
  End;


Procedure CfgFormObj.AddChoice(Lab: ShortString; Var V; Size: Byte; First: LongInt;
  Names: ShortString; Hint: ShortString);
  Begin
  Add(fkChoice, Lab, V, Size, First, First + NameCount(Names) - 1, Hint);
  F[Count].Names := Names;
  End;


Procedure CfgFormObj.AddAction(Caption: ShortString; Proc: CfgProc; Data: Pointer;
  ProcTitle: ShortString; Hint: ShortString);
  Var
    Dummy: Byte;
  Begin
  Add(fkAction, Caption, Dummy, 0, 0, 0, Hint);
  F[Count].Proc := Proc;
  F[Count].ProcData := Data;
  F[Count].ProcTitle := ProcTitle;
  End;


Function CfgFormObj.Execute: Boolean;
  Var
    TF: TTuiForm;
    Br: TBridge;
    I, J, N, Idx, W, Wd: Integer;
    Names: Array Of String;
    Absolute: Boolean;
    Hnt: String;
    A, B: String;
  Begin
  Execute := False;
  If Count = 0 Then
    Exit;
  TF := TTuiForm.Create(CfgToUi(Title));
  Br := TBridge.Create;
  Br.Form := @Self;
  Br.TF := TF;
  Try
    For I := 1 To Count Do
      Begin
      Hnt := CfgToUi(F[I].Hint);
      Case F[I].Kind Of
        fkString, fkDir, fkFile: Idx := TF.AddString(CfgToUi(F[I].Lab), CfgToUi(PShortStr(F[I].P)^), F[I].Size, Hnt);
        fkNumber: Idx := TF.AddNumber(CfgToUi(F[I].Lab), NumberOf(F[I]), F[I].Min, F[I].Max, Hnt);
        fkHex: Idx := TF.AddHex(CfgToUi(F[I].Lab), NumberOf(F[I]), F[I].Size * 2, Hnt);
        fkChar: Idx := TF.AddChar(CfgToUi(F[I].Lab), CfgToUi(Char(F[I].P^)), Hnt);
        fkYesNo: Idx := TF.AddYesNo(CfgToUi(F[I].Lab), Boolean(F[I].P^), Hnt);
        fkText: Idx := TF.AddLabel(CfgToUi(F[I].Lab));
        fkChoice:
          Begin
          N := NameCount(F[I].Names);
          SetLength(Names, N);
          For J := 0 To N - 1 Do
            Names[J] := CfgToUi(NameAt(F[I].Names, J));
          Idx := TF.AddChoice(CfgToUi(F[I].Lab), Names, ChoiceValue(F[I]), F[I].Min, Hnt);
          End;
        fkAction: Idx := TF.AddButton(CfgToUi(F[I].Lab), @Br.Pick, Hnt);
      Else
        Idx := TF.AddLabel('');
      End;
      If F[I].Kind In [fkNumber] Then
        TF.Fields[Idx].Digits := F[I].Zero;
      If F[I].Vis > 0 Then
        TF.Fields[Idx].Width := F[I].Vis;
      If F[I].Filter <> '' Then
        TF.Fields[Idx].Filter := CfgToUi(F[I].Filter);
      If F[I].ReadOnly Then
        TF.Fields[Idx].ReadOnly := True;
      If F[I].Hidden Then
        TF.Fields[Idx].Hidden := True;
      If Assigned(F[I].Proc) And (F[I].Kind <> fkAction) Then
        TF.Fields[Idx].OnPick := @Br.Pick;
      If Assigned(F[I].LeaveProc) Then
        TF.Fields[Idx].OnLeave := @Br.Left;
      End;
    Absolute := (WinW > 0) And (F[1].Row > 0);
    If Absolute Then
      Begin
      W := WinW;
      For I := 1 To Count Do
        Begin
        If F[I].Kind = fkText Then
          J := F[I].Col + Length(F[I].Lab) + 2
        Else If F[I].Kind = fkAction Then
          J := F[I].Col + Length(F[I].Lab) + 6
        Else If F[I].FCol > 0 Then
          Begin
          Wd := F[I].Vis;
          If Wd = 0 Then
            Begin
            If F[I].Kind In [fkNumber, fkHex] Then Wd := 12
            Else If F[I].Kind = fkChoice Then Wd := 14
            Else If F[I].Kind = fkYesNo Then Wd := 4
            Else If F[I].Kind = fkChar Then Wd := 3
            Else Wd := F[I].Size;
            If Wd > 44 Then Wd := 44;
            End;
          J := F[I].FCol + Wd + 2;
          End
        Else
          J := 0;
        If J > W Then
          W := J;
        End;
      If W > CfgScreen.Cols Then
        W := CfgScreen.Cols;
      TF.WinW := W;
      For I := 1 To Count Do              {a string field that would go past the window is shown shorter (it scrolls)}
        If (F[I].FCol > 0) And (F[I].Kind In [fkString, fkDir, fkFile]) Then
          Begin
          Wd := W - F[I].FCol - 2;
          If Wd < 4 Then Wd := 4;
          If F[I].Vis > 0 Then
            Begin
            If Wd < F[I].Vis Then
              TF.Fields[I - 1].Width := Wd;
            End
          Else If Wd < F[I].Size Then
            TF.Fields[I - 1].Width := Wd;
          End;
      For I := 1 To Count Do
        If F[I].Row > 0 Then
          Begin
          J := F[I].FRow;
          If J = 0 Then J := F[I].Row;
          Wd := F[I].FCol;
          If (Wd > 0) And (Wd > F[I].Col) And (F[I].Kind <> fkText) And (Length(F[I].Lab) + 1 > Wd - F[I].Col) Then
            Wd := F[I].Col + Length(F[I].Lab) + 1;   {a column between a long prompt and its field (mktui cuts a prompt where the field begins)}
          TF.Place(I - 1, F[I].Row, F[I].Col, J, Wd);
          End;
      End;
    If TF.Run(CfgUi) Then
      Begin
      Br.CommitAll;
      Execute := True;
      End;
  Finally
    Br.Free;
    TF.Free;
  End;
  End;


End.
