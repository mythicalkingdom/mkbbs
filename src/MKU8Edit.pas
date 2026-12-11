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

Uses TuiCell, TuiKeys, TuiKeyMap, TuiTerm, TuiScreen, TuiUi, MKU8Sub, MKU8Line, TuiChars, TuiFiles, MKU8Ans;

Const
  MaxUndo = 100;

Type
  TU8Editor = Class
    G: TTuiGrid;
    S: TTuiScreen;
    Ui: TTuiUi;
    Name: String;
    Modified: Boolean;
    CX, CY: Integer;                                     {the cursor: the left half of a wide character, never its right half}
    PenFg, PenBg: TTuiColour;
    PenFl: Byte;
    Insert: Boolean;
    Done: Boolean;
    Msg: String;
    BMode: Integer;                                      {0: text; smHalf .. smBraille: drawing in the pixels of a cell (MKU8Sub)}
    PX, PY: Integer;                                     {the pixel cursor in a block mode}
    Down: Integer;                                       {the pen follows the cursor: 0 up, 1 ink 1, 2 ink 2, 3 erase}
    SelOn: Boolean;                                      {a selection: from (SelX, SelY) to the cursor}
    SelX, SelY: Integer;
    Clip: TTuiGrid;                                       {copied cells (nil: nothing yet)}
    LineStyle: Integer;                                  {0: typing; lsLight .. lsRound: the arrows draw lines}
    FillCh: LongWord;                                    {the character the selection is filled with (0: space)}
    PicDir: String;                                      {the folder the last picture came from}
    Recent: TTuiRecentChars;                             {the characters of the picker, the last used first}
    CursorStyle: Integer;                                {how the cursor cell shows: 0 the terminal's cursor only, 1 reversed, 2 reversed with a cross, 3 yellow with a cross, 4 blinking black and white}
    Keys: TTuiBindings;                                  {the keys that run a command (cm...): HandleKey, the shortcut text of the menu and the key help use it}
    MenuCat, MenuSel: Integer;                           {where the menu was left}
    BlinkOn: Boolean;                                    {the phase of style 4}
    Constructor Create(AGrid: TTuiGrid; AScreen: TTuiScreen);
    Destructor Destroy; Override;
    Procedure Compose;                                   {the base layer: the canvas, the key line and the status line}
    Procedure BuildKeys;                                 {the table of keys and commands}
    Procedure HandleKey(Const K: TTuiKey);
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
    Undos, Redos: Array Of TTuiGrid;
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
    Procedure SetBMode(M: Integer);
    Procedure SyncCursor;
    Procedure Plot(X, Y, Ink: Integer);
    Procedure PlotList(Const P: TPixels; Ink: Integer);
    Procedure MovePixel(DX, DY: Integer);
    Procedure Anchor(Tool: Char);
    Procedure FinishShape(Ink: Integer);
    Procedure Fill(Ink: Integer);
    Procedure TestPattern;
    Function  SelRect(Var X0, Y0, X1, Y1: Integer): Boolean;
    Procedure SelCopy(Cut: Boolean);
    Procedure SelPaste;
    Procedure SelClear;
    Procedure SelFill;
    Procedure SelFlip(Horizontal: Boolean);
    Procedure SelFrame;
    Procedure CharPick;
    Procedure CycleLine;
    Procedure AddArms(X, Y: Integer; U, D, L, R: Boolean);
    Procedure FrameBox(X0, Y0, X1, Y1: Integer);
    Function  NbChar(X, Y: Integer): LongWord;
    Procedure JoinHere(Going: Integer);
    Procedure LineMove(Dir: Integer);
    Procedure Centre;
    Procedure ShiftColumn(Ins: Boolean);
    Procedure TextBox;
    Procedure Browse;
    Procedure CycleCursor;
    Procedure ShowCursor;
    Procedure ExportAns;
    Procedure Preview;
    Procedure ImportPicture;
    Function  OpenAns(Const FName: String): Boolean;
    Procedure ModeMenu;
    Procedure MouseBlock(Const K: TTuiKey);
    Function  BlockKey(Const K: TTuiKey): Boolean;
    Function  InkColour(Ink: Integer): TTuiColour;
    Function  PixelPos(Const K: TTuiKey; Var X, Y: Integer): Boolean;
    Public
    PixelMouse: Boolean;                                 {the terminal gives the place inside a cell (mode 1016)}
    Private
    AnchorOn: Boolean;
    AnX, AnY: Integer;
    AnTool: Char;
    Clash: Boolean;
    LastMX, LastMY: Integer;
    CellW, CellH: Integer;
    CanPixel: Boolean;
    End;

Const
  cmNew = 1; cmOpen = 2; cmSave = 3; cmSaveAs = 4; cmQuit = 5; cmUndo = 6; cmRedo = 7;
  cmFg = 8; cmBg = 9; cmSwap = 10; cmBold = 11; cmUnder = 12; cmPick = 13; cmInsert = 14; cmHelp = 15;
  cmInsRow = 16; cmDelRow = 17; cmRedraw = 18; cmClearRow = 19; cmMode = 20; cmTest = 21;
  cmChars = 22; cmLine = 23; cmCopy = 24; cmCut = 25; cmPaste = 26; cmFrame = 27; cmFillSel = 28; cmFlipH = 29; cmFlipV = 30; cmSelAll = 31;
  cmBrowse = 32; cmMove = 33; cmCentre = 34; cmInsCol = 35; cmDelCol = 36; cmTextBox = 37;
  cmExportAns = 38; cmPreview = 39; cmImport = 40; cmCursor = 41;
  cmModeNext = 42; cmBMode1 = 43; {cmBMode1 .. cmBMode1 + 5: the drawing modes 0 to 5}
  cmMenuOpen = 49;


Implementation

Uses SysUtils, MKFile, MKU8File;

Const
  ModeName: Array[0..5] Of String = ('TEXT', 'HALF', 'QUAD', 'SEXT', 'OCT', 'BRAILLE');
  LineNames: Array[0..4] Of String = ('', 'light', 'heavy', 'double', 'rounded');

Constructor TU8Editor.Create(AGrid: TTuiGrid; AScreen: TTuiScreen);
  Begin
  Inherited Create;
  Keys := TTuiBindings.Create;
  BuildKeys;
  G := AGrid;
  S := AScreen;
  Ui := TTuiUi.Create(S, @Compose);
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
  SelOn := False;
  Clip := Nil;
  LineStyle := 0;
  FillCh := 0;
  CursorStyle := 4;
  BlinkOn := True;
  MenuCat := 0;
  MenuSel := 0;
  BMode := 0;
  PX := 0;
  PY := 0;
  Down := 0;
  AnchorOn := False;
  PixelMouse := False;
  CanPixel := False;
  LastMX := -1;
  LastMY := -1;
  CellW := 0;
  CellH := 0;
  Recent := TTuiRecentChars.Create;
  If S.Mouse Then
    TuiQueryPixelMouse;
  End;


Destructor TU8Editor.Destroy;
  Begin
  ClearHistory;
  Clip.Free;
  Recent.Free;
  Keys.Free;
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
    T: TTuiGrid;
    I: Integer;
  Begin
  Modified := True;
  If Typing And LastTyping And (Length(Undos) > 0) Then
    Exit;
  LastTyping := Typing;
  T := TTuiGrid.Create(G.W, G.H);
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
    T: TTuiGrid;
  Begin
  LastTyping := False;
  If Length(Undos) = 0 Then
    Begin
    SetMsg('nothing to undo');
    Exit;
    End;
  T := TTuiGrid.Create(G.W, G.H);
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
    T: TTuiGrid;
  Begin
  LastTyping := False;
  If Length(Redos) = 0 Then
    Begin
    SetMsg('nothing to redo');
    Exit;
    End;
  T := TTuiGrid.Create(G.W, G.H);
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
  Wd := TuiCharWidth(U);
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
    TypeChar(TuiDecode(T, I));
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
    Tmp: TTuiGrid;
    Info: TU8LoadInfo;
    I: Integer;
    U: LongWord;
    Prev: LongWord;
  Begin
  Push(False);
  If Pos(#27, T) > 0 Then
    Begin                                           {coloured text (a .utf): its cells, from the cursor}
    Tmp := TTuiGrid.Create(G.W - CX, G.H - CY);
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
    U := TuiDecode(T, I);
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
    C: PTuiCell;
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
    PX0, M, M2: Integer;
    U: LongWord;
    C: PTuiCell;
    Fg, Bg, GFg: TTuiColour;
    SX0, SY0, SX1, SY1, SXx, SYy: Integer;
  Begin
  S.Clear;
  S.ShowGrid(G, 0, 0, 0, 0, G.W, G.H);
  If SelOn And SelRect(SX0, SY0, SX1, SY1) Then
    For SYy := SY0 To SY1 Do
      For SXx := SX0 To SX1 Do
        S.Next.At(SXx, SYy)^.Flags := S.Next.At(SXx, SYy)^.Flags Xor cfReverse;
  If BMode <> 0 Then
    Begin                                           {the pixel under the cursor, shown as the opposite of what it is}
    C := G.At(CX, CY);
    M := CellMask(G, CX, CY, BMode);
    M2 := M Xor (1 Shl ((PY Mod SubRows(BMode)) * SubCols(BMode) + PX Mod SubCols(BMode)));
    GFg := C^.Fg;
    If M = 0 Then GFg := PenFg;
    U := SubChar(BMode, M2);
    If U = 0 Then U := 32;
    S.Next.Put(CX, CY, U, GFg, C^.Bg, 0);
    End;
  ShowCursor;
  Fg := TuiIndex(0);
  Bg := TuiIndex(7);
  S.PutText(0, G.H, StringOfChar(' ', S.Cols), Fg, Bg, 0);
  If Msg <> '' Then
    S.PutText(1, G.H, Msg, TuiIndex(1), Bg, cfBold)
  Else
    Begin
    If BMode <> 0 Then
      Hint := 'Space draw  b ink 2  e erase  d pen down  u up  l r o shapes  f fill  F8 mode  Alt-1 text'
    Else
      Hint := 'F1 help  F2 fg  F3 bg  F4 swap  F5 bold  F6 under  F8 mode  Alt-C chars  Alt-L lines  Esc menu';
    S.PutText(1, G.H, Hint, Fg, Bg, 0);
    End;
  S.PutText(0, G.H + 1, StringOfChar(' ', S.Cols), TuiIndex(15), TuiIndex(0), 0);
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
  If BMode <> 0 Then
    Begin
    St := St + '   ' + ModeName[BMode] + ' px ' + IntToStr(PX + 1) + ',' + IntToStr(PY + 1);
    Case Down Of
      1: St := St + ' DOWN';
      2: St := St + ' DOWN2';
      3: St := St + ' ERASE';
    End;
    End
  Else If LineStyle <> 0 Then
    St := St + '   LINE ' + LineNames[LineStyle]
  Else If Insert Then
    St := St + '   INS'
  Else
    St := St + '   OVR';
  S.PutText(0, G.H + 1, St, TuiIndex(15), TuiIndex(0), 0);
  PX0 := S.Cols - 12;
  If PX0 > Length(St) + 2 Then
    Begin
    S.PutText(PX0, G.H + 1, 'pen ', TuiIndex(15), TuiIndex(0), 0);
    S.PutText(PX0 + 4, G.H + 1, ' Aa ', PenFg, PenBg, PenFl);
    End;
  S.SetCursor(CX, CY, BMode = 0);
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
    'F8, Alt-1 .. Alt-6                   drawing mode: text, half blocks, quadrants, sextants, octants, Braille',
    '  in a block mode: arrows move one pixel (Shift: one cell); Space draws, b second ink, e erases;',
    '  d / D / E hold the pen down, u lifts it; l r R o O start a line, rectangle, ellipse (R, O filled),',
    '  Space finishes it; f / F flood fill; the mouse draws (right button: second ink, middle: erase)',
    'Shift-arrows, drag                   select; Ctrl-C copy, Ctrl-X cut, Ctrl-V paste, Ctrl-A all, Del clears it',
    'Alt-C                               character picker (groups, U = a code point); Alt-F fills the selection with it',
    'Alt-L                               lines: the arrows draw box characters that join (light, heavy, double, rounded); the cell left is drawn, Space draws this one; Esc ends',
    'Alt-E                               frame the selection;  Alt-H / Alt-J flip it horizontally / vertically',
    'Alt-M move selection, Alt-K centre row, Alt-I / Alt-D insert / delete a column, Alt-T text in a box, Alt-O browse files',
    'Alt-G                               how the cursor shows: the terminal''s own, reversed, reversed with the row and column shaded, yellow with them, blinking black and white',
    'Alt-P import a picture (chafa), Alt-W preview for CP437 / 16 colour callers, Alt-X export a CP437 .ans; Open reads .ans too',
    'F9                                   what this terminal draws (is a glyph missing?)',
    'Ctrl-L                               draw the screen again',
    'Esc                                  the menu of all of them',
    '',
    'any key closes this page']);
  End;


