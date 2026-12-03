{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKProc;
{ MKProc - running programs and asking about processes: what differs between Linux and Windows.

  procRunCapture runs a program with its arguments (no shell), gives it the environment of this program plus some more variables, collects its output
  (standard output and error together) and kills it, with what it started, when it takes too long.  procAlive asks whether a process id is in use.
  (A program run on a terminal for a caller is MKPty.)

  Linux is the primary platform: its bodies are the code the callers had before (fork, execve, a pipe, a process group), unchanged.
  Windows: CreateProcess, a pipe, a job object (killing the job kills what the program started). }

{$MODE OBJFPC}
{$H+}

Interface

Function procRunCapture(Const Prog: String; Const Args: Array Of String; Const EnvAdd: Array Of String; Const Dir: String; Secs, MaxOut: LongInt;
  Var Output: AnsiString): LongInt;
  { Args[0] is the program name as the program is to see it, then its arguments; EnvAdd: 'NAME=value' lines added to the environment; Dir: where it runs ('' = here).
    Result: >= 0 the exit status; -1 not started, or killed by a signal / crashed (Output may say why); -2 killed for being too slow }

Function procAlive(Pid: LongInt): Boolean;
  { the process exists (on Linux also when it is somebody else's) }

{$IFDEF WINDOWS}
Function procEnvBlock(Const Drop, Add: Array Of String): UnicodeString;
  { the environment of this program as a block for CreateProcess: without the variables that start with one of Drop ('TERM='), then the lines of Add; ends with the extra #0 }
Function procCmdLine(Const Args: Array Of String): UnicodeString;
  { the command line of the program Args[0] with the arguments Args[1..] }
{$ENDIF}

Function procQuoteArg(Const A: String): String;
  { one argument as a Windows command line holds it (CommandLineToArgvW rules); the same on Linux, where it is not needed }

Implementation

{$IFDEF UNIX}

Uses MKFile, SysUtils, BaseUnix, Unix;


Function procRunCapture(Const Prog: String; Const Args: Array Of String; Const EnvAdd: Array Of String; Const Dir: String; Secs, MaxOut: LongInt;
  Var Output: AnsiString): LongInt;
  Var
    Argv, Envv: Array Of PChar;
    ArgCopy: Array Of AnsiString;
    EnvS: Array Of AnsiString;
    NA, NE, i, k: Integer;
    Pipe: TFilDes;
    Pid: TPid;
    Buf: Array[0..4095] Of Char;
    Rd, Status, Waited: LongInt;
    P: TPollFd;
    Deadline: Int64;
    Done, TimedOut, Reaped: Boolean;

  Begin
  Output := '';
  procRunCapture := -1;
  NA := Length(Args);
  SetLength(ArgCopy, NA);
  SetLength(Argv, NA + 1);
  For i := 0 To NA - 1 Do
    Begin
    ArgCopy[i] := Args[i];
    Argv[i] := PChar(ArgCopy[i]);
    End;
  Argv[NA] := Nil;
  NE := 0;
  SetLength(EnvS, GetEnvironmentVariableCount + Length(EnvAdd));
  For k := 1 To GetEnvironmentVariableCount Do
    If NE < 60 Then
      Begin
      EnvS[NE] := GetEnvironmentString(k);
      Inc(NE);
      End;
  For k := 0 To High(EnvAdd) Do
    Begin
    EnvS[NE] := EnvAdd[k];
    Inc(NE);
    End;
  SetLength(Envv, NE + 1);
  For k := 0 To NE - 1 Do
    Envv[k] := PChar(EnvS[k]);
  Envv[NE] := Nil;
  If fpPipe(Pipe) <> 0 Then
    Begin
    Output := 'no pipe';
    Exit;
    End;
  Pid := fpFork;
  If Pid < 0 Then
    Begin
    fpClose(Pipe[0]);
    fpClose(Pipe[1]);
    Output := 'cannot fork';
    Exit;
    End;
  If Pid = 0 Then
    Begin
    fpSetsid;                            {its own group: a time out kills what it started, too}
    fpClose(Pipe[0]);
    fpDup2(Pipe[1], 1);
    fpDup2(Pipe[1], 2);
    If Pipe[1] > 2 Then
      fpClose(Pipe[1]);
    k := mfFpOpen('/dev/null', O_RDONLY);
    If k <> 0 Then
      Begin
      fpDup2(k, 0);
      If k > 2 Then
        fpClose(k);
      End;
    If Dir <> '' Then
      If mfFpChDir(Dir) <> 0 Then;
    fpExecve(Prog, PPChar(@Argv[0]), PPChar(@Envv[0]));
    fpExit(127);
    End;
  fpClose(Pipe[1]);
  Deadline := Int64(GetTickCount64) + Int64(Secs) * 1000;
  TimedOut := False;
  Reaped := False;
  Done := False;
  Status := 0;
  While Not Done Do
    Begin
    P.fd := Pipe[0];
    P.events := POLLIN;
    P.revents := 0;
    Rd := fpPoll(@P, 1, 500);
    If Rd > 0 Then
      Begin
      Rd := fpRead(Pipe[0], Buf, SizeOf(Buf));
      If Rd <= 0 Then
        Done := True
      Else If Length(Output) < MaxOut Then
        Begin
        k := Length(Output);
        SetLength(Output, k + Rd);
        Move(Buf, Output[k + 1], Rd);
        End;
      End;
    If (Not Done) And (Rd = 0) And (Not Reaped) Then
      If fpWaitPid(Pid, Status, WNOHANG) = Pid Then
        Begin
        Reaped := True;                  {it has ended and said all it had: a child it left must not keep us}
        Done := True;
        End;
    If (Not Done) And (Int64(GetTickCount64) > Deadline) Then
      Begin
      TimedOut := True;
      fpKill(-Pid, SIGKILL);
      fpKill(Pid, SIGKILL);
      Done := True;
      End;
    End;
  fpClose(Pipe[0]);
  If Not Reaped Then
    Repeat
      Waited := fpWaitPid(Pid, Status, 0);
    Until (Waited = Pid) Or ((Waited < 0) And (fpGetErrno <> ESysEINTR));
  If TimedOut Then
    procRunCapture := -2
  Else If wifexited(Status) Then
    procRunCapture := wexitstatus(Status)
  Else
    procRunCapture := -1;
  End;


Function procAlive(Pid: LongInt): Boolean;
  Begin
  procAlive := (Pid > 0) And ((fpKill(Pid, 0) = 0) Or (fpGetErrno = ESysEPERM));
  End;

{$ELSE}  { Windows }

Uses MKFile, SysUtils, Windows;

Const
  JobObjectExtendedLimitInformationClass = 9;
  JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = $2000;

Type
  TIoCounters = Record
    a, b, c, d, e, f: QWord;
    End;
  TJobBasicLimit = Record
    PerProcessUserTimeLimit, PerJobUserTimeLimit: Int64;
    LimitFlags: DWORD;
    MinimumWorkingSetSize, MaximumWorkingSetSize: PtrUInt;
    ActiveProcessLimit: DWORD;
    Affinity: PtrUInt;
    PriorityClass, SchedulingClass: DWORD;
    End;
  TJobExtLimit = Record
    Basic: TJobBasicLimit;
    Io: TIoCounters;
    ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemoryUsed, PeakJobMemoryUsed: PtrUInt;
    End;


Function CreateJobObjectW(Attr: Pointer; Name: PWideChar): THandle; stdcall; external 'kernel32' name 'CreateJobObjectW';
Function SetInformationJobObject(Job: THandle; InfoClass: LongInt; Info: Pointer; Len: DWORD): LongBool; stdcall; external 'kernel32' name 'SetInformationJobObject';
Function AssignProcessToJobObject(Job, Process: THandle): LongBool; stdcall; external 'kernel32' name 'AssignProcessToJobObject';
Function TerminateJobObject(Job: THandle; ExitCode: UINT): LongBool; stdcall; external 'kernel32' name 'TerminateJobObject';


Function procEnvBlock(Const Drop, Add: Array Of String): UnicodeString;
  Var
    Cur, Blk: PWideChar;
    L: UnicodeString;
    i: Integer;
    Skip: Boolean;

  Begin
  procEnvBlock := '';
  Cur := GetEnvironmentStringsW;
  Blk := Cur;
  While (Cur <> Nil) And (Cur^ <> #0) Do
    Begin
    L := UnicodeString(Cur);
    Skip := False;
    For i := 0 To High(Drop) Do
      If Copy(L, 1, Length(Drop[i])) = UnicodeString(Drop[i]) Then
        Skip := True;
    If Not Skip Then
      procEnvBlock := procEnvBlock + L + #0;
    Inc(Cur, Length(L) + 1);
    End;
  If Blk <> Nil Then
    FreeEnvironmentStringsW(Blk);
  For i := 0 To High(Add) Do
    procEnvBlock := procEnvBlock + UnicodeString(Add[i]) + #0;
  procEnvBlock := procEnvBlock + #0;
  End;


Function procCmdLine(Const Args: Array Of String): UnicodeString;
  Var
    i: Integer;

  Begin
  procCmdLine := '';
  For i := 0 To High(Args) Do
    Begin
    If i > 0 Then
      procCmdLine := procCmdLine + ' ';
    procCmdLine := procCmdLine + UnicodeString(procQuoteArg(Args[i]));
    End;
  End;


Function procRunCapture(Const Prog: String; Const Args: Array Of String; Const EnvAdd: Array Of String; Const Dir: String; Secs, MaxOut: LongInt;
  Var Output: AnsiString): LongInt;
  Var
    SA: TSecurityAttributes;
    RdH, WrH, NulH: THandle;
    SI: TStartupInfoW;
    PI: TProcessInformation;
    Job: THandle;
    Lim: TJobExtLimit;
    Cmd, Env: UnicodeString;
    Buf: Array[0..4095] Of Byte;
    Avail, Got, Code: DWORD;
    Deadline: QWord;
    TimedOut, Done: Boolean;
    i, k: Integer;
    Created: Boolean;
    DirW: UnicodeString;

  Begin
  Output := '';
  procRunCapture := -1;
  Cmd := procCmdLine(Args);
  Env := procEnvBlock([], EnvAdd);

  FillChar(SA, SizeOf(SA), 0);
  SA.nLength := SizeOf(SA);
  SA.bInheritHandle := True;
  If Not CreatePipe(RdH, WrH, @SA, 0) Then
    Begin
    Output := 'no pipe';
    Exit;
    End;
  SetHandleInformation(RdH, HANDLE_FLAG_INHERIT, 0);          { only the write end goes to the program }
  NulH := CreateFileW('NUL', GENERIC_READ, FILE_SHARE_READ Or FILE_SHARE_WRITE, @SA, OPEN_EXISTING, 0, 0);
  FillChar(SI, SizeOf(SI), 0);
  SI.cb := SizeOf(SI);
  SI.dwFlags := STARTF_USESTDHANDLES;
  SI.hStdInput := NulH;
  SI.hStdOutput := WrH;
  SI.hStdError := WrH;
  FillChar(PI, SizeOf(PI), 0);
  If Dir <> '' Then
    DirW := UnicodeString(Dir)
  Else
    DirW := '';
  UniqueString(Cmd);
  If DirW <> '' Then
    Created := CreateProcessW(Nil, PWideChar(Cmd), Nil, Nil, True, CREATE_NO_WINDOW Or CREATE_UNICODE_ENVIRONMENT Or CREATE_SUSPENDED, PWideChar(Env), PWideChar(DirW), @SI, @PI)
  Else
    Created := CreateProcessW(Nil, PWideChar(Cmd), Nil, Nil, True, CREATE_NO_WINDOW Or CREATE_UNICODE_ENVIRONMENT Or CREATE_SUSPENDED, PWideChar(Env), Nil, @SI, @PI);
  CloseHandle(WrH);                                           { the program has its own copy }
  If NulH <> INVALID_HANDLE_VALUE Then
    CloseHandle(NulH);
  If Not Created Then
    Begin
    CloseHandle(RdH);
    Output := 'cannot run ' + Prog + ' (error ' + IntToStr(GetLastError) + ')';
    Exit;
    End;
  { a job: ending it ends what the program started, too }
  Job := CreateJobObjectW(Nil, Nil);
  If Job <> 0 Then
    Begin
    FillChar(Lim, SizeOf(Lim), 0);
    Lim.Basic.LimitFlags := JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    SetInformationJobObject(Job, JobObjectExtendedLimitInformationClass, @Lim, SizeOf(Lim));
    AssignProcessToJobObject(Job, PI.hProcess);
    End;
  ResumeThread(PI.hThread);
  Deadline := GetTickCount64 + QWord(Secs) * 1000;
  TimedOut := False;
  Done := False;
  While Not Done Do
    Begin
    Avail := 0;
    If Not PeekNamedPipe(RdH, Nil, 0, Nil, @Avail, Nil) Then
      Begin
      Done := True;                                           { the pipe is closed: the program and what it started have ended }
      Break;
      End;
    If Avail > 0 Then
      Begin
      Got := 0;
      If ReadFile(RdH, Buf, SizeOf(Buf), Got, Nil) And (Got > 0) Then
        Begin
        If Length(Output) < MaxOut Then
          Begin
          k := Length(Output);
          SetLength(Output, k + Integer(Got));
          Move(Buf, Output[k + 1], Got);
          End;
        End
      Else
        Done := True;
      End
    Else If WaitForSingleObject(PI.hProcess, 0) = WAIT_OBJECT_0 Then
      Done := True                                            { it has ended and said all it had: a child it left must not keep us }
    Else
      Sleep(10);
    If (Not Done) And (GetTickCount64 > Deadline) Then
      Begin
      TimedOut := True;
      If Job <> 0 Then
        TerminateJobObject(Job, 1)
      Else
        TerminateProcess(PI.hProcess, 1);
      Done := True;
      End;
    End;
  CloseHandle(RdH);
  WaitForSingleObject(PI.hProcess, 5000);
  Code := 0;
  GetExitCodeProcess(PI.hProcess, Code);
  CloseHandle(PI.hProcess);
  CloseHandle(PI.hThread);
  If Job <> 0 Then
    CloseHandle(Job);                                         { (kills what is left of the job) }
  If TimedOut Then
    procRunCapture := -2
  Else If Code >= $C0000000 Then
    procRunCapture := -1                                      { crashed }
  Else
    procRunCapture := LongInt(Code);
  End;


Function procAlive(Pid: LongInt): Boolean;
  Var
    H: THandle;
    Code: DWORD;

  Begin
  procAlive := False;
  If Pid <= 0 Then
    Exit;
  H := OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, Pid);
  If H = 0 Then
    Begin
    procAlive := GetLastError = ERROR_ACCESS_DENIED;         { exists, but not ours to ask }
    Exit;
    End;
  Code := 0;
  If GetExitCodeProcess(H, Code) Then
    procAlive := Code = STILL_ACTIVE;
  CloseHandle(H);
  End;

{$ENDIF}

Function procQuoteArg(Const A: String): String;
  { one argument as CommandLineToArgvW (and the C run-time library) reads it back }
  Var
    i, Bs: Integer;
    R: String;
    Need: Boolean;

  Begin
  Need := (A = '') Or (Pos(' ', A) > 0) Or (Pos(#9, A) > 0) Or (Pos('"', A) > 0);
  If Not Need Then
    Begin
    procQuoteArg := A;
    Exit;
    End;
  R := '"';
  Bs := 0;
  For i := 1 To Length(A) Do
    Begin
    If A[i] = '\' Then
      Inc(Bs)
    Else If A[i] = '"' Then
      Begin
      R := R + StringOfChar('\', Bs * 2 + 1) + '"';
      Bs := 0;
      End
    Else
      Begin
      R := R + StringOfChar('\', Bs) + A[i];
      Bs := 0;
      End;
    End;
  procQuoteArg := R + StringOfChar('\', Bs * 2) + '"';
  End;



End.
