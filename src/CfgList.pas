{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit CfgList;   {Numbered lists of things to edit (languages, areas, addresses ...)}

{$I Tui.Def}

{ The lists over mktui (TuiList).  The items of the facade are 1..Count, those of mktui 0..Count-1. }

Interface

Type
  CfgItemStr = Function(Item: Word): ShortString;
  CfgItemEdit = Procedure(Item: Word);
  CfgNavFn = Function(Cur: Word; Forward: Boolean): Word;
  CfgMarks = Array[1..32] Of Boolean;
  CfgBigMarks = Array[1..500] Of Boolean;

Procedure RunList(Title: ShortString; Count: Word; Width: Byte; GetStr: CfgItemStr;
  Edit: CfgItemEdit);
Procedure ShowText(Title: ShortString; Text: AnsiString);
  {A window with a few lines of text (separated by #13)}
Function RunPick(Title: ShortString; Count: Word; Width: Byte; GetStr: CfgItemStr;
  Var Chosen: Word): Boolean;
  {One item of 1..Count; Chosen is the item the bar starts on and gets the choice.  True when one was chosen.}
Function RunPickNav(Title: ShortString; Count: Word; Width: Byte; GetStr: CfgItemStr;
  Var Chosen: Word; Nav: CfgNavFn): Boolean;
  {Like RunPick; Tab and Shift-Tab call Nav(current item, forward) and move the bar there}
Function RunChecks(Title: ShortString; Names: ShortString; Var Marked: CfgMarks): Boolean;
  {Names: the choices separated by '|'.  True when OK was chosen.}
Function RunMarkList(Title: ShortString; Count: Word; Width: Byte; GetStr: CfgItemStr;
  Var Marked: CfgBigMarks): Boolean;
  {Items 1..Count (at most 500) with a mark each.  True when OK was chosen (Marked then holds the result).}

Implementation

Uses SysUtils, TuiList, CfgTui;

Type
  TBridge = Class
    Get: CfgItemStr;
    Edit: CfgItemEdit;
    Nav: CfgNavFn;
    Function  Text(Index: Integer): String;
    Procedure Activate(Index: Integer);
    Function  GoTo_(Index: Integer; Forward: Boolean): Integer;
    End;


Function TBridge.Text(Index: Integer): String;
  Begin
  Text := CfgToUi(Get(Index + 1));
  End;


Procedure TBridge.Activate(Index: Integer);
  Begin
  Edit(Index + 1);
  End;


Function TBridge.GoTo_(Index: Integer; Forward: Boolean): Integer;
  Var
    N: Word;
  Begin
  N := Nav(Index + 1, Forward);
  If N >= 1 Then GoTo_ := N - 1 Else GoTo_ := Index;
  End;


Procedure RunList(Title: ShortString; Count: Word; Width: Byte; GetStr: CfgItemStr;
  Edit: CfgItemEdit);
  Var
    B: TBridge;
  Begin
  If Count = 0 Then
    Exit;
  B := TBridge.Create;
  Try
    B.Get := GetStr;
    B.Edit := Edit;
    TuiRunList(CfgUi, CfgToUi(Title), Count, @B.Text, @B.Activate);
  Finally
    B.Free;
  End;
  End;


Function RunPickNav(Title: ShortString; Count: Word; Width: Byte; GetStr: CfgItemStr;
  Var Chosen: Word; Nav: CfgNavFn): Boolean;
  Var
    B: TBridge;
    L: TTuiList;
  Begin
  RunPickNav := False;
  If Count = 0 Then
    Exit;
  B := TBridge.Create;
  L := TTuiList.Create(CfgToUi(Title), lmPick, Count, @B.Text);
  Try
    B.Get := GetStr;
    If Nav <> Nil Then
      Begin
      B.Nav := Nav;
      L.OnNav := @B.GoTo_;
      End;
    L.Width := Width;
    If (Chosen >= 1) And (Chosen <= Count) Then
      L.Sel := Chosen - 1;
    If L.Run(CfgUi) Then
      Begin
      Chosen := L.Sel + 1;
      RunPickNav := True;
      End;
  Finally
    L.Free;
    B.Free;
  End;
  End;


Function RunPick(Title: ShortString; Count: Word; Width: Byte; GetStr: CfgItemStr;
  Var Chosen: Word): Boolean;
  Begin
  RunPick := RunPickNav(Title, Count, Width, GetStr, Chosen, Nil);
  End;


Function RunMarkList(Title: ShortString; Count: Word; Width: Byte; GetStr: CfgItemStr;
  Var Marked: CfgBigMarks): Boolean;
  Var
    B: TBridge;
    M: Array Of Boolean;
    I: Integer;
  Begin
  RunMarkList := False;
  If (Count = 0) Or (Count > 500) Then
    Exit;
  B := TBridge.Create;
  Try
    B.Get := GetStr;
    SetLength(M, Count);
    For I := 0 To Count - 1 Do
      M[I] := Marked[I + 1];
    If TuiMarkList(CfgUi, CfgToUi(Title), Count, @B.Text, M) Then
      Begin
      For I := 0 To Count - 1 Do
        Marked[I + 1] := M[I];
      RunMarkList := True;
      End;
  Finally
    B.Free;
  End;
  End;


Function RunChecks(Title: ShortString; Names: ShortString; Var Marked: CfgMarks): Boolean;
  Var
    Part: Array Of String;
    M: Array Of Boolean;
    S: ShortString;
    N, I, P: Integer;
  Begin
  RunChecks := False;
  S := Names;
  N := 0;
  While (S <> '') And (N < 32) Do
    Begin
    P := Pos('|', S);
    Inc(N);
    SetLength(Part, N);
    If P = 0 Then
      Begin
      Part[N - 1] := CfgToUi(S);
      S := '';
      End
    Else
      Begin
      Part[N - 1] := CfgToUi(Copy(S, 1, P - 1));
      S := Copy(S, P + 1, 255);
      End;
    End;
  If N = 0 Then
    Exit;
  SetLength(M, N);
  For I := 0 To N - 1 Do
    M[I] := Marked[I + 1];
  If TuiChecks(CfgUi, CfgToUi(Title), Part, M) Then
    Begin
    For I := 0 To N - 1 Do
      Marked[I + 1] := M[I];
    RunChecks := True;
    End;
  End;


Procedure ShowText(Title: ShortString; Text: AnsiString);
  Var
    Lines: Array Of String;
    N, I, Start: Integer;
  Begin
  N := 0;
  Start := 1;
  For I := 1 To Length(Text) + 1 Do
    If (I > Length(Text)) Or (Text[I] = #13) Then
      Begin
      Inc(N);
      SetLength(Lines, N);
      Lines[N - 1] := CfgToUi(Copy(Text, Start, I - Start));
      Start := I + 1;
      End;
  CfgUi.ShowText(CfgToUi(Title), Lines);
  End;


End.
