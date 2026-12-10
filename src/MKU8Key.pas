{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKU8Key;   {mkdraw8: the keyboard and the mouse of a UTF-8 terminal}

{$MODE OBJFPC}
{$H+}

{
     The bytes of the terminal become events: a character (a Unicode code point, with Ctrl and Alt), a key (arrows, Home, End, PgUp, PgDn, Ins, Del, Backspace, Enter, Tab, Esc,
     F1..F12, with Shift, Ctrl and Alt), a mouse report (SGR form: press, release, drag, wheel; the cell, 0 based), a paste (bracketed paste: the text as one event) and a
     resize (SIGWINCH).  A lone Esc is told from the start of a key sequence by waiting 40 ms for the next byte.

     TU8KeyParser takes bytes and gives events (no terminal in it: tests/mkdraw8test.pas feeds it); ReadKey reads the terminal (Unix: poll and read; Windows: console input records, as the plan
     says: the program uses only this interface).  The keys come from the same xterm / VT100 / Linux console / rxvt sequences as MKKbd reads, here with Unicode text and without Free Vision.
}

Interface

Const
  kmShift = 1;                          {Mods}
  kmAlt = 2;
  kmCtrl = 4;

  kUp = 1; kDown = 2; kRight = 3; kLeft = 4; kHome = 5; kEnd = 6; kPgUp = 7; kPgDn = 8; kIns = 9; kDel = 10;
  kBack = 11; kEnter = 12; kTab = 13; kEsc = 14;
  kF1 = 21; kF2 = 22; kF3 = 23; kF4 = 24; kF5 = 25; kF6 = 26; kF7 = 27; kF8 = 28; kF9 = 29; kF10 = 30; kF11 = 31; kF12 = 32;

  maDown = 1;                           {mouse actions}
  maUp = 2;
  maDrag = 3;
  maWheelUp = 4;
  maWheelDown = 5;

Type
  TU8KeyKind = (kkNone, kkChar, kkKey, kkMouse, kkPaste, kkResize, kkReport);

  TU8Key = Record
    Kind: TU8KeyKind;
    Ch: LongWord;                       {kkChar: the character (a Ctrl-letter is the letter, with kmCtrl)}
    Code: Word;                         {kkKey: kUp .. kF12}
    Mods: Byte;                         {kmShift, kmAlt, kmCtrl}
    MX, MY: Integer;                    {kkMouse: the cell, 0 based; kkReport: Code 1 = an answer to the query of a mode (MX the mode, MY 0 unknown, 1 set, 2 reset, 3 and 4 fixed), Code 2 = the size of a cell in pixels (MX wide, MY high)}
    FX, FY: Integer;                    {kkMouse: where in the cell, 0..999 (500 when the terminal reports cells only)}
    Btn: Byte;                          {kkMouse: 1 left, 2 middle, 3 right}
    Act: Byte;                          {kkMouse: maDown ...}
    Text: String;                       {kkPaste: the pasted text (UTF-8)}
    End;

  TU8KeyParser = Object
    Buf: String;
    InPaste: Boolean;
    PasteText: String;
    Procedure Init;
    Procedure Feed(Const S: String);
    Function  Next(Var K: TU8Key; AtEnd: Boolean): Boolean;     {an event; False when the bytes are not enough (AtEnd: nothing more is coming: a lone Esc is an Esc)}
    Function  Pending: Boolean;                                  {bytes are held (the start of a sequence)}
    End;

Procedure KeysOn;                                                {the terminal's mouse and paste reports on (and the resize signal)}
Var
  KeyGone: Boolean;                                                {ReadKey ended because the terminal is gone (and not because the time was up)}

Procedure QueryPixelMouse;                                       {asks whether the terminal has the pixel mouse (mode 1016) and how big a cell is; the answers come as kkReport}
Procedure SetPixelMouse(CellW, CellH: Integer);                  {mode 1016 on: from now on ReadKey gives the cell and the place in it}
Function  PixelMouseOn: Boolean;
Procedure KeysOff;
Function  ReadKey(Var K: TU8Key; TimeoutMs: Integer): Boolean;   {False after the time (-1: wait for ever)}
Function  ReadRaw(TimeoutMs: Integer): Integer;                  {one byte: -1 after the time; for the terminal's answers}
Procedure WriteTerm(Const S: String);                            {bytes to the terminal (a console on Windows)}
Function  ConsoleOpen: Boolean;                                  {Windows: the console in UTF-8, virtual terminal output and input, the window events; False when it cannot (an old console host, not a console).  Unix: True}
Procedure ConsoleClose;                                          {Windows: the modes and code pages as they were}
Function  ConsoleSize(Var Cols, Rows: Integer): Boolean;         {Windows: the size of the window}
Function  ProbeUtf8: Integer;                                    {the terminal in raw mode: 2 it shows UTF-8, 1 it shows CP437, 0 no answer (CR, the bytes C3 A9 and ESC[6n; the column of the answer says)}


Implementation

Uses SysUtils, {$IFDEF UNIX}BaseUnix{$ELSE}Windows{$ENDIF}, MKU8Cell;

Const
  Esc = #27;
  PasteEnd = #27'[201~';


Procedure TU8KeyParser.Init;
  Begin
  Buf := '';
  InPaste := False;
  PasteText := '';
  End;


Procedure TU8KeyParser.Feed(Const S: String);
  Begin
  Buf := Buf + S;
  End;


Function TU8KeyParser.Pending: Boolean;
  Begin
  Pending := (Buf <> '') Or InPaste;
  End;


Function ModsOf(M: Integer): Byte;
  Begin
  Dec(M);
  If M < 0 Then M := 0;
  ModsOf := M And 7;
  End;


Function KeyOfTilde(N: Integer): Word;
  Begin
  Case N Of
    1, 7: KeyOfTilde := kHome;
    2: KeyOfTilde := kIns;
    3: KeyOfTilde := kDel;
    4, 8: KeyOfTilde := kEnd;
    5: KeyOfTilde := kPgUp;
    6: KeyOfTilde := kPgDn;
    11..15: KeyOfTilde := kF1 + (N - 11);
    17..21: KeyOfTilde := kF6 + (N - 17);
    23: KeyOfTilde := kF11;
    24: KeyOfTilde := kF12;
  Else
    KeyOfTilde := 0;
  End;
  End;


Function KeyOfFinal(F: Char): Word;
  Begin
  Case F Of
    'A': KeyOfFinal := kUp;
    'B': KeyOfFinal := kDown;
    'C': KeyOfFinal := kRight;
    'D': KeyOfFinal := kLeft;
    'H': KeyOfFinal := kHome;
    'F': KeyOfFinal := kEnd;
    'P': KeyOfFinal := kF1;
    'Q': KeyOfFinal := kF2;
    'R': KeyOfFinal := kF3;
    'S': KeyOfFinal := kF4;
  Else
    KeyOfFinal := 0;
  End;
  End;


Function TU8KeyParser.Next(Var K: TU8Key; AtEnd: Boolean): Boolean;
  Var
    I, J, E, N, Cnt: Integer;
    B: Byte;
    P: Array[0..3] Of Integer;
    Fin: Char;
    Priv: Boolean;
    Cp: LongWord;
    Mods: Byte;
    PreCh: Char;
    Inter: String;


  Procedure Reset;
    Begin
    FillChar(K, SizeOf(K), 0);
    K.Text := '';
    End;


  Function Utf8Len(First: Byte): Integer;
    Begin
    If First < $80 Then Utf8Len := 1
    Else If (First >= $C2) And (First <= $DF) Then Utf8Len := 2
    Else If (First >= $E0) And (First <= $EF) Then Utf8Len := 3
    Else If (First >= $F0) And (First <= $F4) Then Utf8Len := 4
    Else Utf8Len := 1;
    End;


  Function TakeChar(Start: Integer; Var Used: Integer; Var U: LongWord): Boolean;   {the character at Buf[Start]; False when its bytes are not all there}
    Var
      L, Q: Integer;
    Begin
    L := Utf8Len(Ord(Buf[Start]));
    If Start + L - 1 > Length(Buf) Then
      Begin
      If Not AtEnd Then
        Begin
        TakeChar := False;
        Exit;
        End;
      L := Length(Buf) - Start + 1;
      End;
    Q := Start;
    U := U8Decode(Buf, Q);
    Used := Q - Start;
    TakeChar := True;
    End;


  Begin
  Next := False;
  Reset;
  If InPaste Then
    Begin
    E := Pos(PasteEnd, Buf);
    If E > 0 Then
      Begin
      PasteText := PasteText + Copy(Buf, 1, E - 1);
      Delete(Buf, 1, E + Length(PasteEnd) - 1);
      InPaste := False;
      K.Kind := kkPaste;
      K.Text := PasteText;
      PasteText := '';
      Next := True;
      End
    Else If Length(Buf) > Length(PasteEnd) Then
      Begin                                           {keep the last bytes: they may be the start of the end marker}
      PasteText := PasteText + Copy(Buf, 1, Length(Buf) - Length(PasteEnd) + 1);
      Delete(Buf, 1, Length(Buf) - Length(PasteEnd) + 1);
      End;
    Exit;
    End;
  If Buf = '' Then
    Exit;
  B := Ord(Buf[1]);
  If B = 27 Then
    Begin
    If Length(Buf) = 1 Then
      Begin
      If AtEnd Then
        Begin
        Delete(Buf, 1, 1);
        K.Kind := kkKey;
        K.Code := kEsc;
        Next := True;
        End;
      Exit;
      End;
    If Buf[2] = Esc Then
      Begin
      Delete(Buf, 1, 1);
      K.Kind := kkKey;
      K.Code := kEsc;
      Next := True;
      Exit;
      End;
    If (Buf[2] = '[') Or (Buf[2] = 'O') Then
      Begin
      I := 3;
      Priv := False;
      PreCh := #0;
      Inter := '';
      If (I <= Length(Buf)) And (Buf[2] = '[') And (Buf[I] In ['<', '?', '>', '=']) Then
        Begin
        Priv := Buf[I] = '<';
        PreCh := Buf[I];
        Inc(I);
        End;
      FillChar(P, SizeOf(P), 0);
      Cnt := 0;
      While (I <= Length(Buf)) And (Buf[I] In ['0'..'9', ';']) Do
        Begin
        If Buf[I] = ';' Then
          Begin
          If Cnt < 3 Then Inc(Cnt);
          End
        Else
          P[Cnt] := P[Cnt] * 10 + (Ord(Buf[I]) - 48);
        Inc(I);
        End;
      If (I <= Length(Buf)) And (Buf[2] = '[') And (Buf[I] = '[') Then
        Begin                                         {Linux console: ESC [ [ A .. E = F1 .. F5}
        If I + 1 > Length(Buf) Then
          Begin
          If AtEnd Then Delete(Buf, 1, Length(Buf));
          Exit;
          End;
        N := Ord(Buf[I + 1]) - Ord('A');
        Delete(Buf, 1, I + 1);
        If (N >= 0) And (N <= 4) Then
          Begin
          K.Kind := kkKey;
          K.Code := kF1 + N;
          Next := True;
          End;
        Exit;
        End;
      While (I <= Length(Buf)) And (Buf[I] In [' '..'/']) Do
        Begin
        Inter := Inter + Buf[I];                      {intermediate bytes}
        Inc(I);
        End;
      If I > Length(Buf) Then
        Begin
        If AtEnd Then
          Delete(Buf, 1, Length(Buf));                {cut off: forget it}
        Exit;
        End;
      Fin := Buf[I];
      J := I;
      Delete(Buf, 1, J);
      Mods := 0;
      If Priv Then
        Begin                                         {SGR mouse: ESC [ < button ; column ; row M / m}
        If (Fin = 'M') Or (Fin = 'm') Then
          Begin
          K.Kind := kkMouse;
          K.MX := P[1] - 1;
          K.MY := P[2] - 1;
          K.FX := 500;
          K.FY := 500;
          K.Mods := 0;
          If P[0] And 4 <> 0 Then K.Mods := K.Mods Or kmShift;
          If P[0] And 8 <> 0 Then K.Mods := K.Mods Or kmAlt;
          If P[0] And 16 <> 0 Then K.Mods := K.Mods Or kmCtrl;
          If P[0] And 64 <> 0 Then
            Begin
            If P[0] And 1 = 0 Then K.Act := maWheelUp Else K.Act := maWheelDown;
            End
          Else
            Begin
            K.Btn := (P[0] And 3) + 1;
            If K.Btn > 3 Then K.Btn := 0;
            If Fin = 'm' Then
              K.Act := maUp
            Else If P[0] And 32 <> 0 Then
              K.Act := maDrag
            Else
              K.Act := maDown;
            End;
          Next := True;
          End
        Else
          Next := Next(K, AtEnd);
        Exit;
        End;
      If Cnt >= 1 Then
        Mods := ModsOf(P[1]);
      If (Fin = 'y') And (PreCh = '?') And (Pos('$', Inter) > 0) Then
        Begin                                         {the answer to a query of a mode: ESC [ ? mode ; value $ y}
        K.Kind := kkReport;
        K.Code := 1;
        K.MX := P[0];
        K.MY := P[1];
        Next := True;
        Exit;
        End;
      If (Fin = 't') And (PreCh = #0) And (P[0] = 6) And (Cnt >= 2) Then
        Begin                                         {the size of a cell: ESC [ 6 ; height ; width t}
        K.Kind := kkReport;
        K.Code := 2;
        K.MX := P[2];
        K.MY := P[1];
        Next := True;
        Exit;
        End;
      If (Fin = '~') And (P[0] = 200) Then
        Begin
        InPaste := True;
        PasteText := '';
        Next := Next(K, AtEnd);                       {the text may already be there}
        Exit;
        End;
      If Fin = '~' Then
        N := KeyOfTilde(P[0])
      Else If Fin = 'Z' Then
        Begin
        N := kTab;
        Mods := Mods Or kmShift;
        End
      Else If Fin = 'u' Then
        Begin                                         {CSI code ; mods u (the fixterms / kitty form)}
        If P[0] = 27 Then
          Begin K.Kind := kkKey; K.Code := kEsc; K.Mods := Mods; Next := True; End
        Else If P[0] = 13 Then
          Begin K.Kind := kkKey; K.Code := kEnter; K.Mods := Mods; Next := True; End
        Else If P[0] = 9 Then
          Begin K.Kind := kkKey; K.Code := kTab; K.Mods := Mods; Next := True; End
        Else If P[0] = 127 Then
          Begin K.Kind := kkKey; K.Code := kBack; K.Mods := Mods; Next := True; End
        Else If P[0] >= 32 Then
          Begin K.Kind := kkChar; K.Ch := P[0]; K.Mods := Mods; Next := True; End;
        Exit;
        End
      Else
        N := KeyOfFinal(Fin);
      If N <> 0 Then
        Begin
        K.Kind := kkKey;
        K.Code := N;
        K.Mods := Mods;
        Next := True;
        End
      Else
        Next := Next(K, AtEnd);                       {a sequence that means nothing: dropped, go on with what follows}
      Exit;
      End;
    { ESC and a character: Alt }
    If Not TakeChar(2, I, Cp) Then
      Exit;
    Delete(Buf, 1, 1 + I);
    Mods := kmAlt;
    If Cp = 127 Then
      Begin K.Kind := kkKey; K.Code := kBack; K.Mods := Mods; End
    Else If Cp = 13 Then
      Begin K.Kind := kkKey; K.Code := kEnter; K.Mods := Mods; End
    Else If Cp = 9 Then
      Begin K.Kind := kkKey; K.Code := kTab; K.Mods := Mods; End
    Else If (Cp >= 1) And (Cp <= 26) Then
      Begin K.Kind := kkChar; K.Ch := Cp + 96; K.Mods := Mods Or kmCtrl; End
    Else
      Begin K.Kind := kkChar; K.Ch := Cp; K.Mods := Mods; End;
    Next := True;
    Exit;
    End;
  Case B Of
    13, 10: Begin K.Kind := kkKey; K.Code := kEnter; End;
    9: Begin K.Kind := kkKey; K.Code := kTab; End;
    8, 127: Begin K.Kind := kkKey; K.Code := kBack; End;
    0: Begin K.Kind := kkChar; K.Ch := 32; K.Mods := kmCtrl; End;
    1..7, 11, 12, 14..26:
      Begin
      K.Kind := kkChar;
      K.Ch := B + 96;
      K.Mods := kmCtrl;
      End;
    28..31: Begin Delete(Buf, 1, 1); Exit; End;
  Else
    Begin
    If Not TakeChar(1, I, Cp) Then
      Exit;
    Delete(Buf, 1, I);
    K.Kind := kkChar;
    K.Ch := Cp;
    Next := True;
    Exit;
    End;
  End;
  Delete(Buf, 1, 1);
  Next := True;
  End;


{ ------------------------------------------------------------------ the terminal }

Var
  Parser: TU8KeyParser;
  Resized: Boolean = False;
  Hooked: Boolean = False;
  PixelW: Integer = 0;
  PixelH: Integer = 0;

{$IFDEF UNIX}
Procedure OnWinch(Sig: LongInt); cdecl;
  Begin
  Resized := True;
  End;


Procedure WriteOut(Const S: String);
  Begin
  If S <> '' Then
    fpWrite(1, S[1], Length(S));
  End;


Procedure HookResize;
  Begin
  FpSignal(SIGWINCH, SignalHandler(@OnWinch));
  End;


Function WaitByte(TimeoutMs: Integer): Boolean;   {a byte is there to read (False after the time or after a signal)}
  Var
    P: TPollFD;
  Begin
  P.fd := 0;
  P.events := POLLIN;
  P.revents := 0;
  WaitByte := fpPoll(@P, 1, TimeoutMs) > 0;
  End;


Procedure WriteTerm(Const S: String);
  Begin
  WriteOut(S);
  End;


Function ConsoleOpen: Boolean;
  Begin
  ConsoleOpen := True;
  End;


Procedure ConsoleClose;
  Begin
  End;


Function ConsoleSize(Var Cols, Rows: Integer): Boolean;
  Begin
  ConsoleSize := False;
  End;


Function ReadBytes(Var B; N: Integer): LongInt;   {bytes of the keyboard: > 0 how many, 0 the terminal is gone, -1 interrupted by a signal}
  Var
    K: LongInt;
  Begin
  K := fpRead(0, B, N);
  If K < 0 Then
    Begin
    If fpGetErrno = ESysEINTR Then
      ReadBytes := -1
    Else
      ReadBytes := 0;
    End
  Else
    ReadBytes := K;
  End;
{$ELSE}
{ Windows 10 1809 or later (Windows Terminal, conhost): the console is switched to virtual terminal input (keys and mouse come as the same escape sequences as on Unix, so TU8KeyParser is used
  as it is) and window input (a change of the size comes as an event).  The characters are read as console input records (UTF-16) and given on as UTF-8. }
Var
  HIn: THandle = 0;
  HOut: THandle = 0;
  Pend: String = '';                                {UTF-8 bytes read from the console and not given on yet}
  HiSur: Word = 0;                                  {the first half of a surrogate pair}


Procedure WriteOut(Const S: String);
  Var
    N: DWORD;
    P, L: Integer;
  Begin
  P := 1;
  While P <= Length(S) Do
    Begin
    L := Length(S) - P + 1;
    If L > 16384 Then L := 16384;
    If Not WriteFile(HOut, S[P], L, N, Nil) Or (N = 0) Then
      Break;
    Inc(P, N);
    End;
  End;


Procedure HookResize;
  Begin
  End;


Procedure WriteTerm(Const S: String);
  Begin
  WriteOut(S);
  End;


Const
  ModeProcessedOut = $0001;
  ModeVtOut = $0004;
  ModeNoAutoReturn = $0008;
  ModeWindowIn = $0008;
  ModeMouseIn = $0010;
  ModeExtended = $0080;                              {with no QuickEdit bit: the console's own selection by mouse is off}
  ModeVtIn = $0200;

Var
  OldIn, OldOut: DWORD;
  OldCpIn, OldCpOut: UINT;
  IsOpen: Boolean = False;


Function ConsoleOpen: Boolean;
  Begin
  ConsoleOpen := False;
  If IsOpen Then
    Begin
    ConsoleOpen := True;
    Exit;
    End;
  HIn := GetStdHandle(STD_INPUT_HANDLE);
  HOut := GetStdHandle(STD_OUTPUT_HANDLE);
  If (HIn = 0) Or (HIn = INVALID_HANDLE_VALUE) Or (HOut = 0) Or (HOut = INVALID_HANDLE_VALUE) Then
    Exit;
  If Not GetConsoleMode(HIn, OldIn) Then
    Exit;                                           {not a console}
  If Not GetConsoleMode(HOut, OldOut) Then
    Exit;
  OldCpIn := GetConsoleCP;
  OldCpOut := GetConsoleOutputCP;
  If Not SetConsoleMode(HOut, ModeProcessedOut Or ModeVtOut Or ModeNoAutoReturn) Then
    Exit;                                           {a console host without virtual terminal processing (before Windows 10 1511)}
  If Not SetConsoleMode(HIn, ModeVtIn Or ModeWindowIn Or ModeMouseIn Or ModeExtended) Then
    Begin
    SetConsoleMode(HOut, OldOut);
    Exit;                                           {no virtual terminal input (before Windows 10 1809)}
    End;
  SetConsoleOutputCP(65001);
  SetConsoleCP(65001);
  Pend := '';
  HiSur := 0;
  IsOpen := True;
  ConsoleOpen := True;
  End;


Procedure ConsoleClose;
  Begin
  If Not IsOpen Then
    Exit;
  IsOpen := False;
  SetConsoleMode(HIn, OldIn);
  SetConsoleMode(HOut, OldOut);
  SetConsoleOutputCP(OldCpOut);
  SetConsoleCP(OldCpIn);
  End;


Function ConsoleSize(Var Cols, Rows: Integer): Boolean;
  Var
    Info: TConsoleScreenBufferInfo;
  Begin
  ConsoleSize := False;
  HOut := GetStdHandle(STD_OUTPUT_HANDLE);
  If Not GetConsoleScreenBufferInfo(HOut, Info) Then
    Exit;
  Cols := Info.srWindow.Right - Info.srWindow.Left + 1;
  Rows := Info.srWindow.Bottom - Info.srWindow.Top + 1;
  ConsoleSize := (Cols > 0) And (Rows > 0);
  End;


Procedure AddUtf8(U: LongWord);
  Begin
  Pend := Pend + U8Encode(U);
  End;


Procedure TakeRecords;                              {the console input records that are waiting: characters to Pend, a size change to Resized}
  Var
    Rec: Array[0..63] Of TInputRecord;
    N: DWORD;
    I: Integer;
    W: Word;
  Begin
  N := 0;
  If Not ReadConsoleInputW(HIn, Rec[0], 64, N) Then
    Exit;
  For I := 0 To N - 1 Do
    Case Rec[I].EventType Of
      KEY_EVENT:
        If Rec[I].Event.KeyEvent.bKeyDown Then
          Begin
          W := Word(Rec[I].Event.KeyEvent.UnicodeChar);
          If W = 0 Then
            Continue;
          If (W >= $D800) And (W <= $DBFF) Then
            HiSur := W
          Else If (W >= $DC00) And (W <= $DFFF) Then
            Begin
            If HiSur <> 0 Then
              AddUtf8($10000 + ((LongWord(HiSur) - $D800) Shl 10) + (W - $DC00));
            HiSur := 0;
            End
          Else
            Begin
            HiSur := 0;
            AddUtf8(W);
            End;
          End;
      WINDOW_BUFFER_SIZE_EVENT: Resized := True;
    End;
  End;


Function WaitByte(TimeoutMs: Integer): Boolean;     {a byte is there to read (False after the time or after a change of the size)}
  Var
    T0: QWord;
    Left: Int64;
    R: DWORD;
  Begin
  WaitByte := True;
  T0 := GetTickCount64;
  While Pend = '' Do
    Begin
    If TimeoutMs < 0 Then
      Left := INFINITE
    Else
      Begin
      Left := TimeoutMs - Int64(GetTickCount64 - T0);
      If Left < 0 Then Left := 0;
      End;
    R := WaitForSingleObject(HIn, DWORD(Left));
    If R <> WAIT_OBJECT_0 Then
      Begin
      WaitByte := False;
      Exit;
      End;
    TakeRecords;
    If Resized And (Pend = '') Then
      Begin
      WaitByte := False;
      Exit;
      End;
    If (Pend = '') And (TimeoutMs >= 0) And (GetTickCount64 - T0 >= QWord(TimeoutMs)) Then
      Begin
      WaitByte := False;
      Exit;
      End;
    End;
  End;


Function ReadBytes(Var B; N: Integer): LongInt;
  Begin
  If Pend = '' Then
    If Not WaitByte(0) Then
      Begin
      ReadBytes := -1;
      Exit;
      End;
  If N > Length(Pend) Then N := Length(Pend);
  Move(Pend[1], B, N);
  Delete(Pend, 1, N);
  ReadBytes := N;
  End;
{$ENDIF}


Procedure KeysOn;
  Begin
  If Not Hooked Then
    Begin
    Parser.Init;
    HookResize;
    Hooked := True;
    End;
  WriteOut(Esc + '[?1000h' + Esc + '[?1002h' + Esc + '[?1006h' + Esc + '[?2004h');
  End;


Procedure KeysOff;
  Begin
  PixelW := 0;
  PixelH := 0;
  WriteOut(Esc + '[?1016l' + Esc + '[?2004l' + Esc + '[?1006l' + Esc + '[?1002l' + Esc + '[?1000l');
  End;


Procedure QueryPixelMouse;
  Begin
  WriteOut(Esc + '[?1016$p' + Esc + '[16t');
  End;


Procedure SetPixelMouse(CellW, CellH: Integer);
  Begin
  If (CellW < 1) Or (CellH < 1) Then
    Exit;
  PixelW := CellW;
  PixelH := CellH;
  WriteOut(Esc + '[?1016h');
  End;


Function PixelMouseOn: Boolean;
  Begin
  PixelMouseOn := PixelW > 0;
  End;


Procedure CellOfPixels(Var K: TU8Key);            {a mouse report in pixels: the cell and the place in it}
  Begin
  If (K.Kind <> kkMouse) Or (PixelW <= 0) Then
    Exit;
  If K.MX < 0 Then K.MX := 0;
  If K.MY < 0 Then K.MY := 0;
  K.FX := (K.MX Mod PixelW) * 1000 Div PixelW;
  K.FY := (K.MY Mod PixelH) * 1000 Div PixelH;
  K.MX := K.MX Div PixelW;
  K.MY := K.MY Div PixelH;
  End;


Function ReadKey(Var K: TU8Key; TimeoutMs: Integer): Boolean;
  Var
    B: Array[0..4095] Of Byte;
    N: LongInt;
    S: String;
    T: Integer;
  Begin
  ReadKey := False;
  KeyGone := False;
  FillChar(K, SizeOf(K), 0);
  K.Text := '';
  While True Do
    Begin
    If Resized Then
      Begin
      Resized := False;
      K.Kind := kkResize;
      ReadKey := True;
      Exit;
      End;
    If Parser.Next(K, False) Then
      Begin
      CellOfPixels(K);
      ReadKey := True;
      Exit;
      End;
    If Parser.Pending And (Not Parser.InPaste) And (Parser.Buf <> '') Then
      Begin
      If Not WaitByte(40) Then
        Begin
        If Resized Then
          Continue;
        If Parser.Next(K, True) Then
          Begin
          CellOfPixels(K);
          ReadKey := True;
          Exit;
          End;
        Continue;
        End;
      End
    Else
      Begin
      T := TimeoutMs;
      If Not WaitByte(T) Then
        Begin
        If Resized Then
          Continue;
        Exit;
        End;
      End;
    N := ReadBytes(B, SizeOf(B));
    If N < 0 Then
      Continue;                               {interrupted}
    If N = 0 Then
      Begin
      KeyGone := True;
      Exit;                                   {the terminal is gone}
      End;
    SetLength(S, N);
    Move(B, S[1], N);
    Parser.Feed(S);
    End;
  End;


Function ReadRaw(TimeoutMs: Integer): Integer;
  Var
    B: Byte;
  Begin
  ReadRaw := -1;
  If WaitByte(TimeoutMs) Then
    If ReadBytes(B, 1) = 1 Then
      ReadRaw := B;
  End;


Function ProbeUtf8: Integer;
  Var
    C, Col, Semi: Integer;
  Begin
  ProbeUtf8 := 0;
  WriteOut(#13#$C3#$A9 + Esc + '[6n');
  Repeat                                          {up to the ESC of the answer}
    C := ReadRaw(1000);
  Until (C < 0) Or (C = 27);
  If C < 0 Then
    Exit;
  If ReadRaw(200) <> Ord('[') Then
    Exit;
  Semi := 0;
  Col := 0;
  Repeat
    C := ReadRaw(200);
    If C = Ord(';') Then
      Inc(Semi)
    Else If (C >= Ord('0')) And (C <= Ord('9')) And (Semi = 1) Then
      Col := Col * 10 + (C - 48);
  Until (C < 0) Or (C = Ord('R'));
  If C <> Ord('R') Then
    Exit;
  If Col = 2 Then
    ProbeUtf8 := 2
  Else If Col = 3 Then
    ProbeUtf8 := 1;
  End;


End.
