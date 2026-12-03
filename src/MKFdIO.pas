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

Function  fdSeek(Fd: LongInt; Pos: Int64; Whence: LongInt): Int64;
  { Whence: 0 from the start, 1 from here, 2 from the end; the new position, or -1 }
Function  fdSetSize(Fd: LongInt; Size: Int64): Boolean;
  { cuts (or extends) the file to Size bytes; the position is not moved }
Function  fdLock(Fd: LongInt; NoWait: Boolean): Boolean;
  { the lock of a whole file for this descriptor, exclusive; other processes that take the same lock wait (or, with NoWait, fail); it does not stop others from
    reading or writing (advisory: on Windows a byte far beyond the end is locked, not the file); False when taken by another }
Procedure fdUnlock(Fd: LongInt);
Function  fdTtySize(Fd: LongInt; Var Cols, Rows: Word): Boolean;
  { the size of the terminal window }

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

Uses BaseUnix, Unix, Termio, Sockets;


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


Function fdSeek(Fd: LongInt; Pos: Int64; Whence: LongInt): Int64;
  Begin
  fdSeek := fpLSeek(Fd, Pos, Whence);
  End;


Function fdSetSize(Fd: LongInt; Size: Int64): Boolean;
  Begin
  fdSetSize := fpFTruncate(Fd, Size) = 0;
  End;


Function fdLock(Fd: LongInt; NoWait: Boolean): Boolean;
  Begin
  If NoWait Then
    fdLock := fpFlock(Fd, LOCK_EX Or LOCK_NB) = 0
  Else
    fdLock := fpFlock(Fd, LOCK_EX) = 0;
  End;


Procedure fdUnlock(Fd: LongInt);
  Begin
  fpFlock(Fd, LOCK_UN);
  End;


Function fdTtySize(Fd: LongInt; Var Cols, Rows: Word): Boolean;
  Var
    W: TWinSize;

  Begin
  fdTtySize := False;
  If fpIoctl(Fd, TIOCGWINSZ, @W) = 0 Then
    If (W.ws_col > 0) And (W.ws_row > 0) Then
      Begin
      Cols := W.ws_col;
      Rows := W.ws_row;
      fdTtySize := True;
      End;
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
  { 0, 1 and 2 are standard input, output and error (as on Linux; real handles are never that small); anything else is the handle }
  Begin
  Case Fd Of
    0: HandleOf := GetStdHandle(STD_INPUT_HANDLE);
    1: HandleOf := GetStdHandle(STD_OUTPUT_HANDLE);
    2: HandleOf := GetStdHandle(STD_ERROR_HANDLE);
    Else HandleOf := THandle(PtrInt(Fd));
    End;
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
  If getsockopt(TSocket(HandleOf(Fd)), SOL_SOCKET, SO_TYPE, @T, L) = 0 Then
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
      R := recv(TSocket(HandleOf(Fd)), Buf^, Len, 0);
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
      R := send(TSocket(HandleOf(Fd)), Buf^, Len, 0);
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
      FD_SET(TSocket(HandleOf(Fd)), Rd);
      FD_SET(TSocket(HandleOf(Fd)), Ex);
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
    closesocket(TSocket(HandleOf(Fd)))
  Else
    CloseHandle(HandleOf(Fd));
  Forget(Fd);
  End;


Procedure fdShutdown(Fd: LongInt);
  Begin
  If KindOf(Fd) = KindSocket Then
    shutdown(TSocket(HandleOf(Fd)), 2);
  End;


Function fdSeek(Fd: LongInt; Pos: Int64; Whence: LongInt): Int64;
  Var
    NewPos: Int64;

  Begin
  NewPos := 0;
  If SetFilePointerEx(HandleOf(Fd), Pos, @NewPos, Whence) Then
    fdSeek := NewPos
  Else
    fdSeek := -1;
  End;


Function fdSetSize(Fd: LongInt; Size: Int64): Boolean;
  Var
    Cur: Int64;

  Begin
  fdSetSize := False;
  Cur := 0;
  If Not SetFilePointerEx(HandleOf(Fd), 0, @Cur, 1) Then
    Exit;
  If Not SetFilePointerEx(HandleOf(Fd), Size, Nil, 0) Then
    Exit;
  fdSetSize := SetEndOfFile(HandleOf(Fd));
  SetFilePointerEx(HandleOf(Fd), Cur, Nil, 0);
  End;


Function fdLock(Fd: LongInt; NoWait: Boolean): Boolean;
  Var
    O: TOverlapped;
    Fl: DWORD;

  Begin
  FillChar(O, SizeOf(O), 0);
  O.Offset := $FFFFFFFF;                 { one byte far beyond any end of file: the lock is a flag between the programs, readers are not stopped }
  O.OffsetHigh := $7FFFFFFF;
  Fl := LOCKFILE_EXCLUSIVE_LOCK;
  If NoWait Then
    Fl := Fl Or LOCKFILE_FAIL_IMMEDIATELY;
  fdLock := LockFileEx(HandleOf(Fd), Fl, 0, 1, 0, @O);
  End;


Procedure fdUnlock(Fd: LongInt);
  Var
    O: TOverlapped;

  Begin
  FillChar(O, SizeOf(O), 0);
  O.Offset := $FFFFFFFF;
  O.OffsetHigh := $7FFFFFFF;
  UnlockFileEx(HandleOf(Fd), 0, 1, 0, @O);
  End;


Function fdTtySize(Fd: LongInt; Var Cols, Rows: Word): Boolean;
  Var
    Info: TConsoleScreenBufferInfo;

  Begin
  fdTtySize := False;
  If GetConsoleScreenBufferInfo(GetStdHandle(STD_OUTPUT_HANDLE), Info) Then
    Begin
    Cols := Info.srWindow.Right - Info.srWindow.Left + 1;
    Rows := Info.srWindow.Bottom - Info.srWindow.Top + 1;
    If (Cols > 0) And (Rows > 0) Then
      fdTtySize := True;
    End;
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
