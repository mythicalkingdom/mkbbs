{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKSpawn;
{ MKSpawn - starting the programs of the BBS from mklisten (a caller's mk, the mailer, the tools and the events): what differs between Linux and Windows.

  spStart starts a program with its arguments (no shell), its environment, a folder, and the descriptors it gets as standard input, output and error.
  spPoll / spWait say whether it has ended and how; spStop ends it.  spPipe makes a pipe to read what a program prints.

  Linux is the primary platform: its bodies are the code mklisten had before (fork, dup2, setsid, execve, waitpid), unchanged.
  Windows: CreateProcess; only the three standard handles are inherited by the program (a handle list), so a caller's mk does not hold the listening sockets;
  a program that must not outlive the listener (DieWithParent) goes in a job object that is closed when mklisten ends. }

{$MODE OBJFPC}
{$H+}

Interface

Uses Classes;

Const
  spInherit = -1;                       { the program gets the descriptor this program has }
  spNull    = -2;                       { the program gets the null device (/dev/null, NUL) }

Type
  TSpawn = Record
    Prog: AnsiString;                   { the program to run }
    Args: TStrings;                     { Args[0] is the name as the program sees it, then its arguments }
    Env: TStrings;                      { the whole environment as NAME=value lines; Nil: the one of this program }
    Dir: AnsiString;                    { where it runs ('' = here) }
    StdIn, StdOut, StdErr: LongInt;     { a descriptor, spInherit or spNull }
    CloseFds: Array Of LongInt;         { descriptors of this program the other must not have (the listening sockets) }
    NewSession: Boolean;                { its own session (Linux: setsid) / process group, no console of ours (Windows) }
    DieWithParent: Boolean;             { it ends when this program ends }
    SigPipe: LongInt;                   { Linux: 0 as it is, 1 default (a write to a closed connection ends the program), 2 ignored }
    End;

Procedure spInit(Var S: TSpawn);
  { everything empty: the descriptors spInherit }

Function  spStart(Var S: TSpawn): LongInt;
  { the process id, or -1 (spError says why).  On Linux a program that cannot be run is seen only as exit status 127 and a line on its standard error. }
Function  spError: String;

Function  spPoll(Pid: LongInt; Var Status: LongInt): Integer;
  { 0 still running; 1 ended, Status is the exit status, or negative when it ended abnormally (minus the signal number on Linux, a crash code on Windows);
    -1 not a process of ours }
Function  spReap(Var Pid, Status: LongInt): Boolean;
  { one program started with spStart that has ended (Pid and Status as spPoll gives them); False when none has }
Function  spWait(Pid: LongInt; Var Status: LongInt): Boolean;
  { waits for it to end }
Procedure spStop(Pid: LongInt; Hard: Boolean);
  { Hard = kill it; otherwise ask it to end (Linux SIGTERM; Windows a Ctrl-Break, which only a program on our console gets: wait, then Hard) }

Procedure spReload(Pid: LongInt);
  { ask a program to read its settings again (Linux SIGHUP; Windows has no such request: nothing happens) }

Function  spPipe(Var ReadFd, WriteFd: LongInt): Boolean;
  { a pipe: give WriteFd to a program as StdOut, read ReadFd with fdRead / fdWait }
Procedure spEnvironment(L: TStrings);
  { the environment of this program as NAME=value lines }
Function  spExeName(Const Name: String): String;
  { the file name of a program of ours: Name on Linux, Name.exe on Windows (when it has no extension) }

Implementation

{$IFDEF UNIX}

Uses SysUtils, BaseUnix, Unix, MKFile, MKFdIO;

Var
  LastError: String = '';

Function c_prctl(Option: cInt): cInt; cdecl; varargs; external 'c' name 'prctl';


Procedure spInit(Var S: TSpawn);
  Begin
  S.Prog := '';
  S.Args := Nil;
  S.Env := Nil;
  S.Dir := '';
  S.StdIn := spInherit;
  S.StdOut := spInherit;
  S.StdErr := spInherit;
  SetLength(S.CloseFds, 0);
  S.NewSession := False;
  S.DieWithParent := False;
  S.SigPipe := 0;
  End;


Procedure spEnvironment(L: TStrings);
  Var
    i: Integer;

  Begin
  i := 0;
  While envp[i] <> Nil Do
    Begin
    L.Add(StrPas(envp[i]));
    Inc(i);
    End;
  End;


Function spExeName(Const Name: String): String;
  Begin
  spExeName := Name;
  End;


Function spError: String;
  Begin
  spError := LastError;
  End;


Function spStart(Var S: TSpawn): LongInt;
  Var
    Pid: TPid;
    Argv, Envv: Array Of PChar;
    i, k, Nul: Integer;
    W: AnsiString;
    Src: Array[0..2] Of LongInt;

  Begin
  spStart := -1;
  LastError := '';
  { the child's arrays are made before the fork (the child has to do little between fork and exec) }
  SetLength(Argv, S.Args.Count + 1);
  For i := 0 To S.Args.Count - 1 Do
    Argv[i] := PChar(S.Args[i]);
  Argv[S.Args.Count] := Nil;
  If S.Env <> Nil Then
    Begin
    SetLength(Envv, S.Env.Count + 1);
    For i := 0 To S.Env.Count - 1 Do
      Envv[i] := PChar(S.Env[i]);
    Envv[S.Env.Count] := Nil;
    End;
  Pid := fpFork;
  If Pid < 0 Then
    Begin
    LastError := 'fork failed, error ' + IntToStr(fpGetErrno);
    Exit;
    End;
  If Pid > 0 Then
    Begin
    spStart := Pid;
    Exit;
    End;
  { ---- the child ---- }
  If S.DieWithParent Then
    Begin
    c_prctl(1, SIGTERM);                     {PR_SET_PDEATHSIG: it does not outlive the listener}
    If fpGetPPid = 1 Then
      fpExit(1);
    End;
  For i := 0 To High(S.CloseFds) Do
    If S.CloseFds[i] >= 0 Then
      fpClose(S.CloseFds[i]);
  If S.NewSession Then
    fpSetsid;
  Src[0] := S.StdIn;
  Src[1] := S.StdOut;
  Src[2] := S.StdErr;
  Nul := -1;
  For i := 0 To 2 Do
    If Src[i] = spNull Then
      Begin
      If Nul < 0 Then
        Nul := mfFpOpen('/dev/null', mfO_RDWR);
      Src[i] := Nul;
      End;
  For i := 0 To 2 Do
    If (Src[i] >= 0) And (Src[i] <> i) Then
      fpDup2(Src[i], i);
  For i := 0 To 2 Do                         {the originals are not kept (each one is closed once)}
    If Src[i] > 2 Then
      Begin
      Nul := Src[i];
      fpClose(Nul);
      For k := i + 1 To 2 Do
        If Src[k] = Nul Then
          Src[k] := -1;
      End;
  If S.Dir <> '' Then
    mfFpChDir(S.Dir);
  fpSignal(SIGTERM, SignalHandler(SIG_DFL));
  fpSignal(SIGINT, SignalHandler(SIG_DFL));
  fpSignal(SIGHUP, SignalHandler(SIG_DFL));
  fpSignal(SIGCHLD, SignalHandler(SIG_DFL));
  Case S.SigPipe Of
    1: fpSignal(SIGPIPE, SignalHandler(SIG_DFL));
    2: fpSignal(SIGPIPE, SignalHandler(SIG_IGN));
    End;
  If S.Env <> Nil Then
    fpExecve(S.Prog, PPChar(@Argv[0]), PPChar(@Envv[0]))
  Else
    fpExecve(S.Prog, PPChar(@Argv[0]), envp);
  W := 'mklisten: cannot start ' + S.Prog + ' (error ' + IntToStr(fpGetErrno) + ')' + #10;
  fpWrite(2, W[1], Length(W));
  fpExit(127);
  End;


Function Convert(R: TPid; St: cInt): LongInt;
  Begin
  If wifexited(St) Then
    Convert := wexitstatus(St)
  Else
    Convert := -wtermsig(St);
  End;


Function spPoll(Pid: LongInt; Var Status: LongInt): Integer;
  Var
    R: TPid;
    St: cInt;

  Begin
  R := fpWaitPid(Pid, @St, WNOHANG);
  If R = Pid Then
    Begin
    Status := Convert(R, St);
    spPoll := 1;
    End
  Else If R = 0 Then
    spPoll := 0
  Else
    spPoll := -1;
  End;


Function spReap(Var Pid, Status: LongInt): Boolean;
  Var
    R: TPid;
    St: cInt;

  Begin
  R := fpWaitPid(-1, @St, WNOHANG);
  spReap := R > 0;
  If R > 0 Then
    Begin
    Pid := R;
    Status := Convert(R, St);
    End;
  End;


Function spWait(Pid: LongInt; Var Status: LongInt): Boolean;
  Var
    R: TPid;
    St: cInt;

  Begin
  R := fpWaitPid(Pid, @St, 0);
  spWait := R = Pid;
  If R = Pid Then
    Status := Convert(R, St);
  End;


Procedure spStop(Pid: LongInt; Hard: Boolean);
  Begin
  If Hard Then
    fpKill(Pid, SIGKILL)
  Else
    fpKill(Pid, SIGTERM);
  End;


Procedure spReload(Pid: LongInt);
  Begin
  fpKill(Pid, SIGHUP);
  End;


Function spPipe(Var ReadFd, WriteFd: LongInt): Boolean;
  Var
    Fds: TFilDes;

  Begin
  spPipe := fpPipe(Fds) = 0;
  If spPipe Then
    Begin
    ReadFd := Fds[0];
    WriteFd := Fds[1];
    End;
  End;

{$ELSE}

Uses SysUtils, Windows, MKFile, MKFdIO, MKProc;

Const
  PROC_THREAD_ATTRIBUTE_HANDLE_LIST = $00020002;
  EXTENDED_STARTUPINFO_PRESENT = $00080000;
  CREATE_NO_WINDOW = $08000000;
  CREATE_NEW_PROCESS_GROUP = $00000200;
  CREATE_UNICODE_ENVIRONMENT = $00000400;
  HANDLE_FLAG_INHERIT = 1;
  STARTF_USESTDHANDLES = $00000100;
  JobObjectExtendedLimitInformation = 9;
  JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = $2000;

Type
  TStartupInfoEx = Record
    StartupInfo: TStartupInfoW;
    AttributeList: Pointer;
    End;
  TJobLimits = Record                   { JOBOBJECT_EXTENDED_LIMIT_INFORMATION }
    PerProcessUserTimeLimit, PerJobUserTimeLimit: Int64;
    LimitFlags: DWORD;
    MinimumWorkingSetSize, MaximumWorkingSetSize: PtrUInt;
    ActiveProcessLimit: DWORD;
    Affinity: PtrUInt;
    PriorityClass, SchedulingClass: DWORD;
    IoInfo: Array[0..5] Of QWord;
    ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemoryUsed, PeakJobMemoryUsed: PtrUInt;
    End;
  TProc = Record
    Pid: DWORD;
    H: THandle;
    End;

Function InitializeProcThreadAttributeList(List: Pointer; Count, Flags: DWORD; Var Size: PtrUInt): LongBool; stdcall; external 'kernel32' name 'InitializeProcThreadAttributeList';
Function UpdateProcThreadAttribute(List: Pointer; Flags: DWORD; Attr: PtrUInt; Value: Pointer; Size: PtrUInt; Prev, RetSize: Pointer): LongBool; stdcall; external 'kernel32' name 'UpdateProcThreadAttribute';
Procedure DeleteProcThreadAttributeList(List: Pointer); stdcall; external 'kernel32' name 'DeleteProcThreadAttributeList';
Function CreateJobObjectW(Attr: Pointer; Name: PWideChar): THandle; stdcall; external 'kernel32' name 'CreateJobObjectW';
Function SetInformationJobObject(Job: THandle; InfoClass: LongInt; Info: Pointer; Len: DWORD): LongBool; stdcall; external 'kernel32' name 'SetInformationJobObject';
Function AssignProcessToJobObject(Job, Process: THandle): LongBool; stdcall; external 'kernel32' name 'AssignProcessToJobObject';
Function GenerateConsoleCtrlEvent(Ev, Group: DWORD): LongBool; stdcall; external 'kernel32' name 'GenerateConsoleCtrlEvent';

Var
  LastError: String = '';
  Procs: Array Of TProc;
  Job: THandle = 0;


Procedure spInit(Var S: TSpawn);
  Begin
  S.Prog := '';
  S.Args := Nil;
  S.Env := Nil;
  S.Dir := '';
  S.StdIn := spInherit;
  S.StdOut := spInherit;
  S.StdErr := spInherit;
  SetLength(S.CloseFds, 0);
  S.NewSession := False;
  S.DieWithParent := False;
  S.SigPipe := 0;
  End;


Procedure spEnvironment(L: TStrings);
  Var
    P, Q: PWideChar;
    W: UnicodeString;

  Begin
  P := GetEnvironmentStringsW;
  Q := P;
  While Q^ <> #0 Do
    Begin
    W := Q;
    If (Length(W) > 0) And (W[1] <> '=') Then          { the =C: lines of the drive folders are not variables }
      L.Add(UTF8Encode(W));
    Inc(Q, Length(W) + 1);
    End;
  FreeEnvironmentStringsW(P);
  End;


Function spExeName(Const Name: String): String;
  Begin
  If ExtractFileExt(Name) = '' Then
    spExeName := Name + '.exe'
  Else
    spExeName := Name;
  End;


Function spError: String;
  Begin
  spError := LastError;
  End;


Function Inheritable(Fd: LongInt): THandle;
  { the handle behind a descriptor, marked so a child can inherit it }
  Begin
  Result := THandle(PtrInt(Fd));
  SetHandleInformation(Result, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT);
  End;


Function NullHandle(Write: Boolean): THandle;
  Var
    SA: TSecurityAttributes;
    Acc: DWORD;

  Begin
  SA.nLength := SizeOf(SA);
  SA.lpSecurityDescriptor := Nil;
  SA.bInheritHandle := True;
  If Write Then Acc := GENERIC_WRITE Else Acc := GENERIC_READ;
  Result := CreateFileW('NUL', Acc, FILE_SHARE_READ Or FILE_SHARE_WRITE, @SA, OPEN_EXISTING, 0, 0);
  End;


Function EnvBlock(L: TStrings): UnicodeString;
  Var
    i: Integer;

  Begin
  Result := '';
  For i := 0 To L.Count - 1 Do
    Result := Result + UTF8Decode(L[i]) + #0;
  Result := Result + #0;
  If L.Count = 0 Then
    Result := Result + #0;
  End;


Function spStart(Var S: TSpawn): LongInt;
  Var
    SI: TStartupInfoEx;
    PI: TProcessInformation;
    Hs: Array[0..2] Of THandle;
    Inh: Array[0..2] Of THandle;
    NInh, i, k: Integer;
    Own: Array[0..2] Of Boolean;
    AttrSize: PtrUInt;
    Attr: Pointer;
    Flags: DWORD;
    Cmd, EnvW, DirW, ProgW: UnicodeString;
    DirP: PWideChar;
    Args: Array Of String;
    Lim: TJobLimits;
    Ok: Boolean;
    Src: Array[0..2] Of LongInt;

  Begin
  spStart := -1;
  LastError := '';
  Src[0] := S.StdIn;
  Src[1] := S.StdOut;
  Src[2] := S.StdErr;
  For i := 0 To 2 Do
    Begin
    Own[i] := False;
    Case Src[i] Of
      spInherit:
        Begin
        If i = 0 Then Hs[i] := GetStdHandle(STD_INPUT_HANDLE)
        Else If i = 1 Then Hs[i] := GetStdHandle(STD_OUTPUT_HANDLE)
        Else Hs[i] := GetStdHandle(STD_ERROR_HANDLE);
        If (Hs[i] = 0) Or (Hs[i] = INVALID_HANDLE_VALUE) Then
          Hs[i] := NullHandle(i > 0);
        If Hs[i] = INVALID_HANDLE_VALUE Then Hs[i] := 0 Else SetHandleInformation(Hs[i], HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT);
        End;
      spNull:
        Begin
        Hs[i] := NullHandle(i > 0);
        Own[i] := True;
        End;
      Else
        Hs[i] := Inheritable(Src[i]);
      End;
    End;
  NInh := 0;                                          { the handle list: each handle once }
  FillChar(Inh, SizeOf(Inh), 0);
  For i := 0 To 2 Do
    If Hs[i] <> 0 Then
      Begin
      k := 0;
      While (k < NInh) And (Inh[k] <> Hs[i]) Do
        Inc(k);
      If k = NInh Then
        Begin
        Inh[NInh] := Hs[i];
        Inc(NInh);
        End;
      End;
  FillChar(SI, SizeOf(SI), 0);
  SI.StartupInfo.cb := SizeOf(SI);
  SI.StartupInfo.dwFlags := STARTF_USESTDHANDLES;
  SI.StartupInfo.hStdInput := Hs[0];
  SI.StartupInfo.hStdOutput := Hs[1];
  SI.StartupInfo.hStdError := Hs[2];
  Attr := Nil;
  Flags := CREATE_UNICODE_ENVIRONMENT;
  If NInh > 0 Then
    Begin
    AttrSize := 0;
    InitializeProcThreadAttributeList(Nil, 1, 0, AttrSize);
    GetMem(Attr, AttrSize);
    If InitializeProcThreadAttributeList(Attr, 1, 0, AttrSize)
       And UpdateProcThreadAttribute(Attr, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, @Inh[0], NInh * SizeOf(THandle), Nil, Nil) Then
      Begin
      SI.AttributeList := Attr;
      SI.StartupInfo.cb := SizeOf(SI);
      Flags := Flags Or EXTENDED_STARTUPINFO_PRESENT;
      End
    Else
      Begin
      FreeMem(Attr);
      Attr := Nil;
      SI.StartupInfo.cb := SizeOf(TStartupInfoW);
      End;
    End
  Else
    SI.StartupInfo.cb := SizeOf(TStartupInfoW);
  If S.NewSession Then
    Flags := Flags Or CREATE_NEW_PROCESS_GROUP Or CREATE_NO_WINDOW;
  SetLength(Args, S.Args.Count);
  For i := 0 To S.Args.Count - 1 Do
    Args[i] := S.Args[i];
  Cmd := procCmdLine(Args);
  UniqueString(Cmd);
  ProgW := UTF8Decode(S.Prog);
  DirP := Nil;                                        { an empty string is a pointer to a zero, not Nil: that would be a folder named ''}
  If S.Dir <> '' Then
    Begin
    DirW := UTF8Decode(S.Dir);
    DirP := PWideChar(DirW);
    End;
  If S.Env <> Nil Then
    Begin
    EnvW := EnvBlock(S.Env);
    Ok := CreateProcessW(PWideChar(ProgW), PWideChar(Cmd), Nil, Nil, True, Flags, PWideChar(EnvW), DirP, @SI, @PI);
    End
  Else
    Ok := CreateProcessW(PWideChar(ProgW), PWideChar(Cmd), Nil, Nil, True, Flags, Nil, DirP, @SI, @PI);
  If Attr <> Nil Then
    Begin
    DeleteProcThreadAttributeList(Attr);
    FreeMem(Attr);
    End;
  For i := 0 To 2 Do
    If Own[i] Then
      CloseHandle(Hs[i]);
  If Not Ok Then
    Begin
    LastError := 'CreateProcess failed for ' + S.Prog + ', error ' + IntToStr(GetLastError);
    Exit;
    End;
  CloseHandle(PI.hThread);
  If S.DieWithParent Then
    Begin
    If Job = 0 Then
      Begin
      Job := CreateJobObjectW(Nil, Nil);
      FillChar(Lim, SizeOf(Lim), 0);
      Lim.LimitFlags := JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
      If Job <> 0 Then
        SetInformationJobObject(Job, JobObjectExtendedLimitInformation, @Lim, SizeOf(Lim));
      End;
    If Job <> 0 Then
      AssignProcessToJobObject(Job, PI.hProcess);       { fails when this program is itself in a job that forbids it: then it just lives on }
    End;
  SetLength(Procs, Length(Procs) + 1);
  Procs[High(Procs)].Pid := PI.dwProcessId;
  Procs[High(Procs)].H := PI.hProcess;
  spStart := PI.dwProcessId;
  End;


Function Find(Pid: LongInt): Integer;
  Var
    i: Integer;

  Begin
  Find := -1;
  For i := 0 To High(Procs) Do
    If Procs[i].Pid = DWORD(Pid) Then
      Find := i;
  End;


Procedure Forget(i: Integer);
  Begin
  CloseHandle(Procs[i].H);
  Procs[i] := Procs[High(Procs)];
  SetLength(Procs, High(Procs));
  End;


Function spPoll(Pid: LongInt; Var Status: LongInt): Integer;
  Var
    i: Integer;
    Code: DWORD;

  Begin
  i := Find(Pid);
  If i < 0 Then
    Begin
    spPoll := -1;
    Exit;
    End;
  If WaitForSingleObject(Procs[i].H, 0) = WAIT_TIMEOUT Then
    Begin
    spPoll := 0;
    Exit;
    End;
  Code := 0;
  GetExitCodeProcess(Procs[i].H, Code);
  Status := LongInt(Code);
  Forget(i);
  spPoll := 1;
  End;


Function spReap(Var Pid, Status: LongInt): Boolean;
  Var
    i: Integer;

  Begin
  spReap := False;
  For i := 0 To High(Procs) Do
    Begin
    Pid := LongInt(Procs[i].Pid);
    If spPoll(Pid, Status) = 1 Then
      Begin
      spReap := True;
      Exit;
      End;
    End;
  End;


Function spWait(Pid: LongInt; Var Status: LongInt): Boolean;
  Var
    i: Integer;

  Begin
  i := Find(Pid);
  spWait := False;
  If i < 0 Then
    Exit;
  WaitForSingleObject(Procs[i].H, INFINITE);
  spWait := spPoll(Pid, Status) = 1;
  End;


Procedure spStop(Pid: LongInt; Hard: Boolean);
  Var
    i: Integer;

  Begin
  i := Find(Pid);
  If Hard Then
    Begin
    If i >= 0 Then
      TerminateProcess(Procs[i].H, 1);
    End
  Else
    GenerateConsoleCtrlEvent(1 {CTRL_BREAK_EVENT}, DWORD(Pid));
  End;


Procedure spReload(Pid: LongInt);
  Begin
  End;


Function spPipe(Var ReadFd, WriteFd: LongInt): Boolean;
  Var
    R, W: THandle;

  Begin
  spPipe := CreatePipe(R, W, Nil, 0);
  If spPipe Then
    Begin
    ReadFd := LongInt(PtrInt(R));
    WriteFd := LongInt(PtrInt(W));
    End;
  End;

{$ENDIF}

End.
