{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKApiAct;   {What the JSON API can do (API.md "Actions"): run an event now, call a link now, hang up a node.  Each is what the sysop monitor does with its keys.}

{$mode objfpc}{$H+}

Interface

Uses fpjson;

Function ApiRunEvent(Const RunDir: String; N: Integer; Var Code: Integer; Var Err: String): TJSONObject;
  {asks mklisten to run the event now (events.cmd, as mkmon does); 202.  Nil: Code and Err say why (404 no such event, 503 the scheduler does not run)}

Function ApiPollLink(Const RunDir, Link: String; All: Boolean; Var Code: Integer; Var Err: String): TJSONObject;
  {POLL <address> or POLL * on the control socket of the mailer; what the mailer answers is in the result.  Nil: Code and Err}

Function ApiKickNode(Const RunDir, BbsDir: String; N: Integer; Var Code: Integer; Var Err: String; Var Who: String): TJSONObject;
  {hangs up the caller of a node (the 'K' of the monitor); Who is the name that was on it.  Nil: Code and Err}

Implementation

Uses SysUtils, Classes, BaseUnix, Unix, Sockets, MKApiData, MKHostW;


Function ApiRunEvent(Const RunDir: String; N: Integer; Var Code: Integer; Var Err: String): TJSONObject;
  Var
    L: TStringList;
    i: Integer;
    Found: Boolean;
    St: Stat;
    Fd: LongInt;
    S: String;

  Begin
  Result := Nil;
  If (RunDir = '') Or Not FileExists(RunDir + '/events.info') Then
    Begin
    Code := 503;
    Err := 'the scheduler is not running (no events.info)';
    Exit;
    End;
  If (fpStat(RunDir + '/events.info', St) = 0) And (fpTime - St.st_mtime > 15) Then
    Begin
    Code := 503;
    Err := 'the scheduler does not answer (events.info is old)';
    Exit;
    End;
  L := TStringList.Create;
  Found := False;
  Try
    Try
      L.LoadFromFile(RunDir + '/events.info');
    Except
      L.Clear;
    End;
    For i := 0 To L.Count - 1 Do
      If Copy(L[i], 1, 2) = 'E' + #9 Then
        If StrToIntDef(Copy(L[i], 3, Pos(#9, Copy(L[i], 3, 20) + #9) - 1), 0) = N Then
          Found := True;
  Finally
    L.Free;
  End;
  If Not Found Then
    Begin
    Code := 404;
    Err := 'no such event';
    Exit;
    End;
  S := 'RUN ' + IntToStr(N) + #10;
  Fd := fpOpen(PChar(RunDir + '/events.cmd'), O_WRONLY Or O_CREAT Or O_APPEND, &600);
  If (Fd < 0) Or (fpWrite(Fd, S[1], Length(S)) <> Length(S)) Then
    Begin
    If Fd >= 0 Then
      fpClose(Fd);
    Code := 500;
    Err := 'the request to the scheduler could not be written';
    Exit;
    End;
  fpClose(Fd);
  Result := TJSONObject.Create;
  Result.Add('queued', True);
  Result.Add('event', N);
  Code := 202;
  End;


Function ValidLink(Const S: String): Boolean;
  Var
    i: Integer;

  Begin
  Result := (S <> '') And (Length(S) <= 40);
  For i := 1 To Length(S) Do
    If Not (S[i] In ['0'..'9', ':', '/', '.', '@', 'a'..'z', 'A'..'Z', '-']) Then
      Result := False;
  End;


Function ApiPollLink(Const RunDir, Link: String; All: Boolean; Var Code: Integer; Var Err: String): TJSONObject;
  Var
    Sock: LongInt;
    A: TUnixSockAddr;
    Path, Cmd, Buf, Line, Reply: String;
    Raw: Array[0..4095] Of Char;
    N, p: Integer;
    Fds: TPollFd;
    Start: TDateTime;

  Begin
  Result := Nil;
  If Not All Then
    If Not ValidLink(Link) Then
      Begin
      Code := 400;
      Err := 'the link is an address like 1:110/290';
      Exit;
      End;
  Path := RunDir + '/mailer.sock';
  Sock := -1;
  If (RunDir <> '') And (Length(Path) <= 100) Then
    Begin
    Sock := fpSocket(AF_UNIX, SOCK_STREAM, 0);
    If Sock >= 0 Then
      Begin
      FillChar(A, SizeOf(A), 0);
      A.family := AF_UNIX;
      Move(Path[1], A.path, Length(Path));
      If fpConnect(Sock, @A, SizeOf(A)) <> 0 Then
        Begin
        fpClose(Sock);
        Sock := -1;
        End;
      End;
    End;
  If Sock < 0 Then
    Begin
    Code := 503;
    Err := 'the mailer is not running';
    Exit;
    End;
  If All Then
    Cmd := 'POLL *'#10
  Else
    Cmd := 'POLL ' + Link + #10;
  fpSend(Sock, @Cmd[1], Length(Cmd), MSG_NOSIGNAL);
  Buf := '';
  Reply := '';
  Start := Now;
  While (Reply = '') And ((Now - Start) * 86400 < 4) Do
    Begin
    Fds.fd := Sock;
    Fds.events := POLLIN;
    Fds.revents := 0;
    If fpPoll(@Fds, 1, 300) <= 0 Then
      Continue;
    N := fpRecv(Sock, @Raw[0], SizeOf(Raw), MSG_NOSIGNAL);
    If N <= 0 Then
      Break;
    SetLength(Line, N);
    Move(Raw[0], Line[1], N);
    Buf := Buf + Line;
    Repeat
      p := Pos(#10, Buf);
      If p > 0 Then
        Begin
        Line := Trim(Copy(Buf, 1, p - 1));
        Delete(Buf, 1, p);
        If (Copy(Line, 1, 4) = 'ACK ') Or (Copy(Line, 1, 4) = 'ERR ') Or (Line = 'ACK') Then
          Reply := Line;
        End;
    Until (p = 0) Or (Reply <> '');
    End;
  fpClose(Sock);
  If Reply = '' Then
    Begin
    Code := 504;
    Err := 'the mailer did not answer';
    Exit;
    End;
  If Copy(Reply, 1, 3) = 'ERR' Then
    Begin
    If Pos('is not a link', Reply) > 0 Then
      Code := 404
    Else
      Code := 409;
    Err := Trim(Copy(Reply, 5, 300));
    Exit;
    End;
  Result := TJSONObject.Create;
  Result.Add('ok', True);
  Result.Add('reply', Trim(Copy(Reply, 5, 300)));
  Code := 200;
  End;


Function ApiKickNode(Const RunDir, BbsDir: String; N: Integer; Var Code: Integer; Var Err: String; Var Who: String): TJSONObject;
  Var
    Nodes: TJSONObject;
    Arr: TJSONArray;
    i: Integer;
    Found: Boolean;
    Reply: String;

  Begin
  Result := Nil;
  Who := '';
  Found := False;
  Nodes := ApiNodes(RunDir, BbsDir);
  Try
    Arr := TJSONArray(Nodes.Find('nodes'));
    If Arr <> Nil Then
      For i := 0 To Arr.Count - 1 Do
        If TJSONObject(Arr[i]).Get('node', 0) = N Then
          Begin
          Found := True;
          Who := TJSONObject(Arr[i]).Get('user', '');
          End;
  Finally
    Nodes.Free;
  End;
  If Not Found Then
    Begin
    Code := 404;
    Err := 'no caller on that node';
    Exit;
    End;
  If Not HwNodeCommand(RunDir, N, 'K', 0, Reply) Then
    Begin
    Code := 502;
    Err := Reply;
    Exit;
    End;
  Result := TJSONObject.Create;
  Result.Add('kicked', True);
  Result.Add('node', N);
  Result.Add('user', Who);
  Code := 200;
  End;


End.
