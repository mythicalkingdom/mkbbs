{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKU8Scr;   {mkdraw8: the screen: a frame of cells, written to a UTF-8 terminal as the changes since the last frame}

{$MODE OBJFPC}
{$H+}

{
     The program draws into Next (a TU8Grid the size of the terminal: the canvas through ShowGrid, the menus and the status line through PutText).  Render
     compares Next with Last (what the terminal shows) and returns the escape sequences that make the terminal show Next: for every run of changed
     cells a cursor position, the colours where they change, the text.  The cursor is positioned again after a wide character or a character with
     combining marks, so a terminal that measures one of them differently cannot shift the rest of the row.  The terminal is not asked for anything.

     Render does not touch the terminal; Open / Close / Flush / ReadByte do (Unix, and Windows 10 1809 or later through MKU8Key's console functions).  Colours are cut to what the terminal has
     (Depth: 0 16 colours, 1 256, 2 24 bit; the cells keep their colour).  Open uses the alternate screen with autowrap off; Close and an exit of the program put the terminal back.
}

Interface

Uses MKU8Cell;

Type
  TU8Screen = Class
    Cols, Rows: Integer;
    Depth: Byte;
    Next, Last: TU8Grid;
    CurX, CurY: Integer;
    CurVisible: Boolean;
    Mouse: Boolean;                                                             {Open also switches the mouse and paste reports on (MKU8Key)}
    Constructor Create(ACols, ARows: Integer; ADepth: Byte);
    Destructor Destroy; Override;
    Procedure Clear;                                                            {Next: every cell empty}
    Procedure ShowGrid(G: TU8Grid; OffX, OffY, ScrX, ScrY, CW, CH: Integer);    {a rectangle of G (from OffX, OffY) at ScrX, ScrY of the frame}
    Procedure PutText(X, Y: Integer; Const S: String; Fg, Bg: TU8Colour; Flags: Byte);   {UTF-8 text}
    Procedure SetCursor(X, Y: Integer; Visible: Boolean);
    Function  Render: String;                                                   {the sequences for the changes (''  when there are none); Last becomes Next}
    Procedure Resize(ACols, ARows: Integer);                                    {the terminal has another size: new frames, the next Render draws everything}
    Procedure Invalidate;                                                       {the terminal shows something else: the next Render clears it and draws everything}
    Function  Open: Boolean;                                                    {the terminal in raw mode on the alternate screen}
    Procedure Close;
    Procedure Flush;                                                            {Render and write it}
    Function  ReadByte(TimeoutMs: Integer): Integer;                            {a byte of the keyboard; -1 after the time (-1: wait for ever)}
    Private
    Valid: Boolean;
    PenOk: Boolean;
    PenFg, PenBg: TU8Colour;
    PenFl: Byte;
    LastCurX, LastCurY: Integer;
    LastCurVisible, LastCurValid: Boolean;
    End;

Function TerminalSize(Var Cols, Rows: Integer): Boolean;                        {of the terminal of the program}
Function TerminalDepth: Byte;                                                   {colours of the terminal (COLORTERM, TERM): 0, 1 or 2}
Function TerminalUtf8: Boolean;                                                 {the locale says UTF-8 (LC_ALL, LC_CTYPE, LANG)}
Function TerminalLocaleSet: Boolean;                                            {the locale says something (so a probe of the terminal is not needed to tell it is not UTF-8)}


Implementation

Uses SysUtils, {$IFDEF UNIX}BaseUnix, Termio, {$ENDIF} MKU8File, MKU8Key, MKExtColor;

Const
  Esc = #27;


Constructor TU8Screen.Create(ACols, ARows: Integer; ADepth: Byte);
  Begin
  Inherited Create;
  Cols := ACols;
  Rows := ARows;
  Depth := ADepth;
  Next := TU8Grid.Create(Cols, Rows);
  Last := TU8Grid.Create(Cols, Rows);
  CurX := 0;
  CurY := 0;
  CurVisible := False;
  Mouse := False;
  Valid := False;
  LastCurValid := False;
  End;


Destructor TU8Screen.Destroy;
  Begin
  Close;
  Next.Free;
  Last.Free;
  Inherited Destroy;
  End;


Procedure TU8Screen.Clear;
  Begin
  Next.Clear;
  End;


Procedure TU8Screen.ShowGrid(G: TU8Grid; OffX, OffY, ScrX, ScrY, CW, CH: Integer);
  Begin
  Next.CopyFrom(G, OffX, OffY, CW, CH, ScrX, ScrY);
  End;


Procedure TU8Screen.PutText(X, Y: Integer; Const S: String; Fg, Bg: TU8Colour; Flags: Byte);
  Var
    I: Integer;
    U: LongWord;
  Begin
  I := 1;
  While I <= Length(S) Do
    Begin
    U := U8Decode(S, I);
    If CharWidth(U) = 0 Then
      Next.AddMark(X - 1, Y, U)
    Else
      Begin
      Next.Put(X, Y, U, Fg, Bg, Flags);
      Inc(X, CharWidth(U));
      End;
    End;
  End;


Procedure TU8Screen.SetCursor(X, Y: Integer; Visible: Boolean);
  Begin
  CurX := X;
  CurY := Y;
  CurVisible := Visible;
  End;


Procedure TU8Screen.Resize(ACols, ARows: Integer);
  Begin
  Cols := ACols;
  Rows := ARows;
  Next.Free;
  Last.Free;
  Next := TU8Grid.Create(Cols, Rows);
  Last := TU8Grid.Create(Cols, Rows);
  Invalidate;
  End;


Procedure TU8Screen.Invalidate;
  Begin
  Valid := False;
  LastCurValid := False;
  End;


Function TU8Screen.Render: String;
  Var
    X, Y: Integer;
    R, Body: String;
    C: PU8Cell;
    Again: Boolean;                     {a cursor position is needed before the next cell of the run}


  Function Differs(AX, AY: Integer): Boolean;
    Begin
    Differs := Not Next.Same(AX, AY, Last, AX, AY);
    End;


  Function Cup(AX, AY: Integer): String;
    Begin
    Cup := Esc + '[' + IntToStr(AY + 1) + ';' + IntToStr(AX + 1) + 'H';
    End;


  Begin
  Body := '';
  If Not Valid Then
    Begin
    Body := Esc + '[0m' + Esc + '[2J';
    Last.Clear;
    PenOk := True;
    PenFg := 0;
    PenBg := 0;
    PenFl := 0;
    Valid := True;
    End;
  For Y := 0 To Rows - 1 Do
    Begin
    X := 0;
    While X < Cols Do
      Begin
      C := Next.At(X, Y);
      If (C^.Width = 0) Or Not Differs(X, Y) Then
        Begin
        Inc(X);
        Continue;
        End;
      Body := Body + Cup(X, Y);                                         {a run of changed cells}
      Again := False;
      While X < Cols Do
        Begin
        C := Next.At(X, Y);
        If C^.Width = 0 Then
          Begin
          Inc(X);                                                       {the right half of a wide character: the terminal has moved over it}
          Continue;
          End;
        If Not Differs(X, Y) Then
          Break;
        If Again Then
          Body := Body + Cup(X, Y);
        If (Not PenOk) Or (C^.Fg <> PenFg) Or (C^.Bg <> PenBg) Or (C^.Flags <> PenFl) Then
          Begin
          Body := Body + U8Sgr(C^.Fg, C^.Bg, C^.Flags, Depth);
          PenOk := True;
          PenFg := C^.Fg;
          PenBg := C^.Bg;
          PenFl := C^.Flags;
          End;
        Body := Body + Next.CellText(X, Y);
        Again := (C^.Width = 2) Or (C^.Mark <> 0);
        Inc(X);
        End;
      End;
    End;
  If Body <> '' Then
    Begin
    Last.Clear;
    Last.CopyFrom(Next, 0, 0, Cols, Rows, 0, 0);
    R := Esc + '[?2026h' + Esc + '[?25l' + Body;
    If CurVisible Then
      R := R + Cup(CurX, CurY) + Esc + '[?25h';
    R := R + Esc + '[?2026l';
    LastCurX := CurX;
    LastCurY := CurY;
    LastCurVisible := CurVisible;
    LastCurValid := True;
    End
  Else If (Not LastCurValid) Or (CurVisible <> LastCurVisible) Or (CurVisible And ((CurX <> LastCurX) Or (CurY <> LastCurY))) Then
    Begin
    If CurVisible Then
      R := Cup(CurX, CurY) + Esc + '[?25h'
    Else
      R := Esc + '[?25l';
    LastCurX := CurX;
    LastCurY := CurY;
    LastCurVisible := CurVisible;
    LastCurValid := True;
    End
  Else
    R := '';
  Render := R;
  End;


{ ------------------------------------------------------------------ the terminal }

Function TerminalDepth: Byte;
  Var
    C: String;
  Begin
  C := LowerCase(GetEnvironmentVariable('COLORTERM'));
  If (Pos('truecolor', C) > 0) Or (Pos('24bit', C) > 0) Then
    TerminalDepth := 2
  {$IFDEF MSWINDOWS}
  Else If GetEnvironmentVariable('TERM') = '' Then
    TerminalDepth := 2                               {Windows Terminal and the console host of Windows 10 have 24 bit colours}
  {$ENDIF}
  Else
    TerminalDepth := TermColors(GetEnvironmentVariable('TERM'));
  End;


Function LocaleText: String;
  Begin
  LocaleText := GetEnvironmentVariable('LC_ALL');
  If LocaleText = '' Then
    LocaleText := GetEnvironmentVariable('LC_CTYPE');
  If LocaleText = '' Then
    LocaleText := GetEnvironmentVariable('LANG');
  End;


Function TerminalUtf8: Boolean;
  Var
    S: String;
  Begin
  S := LowerCase(LocaleText);
  TerminalUtf8 := (Pos('utf-8', S) > 0) Or (Pos('utf8', S) > 0);
  {$IFDEF MSWINDOWS}
  TerminalUtf8 := True;                              {the console is set to code page 65001 by Open}
  {$ENDIF}
  End;


Function TerminalLocaleSet: Boolean;
  Begin
  TerminalLocaleSet := LocaleText <> '';
  End;


{$IFDEF UNIX}
Var
  GOpen: Boolean = False;
  GSaved: Termios;


Procedure WriteOut(Const S: String);
  Var
    N, K: LongInt;
  Begin
  N := 0;
  While N < Length(S) Do
    Begin
    K := fpWrite(1, S[N + 1], Length(S) - N);
    If K <= 0 Then
      Begin
      If (K < 0) And (fpGetErrno = ESysEINTR) Then
        Continue;
      Break;
      End;
    Inc(N, K);
    End;
  End;


Procedure RestoreTty;
  Begin
  If Not GOpen Then
    Exit;
  GOpen := False;
  KeysOff;
  WriteOut(Esc + '[0m' + Esc + '[?25h' + Esc + '[?7h' + Esc + '[?1049l');
  TCSetAttr(0, TCSANOW, GSaved);
  End;


Procedure OnSignal(Sig: LongInt); cdecl;
  Begin
  RestoreTty;
  Halt(1);
  End;


Function TerminalSize(Var Cols, Rows: Integer): Boolean;
  Var
    WS: TWinSize;
  Begin
  TerminalSize := False;
  If fpIoctl(1, TIOCGWINSZ, @WS) <> 0 Then
    Exit;
  If (WS.ws_col = 0) Or (WS.ws_row = 0) Then
    Exit;
  Cols := WS.ws_col;
  Rows := WS.ws_row;
  TerminalSize := True;
  End;


Function TU8Screen.Open: Boolean;
  Var
    T: Termios;
  Begin
  Open := False;
  If GOpen Then
    Exit;
  If (IsATTY(0) = 0) Or (IsATTY(1) = 0) Then
    Exit;
  TCGetAttr(0, GSaved);
  T := GSaved;
  CFMakeRaw(T);
  TCSetAttr(0, TCSANOW, T);
  GOpen := True;
  FpSignal(SIGTERM, SignalHandler(@OnSignal));
  FpSignal(SIGHUP, SignalHandler(@OnSignal));
  WriteOut(Esc + '[?1049h' + Esc + '[?7l' + Esc + '[?25l');
  If Mouse Then
    KeysOn;
  Invalidate;
  Open := True;
  End;


Procedure TU8Screen.Close;
  Begin
  RestoreTty;
  Invalidate;
  End;


Procedure TU8Screen.Flush;
  Begin
  WriteOut(Render);
  End;


Function TU8Screen.ReadByte(TimeoutMs: Integer): Integer;
  Var
    P: TPollFD;
    B: Byte;
    K: LongInt;
  Begin
  ReadByte := -1;
  P.fd := 0;
  P.events := POLLIN;
  P.revents := 0;
  K := fpPoll(@P, 1, TimeoutMs);
  If K <= 0 Then
    Exit;
  If fpRead(0, B, 1) = 1 Then
    ReadByte := B;
  End;


Initialization
  AddExitProc(@RestoreTty);

{$ELSE}
{ Windows: MKU8Key.ConsoleOpen puts the console in UTF-8 with virtual terminal output and input (Windows 10 1809 or later); the output is the same escape sequences as on Unix. }
Var
  GOpen: Boolean = False;


Procedure RestoreTty;
  Begin
  If Not GOpen Then
    Exit;
  GOpen := False;
  KeysOff;
  WriteTerm(Esc + '[0m' + Esc + '[?25h' + Esc + '[?7h' + Esc + '[?1049l');
  ConsoleClose;
  End;


Function TerminalSize(Var Cols, Rows: Integer): Boolean;
  Begin
  TerminalSize := ConsoleSize(Cols, Rows);
  End;


Function TU8Screen.Open: Boolean;
  Begin
  Open := False;
  If GOpen Then
    Exit;
  If Not ConsoleOpen Then
    Exit;
  GOpen := True;
  WriteTerm(Esc + '[?1049h' + Esc + '[?7l' + Esc + '[?25l');
  If Mouse Then
    KeysOn;
  Invalidate;
  Open := True;
  End;


Procedure TU8Screen.Close;
  Begin
  RestoreTty;
  Invalidate;
  End;


Procedure TU8Screen.Flush;
  Begin
  WriteTerm(Render);
  End;


Function TU8Screen.ReadByte(TimeoutMs: Integer): Integer;
  Begin
  ReadByte := ReadRaw(TimeoutMs);
  End;


Initialization
  AddExitProc(@RestoreTty);

{$ENDIF}


End.
