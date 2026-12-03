{ SPDX-License-Identifier: GPL-3.0-or-later }
Program ProcTest;
{ MKProc and MKPty: a program run with its output collected (exit status, environment, time limit), and a program run on a pseudo terminal for a caller.
  The test program is its own child ("proctest child <mode>").  Built for Linux and for Windows (under wine); the same results are expected on both. }

{$MODE OBJFPC}
{$H+}

Uses SysUtils, MKProc, MKPty, MKFdIO, MKComAbs, MKComFd, MKSock, MKNet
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


Procedure Child(Const Mode: String);
  Var
    S: String;

  Begin
  If Mode = 'echo' Then
    Begin
    WriteLn('hello from the child');
    Halt(0);
    End;
  If Mode = 'exit3' Then
    Begin
    WriteLn('going');
    Halt(3);
    End;
  If Mode = 'env' Then
    Begin
    WriteLn('MKTEST=', SysUtils.GetEnvironmentVariable('MKTEST'));
    Halt(0);
    End;
  If Mode = 'args' Then
    Begin
    WriteLn('[', ParamStr(3), '][', ParamStr(4), ']');
    Halt(0);
    End;
  If Mode = 'sleep' Then
    Begin
    Sleep(60000);
    Halt(0);
    End;
  If Mode = 'pty' Then
    Begin
    Write('name? ');
    ReadLn(S);
    WriteLn('got:', S);
    Halt(5);
    End;
  Halt(9);
  End;


Function Out_(Var Output: AnsiString; Const A: Array Of String; Const E: Array Of String; Secs: LongInt; Var Rc: LongInt): Boolean;
  Begin
  Rc := procRunCapture(ParamStr(0), A, E, '', Secs, 60000, Output);
  Out_ := True;
  End;


Var
  O: AnsiString;
  Rc, T, Ec, Res: LongInt;
  Sess, Caller: FdComObj;
  L, C, S: LongInt;
  Port: Word;
  Err, Got, Q: String;
  T0: QWord;
  N: Integer;

Begin
If (ParamCount >= 2) And (ParamStr(1) = 'child') Then
  Child(ParamStr(2));

Out_(O, [ParamStr(0), 'child', 'echo'], [], 20, Rc);
Check((Rc = 0) And (Pos('hello from the child', O) > 0), 'run and collect the output');
Out_(O, [ParamStr(0), 'child', 'exit3'], [], 20, Rc);
Check((Rc = 3) And (Pos('going', O) > 0), 'the exit status comes back: ' + IntToStr(Rc));
Out_(O, [ParamStr(0), 'child', 'env'], ['MKTEST=value 1'], 20, Rc);
Check(Pos('MKTEST=value 1', O) > 0, 'a variable added to the environment: ' + Trim(O));
{$IFDEF UNIX}
Out_(O, [ParamStr(0), 'child', 'args', 'two words', 'a"quote'], [], 20, Rc);
Check(Pos('[two words][a"quote]', O) > 0, 'arguments with a blank and a quote arrive whole: ' + Trim(O));
{$ELSE}
{ (the quote is left out on Windows: the program's own run-time library, Free Pascal's, does not read \" as a quote; the blank is the test) }
Out_(O, [ParamStr(0), 'child', 'args', 'two words', 'x y'], [], 20, Rc);
Check(Pos('[two words][x y]', O) > 0, 'arguments with a blank arrive whole: ' + Trim(O));
{$ENDIF}
T0 := GetTickCount64;
Out_(O, [ParamStr(0), 'child', 'sleep'], [], 2, Rc);
Check(Rc = -2, 'a program that takes too long is killed: ' + IntToStr(Rc));
Check(GetTickCount64 - T0 < 15000, 'and it is done at about the time limit: ' + IntToStr(GetTickCount64 - T0) + ' ms');
Rc := procRunCapture('/no/such/program', ['x'], [], '', 5, 1000, O);
Check(Rc <> 0, 'a program that is not there: no success (' + IntToStr(Rc) + ')');
Check(procAlive(LongInt(GetProcessID)), 'procAlive: this process');
Check(Not procAlive(2000000000), 'procAlive: a process that is not there');
Check(Not procAlive(0), 'procAlive: 0 is no process');

{ a program on a pseudo terminal for a caller }
{$IFDEF WINDOWS}
If GetProcAddress(GetModuleHandle('ntdll.dll'), 'wine_get_version') <> Nil Then
  Begin
  WriteLn('skip the pseudo console (wine starts the program without it: it would read the real input; needs a real Windows 10)');
  WriteLn('failures: ', Fails);
  If Fails > 0 Then
    Halt(1);
  Halt(0);
  End;
{$ENDIF}
Port := 44000 + (GetProcessID Mod 2000);
If NetListen('127.0.0.1', Port, L, Err) And NetConnect('127.0.0.1', Port, 3000, C, Err) Then
  Begin
  S := -1;
  N := 0;
  While (S < 0) And (N < 50) Do
    Begin
    If skWait(L, False, 100) Then
      S := skAccept(L);
    Inc(N);
    End;
  Sess.InitFd(S, S);
  Caller.InitFd(C, C);
  Sess.OpenSession;
  Caller.OpenSession;
  ComSession := @Sess;
  Q := 'tester' + #13;
  Caller.SendBlock(Q[1], Length(Q));
  Caller.FlushOut;
  Ec := -1;
  Res := PtyRun(ParamStr(0), 'child pty', 'ansi', Ec);
  If Res = ptyNoPty Then
    WriteLn('skip pseudo terminal (this system has none)')
  Else
    Begin
    Check(Res = 0, 'PtyRun: the program ran: ' + IntToStr(Res));
    Check(Ec = 5, 'PtyRun: its exit status: ' + IntToStr(Ec));
    Got := '';
    T0 := GetTickCount64;
    While (GetTickCount64 - T0 < 3000) And (Pos('got:tester', Got) = 0) Do
      Begin
      If Caller.WaitForChar(100) Then
        Got := Got + Caller.GetChar;
      End;
    Check(Pos('name?', Got) > 0, 'PtyRun: the caller sees what the program wrote');
    Check(Pos('got:tester', Got) > 0, 'PtyRun: the program got what the caller typed');
    End;
  ComSession := Nil;
  skClose(L);
  End
Else
  Check(False, 'pty: a connection for the caller: ' + Err);
WriteLn('failures: ', Fails);
If Fails > 0 Then
  Halt(1);
End.