Procedure TU8Editor.BuildKeys;
  Var
    I: Integer;
  Begin
  Keys.Add('Ctrl+N', cmNew, 'new');
  Keys.Add('Ctrl+O', cmOpen, 'open');
  Keys.Add('Ctrl+S', cmSave, 'save');
  Keys.Add('Alt+S', cmSaveAs, 'saveas');
  Keys.Add('Ctrl+Q', cmQuit, 'quit');
  Keys.Add('Ctrl+Z', cmUndo, 'undo');
  Keys.Add('Ctrl+Y', cmRedo, 'redo');
  Keys.Add('Ctrl+L', cmRedraw, 'redraw');
  Keys.Add('Ctrl+A', cmSelAll, 'selectall');
  Keys.Add('Ctrl+C', cmCopy, 'copy');
  Keys.Add('Ctrl+X', cmCut, 'cut');
  Keys.Add('Ctrl+V', cmPaste, 'paste');
  Keys.Add('Alt+V', cmInsRow, 'insrow');
  Keys.Add('Alt+Y', cmDelRow, 'delrow');
  Keys.Add('Alt+C', cmChars, 'chars');
  Keys.Add('Alt+L', cmLine, 'line');
  Keys.Add('Alt+E', cmFrame, 'frame');
  Keys.Add('Alt+F', cmFillSel, 'fill');
  Keys.Add('Alt+H', cmFlipH, 'fliph');
  Keys.Add('Alt+J', cmFlipV, 'flipv');
  Keys.Add('Alt+M', cmMove, 'move');
  Keys.Add('Alt+K', cmCentre, 'centre');
  Keys.Add('Alt+I', cmInsCol, 'inscol');
  Keys.Add('Alt+D', cmDelCol, 'delcol');
  Keys.Add('Alt+T', cmTextBox, 'textbox');
  Keys.Add('Alt+O', cmBrowse, 'browse');
  Keys.Add('Alt+G', cmCursor, 'cursor');
  Keys.Add('Alt+P', cmImport, 'import');
  Keys.Add('Alt+W', cmPreview, 'preview');
  Keys.Add('Alt+X', cmExportAns, 'exportans');
  Keys.Add('F1', cmHelp, 'help');
  Keys.Add('F2', cmFg, 'fg');
  Keys.Add('F3', cmBg, 'bg');
  Keys.Add('F4', cmSwap, 'swap');
  Keys.Add('F5', cmBold, 'bold');
  Keys.Add('F6', cmUnder, 'underline');
  Keys.Add('F7', cmPick, 'pick');
  Keys.Add('Alt+U', cmPick);
  Keys.Add('F8', cmModeNext, 'nextmode');
  Keys.Add('F9', cmTest, 'test');
  Keys.Add('F10', cmMenuOpen, 'menu');
  Keys.Add('Ins', cmInsert, 'insert');
  For I := 0 To smBraille Do
    Keys.Add('Alt+' + IntToStr(I + 1), cmBMode1 + I, 'mode' + IntToStr(I + 1));
  End;


