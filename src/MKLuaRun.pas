{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKLuaRun;   {Menu command 177: run a Lua program for the caller; also the Lua part of extensions (command 175, hooks) and of mk -x}

{$MODE OBJFPC}
{$H+}

{
     The menu item's data is the path of a Lua 5.4 program ("\" or "/" in the path; a relative path is looked for in the BBS directory), optionally followed by
     parameters (arg[1..n] and ...):

          GAMES\HANGMAN.LUA
          GAMES\HANGMAN.LUA easy 10

     The program is run by the MKLua interpreter (../mklua, see build.sh), built WITHOUT threads (-dMKLUA_NOTHREADS): it runs on the thread of mk, so mk does not need
     cthreads; the price is that the coroutine functions are there but raise "coroutines are not available in this build", and that recursion is limited (1000 calls here).
     Its files are read from and written to the folder the program is in, and nowhere else (the harness confines them); it has no os.execute and no io.popen; os.getenv gives nil.

     The caller is the terminal: print / io.write go through the caller's display (LF is CR LF), io.read reads a line, and the term library (term.readkey, term.getkey(ms),
     term.keypressed, term.clear, term.gotoxy, term.color, term.size, term.sleep, term.endsession) is for full-screen programs.  The arrow keys come as Turbo Pascal reports
     them: 0, then the scan code with the next term.readkey.  host.call(cmd) asks the BBS (an extension has the commands its entry allows; EXTENSIONS.md).

     Whatever ends the program ends the menu command and the menu goes on:
       the end of the program or os.exit        back to the menu
       an error, a limit or Ctrl-C              the message, then Press Enter
       carrier lost, time over, idle timeout    the program is stopped quietly
     Ctrl-C also works while the program computes or waits.

     Built without the interpreter (no -dMKLUA) the command only tells the caller that Lua is not available.
}

Interface

Uses Classes, HostReg;

Procedure RunLuaProgram(Data: ShortString);

Procedure RunLuaExtension(Const Full: AnsiString; Reg: THostRegistry; Secs: LongInt; Args: TStrings; Silent: Boolean);
  {an extension of the sysop (MKExtRun: command 175 or a hook): the program at Full, with the host commands of Reg, for at most Secs seconds of run time (0: no limit); Args[1..] are its
   parameters; Silent (a hook): an error is only logged, the caller is not asked to press Enter}

Function RunLuaScript(Const Full, Text: AnsiString; Reg: THostRegistry; Secs: LongInt; Args: TStrings; Out Err: String): Boolean;
  {mk -x: the program with no caller (standard input and output); True when it ended (also with os.exit), False with an error, a limit or an interruption (Err says it)}

Function LuaAvailable: Boolean;


Implementation


{$IFDEF MKLUA}

Uses
  SysUtils, lua_defs, lua_harness, lua_interp, mklua,
  MKDoor, MKGlobT, MKCallerIO, MKLogEnt;

