{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKUpCore;   {What an upload has to pass, without a caller on the screen: the tests and the scanner of uploads.cfg, the quarantine, the files.bbs line; used by menu command 173 (MKUpload) and by the JSON API (PUT /v1/areas/files/<area>/<name>)}

{$MODE OBJFPC}
{$H+}

Interface

Uses Classes, MKUpCfg;

Type
  TUpLogProc = Procedure(Const S: String);

Var
  UpLog: TUpLogProc = Nil;             {where the lines for the log go (the BBS log for mk, the API log for mkapi); none: nowhere}

Function MoveFile(Const From, To_: String): Boolean;
Function RunTool(Cfg: TUpCfg; Const Cmd, Work, FileName: String; Out Output: String): Integer;
  {the command of uploads.cfg for the file (in Work): its exit code; -1 the program is not there (it is logged once), -2 the time limit (the program is killed), -3 it could not be started.
   In the sandbox when the settings say so and bubblewrap works: no network, the directory of the file read only}
Function FirstLine(Const S: String): String;
Procedure CleanDiz(Const Raw: String; Desc: TStrings);
Function FreeMB(Const Dir: String): Int64;
Procedure Quarantine(Const QDir, Path, Clean, Reason, Output: String; Area: Word; Const Caller: String);

Function ApiUpload(Area: Integer; Const UserName, FileName, BodyFile, DescText: String; Var Code: Integer; Var Err: String; Var Stored: String; Var Size: Int64; Desc: TStrings): Boolean;
  {a file of the API (the body is in BodyFile) as an upload of the user that the token names: his access to the area, the name made safe, the limit of the area, the test, the scanner (a file that fails goes to the quarantine),
   the description (DescText, else FILE_ID.DIZ), the line in the list, the credit of the user.  False: Code (403, 404, 409, 413, 422, 503, 507 ...) and Err say why.  The upload hook is not run.}

Function DosFromUtf8(Const S: String): String;

Implementation

Uses SysUtils, BaseUnix, Unix, Process, MKDoorCfg, MKSandbox, MKGlobT, MKDoor, MKCfgAbs, MKFile, MKString, MKFileList, MKCp437;

Procedure ULog(Const S: String);
  Begin
  If Assigned(UpLog) Then
    UpLog(S);
  End;


Function MoveFile(Const From, To_: String): Boolean;
  Begin
  MoveFile := mfRenameFile(From, To_);
  If Not mfFileExists(To_) Then
    Begin
    If CopyFile(From, To_) Then
      Begin
      mfDeleteFile(From);
      MoveFile := True;
      End;
    End;
  End;


Var
  SandboxNoted: Boolean = False;
  MissingNoted: String = '|';


Function FindProgram(Const Prog: String): String;
  Begin
  If Pos('/', Prog) > 0 Then
    Begin
    If mfFileExists(Prog) Then
      FindProgram := Prog
    Else
      FindProgram := '';
    End
  Else
    FindProgram := FileSearch(Prog, GetEnvironmentVariable('PATH'));
  End;


Function RunTool(Cfg: TUpCfg; Const Cmd, Work, FileName: String; Out Output: String): Integer;
  {the command of uploads.cfg for the file (in Work): its exit code; -1 the program is not there (it is logged once), -2 the time limit (the program is killed), -3 it could not be started.
   In the sandbox when the settings say so and bubblewrap works: no network, the directory of the file read only}
  Var
    Args: TStringList;
    DC: TDoorCfg;
    Prog, Bw, Why, Script: String;
    PR: TProcess;
    RO, RW: TStringList;
    Buf: Array[0..4095] Of Byte;
    n: LongInt;
    T0: Int64;
    Sandboxed: Boolean;
    i: Integer;

  Begin
  Output := '';
  RunTool := -3;
  Args := TStringList.Create;
  Try
    If Not SplitCommand(Cmd, FileName, Work, Args) Then
      Exit;
    Prog := FindProgram(Args[0]);
    If Prog = '' Then
      Begin
      If Pos('|' + Args[0] + '|', MissingNoted) = 0 Then
        Begin
        MissingNoted := MissingNoted + Args[0] + '|';
        ULog('Upload: the program ' + Args[0] + ' of uploads.cfg is not installed: its test is skipped');
        End;
      RunTool := -1;
      Exit;
      End;
    Args[0] := Prog;
    Sandboxed := False;
    Script := ExcludeTrailingPathDelimiter(Work) + '.sh';
    If Cfg.Sandbox Then
      Begin
      DC := TDoorCfg.Create;
      RO := TStringList.Create;
      RW := TStringList.Create;
      Try
        DC.Load(IncludeTrailingPathDelimiter(Config^.GetBbsPath) + 'doors.cfg');
        Bw := FindBwrap(DC.SbProgram);
        If SandboxWorks(Bw, Why) Then
          Begin
          RO.Add(ExcludeTrailingPathDelimiter(Work));
          RO.AddStrings(DC.SbROBinds);
          RO.AddStrings(Cfg.ROBinds);
          RW.AddStrings(DC.SbBinds);
          RW.AddStrings(Cfg.Binds);
          Sandboxed := SandboxWrapper(Script, Bw, 'default', ExcludeTrailingPathDelimiter(Work), RW, RO);
          End
        Else If Not SandboxNoted Then
          Begin
          SandboxNoted := True;
          ULog('Upload: no sandbox for the tests (' + Why + '): they run unwrapped');
          End;
      Finally
        DC.Free;
        RO.Free;
        RW.Free;
      End;
      End;
    PR := TProcess.Create(Nil);
    Try
      If Sandboxed Then
        Begin
        PR.Executable := Script;
        For i := 0 To Args.Count - 1 Do
          PR.Parameters.Add(Args[i]);
        End
      Else
        Begin
        PR.Executable := Args[0];
        For i := 1 To Args.Count - 1 Do
          PR.Parameters.Add(Args[i]);
        End;
      PR.CurrentDirectory := ExcludeTrailingPathDelimiter(Work);
      PR.Options := [poUsePipes, poStderrToOutput];
      Try
        PR.Execute;
      Except
        RunTool := -3;
        Exit;
      End;
      T0 := GetTickCount64;
      While PR.Running Or (PR.Output.NumBytesAvailable > 0) Do
        Begin
        If PR.Output.NumBytesAvailable > 0 Then
          Begin
          n := PR.Output.Read(Buf, SizeOf(Buf));
          If (n > 0) And (Length(Output) < 8000) Then
            Begin
            SetLength(Output, Length(Output) + n);
            Move(Buf, Output[Length(Output) - n + 1], n);
            End;
          End
        Else
          Sleep(20);
        If (GetTickCount64 - T0) > Int64(Cfg.Timeout) * 1000 Then
          Begin
          PR.Terminate(9);
          RunTool := -2;
          Exit;
          End;
        End;
      RunTool := PR.ExitStatus;
      If PR.ExitStatus > 255 Then
        RunTool := (PR.ExitStatus Shr 8) And 255;          {the status as wait gives it: the exit code is in the second byte}
    Finally
      PR.Free;
      If Sandboxed Then
        mfDeleteFile(Script);
    End;
  Finally
    Args.Free;
  End;
  End;


Function FirstLine(Const S: String): String;
  {the first line that says something, without control characters, 70 characters at most}
  Var
    L: TStringList;
    i, j: Integer;
    T: String;

  Begin
  FirstLine := '';
  L := TStringList.Create;
  Try
    L.Text := S;
    For i := 0 To L.Count - 1 Do
      Begin
      T := '';
      For j := 1 To Length(L[i]) Do
        If L[i][j] >= ' ' Then
          T := T + L[i][j];
      T := Trim(T);
      If T <> '' Then
        Begin
        FirstLine := Copy(T, 1, 70);
        Exit;
        End;
      End;
  Finally
    L.Free;
  End;
  End;


Procedure CleanDiz(Const Raw: String; Desc: TStrings);
  {FILE_ID.DIZ as description lines: control characters and the high characters of the DOS days become blanks or are dropped, empty lines at the start and the end go, 10 lines at most}
  Var
    L: TStringList;
    i, j: Integer;
    T: String;

  Begin
  Desc.Clear;
  L := TStringList.Create;
  Try
    L.Text := Raw;
    For i := 0 To L.Count - 1 Do
      Begin
      T := '';
      For j := 1 To Length(L[i]) Do
        If (L[i][j] >= ' ') And (L[i][j] < #127) Then
          T := T + L[i][j]
        Else If L[i][j] = #9 Then
          T := T + ' ';
      T := TrimRight(T);
      If (T = '') And (Desc.Count = 0) Then
        Continue;
      Desc.Add(T);
      End;
    While (Desc.Count > 0) And (Trim(Desc[Desc.Count - 1]) = '') Do
      Desc.Delete(Desc.Count - 1);
    While Desc.Count > 10 Do
      Desc.Delete(Desc.Count - 1);
    For i := 0 To Desc.Count - 1 Do
      Desc[i] := Copy(Trim(Desc[i]), 1, 60);
  Finally
    L.Free;
  End;
  End;


Function FreeMB(Const Dir: String): Int64;
  {MB free on the disk of Dir for the BBS user; -1 when it cannot be told}
  Var
    B: TStatFS;

  Begin
  FreeMB := -1;
  If fpStatFS(PChar(ExcludeTrailingPathDelimiter(Dir)), @B) = 0 Then
    FreeMB := (Int64(B.bavail) * B.bsize) Div 1048576;
  End;


Procedure Quarantine(Const QDir, Path, Clean, Reason, Output: String; Area: Word; Const Caller: String);
  {the refused file moves to QDir under a name with the date, and the note says who, where, why, and what the command printed.  '' = deleted}
  Var
    Stamp, Dest: String;
    N: TStringList;

  Begin
  If QDir = '' Then
    Begin
    mfDeleteFile(Path);
    Exit;
    End;
  mfForceDirs(QDir);
  Stamp := FormatDateTime('yyyymmdd-hhnnss', Now);
  Dest := IncludeTrailingPathDelimiter(QDir) + Stamp + '-' + Clean;
  If Not MoveFile(Path, Dest) Then
    Begin
    mfDeleteFile(Path);
    Exit;
    End;
  N := TStringList.Create;
  Try
    N.Add('file:    ' + Clean);
    N.Add('area:    ' + IntToStr(Area));
    N.Add('caller:  ' + Caller);
    N.Add('when:    ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    N.Add('why:     ' + Reason);
    If Trim(Output) <> '' Then
      Begin
      N.Add('output:');
      N.Add(Copy(Output, 1, 2000));
      End;
    Try
      mfSaveList(N, Dest + '.why');
    Except
    End;
  Finally
    N.Free;
  End;
  End;


Function DosFromUtf8(Const S: String): String;
  {UTF-8 text as the DOS character set (CP437); what has no place there becomes ?}
  Var
    i, n, Extra: Integer;
    U: Cardinal;
    B: Byte;
    C: Byte;

  Begin
  Result := '';
  i := 1;
  While i <= Length(S) Do
    Begin
    C := Ord(S[i]);
    If C < $80 Then
      Begin
      Result := Result + S[i];
      Inc(i);
      Continue;
      End;
    Extra := 0;
    U := $FFFD;
    If (C And $E0) = $C0 Then
      Begin U := C And $1F; Extra := 1; End
    Else If (C And $F0) = $E0 Then
      Begin U := C And $0F; Extra := 2; End
    Else If (C And $F8) = $F0 Then
      Begin U := C And $07; Extra := 3; End;
    If Extra = 0 Then
      Begin
      Result := Result + '?';
      Inc(i);
      Continue;
      End;
    For n := 1 To Extra Do
      If (i + n <= Length(S)) And ((Ord(S[i + n]) And $C0) = $80) Then
        U := (U Shl 6) Or (Ord(S[i + n]) And $3F)
      Else
        U := $FFFD;
    Inc(i, Extra + 1);
    If U > $FFFF Then
      B := 0
    Else
      B := Utf8ToCp437(Word(U));
    If B = 0 Then
      Result := Result + '?'
    Else
      Result := Result + Chr(B);
    End;
  End;


Function ApiUpload(Area: Integer; Const UserName, FileName, BodyFile, DescText: String; Var Code: Integer; Var Err: String; Var Stored: String; Var Size: Int64; Desc: TStrings): Boolean;
  Var
    Sec: SecType;
    Dir, Work, Clean, QDir, Reason, Out_, Cmd, Ask, Raw, Dest: String;
    Cfg: TUpCfg;
    Ty, Rc, Ai: Integer;
    Min: LongInt;
    Diz, Lines: TStringList;
    i: Integer;

  Begin
  Result := False;
  Stored := '';
  Size := 0;
  If UserName = '' Then
    Begin
    Code := 403;
    Err := 'the token does not name a user (-u): the file is credited to a user';
    Exit;
    End;
  If (Area < 1) Or (Area > Config^.GetMaxFileAreas) Or (Config^.GetFileAreaName(Area) = '') Then
    Begin
    Code := 404;
    Err := 'no such file area';
    Exit;
    End;
  User.Init;
  User.SetUserBbsType(DetectBbsType);
  User.GetUserPos(UserName);
  If Not User.UserFound Then
    Begin
    Code := 403;
    Err := 'the user of the token is not there';
    Exit;
    End;
  User.ReadUser;
  Prompts.Init;                       {the library asks for prompt texts: the language file, so that a missing string is empty}
  Prompts.Load(Config^.FindBbsFile(Config^.GetLangFile(1) + '.lc') + Config^.GetLangFile(1) + '.lc');
  If (User.UserInfo^.ExitInfo.User.Attr And 1) <> 0 Then            {1 = deleted}
    Begin
    Code := 403;
    Err := 'the user of the token is deleted';
    Exit;
    End;
  User.GetUserSec(Sec);
  If (Not Config^.FileULAccess(Area, Sec)) Or Config^.GetFileNoUl(Area) Then
    Begin
    Code := 403;
    Err := 'uploads are not allowed in this area for this user';
    Exit;
    End;
  Dir := WithBackSlash(Config^.GetFileAreaPath(Area));
  If (Dir = '') Or Not mfDirExists(Dir) Then
    Begin
    Code := 503;
    Err := 'the folder of the file area is not there';
    Exit;
    End;
  Clean := UploadName(FileName);
  If Clean = '' Then
    Begin
    Code := 400;
    Err := 'the file name has nothing usable in it (A-Z a-z 0-9 . _ - + only)';
    Exit;
    End;
  If InArea(Dir, Clean) Then
    Begin
    Code := 409;
    Err := 'there is a file of that name in the area already';
    Exit;
    End;
  Size := SizeFile(BodyFile);
  If Size <= 0 Then
    Begin
    Code := 400;
    Err := 'the file is empty';
    Exit;
    End;
  Cfg := TUpCfg.Create;
  Diz := TStringList.Create;
  Lines := TStringList.Create;
  Work := '';
  Try
    Cfg.Load(IncludeTrailingPathDelimiter(Config^.GetBbsPath) + 'uploads.cfg');
    QDir := Cfg.QuarantineOf(Area);
    Ai := Cfg.AreaIndex(Area);
    If (Not Cfg.QuarSet) And ((Ai < 0) Or (Not Cfg.Areas[Ai].QuarSet)) Then
      QDir := IncludeTrailingPathDelimiter(Config^.GetBbsPath) + 'quarantine';
    Min := Cfg.MinFreeOf(Area);
    If (Min > 0) And (FreeMB(Dir) >= 0) And (FreeMB(Dir) < Min) Then
      Begin
      Code := 507;
      Err := 'there is not enough free disk space for an upload now';
      ULog('Upload refused: only ' + IntToStr(FreeMB(Dir)) + ' MB free for area ' + IntToStr(Area));
      Exit;
      End;
    If (Cfg.MaxSizeOf(Area) > 0) And (Size > Int64(Cfg.MaxSizeOf(Area)) * 1024) Then
      Begin
      Code := 413;
      Err := 'it is too large, the limit (KB): ' + IntToStr(Cfg.MaxSizeOf(Area));
      Exit;
      End;
    Work := CreateTempDir(Config^.GetTempPath);
    If Work = '' Then
      Work := CreateTempDir(ExtractFilePath(BodyFile));          {the folder of the request, when the BBS has no temp directory that works}
    If Work = '' Then
      Begin
      Code := 503;
      Err := 'no work directory';
      Exit;
      End;
    Work := WithBackSlash(Work);
    If Not MoveFile(BodyFile, Work + Clean) Then
      Begin
      Code := 503;
      Err := 'the file could not be put in the work directory';
      Exit;
      End;
    Reason := '';
    Out_ := '';
    Ty := Cfg.TypeFor(Clean);
    If (Ty >= 0) And (Cfg.Types[Ty].Test <> '') Then
      Begin
      Rc := RunTool(Cfg, Cfg.Types[Ty].Test, Work, Clean, Out_);
      If Rc = -2 Then
        Reason := 'it failed its test: time limit'
      Else If (Rc > 0) Or (Rc = -3) Then
        Begin
        Reason := 'it failed its test: ' + FirstLine(Out_);
        If FirstLine(Out_) = '' Then
          Reason := Reason + 'exit ' + IntToStr(Rc);
        End;
      End;
    If Reason = '' Then
      Begin
      Cmd := Cfg.ScanOf(Area);
      If Cmd <> '' Then
        Begin
        Rc := RunTool(Cfg, Cmd, Work, Clean, Out_);
        If Rc = 1 Then
          Reason := 'the scanner found something: ' + FirstLine(Out_)
        Else If Rc <> 0 Then
          Begin
          If Rc <> -1 Then
            ULog('Upload: the scanner failed for ' + Clean + ' (' + IntToStr(Rc) + ') ' + FirstLine(Out_));
          If Cfg.ScanFail <> 'accept' Then
            Begin
            Code := 503;
            Err := 'it could not be checked, try again later';
            Quarantine(QDir, Work + Clean, Clean, Err, Out_, Area, UserName);
            Exit;
            End;
          End;
        End;
      End;
    If Reason <> '' Then
      Begin
      ULog('Upload refused: ' + Clean + ' by ' + UserName + ' in area ' + IntToStr(Area) + ': ' + Reason);
      Quarantine(QDir, Work + Clean, Clean, Reason, Out_, Area, UserName);
      Code := 422;
      Err := Reason;
      Exit;
      End;
    Ask := Cfg.AskOf(Area);
    If (Ty >= 0) And (Cfg.Types[Ty].Diz <> '') Then
      Begin
      Rc := RunTool(Cfg, Cfg.Types[Ty].Diz, Work, Clean, Raw);
      If Rc = 0 Then
        CleanDiz(Raw, Diz);
      End;
    Desc.Clear;
    If (Ask <> 'never') And (Trim(DescText) <> '') Then
      Begin
      Lines.Text := StringReplace(DosFromUtf8(DescText), #10, LineEnding, [rfReplaceAll]);
      For i := 0 To Lines.Count - 1 Do
        If (Trim(Lines[i]) <> '') And (Desc.Count < 10) Then
          Desc.Add(Copy(Trim(Lines[i]), 1, 60));
      End;
    If Desc.Count = 0 Then
      Desc.AddStrings(Diz);
    Dest := Dir + Clean;
    If Not MoveFile(Work + Clean, Dest) Then
      Begin
      Code := 503;
      Err := 'the file could not be stored';
      ULog('Upload failed (cannot be stored): ' + Dest);
      Exit;
      End;
    Try
      AddListing(Dir, Config^.GetFileListPath(Area), Clean, Desc);
    Except
      ULog('Upload: the file list of area ' + IntToStr(Area) + ' cannot be written');
    End;
    User.UpdateForUL(Size);
    User.WriteUser;
    ULog('Upload: ' + Clean + ' (' + IntToStr(Size) + ' bytes) in area ' + IntToStr(Area) + ' by ' + UserName + ' (API)');
    Stored := Clean;
    Code := 201;
    Result := True;
  Finally
    If Work <> '' Then
      Begin
      CleanDir(Work);
      mfRmDir(ExcludeTrailingPathDelimiter(Work));
      If IoResult <> 0 Then;
      End;
    Cfg.Free;
    Diz.Free;
    Lines.Free;
  End;
  End;


End.