Procedure TU8Editor.MenuKey;
  Var
    N: Integer;
  Begin
  N := Ui.MenuTwo('mkdraw8',
    ['File', 'Edit', 'Colours', 'Draw', 'Selection', 'Rows, columns', 'Help'],
    ['0|' + IntToStr(cmNew) + '|New|' + Keys.KeyText(cmNew),
     '0|' + IntToStr(cmOpen) + '|Open|' + Keys.KeyText(cmOpen),
     '0|' + IntToStr(cmBrowse) + '|Browse files|' + Keys.KeyText(cmBrowse),
     '0|' + IntToStr(cmSave) + '|Save|' + Keys.KeyText(cmSave),
     '0|' + IntToStr(cmSaveAs) + '|Save as|' + Keys.KeyText(cmSaveAs),
     '0|' + IntToStr(cmImport) + '|Import a picture|' + Keys.KeyText(cmImport),
     '0|' + IntToStr(cmExportAns) + '|Export a CP437 .ans|' + Keys.KeyText(cmExportAns),
     '0|' + IntToStr(cmPreview) + '|Preview for CP437|' + Keys.KeyText(cmPreview),
     '0|' + IntToStr(cmQuit) + '|Quit|' + Keys.KeyText(cmQuit),
     '1|' + IntToStr(cmUndo) + '|Undo|' + Keys.KeyText(cmUndo),
     '1|' + IntToStr(cmRedo) + '|Redo|' + Keys.KeyText(cmRedo),
     '1|' + IntToStr(cmSelAll) + '|Select all|' + Keys.KeyText(cmSelAll),
     '1|' + IntToStr(cmCopy) + '|Copy|' + Keys.KeyText(cmCopy),
     '1|' + IntToStr(cmCut) + '|Cut|' + Keys.KeyText(cmCut),
     '1|' + IntToStr(cmPaste) + '|Paste|' + Keys.KeyText(cmPaste),
     '1|' + IntToStr(cmMove) + '|Move the selection|' + Keys.KeyText(cmMove),
     '2|' + IntToStr(cmFg) + '|Foreground colour|' + Keys.KeyText(cmFg),
     '2|' + IntToStr(cmBg) + '|Background colour|' + Keys.KeyText(cmBg),
     '2|' + IntToStr(cmSwap) + '|Swap the colours|' + Keys.KeyText(cmSwap),
     '2|' + IntToStr(cmBold) + '|Bold|' + Keys.KeyText(cmBold),
     '2|' + IntToStr(cmUnder) + '|Underline|' + Keys.KeyText(cmUnder),
     '2|' + IntToStr(cmPick) + '|Colours of the cell|' + Keys.KeyText(cmPick),
     '3|' + IntToStr(cmModeNext) + '|Next drawing mode|' + Keys.KeyText(cmModeNext),
     '3|' + IntToStr(cmMode) + '|Drawing mode|' + Keys.KeyText(cmMode),
     '3|' + IntToStr(cmChars) + '|Characters|' + Keys.KeyText(cmChars),
     '3|' + IntToStr(cmLine) + '|Line style|' + Keys.KeyText(cmLine),
     '3|' + IntToStr(cmTextBox) + '|Text in a box|' + Keys.KeyText(cmTextBox),
     '3|' + IntToStr(cmCursor) + '|Cursor look|' + Keys.KeyText(cmCursor),
     '3|' + IntToStr(cmInsert) + '|Insert / overwrite|' + Keys.KeyText(cmInsert),
     '3|' + IntToStr(cmTest) + '|What this terminal draws|' + Keys.KeyText(cmTest),
     '4|' + IntToStr(cmFillSel) + '|Fill with the character|' + Keys.KeyText(cmFillSel),
     '4|' + IntToStr(cmFrame) + '|Frame|' + Keys.KeyText(cmFrame),
     '4|' + IntToStr(cmFlipH) + '|Flip horizontally|' + Keys.KeyText(cmFlipH),
     '4|' + IntToStr(cmFlipV) + '|Flip vertically|' + Keys.KeyText(cmFlipV),
     '4|' + IntToStr(cmCentre) + '|Centre the row|' + Keys.KeyText(cmCentre),
     '5|' + IntToStr(cmInsRow) + '|Insert a row|' + Keys.KeyText(cmInsRow),
     '5|' + IntToStr(cmDelRow) + '|Delete a row|' + Keys.KeyText(cmDelRow),
     '5|' + IntToStr(cmClearRow) + '|Clear the row|',
     '5|' + IntToStr(cmInsCol) + '|Insert a column|' + Keys.KeyText(cmInsCol),
     '5|' + IntToStr(cmDelCol) + '|Delete a column|' + Keys.KeyText(cmDelCol),
     '6|' + IntToStr(cmHelp) + '|Keys|' + Keys.KeyText(cmHelp),
     '6|' + IntToStr(cmRedraw) + '|Draw the screen again|Ctrl-L'], MenuCat, MenuSel);
  If N >= 0 Then
    Command(N);
  End;


Procedure TU8Editor.Command(Cmd: Integer);
  Var
    C: TTuiColour;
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
    cmMode: ModeMenu;
    cmModeNext: SetBMode((BMode + 1) Mod (smBraille + 1));
    cmBMode1..cmBMode1 + 5: SetBMode(Cmd - cmBMode1);
    cmMenuOpen: MenuKey;
    cmTest: TestPattern;
    cmChars: CharPick;
    cmLine: CycleLine;
    cmCopy: SelCopy(False);
    cmCut: SelCopy(True);
    cmPaste: SelPaste;
    cmFrame: SelFrame;
    cmFillSel: SelFill;
    cmFlipH: SelFlip(True);
    cmFlipV: SelFlip(False);
    cmBrowse: Browse;
    cmCursor: CycleCursor;
    cmExportAns: ExportAns;
    cmPreview: Preview;
    cmImport: ImportPicture;
    cmMove:
      Begin
      SelCopy(True);
      If Clip <> Nil Then SetMsg('moving: put the cursor where it goes and press Ctrl-V');
      End;
    cmCentre: Centre;
    cmInsCol: ShiftColumn(True);
    cmDelCol: ShiftColumn(False);
    cmTextBox: TextBox;
    cmSelAll:
      Begin
      SelOn := True;
      SelX := 0;
      SelY := 0;
      CX := G.W - 1;
      CY := G.H - 1;
      End;
  End;
  End;