Const
  LuaMaxDepth = 1000;                  {nested calls: the main stack of mk (8 MB) has room for about twice that in the worst case (MKLua README: a stack overflow ends the caller's mk)}
  LuaMaxBytes = 48 * 1024 * 1024;      {live heap of the script}
  LuaMaxFileBytes = 4 * 1024 * 1024;   {a file the script writes or opens}
  LuaMaxOpenFiles = 8;

Type
  TLuaTerm = Class(TMKTerm)
  Private
    FScan: Integer;                    {the scan code that follows an extended key, -1 = none}
    Procedure StopRun(Const Why: String);
  Public
    IO: TCallerIO;
    Reg: THostRegistry;                {HostCall: the commands of an extension; Nil for a plain program}
    Ended: Boolean;                    {term.endsession: the call is over, the program was stopped}
    Constructor Create;
    Destructor Destroy; Override;
    Procedure Write(Const S: RawByteString); Override;
    Function  ReadLine(Out Line: RawByteString): Boolean; Override;
    Function  LineEndEchoed: Boolean; Override;
    Function  ReadKey: Integer; Override;
    Function  KeyPressed: Boolean; Override;
    Procedure ClearScreen; Override;
    Procedure GotoXY(X, Y: Integer); Override;
    Procedure GetXY(Out X, Y: Integer); Override;
    Procedure SetColor(Fg, Bg: Integer); Override;
    Procedure EndSession; Override;
    Function  HostCall(Const Cmd: RawByteString; Out Err: String): RawByteString; Override;
  End;

  { called by the interpreter every few thousand steps and while the program waits }
  TYielder = Class
    Session: TLuaSession;
    IO: TCallerIO;
    Procedure Yield;
  End;

  { mk -x: standard input and output, the host commands of the registry }
  TLuaScriptTerm = Class(TConsoleTerm)
  Public
    Reg: THostRegistry;
    Function HostCall(Const Cmd: RawByteString; Out Err: String): RawByteString; Override;
  End;


Constructor TLuaTerm.Create;
  Begin
  Inherited Create;
  FScan := -1;
  IO := TCallerIO.Create(@StopRun);
  End;


Destructor TLuaTerm.Destroy;
  Begin
  IO.Free;
  Inherited Destroy;
  End;


Procedure TLuaTerm.StopRun(Const Why: String);
  {Ctrl-C, carrier lost, time over: end the program from inside a wait}
  Begin
  Raise EMKBreak.Create(Why);
  End;


Procedure TLuaTerm.Write(Const S: RawByteString);
  Begin
  IO.Write(S);
  End;


Function TLuaTerm.ReadLine(Out Line: RawByteString): Boolean;
  Begin
  Line := IO.ReadLine;
  Result := True;
  End;


Function TLuaTerm.LineEndEchoed: Boolean;
  Begin
  Result := False;                     {the interpreter writes CR LF}
  End;


Function TLuaTerm.ReadKey: Integer;
  Var
    K: AnsiString;

  Begin
  If FScan >= 0 Then
    Begin
    Result := FScan;
    FScan := -1;
    Exit;
    End;
  IO.RawKey(True, K);
  If (Length(K) = 2) And (K[1] = #0) Then
    Begin
    FScan := Ord(K[2]);                {an arrow key: 0 now, the scan code with the next ReadKey}
    Result := 0;
    End
  Else
    Result := Ord(K[1]);
  End;


Function TLuaTerm.KeyPressed: Boolean;
  Begin
  Result := (FScan >= 0) Or IO.KeyAvailable;
  End;


Procedure TLuaTerm.ClearScreen;
  Begin
  IO.ClearScreen;
  End;


Procedure TLuaTerm.GotoXY(X, Y: Integer);
  Begin
  IO.GotoXY(X, Y);
  End;


Procedure TLuaTerm.GetXY(Out X, Y: Integer);
  Begin
  X := IO.X;
  Y := IO.Y;
  End;


Procedure TLuaTerm.SetColor(Fg, Bg: Integer);
  Begin
  IO.SetColor(Fg, Bg);
  End;


Procedure TLuaTerm.EndSession;
  Begin
  RunLog('Lua program ended the call');
  User.UserInfo^.Ok := False;          {as bbs.hangup does}
  User.UserInfo^.NotOkReason := 6;
  Ended := True;
  Raise EMKBreak.Create('the program ended the session');
  End;


Function TLuaTerm.HostCall(Const Cmd: RawByteString; Out Err: String): RawByteString;
  Var
    E: AnsiString;

  Begin
  If Reg <> Nil Then
    Begin
    Result := Reg.Call(Cmd, E);
    Err := E;
    End
  Else
    Result := Inherited HostCall(Cmd, Err);
  End;


Procedure TYielder.Yield;
  Begin
  IO.Idle;
  If IO.PollBreak Then
    Session.RequestBreak;              {Ctrl-C or the caller is gone: stops at the next check}
  End;


Function TLuaScriptTerm.HostCall(Const Cmd: RawByteString; Out Err: String): RawByteString;
  Var
    E: AnsiString;

  Begin
  Result := Reg.Call(Cmd, E);
  Err := E;
  End;


Procedure SetLimits(S: TLuaSession; Secs: LongInt);
  Var
    L: TLuaLimits;

  Begin
  L := S.Limits;
  L.MaxDepth := LuaMaxDepth;
  L.MaxBytes := LuaMaxBytes;
  L.MaxFileBytes := LuaMaxFileBytes;
  L.MaxOpenFiles := LuaMaxOpenFiles;
  If Secs > 0 Then
    L.MaxTimeMs := Int64(Secs) * 1000;
  S.Limits := L;
  End;


Procedure AddParams(S: TLuaSession; Rest: AnsiString);
  Var
    p: Integer;

  Begin
  Rest := Trim(Rest);
  While Rest <> '' Do
    Begin
    p := Pos(' ', Rest);
    If p = 0 Then
      p := Length(Rest) + 1;
    S.Params.Add(Copy(Rest, 1, p - 1));
    Rest := Trim(Copy(Rest, p + 1, 255));
    End;
  End;


{------------------------------------------------------------ the command}

Procedure RunLuaText(Const Full, Text: AnsiString; Const Rest: AnsiString; Reg: THostRegistry; Secs: LongInt; Args: TStrings; Silent: Boolean);
  Var
    Term: TLuaTerm;
    Files: TDiskFiles;
    Session: TLuaSession;
    Yielder: TYielder;
    Status: TRunResult;
    Quiet, Failed: Boolean;
    i: Integer;

  Begin
  User.PostStatus(uoDoor);
  RunLog('Lua program : ' + Full + Copy(' ' + Rest, 1, 255 * Ord(Rest <> '')));
  Status := rrError;
  Failed := False;
  Term := TLuaTerm.Create;
  Term.Reg := Reg;
  Files := TDiskFiles.Create(ExtractFileDir(Full));
  Session := TLuaSession.Create(Term, Files);
  Yielder := TYielder.Create;
  Try
    Yielder.Session := Session;
    Yielder.IO := Term.IO;
    Session.OnYield := @Yielder.Yield;
    Session.ReportErrors := True;      {an error, a limit or an interrupt is written to the caller}
    SetLimits(Session, Secs);
    If Args <> Nil Then
      For i := 1 To Args.Count - 1 Do
        Session.Params.Add(Args[i]);
    AddParams(Session, Rest);
    Try
      If Session.LoadSource(Text, ExtractFileName(Full)) Then
        Status := Session.Run
      Else
        Begin
        Failed := True;                {a compile error}
        User.DisplayStrLn(Session.LastError);
        RunLog('Lua compile error : ' + Session.LastError);
        End;
    Except
      On E: Exception Do
        Begin
        Failed := True;
        User.DisplayStrLn('Error: ' + E.Message);
        RunLog('Lua error : ' + E.ClassName + ': ' + E.Message);
        End;
    End;
    Quiet := Term.IO.Gone Or Term.Ended;
    If (Not Quiet) And (Term.IO.X > 1) And (Not Failed) Then
      User.DisplayNewLine;             {the program stopped in the middle of a line}
    If Not Failed Then
      Case Status Of
        rrEnd: RunLog('Lua ended (end)');
        rrHalt: RunLog('Lua ended (exit ' + IntToStr(Session.ExitCode) + ')');
        rrError: RunLog('Lua ended (error): ' + Copy(Session.LastError, 1, 200));
        rrLimit: RunLog('Lua ended (limit): ' + Copy(Session.LastError, 1, 200));
        rrBreak: RunLog('Lua ended (break)' + Copy(' - caller gone', 1, 15 * Ord(Quiet)));
        End;
    If (Not Quiet) And (Not Silent) And (Failed Or (Status In [rrError, rrLimit, rrBreak])) Then
      User.PressEnter;                 {an error, a limit or a break: let the caller read it}
  Finally
    Yielder.Free;
    Session.Free;
    Files.Free;
    Term.Free;
  End;
  End;


Procedure RunLuaProgram(Data: ShortString);
  Var
    Name, Full, Rest, Text: AnsiString;
    i, p: Integer;

  Begin
  Name := Trim(Data);
  For i := 1 To Length(Name) Do
    If Name[i] = '\' Then
      Name[i] := '/';
  Rest := '';
  Full := FindProgramFile(Name);       {the whole text may be a path}
  If Full = '' Then
    Begin                              {the first word is the path, the rest are parameters}
    p := Pos(' ', Name);
    If p > 0 Then
      Begin
      Rest := Trim(Copy(Name, p + 1, 255));
      Name := Copy(Name, 1, p - 1);
      Full := FindProgramFile(Name);
      End;
    End;
  If (Length(Name) >= 2) And (Name[1] = '"') And (Name[Length(Name)] = '"') Then
    Name := Copy(Name, 2, Length(Name) - 2);
  If Full = '' Then
    Begin
    User.DisplayStrLn('Error: ' + Name + ' Not Found');
    RunLog('Lua program not found : ' + Name);
    User.PressEnter;
    Exit;
    End;
  If Not ReadWholeFile(Full, Text) Then
    Begin
    User.DisplayStrLn('Error: ' + Name + ' cannot be read');
    RunLog('Lua program cannot be read : ' + Full);
    User.PressEnter;
    Exit;
    End;
  RunLuaText(Full, Text, Rest, Nil, 0, Nil, False);
  End;


Procedure RunLuaExtension(Const Full: AnsiString; Reg: THostRegistry; Secs: LongInt; Args: TStrings; Silent: Boolean);
  Var
    Text: AnsiString;

  Begin
  If Not ReadWholeFile(Full, Text) Then
    Begin
    User.DisplayStrLn('Error: the extension cannot be read');
    RunLog('Lua extension cannot be read : ' + Full);
    User.PressEnter;
    Exit;
    End;
  RunLuaText(Full, Text, '', Reg, Secs, Args, Silent);
  End;


{------------------------------------------------------------ mk -x}

Function RunLuaScript(Const Full, Text: AnsiString; Reg: THostRegistry; Secs: LongInt; Args: TStrings; Out Err: String): Boolean;
  Var
    Term: TLuaScriptTerm;
    Files: TDiskFiles;
    Session: TLuaSession;
    Status: TRunResult;
    i: Integer;

  Begin
  Result := False;
  Err := '';
  Term := TLuaScriptTerm.Create;
  Term.Reg := Reg;
  Files := TDiskFiles.Create(ExtractFileDir(Full));
  Session := TLuaSession.Create(Term, Files);
  Try
    SetLimits(Session, Secs);
    If Args <> Nil Then
      For i := 1 To Args.Count - 1 Do
        Session.Params.Add(Args[i]);
    If Not Session.LoadSource(Text, ExtractFileName(Full)) Then
      Begin
      Err := Session.LastError;
      Exit;
      End;
    Status := Session.Run;
    Result := Status In [rrEnd, rrHalt];
    If Not Result Then
      Err := Session.LastError;
    If (Status = rrHalt) And (Session.ExitCode <> 0) Then
      Result := False;
  Finally
    Session.Free;
    Files.Free;
    Term.Free;
  End;
  End;


Function LuaAvailable: Boolean;
  Begin
  Result := True;
  End;


{$ELSE}


Uses MKDoor, MKLogEnt, MKCallerIO;


Procedure RunLuaProgram(Data: ShortString);
  Begin
  User.DisplayStrLn('Lua is not available in this version of MK');
  If LogEntry.LI <> Nil Then
    LogEntry.WriteEntry('Lua program ignored (not built in) : ' + Data);
  User.PressEnter;
  End;


Procedure RunLuaExtension(Const Full: AnsiString; Reg: THostRegistry; Secs: LongInt; Args: TStrings; Silent: Boolean);
  Begin
  User.DisplayStrLn('Lua is not available in this version of MK');
  User.PressEnter;
  End;


Function RunLuaScript(Const Full, Text: AnsiString; Reg: THostRegistry; Secs: LongInt; Args: TStrings; Out Err: String): Boolean;
  Begin
  Err := 'Lua is not built into this mk';
  Result := False;
  End;


Function LuaAvailable: Boolean;
  Begin
  Result := False;
  End;


{$ENDIF}


End.
