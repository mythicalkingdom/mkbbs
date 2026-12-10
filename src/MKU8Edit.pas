{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKU8Edit;   {mkdraw8: the editor: a grid, a cursor, a pen, undo, files (MKDRAW8-PLAN.md, phase 2)}

{$MODE OBJFPC}
{$H+}

{
     Phase 2 of the plan: typing, moving, deleting, insert and overwrite, paste, mouse, the colour of the pen (foreground, background, bold, underline), undo and redo, new, open, save, save as
     and leaving with a question.  The block tools come in phase 3.  Everything that changes the grid first takes a snapshot of it (the grid is small): Undo and Redo go back and forth
     through the snapshots; typing a row of characters is one step.
}

Interface

Uses MKU8Cell, MKU8Key, MKU8Scr, MKU8Ui;

Const
  MaxUndo = 100;

Type
  TU8Editor = Class
    G: TU8Grid;
    S: TU8Screen;
    Ui: TU8Ui;
    Name: String;
    Modified: Boolean;
    CX, CY: Integer;                                     {the cursor: the left half of a wide character, never its right half}
    PenFg, PenBg: TU8Colour;
    PenFl: Byte;
    Insert: Boolean;
    Done: Boolean;
    Msg: String;
    Constructor Create(AGrid: TU8Grid; AScreen: TU8Screen);
    Destructor Destroy; Override;
    Procedure Compose;                                   {the base layer: the canvas, the key line and the status line}
    Procedure HandleKey(Const K: TU8Key);
    Procedure Run;                                       {until the user leaves}
    Function  OpenFile(Const FName: String): Boolean;
    Procedure NewFile;
    Function  SaveFile: Boolean;
    Function  SaveFileAs: Boolean;
    Function  QuitOk: Boolean;                           {changes are saved or thrown away: the program may end}
    Procedure Undo;
    Procedure Redo;
    Procedure TypeText(Const T: String);                 {as typed (also a paste without escape sequences)}
    Procedure Command(Cmd: Integer);
    Private
    Undos, Redos: Array Of TU8Grid;
    LastTyping: Boolean;
    Procedure Push(Typing: Boolean);
    Procedure ClearHistory;
    Procedure Norm;
    Procedure MoveRight;
    Procedure MoveLeft;
    Procedure TypeChar(U: LongWord);
    Procedure DeleteAt;
    Procedure DoPaste(Const T: String);
    Procedure PickPen;
    Procedure MenuKey;
    Procedure Help;
    Procedure SetMsg(Const M: String);
    End;

Const
  cmNew = 1; cmOpen = 2; cmSave = 3; cmSaveAs = 4; cmQuit = 5; cmUndo = 6; cmRedo = 7;
  cmFg = 8; cmBg = 9; cmSwap = 10; cmBold = 11; cmUnder = 12; cmPick = 13; cmInsert = 14; cmHelp = 15;
  cmInsRow = 16; cmDelRow = 17; cmRedraw = 18; cmClearRow = 19;


Implementation

Uses SysUtils, MKFile, MKU8File;

Constructor TU8Editor.Create(AGrid: TU8Grid; AScreen: TU8Screen);
  Begin
  Inherited Create;
  G := AGrid;
  S := AScreen;
  Ui := TU8Ui.Create(S, @Compose);
  Name := '';
  Modified := False;
  CX := 0;
  CY := 0;
  PenFg := 0;
  PenBg := 0;
  PenFl := 0;
  Insert := False;
  Done := False;
  Msg := '';
  LastTyping := False;
  End;


Destructor TU8Editor.Destroy;
  Begin
  ClearHistory;
  Ui.Free;
  Inherited Destroy;
  End;


Procedure TU8Editor.SetMsg(Const M: String);
  Begin
  Msg := M;
  End;


Procedure TU8Editor.ClearHistory;
  Var
    I: Integer;
  Begin
  For I := 0 To High(Undos) Do Undos[I].Free;
  For I := 0 To High(Redos) Do Redos[I].Free;
  SetLength(Undos, 0);
  SetLength(Redos, 0);
  LastTyping := False;
  End;


Procedure TU8Editor.Push(Typing: Boolean);
  Var
    T: TU8Grid;
    I: Integer;
  Begin
  Modified := True;
  If Typing And LastTyping And (Length(Undos) > 0) Then
    Exit;
  LastTyping := Typing;
  T := TU8Grid.Create(G.W, G.H);
  T.TakeFrom(G);
  SetLength(Undos, Length(Undos) + 1);
  Undos[High(Undos)] := T;
  If Length(Undos) > MaxUndo Then
    Begin
    Undos[0].Free;
    For I := 1 To High(Undos) Do
      Undos[I - 1] := Undos[I];
    SetLength(Undos, Length(Undos) - 1);
    End;
  For I := 0 To High(Redos) Do
    Redos[I].Free;
  SetLength(Redos, 0);
  End;


Procedure TU8Editor.Undo;
  Var
    T: TU8Grid;
  Begin
  LastTyping := False;
  If Length(Undos) = 0 Then
    Begin
    SetMsg('nothing to undo');
    Exit;
    End;
  T := TU8Grid.Create(G.W, G.H);
  T.TakeFrom(G);
  SetLength(Redos, Length(Redos) + 1);
  Redos[High(Redos)] := T;
  G.TakeFrom(Undos[High(Undos)]);
  Undos[High(Undos)].Free;
  SetLength(Undos, Length(Undos) - 1);
  Modified := True;
  Norm;
  SetMsg('undone');
  End;


Procedure TU8Editor.Redo;
  Var
    T: TU8Grid;
  Begin
  LastTyping := False;
  If Length(Redos) = 0 Then
    Begin
    SetMsg('nothing to redo');
    Exit;
    End;
  T := TU8Grid.Create(G.W, G.H);
  T.TakeFrom(G);
  SetLength(Undos, Length(Undos) + 1);
  Undos[High(Undos)] := T;
  G.TakeFrom(Redos[High(Redos)]);
  Redos[High(Redos)].Free;
  SetLength(Redos, Length(Redos) - 1);
  Modified := True;
  Norm;
  SetMsg('redone');
  End;


Procedure TU8Editor.Norm;
  Begin
  If CX < 0 Then CX := 0;
  If CX >= G.W Then CX := G.W - 1;
  If CY < 0 Then CY := 0;
  If CY >= G.H Then CY := G.H - 1;
  If (G.At(CX, CY)^.Width = 0) And (CX > 0) Then
    Dec(CX);
  End;


Procedure TU8Editor.MoveRight;
  Begin
  If G.At(CX, CY)^.Width = 2 Then
    Inc(CX, 2)
  Else
    Inc(CX);
  Norm;
  End;


Procedure TU8Editor.MoveLeft;
  Begin
  Dec(CX);
  Norm;
  End;


Procedure TU8Editor.TypeChar(U: LongWord);
  Var
    Wd: Integer;
  Begin
  Wd := CharWidth(U);
  If (U < 32) Or ((U >= $7F) And (U < $A0)) Then
    Exit;
  If Wd = 0 Then
    Begin
    If CX > 0 Then
      Begin
      If (CX = G.W - 1) And (G.At(CX, CY)^.Ch <> 0) Then
        G.AddMark(CX, CY, U)                         {at the last column the cursor stays on the character}
      Else
        G.AddMark(CX - 1, CY, U);
      End;
    Exit;
    End;
  If CX + Wd > G.W Then
    Begin
    SetMsg('a wide character does not fit here');
    Exit;
    End;
  If Insert Then
    G.ShiftRow(CY, CX, Wd);
  G.Put(CX, CY, U, PenFg, PenBg, PenFl);
  If CX + Wd <= G.W - 1 Then
    Inc(CX, Wd);
  End;


Procedure TU8Editor.TypeText(Const T: String);
  Var
    I: Integer;
  Begin
  Push(True);
  I := 1;
  While I <= Length(T) Do
    TypeChar(U8Decode(T, I));
  End;


Procedure TU8Editor.DeleteAt;
  Var
    Wd: Integer;
  Begin
  Push(False);
  Wd := G.At(CX, CY)^.Width;
  If Wd < 1 Then Wd := 1;
  If Insert Then
    G.ShiftRow(CY, CX, -Wd)
  Else
    G.EraseCell(CX, CY, PenBg);
  End;


Procedure TU8Editor.DoPaste(Const T: String);
  Var
    Tmp: TU8Grid;
    Info: TU8LoadInfo;
    I: Integer;
    U: LongWord;
    Prev: LongWord;
  Begin
  Push(False);
  If Pos(#27, T) > 0 Then
    Begin                                           {coloured text (a .utf): its cells, from the cursor}
    Tmp := TU8Grid.Create(G.W - CX, G.H - CY);
    FillChar(Info, SizeOf(Info), 0);
    U8Load(Tmp, T, Info);
    G.CopyFrom(Tmp, 0, 0, Tmp.W, Info.RowsUsed, CX, CY);
    G.Repair(CY);
    Tmp.Free;
    If Info.Cut > 0 Then
      SetMsg('the paste was cut at the edge');
    Exit;
    End;
  I := 1;
  Prev := 0;
  While I <= Length(T) Do
    Begin
    U := U8Decode(T, I);
    If (U = 10) And (Prev = 13) Then
      Begin
      Prev := U;
      Continue;
      End;
    Prev := U;
    If (U = 13) Or (U = 10) Then
      Begin
      CX := 0;
      If CY < G.H - 1 Then Inc(CY);
      End
    Else If U = 9 Then
      Begin
      Repeat
        TypeChar(32);
      Until (CX Mod 8 = 0) Or (CX >= G.W - 1);
      End
    Else
      TypeChar(U);
    End;
  End;


Procedure TU8Editor.PickPen;
  Var
    C: PU8Cell;
  Begin
  C := G.At(CX, CY);
  PenFg := C^.Fg;
  PenBg := C^.Bg;
  PenFl := C^.Flags;
  SetMsg('pen: the colours of the cell');
  End;


{ ------------------------------------------------------------------ the screen }

Procedure TU8Editor.Compose;
  Var
    Hint, St, Code: String;
    PX: Integer;
    C: PU8Cell;
    Fg, Bg: TU8Colour;
  Begin
  S.Clear;
  S.ShowGrid(G, 0, 0, 0, 0, G.W, G.H);
  Fg := U8Index(0);
  Bg := U8Index(7);
  S.PutText(0, G.H, StringOfChar(' ', S.Cols), Fg, Bg, 0);
  If Msg <> '' Then
    S.PutText(1, G.H, Msg, U8Index(1), Bg, cfBold)
  Else
    Begin
    Hint := 'F1 help  F2 fg  F3 bg  F4 swap  F5 bold  F6 under  Ins mode  Ctrl-S save  Esc menu';
    S.PutText(1, G.H, Hint, Fg, Bg, 0);
    End;
  S.PutText(0, G.H + 1, StringOfChar(' ', S.Cols), U8Index(15), U8Index(0), 0);
  C := G.At(CX, CY);
  If C^.Ch = 0 Then
    Code := '0020'
  Else
    Code := IntToHex(C^.Ch, 4);
  If Name = '' Then
    St := ' (new)'
  Else
    St := ' ' + ExtractFileName(Name);
  If Modified Then
    St := St + '*';
  St := St + '   ' + IntToStr(CX + 1) + ',' + IntToStr(CY + 1) + '   U+' + Code;
  If Insert Then
    St := St + '   INS'
  Else
    St := St + '   OVR';
  S.PutText(0, G.H + 1, St, U8Index(15), U8Index(0), 0);
  PX := S.Cols - 12;
  If PX > Length(St) + 2 Then
    Begin
    S.PutText(PX, G.H + 1, 'pen ', U8Index(15), U8Index(0), 0);
    S.PutText(PX + 4, G.H + 1, ' Aa ', PenFg, PenBg, PenFl);
    End;
  S.SetCursor(CX, CY, True);
  End;


{ ------------------------------------------------------------------ keys }

Procedure TU8Editor.Help;
  Begin
  Ui.ShowText('mkdraw8: keys', [
    'arrows, Home, End, PgUp, PgDn, Tab   move the cursor (the mouse too)',
    'any character                        type it in the pen colours (Ins: insert / overwrite)',
    'Backspace, Delete                    clear a cell (in insert mode: close the gap)',
    'Enter                                start of the next row',
    'Alt-V, Alt-Y                         insert a row, delete a row',
    'F2, F3                               colour of the pen: foreground, background',
    'F4, F5, F6                           swap foreground and background, bold, underline',
    'F7 or Alt-U                          take the colours of the cell under the cursor',
    'Ctrl-Z, Ctrl-Y                       undo, redo',
    'Ctrl-N, Ctrl-O, Ctrl-S, Alt-S        new, open, save, save as',
    'Ctrl-Q                               leave',
    'Ctrl-L                               draw the screen again',
    'Esc                                  the menu of all of them',
    '',
    'any key closes this page']);
  End;


Procedure TU8Editor.MenuKey;
  Var
    N: Integer;
  Begin
  N := Ui.Menu('mkdraw8', [
    'New                   Ctrl-N',
    'Open                  Ctrl-O',
    'Save                  Ctrl-S',
    'Save as               Alt-S',
    'Undo                  Ctrl-Z',
    'Redo                  Ctrl-Y',
    'Foreground colour     F2',
    'Background colour     F3',
    'Swap the colours      F4',
    'Bold                  F5',
    'Underline             F6',
    'Colours of the cell   F7',
    'Insert / overwrite    Ins',
    'Insert a row          Alt-V',
    'Delete a row          Alt-Y',
    'Clear the row',
    'Draw the screen again Ctrl-L',
    'Help                  F1',
    'Quit                  Ctrl-Q'], 0);
  Case N Of
    0: Command(cmNew);
    1: Command(cmOpen);
    2: Command(cmSave);
    3: Command(cmSaveAs);
    4: Command(cmUndo);
    5: Command(cmRedo);
    6: Command(cmFg);
    7: Command(cmBg);
    8: Command(cmSwap);
    9: Command(cmBold);
    10: Command(cmUnder);
    11: Command(cmPick);
    12: Command(cmInsert);
    13: Command(cmInsRow);
    14: Command(cmDelRow);
    15: Command(cmClearRow);
    16: Command(cmRedraw);
    17: Command(cmHelp);
    18: Command(cmQuit);
  End;
  End;


Procedure TU8Editor.Command(Cmd: Integer);
  Var
    C: TU8Colour;
    X: Integer;
    FN: String;
  Begin
  LastTyping := False;
  Case Cmd Of
    cmNew: NewFile;
    cmOpen:
      Begin
      If Modified Then
        If Ui.Ask('Throw away the changes? (Y/N)', 'YN') <> 'Y' Then
          Exit;
      FN := Name;
      If Ui.Input('Open', FN, 200) And (FN <> '') Then
        OpenFile(FN);
      End;
    cmSave: SaveFile;
    cmSaveAs: SaveFileAs;
    cmQuit: If QuitOk Then Done := True;
    cmUndo: Undo;
    cmRedo: Redo;
    cmFg:
      Begin
      C := PenFg;
      If Ui.PickColour('Foreground colour', C) Then PenFg := C;
      End;
    cmBg:
      Begin
      C := PenBg;
      If Ui.PickColour('Background colour', C) Then PenBg := C;
      End;
    cmSwap:
      Begin
      C := PenFg;
      PenFg := PenBg;
      PenBg := C;
      End;
    cmBold: PenFl := PenFl Xor cfBold;
    cmUnder: PenFl := PenFl Xor cfUnderline;
    cmPick: PickPen;
    cmInsert: Insert := Not Insert;
    cmHelp: Help;
    cmInsRow:
      Begin
      Push(False);
      G.InsertRow(CY);
      End;
    cmDelRow:
      Begin
      Push(False);
      G.DeleteRow(CY);
      End;
    cmClearRow:
      Begin
      Push(False);
      For X := 0 To G.W - 1 Do
        G.EraseCell(X, CY, 0);
      End;
    cmRedraw: S.Invalidate;
  End;
  End;


Procedure TU8Editor.HandleKey(Const K: TU8Key);
  Var
    X: Integer;
    C: PU8Cell;
  Begin
  If K.Kind <> kkResize Then
    Msg := '';
  Case K.Kind Of
    kkChar:
      Begin
      If K.Mods And kmCtrl <> 0 Then
        Begin
        Case K.Ch Of
          Ord('s'): Command(cmSave);
          Ord('q'): Command(cmQuit);
          Ord('o'): Command(cmOpen);
          Ord('n'): Command(cmNew);
          Ord('z'): Command(cmUndo);
          Ord('y'): Command(cmRedo);
          Ord('l'): Command(cmRedraw);
        End;
        End
      Else If K.Mods And kmAlt <> 0 Then
        Begin
        Case K.Ch Of
          Ord('u'): Command(cmPick);
          Ord('v'): Command(cmInsRow);
          Ord('y'): Command(cmDelRow);
          Ord('s'): Command(cmSaveAs);
        End;
        End
      Else
        Begin
        Push(True);
        TypeChar(K.Ch);
        End;
      End;
    kkKey:
      Begin
      If K.Code <> kBack Then
        If Not (K.Code In [kDel]) Then
          LastTyping := False;
      Case K.Code Of
        kUp: Begin Dec(CY); Norm; End;
        kDown: Begin Inc(CY); Norm; End;
        kLeft: MoveLeft;
        kRight: MoveRight;
        kHome: Begin CX := 0; Norm; End;
        kEnd:
          Begin
          X := G.W - 1;
          While (X >= 0) And G.IsBlank(G.At(X, CY)^) Do
            Dec(X);
          If X < 0 Then
            CX := 0
          Else
            Begin
            If G.At(X, CY)^.Width = 0 Then Dec(X);
            CX := X + G.At(X, CY)^.Width;
            End;
          Norm;
          End;
        kPgUp: Begin Dec(CY, 8); Norm; End;
        kPgDn: Begin Inc(CY, 8); Norm; End;
        kTab: Begin CX := (CX Div 8 + 1) * 8; Norm; End;
        kEnter: Begin CX := 0; Inc(CY); Norm; End;
        kBack:
          Begin
          If CX > 0 Then
            Begin
            MoveLeft;
            DeleteAt;
            End;
          End;
        kDel: DeleteAt;
        kIns: Command(cmInsert);
        kEsc: MenuKey;
        kF1: Command(cmHelp);
        kF2: Command(cmFg);
        kF3: Command(cmBg);
        kF4: Command(cmSwap);
        kF5: Command(cmBold);
        kF6: Command(cmUnder);
        kF7: Command(cmPick);
        kF10: MenuKey;
      End;
      End;
    kkMouse:
      If (K.Btn = 1) And ((K.Act = maDown) Or (K.Act = maDrag)) And (K.MX >= 0) And (K.MX < G.W) And (K.MY >= 0) And (K.MY < G.H) Then
        Begin
        LastTyping := False;
        CX := K.MX;
        CY := K.MY;
        Norm;
        End;
    kkPaste: DoPaste(K.Text);
  End;
  C := G.At(CX, CY);
  If C = Nil Then
    Norm;
  End;


Procedure TU8Editor.Run;
  Var
    K: TU8Key;
  Begin
  While Not Done Do
    Begin
    Ui.Draw;
    S.Flush;
    If Not Ui.GetKey(K) Then
      Break;
    HandleKey(K);
    End;
  End;


{ ------------------------------------------------------------------ files }

Function TU8Editor.OpenFile(Const FName: String): Boolean;
  Var
    T: TU8Grid;
    Info: TU8LoadInfo;
    M: String;
  Begin
  OpenFile := False;
  T := TU8Grid.Create(G.W, G.H);
  If Not U8LoadFile(T, FName, Info) Then
    Begin
    T.Free;
    SetMsg('cannot read ' + FName);
    Exit;
    End;
  G.TakeFrom(T);
  T.Free;
  Name := FName;
  Modified := False;
  CX := 0;
  CY := 0;
  ClearHistory;
  M := 'read ' + ExtractFileName(FName);
  If Info.Ignored > 0 Then M := M + ', ' + IntToStr(Info.Ignored) + ' sequences ignored';
  If Info.BadUtf8 > 0 Then M := M + ', ' + IntToStr(Info.BadUtf8) + ' invalid UTF-8';
  If Info.Cut > 0 Then M := M + ', ' + IntToStr(Info.Cut) + ' characters below the last row cut';
  SetMsg(M);
  OpenFile := True;
  End;


Procedure TU8Editor.NewFile;
  Begin
  If Modified Then
    If Ui.Ask('Throw away the changes? (Y/N)', 'YN') <> 'Y' Then
      Exit;
  G.Clear;
  G.Ice := False;
  Name := '';
  Modified := False;
  CX := 0;
  CY := 0;
  ClearHistory;
  End;


Function TU8Editor.SaveFile: Boolean;
  Begin
  SaveFile := False;
  If Name = '' Then
    Begin
    SaveFile := SaveFileAs;
    Exit;
    End;
  If U8SaveFile(G, Name, True) Then
    Begin
    Modified := False;
    SetMsg('saved ' + ExtractFileName(Name));
    SaveFile := True;
    End
  Else
    SetMsg('cannot write ' + Name);
  End;


Function TU8Editor.SaveFileAs: Boolean;
  Var
    N: String;
  Begin
  SaveFileAs := False;
  N := Name;
  If Not Ui.Input('Save as', N, 200) Then
    Exit;
  If N = '' Then
    Exit;
  If (Pos('.', ExtractFileName(N)) = 0) Then
    N := N + '.utf';
  If (N <> Name) And mfFileExists(N) Then
    If Ui.Ask('Overwrite ' + ExtractFileName(N) + '? (Y/N)', 'YN') <> 'Y' Then
      Exit;
  Name := N;
  SaveFileAs := SaveFile;
  End;


Function TU8Editor.QuitOk: Boolean;
  Begin
  QuitOk := True;
  If Not Modified Then
    Exit;
  Case Ui.Ask('Save the changes? (Y)es  (N)o  Esc stays', 'YN') Of
    'Y': QuitOk := SaveFile;
    'N': QuitOk := True;
  Else
    QuitOk := False;
  End;
  End;


End.