Procedure TU8Editor.HandleKey(Const K: TTuiKey);
  Var
    X, N: Integer;
    C: PTuiCell;
  Begin
  If K.Kind <> kkResize Then
    Msg := '';
  If K.Kind = kkReport Then
    Begin
    If (K.Code = 1) And (K.MX = 1016) And ((K.MY = 1) Or (K.MY = 2)) Then
      CanPixel := True;
    If K.Code = 2 Then
      Begin
      CellW := K.MX;
      CellH := K.MY;
      End;
    If CanPixel And (CellW > 0) And (CellH > 0) And Not PixelMouse Then
      Begin
      PixelMouse := True;
      TuiSetPixelMouse(CellW, CellH);
      End;
    Exit;
    End;
  If BMode <> 0 Then
    If BlockKey(K) Then
      Exit;
  If K.Kind In [kkChar, kkKey] Then
    Begin
    N := Keys.Find(K);
    If N >= 0 Then
      Begin
      Command(N);
      If G.At(CX, CY) = Nil Then
        Norm;
      Exit;
      End;
    End;
  Case K.Kind Of
    kkChar:
      Begin
      If K.Mods And (kmCtrl Or kmAlt) = 0 Then               {a key with Ctrl or Alt that is not in the table does nothing}
        If (LineStyle <> 0) And (K.Ch = 32) Then
          Begin
          Push(False);
          JoinHere(-1);                           {Space: draw this cell from the lines that point at it (the end of a line, the last corner)}
          End
        Else
          Begin
          SelOn := False;
          Push(True);
          TypeChar(K.Ch);
          End;
      End;
    kkKey:
      Begin
      If (K.Mods And kmShift <> 0) And (K.Code In [kUp, kDown, kLeft, kRight, kHome, kEnd, kPgUp, kPgDn]) Then
        Begin
        If Not SelOn Then
          Begin
          SelOn := True;
          SelX := CX;
          SelY := CY;
          End;
        End
      Else If (K.Code In [kUp, kDown, kLeft, kRight, kHome, kEnd, kPgUp, kPgDn, kTab, kEnter]) Then
        SelOn := False;
      If (LineStyle <> 0) And (K.Mods And kmShift = 0) And (K.Code In [kUp, kDown, kLeft, kRight]) Then
        Begin
        Case K.Code Of
          kUp: LineMove(dirUp);
          kDown: LineMove(dirDown);
          kLeft: LineMove(dirLeft);
          kRight: LineMove(dirRight);
        End;
        Exit;
        End;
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
          If SelOn Then SelClear Else
          Begin
          If CX > 0 Then
            Begin
            MoveLeft;
            DeleteAt;
            End;
          End;
        kDel: If SelOn Then SelClear Else DeleteAt;
        kEsc: If SelOn Then SelOn := False Else If LineStyle <> 0 Then Begin LineStyle := 0; SetMsg('lines off') End Else MenuKey;
      End;
      End;
    kkMouse:
      If (K.Btn = 1) And ((K.Act = maDown) Or (K.Act = maDrag)) And (K.MX >= 0) And (K.MX < G.W) And (K.MY >= 0) And (K.MY < G.H) Then
        Begin
        LastTyping := False;
        If K.Act = maDown Then
          Begin
          SelOn := False;
          SelX := K.MX;
          SelY := K.MY;
          End
        Else If Not SelOn And ((K.MX <> SelX) Or (K.MY <> SelY)) Then
          SelOn := True;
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
    K: TTuiKey;
  Begin
  While Not Done Do
    Begin
    Ui.Draw;
    S.Flush;
    If CursorStyle = 4 Then
      Begin
      Case Ui.GetKeyTimed(K, 500) Of
        0: Begin BlinkOn := True; HandleKey(K); End;
        1: BlinkOn := Not BlinkOn;
      Else
        Break;
      End;
      End
    Else
      Begin
      If Not Ui.GetKey(K) Then
        Break;
      HandleKey(K);
      End;
    End;
  End;


{ ------------------------------------------------------------------ drawing in the pixels of a cell }

Procedure TU8Editor.SyncCursor;
  Begin
  If BMode <> 0 Then
    Begin
    If PX < 0 Then PX := 0;
    If PY < 0 Then PY := 0;
    If PX >= G.W * SubCols(BMode) Then PX := G.W * SubCols(BMode) - 1;
    If PY >= G.H * SubRows(BMode) Then PY := G.H * SubRows(BMode) - 1;
    CX := PX Div SubCols(BMode);
    CY := PY Div SubRows(BMode);
    End;
  End;


Procedure TU8Editor.SetBMode(M: Integer);
  Begin
  If (M < 0) Or (M > smBraille) Or (M = BMode) Then
    Exit;
  LastTyping := False;
  AnchorOn := False;
  Down := 0;
  If M = 0 Then
    Begin
    CX := PX Div SubCols(BMode);
    CY := PY Div SubRows(BMode);
    BMode := 0;
    Norm;
    End
  Else
    Begin
    If BMode = 0 Then
      Begin
      PX := CX * SubCols(M);
      PY := CY * SubRows(M);
      End
    Else
      Begin
      PX := (PX Div SubCols(BMode)) * SubCols(M);
      PY := (PY Div SubRows(BMode)) * SubRows(M);
      End;
    BMode := M;
    SyncCursor;
    If PenFg = PenBg Then
      PenFg := TuiIndex(7);                            {the same colour on both: nothing would show}
    End;
  SetMsg('mode ' + ModeName[BMode]);
  End;


Function TU8Editor.InkColour(Ink: Integer): TTuiColour;
  Begin
  If Ink = 2 Then
    InkColour := PenBg
  Else
    InkColour := PenFg;
  End;


Procedure TU8Editor.Plot(X, Y, Ink: Integer);
  Begin
  If (X < 0) Or (Y < 0) Or (X >= G.W * SubCols(BMode)) Or (Y >= G.H * SubRows(BMode)) Then
    Exit;
  If Ink = 3 Then
    ErasePixel(G, X, Y, BMode)
  Else If PaintPixel(G, X, Y, BMode, InkColour(Ink)) Then
    Clash := True;
  End;


Procedure TU8Editor.PlotList(Const P: TPixels; Ink: Integer);
  Var
    I: Integer;
  Begin
  Clash := False;
  For I := 0 To High(P) Do
    Plot(P[I].X, P[I].Y, Ink);
  If Clash Then
    SetMsg('a cell has two colours: the new one is its background now');
  End;


Procedure TU8Editor.MovePixel(DX, DY: Integer);
  Begin
  PX := PX + DX;
  PY := PY + DY;
  SyncCursor;
  If Down <> 0 Then
    Begin
    Push(True);
    Clash := False;
    Plot(PX, PY, Down);
    If Clash Then
      SetMsg('a cell has two colours: the new one is its background now');
    End
  Else
    LastTyping := False;
  End;


Procedure TU8Editor.Anchor(Tool: Char);
  Begin
  If AnchorOn And (AnTool = Tool) Then
    Begin
    AnchorOn := False;
    SetMsg('cancelled');
    Exit;
    End;
  AnchorOn := True;
  AnX := PX;
  AnY := PY;
  AnTool := Tool;
  Case Tool Of
    'l': SetMsg('line from here: move, then Space (b: second ink, e: erase) or Esc');
    'r': SetMsg('rectangle from this corner: move, then Space or Esc');
    'R': SetMsg('filled rectangle from this corner: move, then Space or Esc');
    'o': SetMsg('ellipse in the box from this corner: move, then Space or Esc');
    'O': SetMsg('filled ellipse in the box from this corner: move, then Space or Esc');
  End;
  End;


