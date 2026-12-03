{ SPDX-License-Identifier: GPL-3.0-or-later }
Program SpawnTest;
{ MKSpawn: a program started with its arguments, environment, folder and descriptors (a pipe, a socket as the caller's connection, the null device), how it
  ended, killed, and that it does not hold the listening socket.  The test program is its own child ("spawntest child <mode>").
  Built for Linux and for Windows (under wine); the same results are expected on both. }

{$MODE OBJFPC}
{$H+}

Uses SysUtils, Classes, MKSpawn, MKFdIO, MKSock, MKNet
  {$IFDEF UNIX}, BaseUnix{$ELSE}, Windows{$ENDIF};

Var
  Fails: Integer = 0;

Procedure Check(Ok: Boolean; Const What: String);
  Begin
  If Ok Then
    WriteLn('ok   ', What)
  Else
    Begin
    WriteLn('FAIL ', What);
    Inc(Fails);
    End;
  End;


Procedure Say(Const S: String);
  Begin
  If S <> '' Then
    fdWrite(1, @S[1], Length(S));
  End;


Procedure Child(Const Mode: String);
  Var
    Buf: Array[0..255] Of Char;
    N: LongInt;
    Line, Part: String;
    Fd: LongInt;

  Begin
  If Mode = 'env' Then
    Begin
    Say('MKTEST=' + SysUtils.GetEnvironmentVariable('MKTEST') + ';ARGS=' + IntToStr(ParamCount) + ';A3=' + ParamStr(3) + ';DIR=' +
      ExtractFileName(ExcludeTrailingPathDelimiter(GetCurrentDir)) + ';');
    Halt(0);
    End;
  If Mode = 'exit4' Then
    Halt(4);
  If Mode = 'sleep' Then
    Begin
    Sleep(60000);
    Halt(0);
    End;
  If Mode = 'line' Then
    Begin
    Line := '';
    Repeat
      N := fdRead(0, @Buf, SizeOf(Buf));
      If N <= 0 Then
        Break;
      SetString(Part, PChar(@Buf[0]), N);
      Line := Line + Part;
    Until Pos(#10, Line) > 0;
    Say('ECHO:' + Trim(Line));
    Halt(7);
    End;
  If Mode = 'eof' Then
    Begin
    N := fdRead(0, @Buf, SizeOf(Buf));
    If N = 0 Then
      Say('eof')
    Else
      Say('data:' + IntToStr(N));
    Halt(0);
    End;
  If Mode = 'kind' Then
    Begin
    If fdIsSocket(0) Then
      Say('socket')
    Else
      Say('not a socket');
    Halt(0);
    End;
  If Mode = 'wait' Then
    Begin
    If fdWait(0, 300) Then
      Say('early;')
    Else
      Say('quiet;');
    If fdWait(0, 10000) And (fdRead(0, @Buf, 1) = 1) Then
      Say('got ' + Buf[0])
    Else
      Say('nothing');
    Halt(0);
    End;
  If Mode = 'leak' Then
    Begin
    Fd := StrToIntDef(SysUtils.GetEnvironmentVariable('MKLEAK'), -1);
    If (Fd >= 0) And fdIsSocket(Fd) Then
      Say('leaked')
    Else
      Say('closed');
    Halt(0);
    End;
  Halt(9);
  End;


Function Start(Const Mode: String; Extra: Array Of String; Var S: TSpawn; Args, EnvL: TStringList): LongInt;
  Var
    i: Integer;

  Begin
  Args.Clear;
  Args.Add(ParamStr(0));
  Args.Add('child');
  Args.Add(Mode);
  For i := 0 To High(Extra) Do
    Args.Add(Extra[i]);
  S.Prog := ParamStr(0);
  S.Args := Args;
  Start := spStart(S);
  End;


Function ReadAll(Fd: LongInt; Ms: LongInt): String;
  Var
    Buf: Array[0..255] Of Char;
    N: LongInt;
    Part: String;

  Begin
  Result := '';
  While fdWait(Fd, Ms) Do
    Begin
    N := fdRead(Fd, @Buf, SizeOf(Buf));
    If N <= 0 Then
      Break;
    SetString(Part, PChar(@Buf[0]), N);
    Result := Result + Part;
    End;
  End;


Function WaitEnd(Pid: LongInt; Var Status: LongInt; Secs: Integer): Boolean;
  Var
    T: QWord;

  Begin
  T := GetTickCount64 + Secs * 1000;
  Repeat
    If spPoll(Pid, Status) = 1 Then
      Begin
      WaitEnd := True;
      Exit;
      End;
    Sleep(50);
  Until GetTickCount64 > T;
  WaitEnd := False;
  End;


Var
  S: TSpawn;
  Args, EnvL: TStringList;
  Pid, Pid2, Status, Rd, Wr, L, C, A: LongInt;
  Port: Word;
  Err, Got, Dir: String;
  N: Integer;
  T: QWord;
  Buf: Array[0..255] Of Char;
  Q: String;
  Ended: Boolean;

Begin
If (ParamCount >= 2) And (ParamStr(1) = 'child') Then
  Child(ParamStr(2));
Args := TStringList.Create;
EnvL := TStringList.Create;
Check(spExeName('mk') = {$IFDEF UNIX}'mk'{$ELSE}'mk.exe'{$ENDIF}, 'spExeName');

{ the environment, a folder, the arguments; the output through a pipe }
Dir := IncludeTrailingPathDelimiter(GetTempDir) + 'spawntest-dir';
ForceDirectories(Dir);
spInit(S);
spEnvironment(EnvL);
EnvL.Add('MKTEST=value 1');
S.Env := EnvL;
S.Dir := Dir;
Check(spPipe(Rd, Wr), 'a pipe');
S.StdOut := Wr;
Pid := Start('env', ['two words'], S, Args, EnvL);
fdClose(Wr);
Check(Pid > 0, 'a program is started: pid ' + IntToStr(Pid) + ' ' + spError);
Got := ReadAll(Rd, 5000);
fdClose(Rd);
Check(WaitEnd(Pid, Status, 20) And (Status = 0), 'it ended with status 0');
Check(Pos('MKTEST=value 1;', Got) > 0, 'the environment: ' + Got);
Check(Pos('A3=two words;', Got) > 0, 'an argument with a blank arrives whole');
Check(Pos('DIR=spawntest-dir;', Got) > 0, 'it runs in the folder given');
RemoveDir(Dir);

{ the exit status; spReap }
spInit(S);
Pid := Start('exit4', [], S, Args, EnvL);
Pid2 := 0;
Status := 0;
T := GetTickCount64 + 20000;
While (Not spReap(Pid2, Status)) And (GetTickCount64 < T) Do
  Sleep(50);
Check((Pid2 = Pid) And (Status = 4), 'spReap gives the program and its exit status 4: ' + IntToStr(Pid2) + '/' + IntToStr(Status));
Check(spPoll(Pid, Status) = -1, 'and it is forgotten afterwards');

{ killed }
spInit(S);
Pid := Start('sleep', [], S, Args, EnvL);
Sleep(300);
Check(spPoll(Pid, Status) = 0, 'a program that sleeps is running');
spStop(Pid, True);
Ended := WaitEnd(Pid, Status, 20);
Check(Ended And (Status <> 0), 'spStop(Hard) ends it (status ' + IntToStr(Status) + ')');

{ a connection handed to a program is known as a socket there (so its reads and writes are the socket's) }
Port := 45500 + (GetProcessID Mod 2000);
If NetListen('127.0.0.1', Port, L, Err) And NetConnect('127.0.0.1', Port, 3000, C, Err) Then
  Begin
  A := -1;
  N := 0;
  While (A < 0) And (N < 50) Do
    Begin
    If skWait(L, False, 100) Then
      A := skAccept(L);
    Inc(N);
    End;
  skSetNonBlock(A, False);
  spInit(S);
  S.StdIn := A;
  Check(spPipe(Rd, Wr), 'a pipe');
  S.StdOut := Wr;
  Pid := Start('kind', [], S, Args, EnvL);
  fdClose(Wr);
  fdClose(A);
  Got := ReadAll(Rd, 5000);
  fdClose(Rd);
  WaitEnd(Pid, Status, 20);
  Check(Pos('socket', Got) = 1, 'the connection is a socket in the program: ' + Got);
  { waiting with a time-out: quiet first, then data }
  fdClose(C);
  fdClose(L);
  End;
Port := 46000 + (GetProcessID Mod 2000);
If NetListen('127.0.0.1', Port, L, Err) And NetConnect('127.0.0.1', Port, 3000, C, Err) Then
  Begin
  A := -1;
  N := 0;
  While (A < 0) And (N < 50) Do
    Begin
    If skWait(L, False, 100) Then
      A := skAccept(L);
    Inc(N);
    End;
  skSetNonBlock(A, False);
  spInit(S);
  S.StdIn := A;
  Check(spPipe(Rd, Wr), 'a pipe');
  S.StdOut := Wr;
  Pid := Start('wait', [], S, Args, EnvL);
  fdClose(Wr);
  fdClose(A);
  Sleep(1200);
  Q := 'x';
  fdWrite(C, @Q[1], 1);
  Got := ReadAll(Rd, 8000);
  fdClose(Rd);
  WaitEnd(Pid, Status, 20);
  Check(Got = 'quiet;got x', 'a wait with a time-out is quiet first, then sees the data: ' + Got);
  fdClose(C);
  fdClose(L);
  End;

{ the null device as input }
spInit(S);
S.StdIn := spNull;
Check(spPipe(Rd, Wr), 'a pipe');
S.StdOut := Wr;
Pid := Start('eof', [], S, Args, EnvL);
fdClose(Wr);
Got := ReadAll(Rd, 5000);
fdClose(Rd);
WaitEnd(Pid, Status, 20);
Check(Got = 'eof', 'the null device as standard input is at its end: ' + Got);

{ a program that does not exist }
spInit(S);
S.Prog := 'no-such-program-here';
Args.Clear;
Args.Add('no-such-program-here');
S.Args := Args;
Pid := spStart(S);
If Pid > 0 Then
  Begin
  Ended := WaitEnd(Pid, Status, 20);
  Check(Ended And (Status = 127), 'a program that is not there: status 127 (Linux): ' + IntToStr(Status));
  End
Else
  Check(spError <> '', 'a program that is not there: not started, with a reason (Windows): ' + spError);

{ a caller: the connection as standard input and output of the program; the listening socket is not held by it }
Port := 45000 + (GetProcessID Mod 2000);
If NetListen('127.0.0.1', Port, L, Err) And NetConnect('127.0.0.1', Port, 3000, C, Err) Then
  Begin
  A := -1;
  N := 0;
  While (A < 0) And (N < 50) Do
    Begin
    If skWait(L, False, 100) Then
      A := skAccept(L);
    Inc(N);
    End;
  Check(A >= 0, 'a connection is accepted');
  skSetNonBlock(A, False);
  spInit(S);
  S.StdIn := A;
  S.StdOut := A;
  SetLength(S.CloseFds, 1);
  S.CloseFds[0] := L;
  S.NewSession := True;
  EnvL.Clear;
  spEnvironment(EnvL);
  EnvL.Add('MKLEAK=' + IntToStr(L));
  S.Env := EnvL;
  Pid := Start('line', [], S, Args, EnvL);
  fdClose(A);
  Check(Pid > 0, 'the program for the caller is started ' + spError);
  Q := 'hello' + #13#10;
  fdWrite(C, @Q[1], Length(Q));
  Got := ReadAll(C, 5000);
  Check(Pos('ECHO:hello', Got) > 0, 'it reads from and writes to the connection: ' + Got);
  Ended := WaitEnd(Pid, Status, 20);
  Check(Ended And (Status = 7), 'and ends with its status: ' + IntToStr(Status));
  fdClose(C);
  { the listening socket stays with the listener }
  spInit(S);
  Check(spPipe(Rd, Wr), 'a pipe');
  S.StdOut := Wr;
  SetLength(S.CloseFds, 1);
  S.CloseFds[0] := L;
  EnvL.Clear;
  spEnvironment(EnvL);
  EnvL.Add('MKLEAK=' + IntToStr(L));
  S.Env := EnvL;
  Pid := Start('leak', [], S, Args, EnvL);
  fdClose(Wr);
  Got := ReadAll(Rd, 5000);
  fdClose(Rd);
  WaitEnd(Pid, Status, 20);
  Check(Got = 'closed', 'the program does not hold the listening socket: ' + Got);
  fdClose(L);
  End
Else
  Check(False, 'a listening socket: ' + Err);
Args.Free;
EnvL.Free;
WriteLn('failures: ', Fails);
If Fails > 0 Then
  Halt(1);
End.
