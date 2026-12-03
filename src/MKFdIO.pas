{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKFdIO;
{ MKFdIO - reading, writing and waiting on a descriptor, and the terminal modes: what the comm sessions (MKComFd, MKComStd) need that differs
  between Linux and Windows.

  A descriptor is a LongInt.  On Linux it is a file descriptor (a socket, a pipe, a pty, standard input or output).  On Windows it is the handle of a
  socket, a pipe or the console; which of them it is, is found out (and remembered), so the sessions need not know.  -1 is "no descriptor".
  Linux is the primary platform: its bodies are the calls MKComFd and MKComStd made before, unchanged.

  Results of fdRead and fdWrite: > 0 the number of bytes, 0 end of file (read), -1 failed (the other end is gone), -2 try again (nothing now, or interrupted). }

{$MODE OBJFPC}
{$H-}

Interface

Type
  TFdTty = Record                       { the saved terminal state (opaque) }
    Data: Array[0..255] Of Byte;
    End;

Function  fdRead(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
Function  fdWrite(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
Function  fdWait(Fd: LongInt; TimeoutMs: LongInt): Boolean;
  { True when there is something to read, or the other end has gone (a read will say); False on time-out }
Procedure fdClose(Fd: LongInt);
Procedure fdShutdown(Fd: LongInt);
  { a socket: tell the other end that this one is done; anything else: nothing }

Procedure fdIgnoreBrokenPipe;
  { a write to a connection that is gone must be an error result, not a signal that ends the program (Linux); Windows has no such signal }

Function  fdIsSocket(Fd: LongInt): Boolean;
Function  fdIsTerminal(Fd: LongInt): Boolean;
Function  fdTtyRaw(Fd: LongInt; Var Saved: TFdTty): Boolean;
  { the terminal as a BBS needs it: no echo, no line editing, no conversion, a read gives what is there (Windows: also the keys as ANSI sequences, and ANSI
    sequences on output are understood, and the output code page is 437); Saved gets the state to give back }
Procedure fdTtyRestore(Fd: LongInt; Var Saved: TFdTty);

Implementation

{$IFDEF UNIX}

Uses BaseUnix, Termio, Sockets;


Function fdRead(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
  Var
    N: LongInt;

  Begin
  N := fpRead(Fd, Buf^, Len);
  If N < 0 Then
    Begin
    If (fpGetErrno = ESysEINTR) Or (fpGetErrno = ESysEAGAIN) Then
      N := -2;
    End;
  fdRead := N;
  End;


Function fdWrite(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
  Var
    N: LongInt;

  Begin
  N := fpWrite(Fd, Buf^, Len);
  If N < 0 Then
    Begin
    If (fpGetErrno = ESysEINTR) Or (fpGetErrno = ESysEAGAIN) Then
      N := -2;
    End;
  fdWrite := N;
  End;


Function fdWait(Fd: LongInt; TimeoutMs: LongInt): Boolean;
  Var
    P: TPollFd;
    R: cInt;

  Begin
  fdWait := False;
  P.fd := Fd;
  P.events := POLLIN;
  P.revents := 0;
  R := fpPoll(@P, 1, TimeoutMs);
  If R <= 0 Then
    Exit;
  fdWait := (P.revents And (POLLIN Or POLLHUP Or POLLERR)) <> 0;
  End;


Procedure fdClose(Fd: LongInt);
  Begin
  fpClose(Fd);
  End;


Procedure fdShutdown(Fd: LongInt);
  Begin
  fpShutdown(Fd, 2);                     {sockets: tell the peer; harmless otherwise}
  End;


Procedure fdIgnoreBrokenPipe;
  Begin
  fpSignal(SIGPIPE, SignalHandler(SIG_IGN));
  End;


Function fdIsSocket(Fd: LongInt): Boolean;
  Var
    St: Stat;

  Begin
  fdIsSocket := (fpFStat(Fd, St) = 0) And fpS_ISSOCK(St.st_mode);
  End;


Function fdIsTerminal(Fd: LongInt): Boolean;
  Var
    Tio: Termios;

  Begin
  fdIsTerminal := (TCGetAttr(Fd, Tio) = 0);
  End;


Function fdTtyRaw(Fd: LongInt; Var Saved: TFdTty): Boolean;
  Var
    Tio: Termios;

  Begin
  fdTtyRaw := False;
  If TCGetAttr(Fd, Tio) <> 0 Then
    Exit;
  Move(Tio, Saved.Data, SizeOf(Tio));
  CFMakeRaw(Tio);
  Tio.c_cc[VMIN] := 0;
  Tio.c_cc[VTIME] := 0;
  fdTtyRaw := (TCSetAttr(Fd, TCSANOW, Tio) = 0);
  End;


Procedure fdTtyRestore(Fd: LongInt; Var Saved: TFdTty);
  Var
    Tio: Termios;

  Begin
  Move(Saved.Data, Tio, SizeOf(Tio));
  TCSetAttr(Fd, TCSANOW, Tio);
  End;

{$ELSE}  { Windows }

Uses Windows, WinSock2;

Const
  KindUnknown = 0;
  KindSocket  = 1;
  KindPipe    = 2;
  KindConsole = 3;
  KindFile    = 4;
  CacheSize   = 16;

Type
  TTtySave = Record
    InMode, OutMode: DWORD;
    OutCP: UINT;
    Valid: Boolean;
    End;

Var
  CacheFd: Array[0..CacheSize - 1] Of LongInt;
  CacheKind: Array[0..CacheSize - 1] Of Byte;
  CacheNext: Integer = 0;


Function HandleOf(Fd: LongInt): THandle;
  Begin
  HandleOf := THandle(PtrInt(Fd));
  End;


Function KindOf(Fd: LongInt): Byte;
  Var
    i: Integer;
    T: LongInt;
    L: LongInt;
    M: DWORD;
    K: Byte;

  Begin
  For i := 0 To CacheSize - 1 Do
    If (CacheFd[i] = Fd) And (CacheKind[i] <> KindUnknown) Then
      Begin
      KindOf := CacheKind[i];
      Exit;
      End;
  L := SizeOf(T);
  If getsockopt(TSocket(Fd), SOL_SOCKET, SO_TYPE, @T, L) = 0 Then
    K := KindSocket
  Else If GetFileType(HandleOf(Fd)) = FILE_TYPE_PIPE Then
    K := KindPipe
  Else If (GetFileType(HandleOf(Fd)) = FILE_TYPE_CHAR) And GetConsoleMode(HandleOf(Fd), M) Then
    K := KindConsole
  Else
    K := KindFile;
  CacheFd[CacheNext] := Fd;
  CacheKind[CacheNext] := K;
  CacheNext := (CacheNext + 1) Mod CacheSize;
  KindOf := K;
  End;


Procedure Forget(Fd: LongInt);
  Var
    i: Integer;

  Begin
  For i := 0 To CacheSize - 1 Do
    If CacheFd[i] = Fd Then
      CacheKind[i] := KindUnknown;
  End;


Function fdRead(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
  Var
    N: DWORD;
    R: LongInt;

  Begin
  Case KindOf(Fd) Of
    KindSocket:
      Begin
      R := recv(TSocket(Fd), Buf^, Len, 0);
      If R < 0 Then
        Begin
        If WSAGetLastError = WSAEWOULDBLOCK Then
          R := -2
        Else
          R := -1;
        End;
      fdRead := R;
      End;
    Else
      Begin
      N := 0;
      If ReadFile(HandleOf(Fd), Buf^, Len, N, Nil) Then
        fdRead := N                       { 0: end of file }
      Else If GetLastError = ERROR_BROKEN_PIPE Then
        fdRead := 0
      Else
        fdRead := -1;
      End;
    End;
  End;


Function fdWrite(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
  Var
    N: DWORD;
    R: LongInt;

  Begin
  Case KindOf(Fd) Of
    KindSocket:
      Begin
      R := send(TSocket(Fd), Buf^, Len, 0);
      If R < 0 Then
        Begin
        If WSAGetLastError = WSAEWOULDBLOCK Then
          R := -2
        Else
          R := -1;
        End;
      fdWrite := R;
      End;
    Else
      Begin
      N := 0;
      If WriteFile(HandleOf(Fd), Buf^, Len, N, Nil) Then
        fdWrite := N
      Else
        fdWrite := -1;
      End;
    End;
  End;


Function ConsoleReady(H: THandle): Boolean;
  { a key press with a character is waiting (other input events are thrown away) }
  Var
    N, Got, i: DWORD;
    Rec: Array[0..31] Of TInputRecord;

  Begin
  ConsoleReady := False;
  While True Do
    Begin
    N := 0;
    If (Not GetNumberOfConsoleInputEvents(H, N)) Or (N = 0) Then
      Exit;
    Got := 0;
    If Not PeekConsoleInputW(H, Rec[0], 32, Got) Then
      Exit;
    For i := 0 To Got - 1 Do
      If (Rec[i].EventType = KEY_EVENT) And Rec[i].Event.KeyEvent.bKeyDown And (Rec[i].Event.KeyEvent.UnicodeChar <> #0) Then
        Begin
        ConsoleReady := True;
        Exit;
        End;
    ReadConsoleInputW(H, Rec[0], Got, Got);       { nothing usable in the first events: drop them and look further }
    End;
  End;


Function fdWait(Fd: LongInt; TimeoutMs: LongInt): Boolean;
  Var
    Rd, Ex: TFDSet;
    TV: TTimeVal;
    P: PTimeVal;
    Avail: DWORD;
    T0: QWord;
    H: THandle;

  Begin
  fdWait := False;
  Case KindOf(Fd) Of
    KindSocket:
      Begin
      FD_ZERO(Rd);
      FD_ZERO(Ex);
      FD_SET(TSocket(Fd), Rd);
      FD_SET(TSocket(Fd), Ex);
      If TimeoutMs < 0 Then
        P := Nil
      Else
        Begin
        TV.tv_sec := TimeoutMs Div 1000;
        TV.tv_usec := (TimeoutMs Mod 1000) * 1000;
        P := @TV;
        End;
      fdWait := select(0, @Rd, Nil, @Ex, P) > 0;
      End;
    KindPipe:
      Begin
      H := HandleOf(Fd);
      T0 := GetTickCount64;
      Repeat
        Avail := 0;
        If Not PeekNamedPipe(H, Nil, 0, Nil, @Avail, Nil) Then
          Begin
          fdWait := True;                { broken: the read says it }
          Exit;
          End;
        If Avail > 0 Then
          Begin
          fdWait := True;
          Exit;
          End;
        If TimeoutMs = 0 Then
          Exit;
        Sleep(5);
      Until (TimeoutMs >= 0) And (GetTickCount64 - T0 >= QWord(TimeoutMs));
      End;
    KindConsole:
      Begin
      H := HandleOf(Fd);
      T0 := GetTickCount64;
      Repeat
        If ConsoleReady(H) Then
          Begin
          fdWait := True;
          Exit;
          End;
        If TimeoutMs = 0 Then
          Exit;
        WaitForSingleObject(H, 20);
      Until (TimeoutMs >= 0) And (GetTickCount64 - T0 >= QWord(TimeoutMs));
      End;
    Else
      fdWait := True;                    { a file: a read does not wait }
    End;
  End;


Procedure fdClose(Fd: LongInt);
  Begin
  If KindOf(Fd) = KindSocket Then
    closesocket(TSocket(Fd))
  Else
    CloseHandle(HandleOf(Fd));
  Forget(Fd);
  End;


Procedure fdShutdown(Fd: LongInt);
  Begin
  If KindOf(Fd) = KindSocket Then
    shutdown(TSocket(Fd), 2);
  End;


Procedure fdIgnoreBrokenPipe;
  Begin
  End;


Function fdIsSocket(Fd: LongInt): Boolean;
  Begin
  fdIsSocket := KindOf(Fd) = KindSocket;
  End;


Function fdIsTerminal(Fd: LongInt): Boolean;
  Var
    M: DWORD;

  Begin
  fdIsTerminal := (KindOf(Fd) = KindConsole) And GetConsoleMode(HandleOf(Fd), M);
  End;


Function fdTtyRaw(Fd: LongInt; Var Saved: TFdTty): Boolean;
  Const
    ENABLE_VIRTUAL_TERMINAL_INPUT = $0200;
    ENABLE_VIRTUAL_TERMINAL_PROCESSING = $0004;
    DISABLE_NEWLINE_AUTO_RETURN = $0008;
  Var
    S: TTtySave;
    HIn, HOut: THandle;

  Begin
  fdTtyRaw := False;
  FillChar(S, SizeOf(S), 0);
  HIn := GetStdHandle(STD_INPUT_HANDLE);
  HOut := GetStdHandle(STD_OUTPUT_HANDLE);
  If Not GetConsoleMode(HIn, S.InMode) Then
    Exit;
  GetConsoleMode(HOut, S.OutMode);
  S.OutCP := GetConsoleOutputCP;
  S.Valid := True;
  Move(S, Saved.Data, SizeOf(S));
  { keys come as the ANSI sequences a terminal sends; no echo, no line editing, no Ctrl-C handling }
  If Not SetConsoleMode(HIn, ENABLE_VIRTUAL_TERMINAL_INPUT) Then
    Exit;
  SetConsoleMode(HOut, ENABLE_PROCESSED_OUTPUT Or ENABLE_VIRTUAL_TERMINAL_PROCESSING Or DISABLE_NEWLINE_AUTO_RETURN);
  SetConsoleOutputCP(437);
  fdTtyRaw := True;
  End;


Procedure fdTtyRestore(Fd: LongInt; Var Saved: TFdTty);
  Var
    S: TTtySave;

  Begin
  Move(Saved.Data, S, SizeOf(S));
  If Not S.Valid Then
    Exit;
  SetConsoleMode(GetStdHandle(STD_INPUT_HANDLE), S.InMode);
  SetConsoleMode(GetStdHandle(STD_OUTPUT_HANDLE), S.OutMode);
  SetConsoleOutputCP(S.OutCP);
  End;

Var
  WSD: TWSAData;

Initialization
  WSAStartup($202, WSD);                 { the sockets must be known to Winsock before KindOf asks }
  FillChar(CacheFd, SizeOf(CacheFd), $FF);
  FillChar(CacheKind, SizeOf(CacheKind), 0);

{$ENDIF}

End.