Procedure TU8Editor.FinishShape(Ink: Integer);
  Var
    P: TPixels;
  Begin
  P := Nil;
  Case AnTool Of
    'l': LinePixels(AnX, AnY, PX, PY, P);
    'r': RectPixels(AnX, AnY, PX, PY, False, P);
    'R': RectPixels(AnX, AnY, PX, PY, True, P);
    'o': EllipsePixels(AnX, AnY, PX, PY, False, P);
    'O': EllipsePixels(AnX, AnY, PX, PY, True, P);
  End;
  AnchorOn := False;
  Push(False);
  PlotList(P, Ink);
  End;


Procedure TU8Editor.Fill(Ink: Integer);
  Var
    P: TPixels;
  Begin
  P := Nil;
  If (Ink <> 3) And (PixelColour(G, PX, PY, BMode) = InkColour(Ink)) Then
    Exit;
  FloodPixels(G, PX, PY, BMode, P);
  Push(False);
  PlotList(P, Ink);
  End;


Function TU8Editor.PixelPos(Const K: TTuiKey; Var X, Y: Integer): Boolean;
  Begin
  PixelPos := False;
  If (K.MX < 0) Or (K.MX >= G.W) Or (K.MY < 0) Or (K.MY >= G.H) Then
    Exit;
  X := K.MX * SubCols(BMode) + K.FX * SubCols(BMode) Div 1000;
  Y := K.MY * SubRows(BMode) + K.FY * SubRows(BMode) Div 1000;
  PixelPos := True;
  End;


Procedure TU8Editor.MouseBlock(Const K: TTuiKey);
  Var
    Ink, X, Y, I, CellsX, CellsY: Integer;
    P: TPixels;
  Begin
  If K.Act = maUp Then
    Begin
    LastMX := -1;
    LastMY := -1;
    Exit;
    End;
  If (K.Act <> maDown) And (K.Act <> maDrag) Then
    Exit;
  If Not PixelPos(K, X, Y) Then
    Exit;
  Case K.Btn Of
    1: Ink := 1;
    3: Ink := 2;
    2: Ink := 3;
  Else
    Exit;
  End;
  PX := X;
  PY := Y;
  SyncCursor;
  Push(K.Act = maDrag);
  Clash := False;
  If PixelMouse Then
    Begin
    P := Nil;
    If (K.Act = maDrag) And (LastMX >= 0) Then
      LinePixels(LastMX, LastMY, PX, PY, P)
    Else
      LinePixels(PX, PY, PX, PY, P);
    For I := 0 To High(P) Do
      Plot(P[I].X, P[I].Y, Ink);
    End
  Else
    Begin                                           {the terminal gives cells only: a click sets the whole cell}
    CellsX := PX Div SubCols(BMode);
    CellsY := PY Div SubRows(BMode);
    PaintCell(G, CellsX, CellsY, BMode, InkColour(Ink), Ink = 3);
    PX := CellsX * SubCols(BMode);
    PY := CellsY * SubRows(BMode);
    End;
  LastMX := PX;
  LastMY := PY;
  If Clash Then
    SetMsg('a cell has two colours: the new one is its background now');
  End;


Function TU8Editor.BlockKey(Const K: TTuiKey): Boolean;
  Var
    Step: Integer;
  Begin
  BlockKey := True;
  If K.Kind = kkMouse Then
    Begin
    MouseBlock(K);
    Exit;
    End;
  If K.Kind = kkKey Then
    Begin
    If K.Mods And kmShift <> 0 Then
      Step := 1                                       {Shift: a whole cell}
    Else
      Step := 0;
    Case K.Code Of
      kLeft: If Step = 1 Then MovePixel(-SubCols(BMode), 0) Else MovePixel(-1, 0);
      kRight: If Step = 1 Then MovePixel(SubCols(BMode), 0) Else MovePixel(1, 0);
      kUp: If Step = 1 Then MovePixel(0, -SubRows(BMode)) Else MovePixel(0, -1);
      kDown: If Step = 1 Then MovePixel(0, SubRows(BMode)) Else MovePixel(0, 1);
      kHome: MovePixel(-PX, 0);
      kEnd: MovePixel(G.W * SubCols(BMode), 0);
      kPgUp: MovePixel(0, -8 * SubRows(BMode));
      kPgDn: MovePixel(0, 8 * SubRows(BMode));
      kBack, kDel:
        If AnchorOn Then FinishShape(3)
        Else
          Begin
          Push(False);
          Plot(PX, PY, 3);
          End;
      kEnter: If AnchorOn Then FinishShape(1) Else BlockKey := False;
      kEsc:
        If AnchorOn Then
          Begin
          AnchorOn := False;
          SetMsg('cancelled');
          End
        Else
          BlockKey := False;
      kF8: SetBMode((BMode + 1) Mod (smBraille + 1));
    Else
      BlockKey := False;
    End;
    Exit;
    End;
  If K.Kind = kkChar Then
    Begin
    If K.Mods And kmAlt <> 0 Then
      Begin
      If (K.Ch >= Ord('1')) And (K.Ch <= Ord('6')) Then
        SetBMode(K.Ch - Ord('1'))
      Else
        BlockKey := False;
      Exit;
      End;
    If K.Mods And kmCtrl <> 0 Then
      Begin
      BlockKey := False;
      Exit;
      End;
    Case K.Ch Of
      32:
        If AnchorOn Then FinishShape(1)
        Else
          Begin
          Push(False);
          Clash := False;
          Plot(PX, PY, 1);
          If Clash Then SetMsg('a cell has two colours: the new one is its background now');
          End;
      Ord('b'):
        If AnchorOn Then FinishShape(2)
        Else
          Begin
          Push(False);
          Clash := False;
          Plot(PX, PY, 2);
          If Clash Then SetMsg('a cell has two colours: the new one is its background now');
          End;
      Ord('e'):
        If AnchorOn Then FinishShape(3)
        Else
          Begin
          Push(False);
          Plot(PX, PY, 3);
          End;
      Ord('d'), Ord('D'), Ord('E'):
        Begin
        If K.Ch = Ord('d') Then Down := 1 Else If K.Ch = Ord('D') Then Down := 2 Else Down := 3;
        Push(False);
        Plot(PX, PY, Down);
        SetMsg('pen down: it draws as the cursor moves (u lifts it)');
        End;
      Ord('u'): Begin Down := 0; LastTyping := False; SetMsg('pen up'); End;
      Ord('l'), Ord('r'), Ord('R'), Ord('o'), Ord('O'): Anchor(Chr(K.Ch));
      Ord('f'): Fill(1);
      Ord('F'): Fill(2);
    Else
      SetMsg('drawing mode ' + ModeName[BMode] + ': Alt-1 is text again (F1 shows the keys)');
    End;
    Exit;
    End;
  BlockKey := False;
  End;


Procedure TU8Editor.ModeMenu;
  Var
    N: Integer;
  Begin
  N := Ui.Menu('Mode', [
    'Text                   Alt-1',
    'Half blocks  1 x 2     Alt-2',
    'Quadrants    2 x 2     Alt-3',
    'Sextants     2 x 3     Alt-4',
    'Octants      2 x 4     Alt-5',
    'Braille      2 x 4     Alt-6'], BMode);
  If N >= 0 Then
    SetBMode(N);
  End;


Procedure TU8Editor.TestPattern;
  Begin
  Ui.ShowText('what this terminal draws', [
    'half blocks   ' + #$E2#$96#$80#$E2#$96#$84#$E2#$96#$88#$E2#$96#$8C#$E2#$96#$90,
    'quadrants     ' + #$E2#$96#$98#$E2#$96#$9D#$E2#$96#$96#$E2#$96#$97#$E2#$96#$9A#$E2#$96#$9E#$E2#$96#$9B#$E2#$96#$9C#$E2#$96#$99#$E2#$96#$9F,
    'sextants      ' + TuiEncode($1FB00) + TuiEncode($1FB01) + TuiEncode($1FB02) + TuiEncode($1FB0F) + TuiEncode($1FB1E) + TuiEncode($1FB2D) + TuiEncode($1FB3B),
    'octants       ' + TuiEncode($1CD00) + TuiEncode($1CD01) + TuiEncode($1CD02) + TuiEncode($1CD50) + TuiEncode($1CD80) + TuiEncode($1CDE5),
    'corners, quarters  ' + TuiEncode($1CEA8) + TuiEncode($1CEAB) + TuiEncode($1CEA3) + TuiEncode($1CEA0) + TuiEncode($1FBE6) + TuiEncode($1FBE7) + TuiEncode($1FB82),
    'Braille       ' + TuiEncode($2801) + TuiEncode($2803) + TuiEncode($2807) + TuiEncode($28FF) + TuiEncode($2840) + TuiEncode($2880),
    '',
    'A box in place of a character: the font of the terminal lacks it',
    '(sextants need Unicode 13, octants Unicode 16).']);
  End;


{ ------------------------------------------------------------------ selection, clipboard, lines, characters }

Function TU8Editor.SelRect(Var X0, Y0, X1, Y1: Integer): Boolean;
  Var
    T: Integer;
  Begin
  SelRect := False;
  If Not SelOn Then
    Exit;
  X0 := SelX; Y0 := SelY; X1 := CX; Y1 := CY;
  If X0 > X1 Then Begin T := X0; X0 := X1; X1 := T; End;
  If Y0 > Y1 Then Begin T := Y0; Y0 := Y1; Y1 := T; End;
  If (X0 > 0) And (G.At(X0, Y0)^.Width = 0) Then Dec(X0);
  If (G.At(X1, Y0)^.Width = 2) And (X1 < G.W - 1) Then Inc(X1);
  If (G.At(X1, Y1)^.Width = 2) And (X1 < G.W - 1) Then Inc(X1);
  If (G.At(X0, Y1)^.Width = 0) And (X0 > 0) Then Dec(X0);
  SelRect := True;
  End;


Procedure TU8Editor.SelCopy(Cut: Boolean);
  Var
    X0, Y0, X1, Y1, X, Y: Integer;
  Begin
  If Not SelRect(X0, Y0, X1, Y1) Then
    Begin
    SetMsg('select first (Shift and the arrows, or drag the mouse)');
    Exit;
    End;
  Clip.Free;
  Clip := TTuiGrid.Create(X1 - X0 + 1, Y1 - Y0 + 1);
  Clip.CopyFrom(G, X0, Y0, X1 - X0 + 1, Y1 - Y0 + 1, 0, 0);
  If Cut Then
    Begin
    Push(False);
    For Y := Y0 To Y1 Do
      For X := X0 To X1 Do
        G.Blank(X, Y, 0, 0, 0);
    SetMsg('cut ' + IntToStr(X1 - X0 + 1) + ' x ' + IntToStr(Y1 - Y0 + 1));
    End
  Else
    SetMsg('copied ' + IntToStr(X1 - X0 + 1) + ' x ' + IntToStr(Y1 - Y0 + 1));
  SelOn := False;
  End;


Procedure TU8Editor.SelPaste;
  Var
    Y: Integer;
  Begin
  If Clip = Nil Then
    Begin
    SetMsg('nothing copied yet');
    Exit;
    End;
  Push(False);
  G.CopyFrom(Clip, 0, 0, Clip.W, Clip.H, CX, CY);
  For Y := CY To CY + Clip.H - 1 Do
    If Y < G.H Then G.Repair(Y);
  SelOn := False;
  End;


Procedure TU8Editor.SelClear;
  Var
    X0, Y0, X1, Y1, X, Y: Integer;
  Begin
  If Not SelRect(X0, Y0, X1, Y1) Then
    Exit;
  Push(False);
  For Y := Y0 To Y1 Do
    For X := X0 To X1 Do
      G.Blank(X, Y, 0, 0, 0);
  SelOn := False;
  End;


Procedure TU8Editor.SelFill;
  Var
    X0, Y0, X1, Y1, X, Y: Integer;
  Begin
  If Not SelRect(X0, Y0, X1, Y1) Then
    Begin
    SetMsg('select first (Shift and the arrows, or drag the mouse)');
    Exit;
    End;
  If (FillCh <> 0) And (TuiCharWidth(FillCh) <> 1) Then
    Begin
    SetMsg('only a character one column wide fills');
    Exit;
    End;
  Push(False);
  For Y := Y0 To Y1 Do
    For X := X0 To X1 Do
      If FillCh = 0 Then
        G.Blank(X, Y, PenFg, PenBg, PenFl)
      Else
        G.Put(X, Y, FillCh, PenFg, PenBg, PenFl);
  SelOn := False;
  End;


Procedure TU8Editor.SelFlip(Horizontal: Boolean);
  Var
    X0, Y0, X1, Y1, X, Y: Integer;
    T: TTuiCell;
  Begin
  If Not SelRect(X0, Y0, X1, Y1) Then
    Begin
    SetMsg('select first (Shift and the arrows, or drag the mouse)');
    Exit;
    End;
  For Y := Y0 To Y1 Do
    For X := X0 To X1 Do
      If G.At(X, Y)^.Width <> 1 Then
        Begin
        SetMsg('wide characters cannot be flipped');
        Exit;
        End;
  Push(False);
  If Horizontal Then
    Begin
    For Y := Y0 To Y1 Do
      For X := 0 To (X1 - X0 + 1) Div 2 - 1 Do
        Begin
        T := G.At(X0 + X, Y)^;
        G.At(X0 + X, Y)^ := G.At(X1 - X, Y)^;
        G.At(X1 - X, Y)^ := T;
        End;
    End
  Else
    For Y := 0 To (Y1 - Y0 + 1) Div 2 - 1 Do
      For X := X0 To X1 Do
        Begin
        T := G.At(X, Y0 + Y)^;
        G.At(X, Y0 + Y)^ := G.At(X, Y1 - Y)^;
        G.At(X, Y1 - Y)^ := T;
        End;
  SetMsg('flipped (the characters themselves are not mirrored)');
  End;


Procedure TU8Editor.AddArms(X, Y: Integer; U, D, L, R: Boolean);
  Var
    C: PTuiCell;
    A: TArms;
    St: Integer;
  Begin
  C := G.At(X, Y);
  If C = Nil Then
    Exit;
  FillChar(A, SizeOf(A), 0);
  If U Then A[dirUp] := 1;
  If D Then A[dirDown] := 1;
  If L Then A[dirLeft] := 1;
  If R Then A[dirRight] := 1;
  St := LineStyle;
  If St = 0 Then St := lsLight;
  St := LineMerge(C^.Ch, A, St);
  If St <> 0 Then
    G.Put(X, Y, St, PenFg, PenBg, PenFl);
  End;


Procedure TU8Editor.FrameBox(X0, Y0, X1, Y1: Integer);          {the border of the rectangle in the line style: every border cell gets the arms that make the border}
  Var
    X, Y: Integer;
    SideX, SideY: Boolean;
  Begin
  For Y := Y0 To Y1 Do
    For X := X0 To X1 Do
      Begin
      SideX := (X = X0) Or (X = X1);
      SideY := (Y = Y0) Or (Y = Y1);
      If SideX Or SideY Then
        AddArms(X, Y, SideX And (Y > Y0), SideX And (Y < Y1), SideY And (X > X0), SideY And (X < X1));
      End;
  End;


Function TU8Editor.NbChar(X, Y: Integer): LongWord;
  Var
    C: PTuiCell;
  Begin
  NbChar := 0;
  C := G.At(X, Y);
  If (C <> Nil) And (C^.Width = 1) Then
    NbChar := C^.Ch;
  End;


Procedure TU8Editor.JoinHere(Going: Integer);                     {the character of the cursor cell from its neighbours and the direction the line leaves in}
  Var
    St: Integer;
    U: LongWord;
  Begin
  St := LineStyle;
  If St = 0 Then St := lsLight;
  U := LineJoin(NbChar(CX, CY - 1), NbChar(CX, CY + 1), NbChar(CX - 1, CY), NbChar(CX + 1, CY), Going, St);
  If U <> 0 Then
    G.Put(CX, CY, U, PenFg, PenBg, PenFl)
  Else If Going < 0 Then
    SetMsg('no line points at this cell');
  End;


Procedure TU8Editor.LineMove(Dir: Integer);
  Var
    NX, NY: Integer;
  Begin
  NX := CX;
  NY := CY;
  Case Dir Of
    dirUp: Dec(NY);
    dirDown: Inc(NY);
    dirLeft: Dec(NX);
    dirRight: Inc(NX);
  End;
  If G.At(NX, NY) = Nil Then
    Exit;
  Push(False);
  JoinHere(Dir);                                    {the cell that is left; the one arrived at is drawn when it is left (or with Space)}
  CX := NX;
  CY := NY;
  Norm;
  End;


Procedure TU8Editor.CycleCursor;
  Begin
  CursorStyle := (CursorStyle + 1) Mod 5;
  BlinkOn := True;
  Case CursorStyle Of
    0: SetMsg('cursor: the terminal''s own');
    1: SetMsg('cursor: the cell reversed');
    2: SetMsg('cursor: the cell reversed, the row and column shaded');
    3: SetMsg('cursor: a yellow cell, the row and column shaded');
    4: SetMsg('cursor: the cell blinks black and white');
  End;
  End;


Function Shade(C: TTuiColour): TTuiColour;           {a little lighter on a dark colour, darker on a light one (the default counts as black)}
  Var
    R, G, B: Byte;
    Lum: Integer;
  Begin
  TuiToRgb(C, 0, 0, 0, R, G, B);
  Lum := (R * 30 + G * 59 + B * 11) Div 100;
  If Lum < 110 Then
    Shade := TuiRgb(R + (255 - R) * 22 Div 100, G + (255 - G) * 22 Div 100, B + (255 - B) * 30 Div 100)
  Else
    Shade := TuiRgb(R * 70 Div 100, G * 70 Div 100, B * 70 Div 100);
  End;


Procedure TU8Editor.ShowCursor;                    {over the composed screen: so that the cursor is easy to find on any picture}
  Var
    X, Y: Integer;
    C: PTuiCell;
  Begin
  If CursorStyle = 0 Then
    Exit;
  If (CursorStyle = 2) Or (CursorStyle = 3) Then
    Begin
    For X := 0 To G.W - 1 Do
      Begin
      C := S.Next.At(X, CY);
      C^.Bg := Shade(C^.Bg);
      End;
    For Y := 0 To G.H - 1 Do
      If Y <> CY Then
        Begin
        C := S.Next.At(CX, Y);
        C^.Bg := Shade(C^.Bg);
        End;
    End;
  For X := CX To CX + 1 Do
    Begin
    C := S.Next.At(X, CY);
    If (C = Nil) Or ((X > CX) And (C^.Width <> 0)) Then
      Break;
    If CursorStyle = 4 Then
      Begin
      If BlinkOn Then
        Begin C^.Bg := TuiIndex(15); C^.Fg := TuiIndex(0); End
      Else
        Begin C^.Bg := TuiIndex(0); C^.Fg := TuiIndex(15); End;
      C^.Flags := C^.Flags And Not cfReverse;
      End
    Else If CursorStyle = 3 Then
      Begin
      C^.Bg := TuiIndex(11);
      If (C^.Ch <> 0) And (C^.Fg = TuiIndex(11)) Then C^.Fg := TuiIndex(0);
      If TuiKind(C^.Fg) = ckDefault Then C^.Fg := TuiIndex(0);
      C^.Flags := C^.Flags And Not cfReverse;
      End
    Else
      C^.Flags := C^.Flags Xor cfReverse;
    End;
  End;


Procedure TU8Editor.Centre;
  Var
    X, First, Last, N: Integer;
    T: TTuiGrid;
  Begin
  First := -1;
  Last := -1;
  For X := 0 To G.W - 1 Do
    If Not G.IsBlank(G.At(X, CY)^) Then
      Begin
      If First < 0 Then First := X;
      Last := X;
      End;
  If First < 0 Then
    Exit;
  If G.At(Last, CY)^.Width = 2 Then
    Inc(Last);
  N := Last - First + 1;
  T := TTuiGrid.Create(G.W, 1);
  T.CopyFrom(G, 0, CY, G.W, 1, 0, 0);
  Push(False);
  For X := 0 To G.W - 1 Do
    G.Blank(X, CY, 0, 0, 0);
  G.CopyFrom(T, First, 0, N, 1, (G.W - N) Div 2, CY);
  T.Free;
  End;


Procedure TU8Editor.ShiftColumn(Ins: Boolean);
  Var
    Y: Integer;
  Begin
  Push(False);
  For Y := 0 To G.H - 1 Do
    Begin
    If Ins Then
      G.ShiftRow(Y, CX, 1)
    Else
      G.ShiftRow(Y, CX, -1);
    G.Repair(Y);
    End;
  End;


Procedure TU8Editor.TextBox;
  Var
    T: String;
    I, N, X, W, B: Integer;
    U: LongWord;
  Begin
  T := '';
  If Not Ui.Input('Text in a box', T, 70) Or (T = '') Then
    Exit;
  N := 0;
  I := 1;
  While I <= Length(T) Do
    Begin
    U := TuiDecode(T, I);
    Inc(N, TuiCharWidth(U));
    End;
  W := N + 2;
  If (CX + W > G.W) Or (CY + 2 >= G.H) Then
    Begin
    SetMsg('the box does not fit here');
    Exit;
    End;
  Push(False);
  For B := 0 To 2 Do
    For X := 0 To W - 1 Do
      G.Blank(CX + X, CY + B, PenFg, PenBg, PenFl);
  FrameBox(CX, CY, CX + W - 1, CY + 2);
  X := CX + 1;
  I := 1;
  While I <= Length(T) Do
    Begin
    U := TuiDecode(T, I);
    If TuiCharWidth(U) = 0 Then
      G.AddMark(X - 1, CY + 1, U)
    Else
      Begin
      G.Put(X, CY + 1, U, PenFg, PenBg, PenFl);
      Inc(X, TuiCharWidth(U));
      End;
    End;
  End;


Procedure TU8Editor.Browse;
  Var
    FN, D: String;
  Begin
  If Modified Then
    If Ui.Ask('Throw away the changes? (Y/N)', 'YN') <> 'Y' Then
      Exit;
  If Name = '' Then D := '.' Else D := ExtractFileDir(mfExpand(Name));
  If TuiChooseFile(Ui, 'Open', D, '.utf,.ans,.avt', FN) Then
    OpenFile(FN);
  End;


Procedure TU8Editor.ExportAns;
  Var
    N: String;
  Begin
  N := ChangeFileExt(Name, '.ans');
  If Name = '' Then N := 'screen.ans';
  If Not Ui.Input('Export CP437 .ans', N, 200) Or (N = '') Then
    Exit;
  If mfFileExists(N) Then
    If Ui.Ask('Overwrite ' + ExtractFileName(N) + '? (Y/N)', 'YN') <> 'Y' Then
      Exit;
  If U8WriteBytes(N, U8ToAns(G), True) Then
    SetMsg('wrote ' + ExtractFileName(N) + ' (CP437, 16 colours)')
  Else
    SetMsg('cannot write ' + N);
  End;


Procedure TU8Editor.Preview;
  Var
    T: TTuiGrid;
    K: TTuiKey;
    View: Integer;
    Cap: String;
  Begin
  T := TTuiGrid.Create(G.W, G.H);
  View := 1;
  Try
    While True Do
      Begin
      Case View Of
        1: Begin U8Preview(G, T, True, 0); Cap := '1  a caller with CP437 and 16 colours'; End;
        2: Begin U8Preview(G, T, False, 0); Cap := '2  UTF-8 with 16 colours'; End;
        3: Begin U8Preview(G, T, False, 1); Cap := '3  UTF-8 with 256 colours'; End;
      End;
      S.Clear;
      S.ShowGrid(T, 0, 0, 0, 0, G.W, G.H);
      S.PutText(0, G.H, StringOfChar(' ', S.Cols), TuiIndex(0), TuiIndex(7), 0);
      S.PutText(1, G.H, 'Preview: ' + Cap + '   (1 2 3 change, any other key ends)', TuiIndex(0), TuiIndex(7), 0);
      S.PutText(0, G.H + 1, StringOfChar(' ', S.Cols), TuiIndex(15), TuiIndex(0), 0);
      S.SetCursor(0, 0, False);
      S.Flush;
      If Not Ui.GetKey(K) Then
        Exit;
      If (K.Kind = kkChar) And (K.Mods = 0) And (K.Ch >= Ord('1')) And (K.Ch <= Ord('3')) Then
        View := K.Ch - Ord('0')
      Else If (K.Kind = kkChar) Or (K.Kind = kkKey) Then
        Break;
      End;
  Finally
    T.Free;
  End;
  End;


Procedure TU8Editor.ImportPicture;
  Var
    P, U, D: String;
    N: Integer;
    Syms: String;
  Begin
  D := PicDir;
  If (D = '') Or (Not mfDirExists(D)) Then
    Begin
    If Name = '' Then D := '.' Else D := ExtractFileDir(mfExpand(Name));
    End;
  If Not TuiChooseFile(Ui, 'Picture (chafa)', D, '.png,.jpg,.jpeg,.gif,.webp,.bmp,.tif,.tiff,.svg,.avif,.heic,.jxl,.qoi,.ico', P) Or (P = '') Then
    Exit;
  If mfDirExists(P) Then
    Begin
    SetMsg(P + ' is a folder');
    Exit;
    End;
  PicDir := ExtractFileDir(mfExpand(P));
  If Not mfFileExists(P) Then
    Begin
    SetMsg('no such file: ' + P);
    Exit;
  End;
  N := Ui.Menu('Characters', ['blocks, borders (CP437 callers see it too)', 'sextants and blocks', 'Braille (fine detail, one colour a cell)', 'everything chafa has'], 0);
  If N < 0 Then
    Exit;
  Case N Of
    0: Syms := 'block+border+space';
    1: Syms := 'block+sextant+space';
    2: Syms := 'braille+space';
  Else
    Syms := 'all';
  End;
  If Not ChafaPicture(P, Syms, G.W - CX, G.H - CY, U) Then
    Begin
    SetMsg('chafa failed or is not installed (apt install chafa)');
    Exit;
  End;
  DoPaste(U);
  SetMsg('imported ' + ExtractFileName(P) + ' at the cursor');
  End;


Function TU8Editor.OpenAns(Const FName: String): Boolean;
  Var
    Raw: String;
    T: TTuiGrid;
    Info: TU8LoadInfo;
  Begin
  OpenAns := False;
  If Not U8ReadBytes(FName, Raw) Then
    Begin
    SetMsg('cannot read ' + FName);
    Exit;
    End;
  T := TTuiGrid.Create(G.W, G.H);
  FillChar(Info, SizeOf(Info), 0);
  U8Load(T, AnsToUtf(Raw), Info);
  G.TakeFrom(T);
  T.Free;
  Name := ChangeFileExt(FName, '.utf');
  Modified := True;
  CX := 0;
  CY := 0;
  ClearHistory;
  SetMsg('CP437 ' + ExtractFileName(FName) + ' converted: Save writes ' + ExtractFileName(Name));
  OpenAns := True;
  End;


Procedure TU8Editor.SelFrame;
  Var
    X0, Y0, X1, Y1, X, Y: Integer;
  Begin
  If Not SelRect(X0, Y0, X1, Y1) Then
    Begin
    SetMsg('select the corners first (Shift and the arrows)');
    Exit;
    End;
  If (X1 <= X0) Or (Y1 <= Y0) Then
    Begin
    SetMsg('the selection is too small for a frame');
    Exit;
    End;
  Push(False);
  FrameBox(X0, Y0, X1, Y1);
  SelOn := False;
  End;


Procedure TU8Editor.CycleLine;
  Begin
  LineStyle := (LineStyle + 1) Mod 5;
  If LineStyle = 0 Then
    SetMsg('lines off: the arrows move again')
  Else
    SetMsg('lines: ' + LineNames[LineStyle] + ' (the arrows draw the cell they leave; Space draws this one; Alt-L next style)');
  End;


Procedure TU8Editor.CharPick;
  Var
    U: LongWord;
  Begin
  U := FillCh;
  If TuiPickChar(Ui, Recent, U) Then
    Begin
    FillCh := U;
    If SelOn Then
      SetMsg('Alt-F fills the selection with it')
    Else If TuiCharWidth(U) = 0 Then
      Begin
      Push(True);
      TypeChar(U);
      End
    Else
      Begin
      Push(True);
      TypeChar(U);
      End;
    End;
  End;


{ ------------------------------------------------------------------ files }

Function TU8Editor.OpenFile(Const FName: String): Boolean;
  Var
    T: TTuiGrid;
    Info: TU8LoadInfo;
    M: String;
  Begin
  OpenFile := False;
  If (LowerCase(ExtractFileExt(FName)) = '.ans') Or (LowerCase(ExtractFileExt(FName)) = '.avt') Then
    Begin
    OpenFile := OpenAns(FName);
    Exit;
    End;
  T := TTuiGrid.Create(G.W, G.H);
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
  SetGridIce(G, False);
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
